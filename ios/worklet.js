// Runs inside the app on its own Bare thread. It owns the Board and talks to
// SwiftUI over Bare.IPC, one JSON message per line.
import { Board } from '../lib/board.js'
import b4a from 'b4a'

const { IPC } = Bare

const storage = arg('--storage')
const key = arg('--key')

const board = new Board(storage, { key })
await board.ready()

send({ event: 'ready', key: board.key, id: board.id })

let pending = null
const changed = () => {
  // Coalesce bursts of updates while a big sync lands.
  if (pending) return
  pending = setTimeout(() => {
    pending = null
    sendState().catch((err) => send({ event: 'error', message: err.message }))
  }, 100)
}

board.on('update', changed)
board.on('peer', (conn) => {
  changed()
  conn.on('close', changed)
})
// Remote lengths change without a view update, so the outbox needs a tick.
setInterval(changed, 2000)
changed()

let buffered = ''
IPC.on('data', (data) => {
  buffered += data.toString()
  let newline
  while ((newline = buffered.indexOf('\n')) !== -1) {
    const line = buffered.slice(0, newline)
    buffered = buffered.slice(newline + 1)
    handle(JSON.parse(line))
      .then((id) => msgId(line) && send({ event: 'done', req: msgId(line), id }))
      .catch((err) => send({ event: 'error', req: msgId(line), message: err.message }))
  }
})

Bare.on('suspend', () => board.swarm && board.swarm.suspend())
Bare.on('resume', () => board.swarm && board.swarm.resume())

async function handle(msg) {
  let id = null
  if (msg.cmd === 'post') id = await board.post(msg.op)
  else if (msg.cmd === 'update') id = await board.update(msg.ref, msg.status, msg.note, msg.by)
  else if (msg.cmd === 'start') id = await board.start({ name: msg.name, area: msg.area })
  else if (msg.cmd === 'addPhoto') return board.addPhoto(b4a.from(msg.data, 'base64'))
  else if (msg.cmd === 'photo') {
    const bytes = await board.photo(msg.ref)
    return bytes ? b4a.toString(bytes, 'base64') : null
  }
  changed()
  return id
}

async function sendState() {
  send({
    event: 'state',
    meta: await board.meta(),
    me: board.id,
    peers: board.connections,
    outbox: board.outbox,
    posts: (await board.list()).map(withDelivery)
  })
}

// Marks our own posts (and updates) that no other phone has yet.
function withDelivery(post) {
  const mine = (id) => id.startsWith(board.id + '.')
  const index = (id) => Number(id.slice(id.lastIndexOf('.') + 1))
  const waiting = [post, ...post.updates].some((p) => mine(p.id) && !board.delivered(index(p.id)))
  return { ...post, waiting }
}

function msgId(line) {
  try {
    return JSON.parse(line).req || null
  } catch {
    return null
  }
}

function send(msg) {
  IPC.write(JSON.stringify(msg) + '\n')
}

function arg(name) {
  const i = Bare.argv.indexOf(name)
  return i === -1 ? null : Bare.argv[i + 1]
}
