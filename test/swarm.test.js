import test from 'brittle'
import tmp from 'test-tmp'
import createTestnet from 'hyperdht/testnet.js'
import { Board } from '../lib/board.js'

// A private DHT on localhost stands in for a LAN with no internet, where
// one laptop runs `npm run lan-bootstrap` and every phone points at it.
test('phones find each other over Hyperswarm and sync', async (t) => {
  const testnet = await createTestnet(3, t.teardown)
  const { bootstrap } = testnet

  const a = new Board(await tmp(t), { bootstrap })
  await a.ready()
  const b = new Board(await tmp(t), { key: a.key, bootstrap })
  await b.ready()
  t.teardown(() => Promise.all([a.close(), b.close()]))

  await a.missing({ name: 'Ada Obi', place: 'Ikorodu' })

  const seen = new Promise((resolve) => {
    b.on('update', async () => {
      if ((await b.list()).length === 1) resolve()
    })
  })
  await seen

  const [post] = await b.list()
  t.is(post.name, 'Ada Obi')
})

test('a phone keeps its DHT identity across restarts', async (t) => {
  const testnet = await createTestnet(3, t.teardown)
  const dir = await tmp(t)

  const first = new Board(dir, { bootstrap: testnet.bootstrap })
  await first.ready()
  const key = first.key
  const id = first.peerKey
  await first.close()

  const again = new Board(dir, { key, bootstrap: testnet.bootstrap })
  await again.ready()
  t.teardown(() => again.close())
  t.is(again.peerKey, id)

  // The identity has a namespace of its own, so no named log shares its key.
  const log = again.store.get({ name: 'swarm' })
  await log.ready()
  t.not(log.keyPair.publicKey.toString('hex'), id, 'a log named swarm has its own key')
  const old = await again.store.createKeyPair('waterline/swarm')
  t.not(old.publicKey.toString('hex'), id, 'not the pre-namespace identity')
})
