import Autobase from 'autobase'
import Corestore from 'corestore'
import Hyperbee from 'hyperbee'
import Hyperswarm from 'hyperswarm'
import b4a from 'b4a'
import { EventEmitter } from 'events'
import { validate, normalizeName } from './schema.js'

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
    this.swarm = null
    this._posting = Promise.resolve()
    this._delivered = 0
    this._swarmOpts = swarm ? { bootstrap } : null
    this.base.on('update', () => this.emit('update'))
  }

  async ready() {
    await this.base.ready()
    // Remember how much of our core a phone held when it left, so posts it
    // carries away stop counting as waiting.
    this.base.local.on('peer-remove', (peer) => {
      this._delivered = Math.max(this._delivered, peer.remoteContiguousLength)
    })
    if (this._swarmOpts) {
      this.swarm = new Hyperswarm({ bootstrap: this._swarmOpts.bootstrap })
      this.swarm.on('connection', (conn) => {
        this.base.replicate(conn)
        this.emit('peer', conn)
      })
      this.swarm.join(this.base.discoveryKey)
    }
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

  // Our own posts no connected phone has yet. Read from what each peer says
  // it holds of our core, so it is what they really have, not a guess.
  get outbox() {
    const local = this.base.local
    for (const peer of local.peers) this._delivered = Math.max(this._delivered, peer.remoteContiguousLength)
    return Math.max(0, local.length - this._delivered)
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

  async close() {
    if (this.swarm) await this.swarm.destroy()
    await this.base.close()
    await this.store.close()
  }
}

function open(store) {
  return new Hyperbee(store.get('view'), {
    keyEncoding: 'utf-8',
    valueEncoding: 'json',
    extension: false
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
