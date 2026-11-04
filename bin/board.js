#!/usr/bin/env node
import { command, flag } from 'paparam'
import readline from 'readline'
import fs from 'fs'
import { Board } from '../lib/board.js'
import { HELP_KINDS } from '../lib/schema.js'

const cmd = command(
  'disaster-board',
  flag('--storage|-s [dir]', 'Where this phone keeps its copy of the board'),
  flag('--key|-k [key]', 'Join an existing board instead of starting one'),
  flag('--bootstrap|-b [host:port]', 'Use a local DHT, for a LAN with no internet')
)

const args = cmd.parse()
if (!args) process.exit(0)

const board = new Board(args.flags.storage || './data/default', {
  key: args.flags.key || null,
  bootstrap: args.flags.bootstrap ? [args.flags.bootstrap] : undefined
})
await board.ready()

console.log('Board key (share it):', board.key)
board.on('peer', () => console.log(`\n[met a phone, ${board.peers} connected]`))

const usage = `
  missing <name> [@ place] [-- note]
  safe <name> [@ place] [-- note]
  help <${HELP_KINDS.join('|')}> @ <place> [-- note]
  found <id> [-- note]
  photo <file.jpg> <name> [@ place]
  getphoto <id> <out.jpg>
  name <board name> [@ area]
  list [missing|safe|found|help]
  matches
  status
  quit
`
console.log(usage)

const rl = readline.createInterface({ input: process.stdin, output: process.stdout })
rl.setPrompt('> ')
rl.prompt()

// Lines run one after another, so pasted commands keep their order.
let queue = Promise.resolve()
let closed = false

rl.on('line', (line) => {
  queue = queue.then(async () => {
    try {
      await run(line.trim())
    } catch (err) {
      console.log('!', err.message)
    }
    if (!closed) rl.prompt()
  })
})

rl.on('close', async () => {
  closed = true
  await queue
  await board.close()
  process.exit(0)
})

async function run(line) {
  const [verb, ...rest] = line.split(' ')
  const { head, place, note } = parse(rest.join(' '))

  switch (verb) {
    case 'missing':
    case 'safe':
      return show(await board.get(await board[verb]({ name: head, place, note })))
    case 'help':
      return show(await board.get(await board.help({ kind: head, place, note })))
    case 'photo': {
      // photo <file.jpg> <name> [@ place]: report someone missing, with a photo
      const [file, ...name] = head.split(' ')
      const ref = await board.addPhoto(fs.readFileSync(file))
      return show(await board.get(await board.missing({ name: name.join(' '), place, note, photo: ref })))
    }
    case 'getphoto': {
      // getphoto <id> <out.jpg>: fetch the photo on a post, from whoever has it
      const [id, out] = head.split(' ')
      const post = await board.get(await resolve(id))
      const bytes = post && post.photo && (await board.photo(post.photo))
      if (!bytes) return console.log('no photo there yet')
      fs.writeFileSync(out, bytes)
      return console.log('saved', bytes.byteLength, 'bytes to', out)
    }
    case 'name':
      await board.start({ name: head, area: place })
      return console.log('board is now called', head)
    case 'found':
      return show(await board.get(await board.update(await resolve(head), 'found', note)))
    case 'list': {
      const posts = head === 'help' ? await board.list({ type: 'help' }) : await board.list({ status: head || undefined })
      if (posts.length === 0) console.log('nothing yet')
      return posts.forEach(show)
    }
    case 'matches': {
      const matches = await board.matches()
      if (matches.length === 0) console.log('no matches yet')
      for (const { missing, safe } of matches) {
        console.log(`${missing.name} is reported missing (${short(missing.id)}), and someone posted "${safe.name}" as safe at ${safe.place || 'an unknown place'}`)
      }
      return
    }
    case 'status': {
      const { base } = board
      console.log(`peers ${board.peers}  writer ${base.writable}  system length ${base.length}  signed ${base.signedLength}  posts ${(await board.list()).length}`)
      return
    }
    case 'quit':
      return rl.close()
    case '':
      return
    default:
      console.log(usage)
  }
}

// "Ada Obi @ Ikorodu -- near the market" -> head, place, note
function parse(text) {
  const [main, note] = text.split(' -- ')
  const [head, place] = main.split(' @ ')
  return { head: head.trim(), place: place && place.trim(), note: note && note.trim() }
}

async function resolve(shortId) {
  const hits = (await board.list()).filter((p) => short(p.id) === shortId)
  if (hits.length !== 1) throw new Error('no post with id ' + shortId)
  return hits[0].id
}

function short(id) {
  const [author, seq] = id.split('.')
  return author.slice(0, 6) + '.' + seq
}

function show(post) {
  const what = post.type === 'help' ? `HELP ${post.kind} [${post.status || 'open'}]` : post.status.toUpperCase()
  const who = post.type === 'help' ? post.place : `${post.name}${post.place ? ' @ ' + post.place : ''}`
  console.log(`${short(post.id)}  ${what}  ${who}${post.note ? ' - ' + post.note : ''}${post.photo ? '  [photo]' : ''}`)
  for (const u of post.updates) console.log(`         ${u.status}${u.note ? ': ' + u.note : ''}`)
}
