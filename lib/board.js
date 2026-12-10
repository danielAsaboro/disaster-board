import Autobase from 'autobase'
import Corestore from 'corestore'
import Hyperbee from 'hyperbee'
import Hyperdrive from 'hyperdrive'
import HyperDHT from 'hyperdht'
import Hyperswarm from 'hyperswarm'
import crypto from 'hypercore-crypto'
import b4a from 'b4a'
import { EventEmitter } from 'events'
import { validate, normalizeName, MAX_PHOTO } from './schema.js'

// Any one phone can post this many times before apply starts ignoring it.
// Counted inside the view, so every peer enforces the same limit.
const MAX_POSTS_PER_WRITER = 500

export class Board extends EventEmitter {
  constructor(storage, { key = null, bootstrap, swarm = true } = {}) {
    super()
    this.store = new Corestore(storage)
    this.base = new Autobase(this.store, key && toBuffer(key), {
      valueEncoding: 'json',
      // Lets a phone that was never added post anyway. apply() decides
      // whether the post counts, so nobody has to approve writers mid-flood.
      optimistic: true,
      ackInterval: 1000,
      open,
      apply
    })
    // Our photos: a Hyperdrive in its own namespace of the same Corestore,
    // so one replication stream per phone carries posts and photos alike.
    this.drive = new Hyperdrive(this.store.namespace('photos'))
    this.dht = null
    this.swarm = null
    this._relayed = 0
    this._relaying = Promise.resolve()
    this._posting = Promise.resolve()
    this._swarmOpts = swarm ? { bootstrap } : null
    this.base.on('update', () => {
      this.emit('update')
      this._relayPhotos()
    })
  }

  async ready() {
    await this.base.ready()
    await this.drive.ready()
    if (this._swarmOpts) {
      // Derived from the Corestore's primary key, so this phone keeps the
      // same identity on the DHT across restarts and peers can recognise it.
      const keyPair = await this.store.createKeyPair('swarm', IDENTITY)
      this.dht = new HyperDHT({ bootstrap: this._swarmOpts.bootstrap, keyPair })
      this.swarm = new Hyperswarm({ dht: this.dht, keyPair })
      this.swarm.on('connection', (conn) => {
        this.base.replicate(conn)
        this.emit('peer', conn)
      })
      this.swarm.join(this.base.discoveryKey)
    }
  }

  // Our public key on the DHT.
  get peerKey() {
    return this.swarm ? b4a.toString(this.swarm.keyPair.publicKey, 'hex') : null
  }

  get key() {
    return b4a.toString(this.base.key, 'hex')
  }

  get id() {
    return b4a.toString(this.base.local.key, 'hex')
  }

  get peers() {
    return this.swarm ? this.swarm.connections.size : 0
  }

  // The phones we are connected to right now, by their swarm key.
  get connections() {
    if (!this.swarm) return []
    return [...this.swarm.connections].map((c) => b4a.toString(c.remotePublicKey, 'hex'))
  }

  // Our own posts no other phone has yet. Hypercore keeps, on disk, the
  // longest run of our core any peer has told us it holds, so this survives
  // restarts and counts what peers really have, not a guess.
  get outbox() {
    const local = this.base.local
    return Math.max(0, local.length - local.remoteContiguousLength)
  }

  // Whether some other phone holds the block at this index of our core.
  delivered(index) {
    return index < this.base.local.remoteContiguousLength
  }

  // Name and area of the board, posted once by whoever started it.
  async meta() {
    const node = await this.base.view.get('meta')
    return node && node.value
  }

  start({ name, area }) {
    return this.post({ type: 'meta', name, area })
  }

  // Returns the post's id, which is unforgeable: the author's core key and
  // the position of the block in that core.
  post(op) {
    const value = { ...op, at: op.at || Date.now() }
    const err = validate(value)
    if (err) return Promise.reject(new Error(err))
    // One append at a time, so the length we read back is our own block's.
    const done = this._posting.then(async () => {
      await this.base.append(value, { optimistic: !this.base.writable })
      await this.base.update()
      return postId(this.base.local.key, this.base.local.length)
    })
    this._posting = done.catch(() => {})
    return done
  }

  missing(person) {
    return this.post({ type: 'person', status: 'missing', ...person })
  }

  safe(person) {
    return this.post({ type: 'person', status: 'safe', ...person })
  }

  help(offer) {
    return this.post({ type: 'help', ...offer })
  }

  update(ref, status, note = '', by) {
    return this.post({ type: 'update', ref, status, note, by })
  }

  async get(id) {
    const node = await this.base.view.get('post/' + id)
    return node && node.value
  }

  async list({ type, status } = {}) {
    const prefix = status ? 'status/' + status + '/' : 'post/'
    const out = []
    for await (const { value } of this.base.view.createReadStream(range(prefix))) {
      const post = status ? await this.get(value) : value
      if (post && (!type || post.type === type)) out.push(post)
    }
    return out.sort((a, b) => b.at - a.at)
  }

  // People reported missing who someone else has since reported safe
  // under the same name. A lead to check, not proof.
  async matches() {
    const out = []
    for (const person of await this.list({ status: 'missing' })) {
      const prefix = 'name/' + normalizeName(person.name) + '/'
      for await (const { value } of this.base.view.createReadStream(range(prefix))) {
        const other = await this.get(value)
        if (other && other.id !== person.id && other.status === 'safe') {
          out.push({ missing: person, safe: other })
        }
      }
    }
    return out
  }

  // Stores the photo in our drive and returns the reference a post carries.
  // Named by content hash, so posting the same photo twice stores it once.
  async addPhoto(bytes) {
    if (bytes.byteLength > MAX_PHOTO) throw new Error('photo is larger than ' + MAX_PHOTO + ' bytes')
    const name = b4a.toString(crypto.hash(bytes), 'hex') + '.jpg'
    await this.drive.put('/' + name, bytes)
    return b4a.toString(this.drive.key, 'hex') + '/' + name
  }

  // Reads a photo from whichever drive holds it. Only that photo's blocks
  // are fetched (sparse), from any connected phone that has them.
  async photo(ref, { timeout = 10000 } = {}) {
    const [driveKey, name] = ref.split('/')
    if (driveKey === b4a.toString(this.drive.key, 'hex')) return this.drive.get('/' + name)
    // Hyperdrive closes the Corestore it is given, so it gets its own session.
    const drive = new Hyperdrive(this.store.session(), b4a.from(driveKey, 'hex'))
    try {
      // A drive we have never seen has length 0 here, and a lookup in an
      // empty tree returns at once. Ask connected peers for its length first.
      await drive.ready()
      if (drive.core.length === 0) await drive.core.update({ wait: true })
      const entry = await drive.entry('/' + name, { wait: true, timeout })
      if (!entry || !entry.value.blob || entry.value.blob.byteLength > MAX_PHOTO) return null
      return await drive.get('/' + name, { wait: true, timeout })
    } finally {
      await drive.close()
    }
  }

  // Every phone fetches the photos of new posts as they arrive, so it can
  // hand them on later to phones the poster never meets. Walks only what
  // changed in the view since last time.
  _relayPhotos() {
    this._relaying = this._relaying.then(async () => {
      // A snapshot, so the view cannot move while we walk it.
      const view = this.base.view.snapshot()
      const refs = []
      try {
        for await (const { left } of view.createDiffStream(this._relayed, range('post/'))) {
          if (left && left.value.photo) refs.push(left.value.photo)
        }
        this._relayed = view.version
      } catch {
        // The view was reordered by a peer we just met: walk it all again.
        this._relayed = 0
        return
      } finally {
        await view.close()
      }
      for (const ref of refs) await this.photo(ref).catch(() => null)
    })
  }

  close() {
    if (!this._closing) this._closing = this._close()
    return this._closing
  }

  async _close() {
    await this._relaying
    await this.drive.close()
    if (this.swarm) await this.swarm.destroy()
    await this.base.close()
    await this.store.close()
  }
}

// The phone's network identity is derived on a namespace reserved for it.
// createKeyPair(name) alone shares a key space with named logs, so a log that
// happened to be called "waterline/swarm" would sign with the network key.
// No namespace() chain can reach this one: it is hashed from its own label,
// the way Corestore makes its own root namespace.
const [IDENTITY] = crypto.namespace('waterline/identity', 1)

// The Hyperbee extension stays on (the default): a fresh phone's cold read
// asks a peer that already has the view which blocks it will touch, and
// fetches them in one wave, two or three round trips instead of nine to fifteen.
function open(store) {
  return new Hyperbee(store.get('view'), {
    keyEncoding: 'utf-8',
    valueEncoding: 'json'
  })
}

// Runs on every peer, in the same order, and may be undone and rerun when
// new posts arrive from a peer we just met. It must only read and write the view.
async function apply(nodes, view, host) {
  for (const node of nodes) {
    const op = node.value
    if (op === null || validate(op)) continue

    const author = b4a.toString(node.from.key, 'hex')
    const counter = await view.get('writer/' + author)
    const count = counter ? counter.value : 0
    if (count >= MAX_POSTS_PER_WRITER) continue

    // First valid post from a stranger: let them in as a non-indexing
    // writer so their later posts are ordinary appends.
    if (counter === null && !b4a.equals(node.from.key, host.key)) {
      await host.addWriter(node.from.key, { indexer: false })
    }
    await view.put('writer/' + author, count + 1)

    const id = postId(node.from.key, node.length)
    if (op.type === 'meta') {
      // Only the board's creator names it.
      if (b4a.equals(node.from.key, host.key)) await view.put('meta', { name: op.name, area: op.area || '' })
      continue
    }
    if (op.type === 'update') await applyUpdate(view, op, id, author)
    else await applyPost(view, op, id, author)
  }
}

async function applyPost(view, op, id, author) {
  const post = { ...op, id, author, updates: [] }
  await view.put('post/' + id, post)
  if (op.type === 'person') {
    await view.put('status/' + op.status + '/' + id, id)
    await view.put('name/' + normalizeName(op.name) + '/' + id, id)
  }
}

async function applyUpdate(view, op, id, author) {
  const target = await view.get('post/' + op.ref)
  if (!target) return
  const post = target.value
  if (post.type === 'person') {
    await view.del('status/' + post.status + '/' + post.id)
    await view.put('status/' + op.status + '/' + post.id, post.id)
    post.status = op.status
  } else {
    post.status = op.status
  }
  post.updates.push({ id, author, by: op.by, status: op.status, note: op.note, at: op.at })
  await view.put('post/' + post.id, post)
}

function postId(key, length) {
  return b4a.toString(key, 'hex') + '.' + (length - 1)
}

function range(prefix) {
  return { gte: prefix, lt: prefix + '\xff' }
}

function toBuffer(key) {
  return typeof key === 'string' ? b4a.from(key, 'hex') : key
}
