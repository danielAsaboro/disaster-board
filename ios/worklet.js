// Runs inside the iPad app on its own Bare thread. It owns the Board and
// talks to the SwiftUI side over Bare.IPC, one JSON message per line.
import { Board } from '../lib/board.js'

const { IPC } = Bare

const storage = arg('--storage')
const key = arg('--key')

const board = new Board(storage, { key })
await board.ready()

send({ event: 'ready', key: board.key, id: board.id })
board.on('update', sendState)
board.on('peer', (conn) => {
  sendState()
  conn.on('close', sendState)
})
await sendState()

let buffered = ''
IPC.on('data', (data) => {
  buffered += data.toString()
  let newline
  while ((newline = buffered.indexOf('\n')) !== -1) {
    const line = buffered.slice(0, newline)
    buffered = buffered.slice(newline + 1)
    handle(JSON.parse(line)).catch((err) => send({ event: 'error', message: err.message }))
  }
})

Bare.on('suspend', () => board.swarm && board.swarm.suspend())
Bare.on('resume', () => board.swarm && board.swarm.resume())

async function handle(msg) {
  if (msg.cmd === 'post') await board.post(msg.op)
  else if (msg.cmd === 'update') await board.update(msg.ref, msg.status, msg.note)
  await sendState()
}

async function sendState() {
  send({
    event: 'state',
    peers: board.peers,
    posts: await board.list(),
    matches: (await board.matches()).map((m) => ({ missing: m.missing.id, safe: m.safe.id }))
  })
}

function send(msg) {
  IPC.write(JSON.stringify(msg) + '\n')
}

function arg(name) {
  const i = Bare.argv.indexOf(name)
  return i === -1 ? null : Bare.argv[i + 1]
}
