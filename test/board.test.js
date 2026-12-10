import test from 'brittle'
import tmp from 'test-tmp'
import { replicateAndSync } from 'autobase-test-helpers'
import { Board } from '../lib/board.js'

// Two boards "meet" when their bases replicate, like two phones on the same
// Wi-Fi. No swarm here, so each test controls exactly who meets whom.
async function phones(t, n) {
  const first = new Board(await tmp(t), { swarm: false })
  await first.ready()
  const all = [first]
  for (let i = 1; i < n; i++) {
    const board = new Board(await tmp(t), { key: first.key, swarm: false })
    await board.ready()
    all.push(board)
  }
  t.teardown(() => Promise.all(all.map((b) => b.close())))
  return all
}

const meet = (...boards) => replicateAndSync(boards.map((b) => b.base))

test('a stranger with only the board key can post', async (t) => {
  const [a, b] = await phones(t, 2)

  await a.missing({ name: 'Ada Obi', place: 'Ikorodu' })
  await b.help({ kind: 'shelter', place: 'St. Paul school, Ikorodu' })
  await meet(a, b)

  t.is((await a.list()).length, 2)
  t.is((await b.list()).length, 2)
  t.ok(b.base.writable, 'b was let in by its first valid post')
  t.ok(b.base.view.extension, 'the view has the Hyperbee extension, so a cold read asks a peer which blocks to fetch')
})

test('posts hop through a phone that met both sides', async (t) => {
  const [a, b, c] = await phones(t, 3)

  await a.missing({ name: 'Ada Obi' })
  await c.safe({ name: 'Tunde Bello', place: 'Mile 12 camp' })

  await meet(a, b) // b carries a's post away
  await meet(b, c) // and hands it to c, who never met a

  const names = (await c.list()).map((p) => p.name).sort()
  t.alike(names, ['Ada Obi', 'Tunde Bello'])

  await meet(b, a) // c's post comes back the same way
  t.is((await a.list()).length, 2)
})

test('two strangers sync without the board creator', async (t) => {
  const [, b, c] = await phones(t, 3)

  await b.missing({ name: 'Ada Obi' })
  await c.safe({ name: 'Ada Obi', place: 'Mile 12 camp' })
  await meet(b, c)

  t.is((await b.list()).length, 2)
  t.is((await c.list()).length, 2)
})

test('a safe report under the same name matches a missing one', async (t) => {
  const [a, b] = await phones(t, 2)

  const missing = await a.missing({ name: 'Ada Obi', place: 'Ikorodu' })
  await b.safe({ name: 'obi  ADA', place: 'Mile 12 camp' })
  await meet(a, b)

  const matches = await a.matches()
  t.is(matches.length, 1)
  t.is(matches[0].missing.id, missing)
  t.is(matches[0].safe.place, 'Mile 12 camp')
})

test('anyone can mark a person found', async (t) => {
  const [a, b] = await phones(t, 2)

  const id = await a.missing({ name: 'Ada Obi' })
  await meet(a, b)
  await b.update(id, 'found', 'With her aunt at Mile 12')
  await meet(a, b)

  const post = await a.get(id)
  t.is(post.status, 'found')
  t.is(post.updates[0].note, 'With her aunt at Mile 12')
  t.is((await a.list({ status: 'missing' })).length, 0)
  t.is((await a.list({ status: 'found' })).length, 1)
})

test('invalid posts are ignored on every peer', async (t) => {
  const [a, b] = await phones(t, 2)

  // What a modified client could append, bypassing post()'s check.
  await b.base.append({ type: 'person', status: 'dead?', name: 'x', at: 1 }, { optimistic: true })
  await b.base.append({ type: 'help', kind: 'boat', place: 'Ajegunle jetty', at: 2 }, { optimistic: true })
  await meet(a, b)

  const posts = await a.list()
  t.is(posts.length, 1)
  t.is(posts[0].kind, 'boat')
  await t.exception(() => a.missing({ name: '' }), /name is required/)
})

test('only the creator can name the board', async (t) => {
  const [a, b] = await phones(t, 2)

  await a.start({ name: 'Ikorodu flood', area: 'Ikorodu, Lagos' })
  await b.post({ type: 'meta', name: 'Fake board' })
  await meet(a, b)

  t.alike(await b.meta(), { name: 'Ikorodu flood', area: 'Ikorodu, Lagos' })
})

test('outbox counts posts no connected phone has yet', async (t) => {
  const [a, b] = await phones(t, 2)

  await b.missing({ name: 'Ada Obi' })
  await b.help({ kind: 'boat', place: 'Ajegunle jetty' })
  t.is(b.outbox, 2, 'nobody has them')

  await meet(a, b)
  t.is(b.outbox, 0, 'a has both after meeting')
})

// A live link between two phones, kept open until the returned close().
function link(x, y) {
  const s1 = x.base.replicate(true)
  const s2 = y.base.replicate(false)
  s1.pipe(s2).pipe(s1)
  return () => Promise.all([closed(s1), closed(s2)])
}

function closed(stream) {
  return new Promise((resolve) => {
    stream.on('close', resolve)
    stream.destroy()
  })
}

async function settle(...boards) {
  for (let i = 0; i < 20; i++) {
    await Promise.all(boards.map((b) => b.base.update()))
    await Promise.all(boards.map((b) => b._relaying))
    await new Promise((resolve) => setTimeout(resolve, 50))
  }
}

test('a photo reaches a phone its poster never met', async (t) => {
  const [a, b, c] = await phones(t, 3)
  const jpeg = Buffer.alloc(40 * 1024, 7)

  const ref = await a.addPhoto(jpeg)
  await a.missing({ name: 'Ada Obi', photo: ref })

  const ab = link(a, b)
  await settle(a, b)
  await ab()

  await a.close() // a leaves the area
  const bc = link(b, c)
  await settle(b, c)

  const [post] = await c.list({ type: 'person' })
  t.is(post.photo, ref)
  t.alike(await c.photo(ref, { timeout: 5000 }), jpeg, 'c got the photo from b')
  await bc()
})

test('the same photo is stored once', async (t) => {
  const [a] = await phones(t, 1)
  const jpeg = Buffer.alloc(10 * 1024, 1)
  t.is(await a.addPhoto(jpeg), await a.addPhoto(jpeg))
  t.is(a.drive.blobs.core.length > 0, true)
})

test('photos over the size limit are refused', async (t) => {
  const [a] = await phones(t, 1)
  await t.exception(a.addPhoto(Buffer.alloc(300 * 1024)), /larger than/)
  await t.exception(a.missing({ name: 'X', photo: 'not-a-ref' }), /photo must be/)
})
