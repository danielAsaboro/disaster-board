#!/usr/bin/env node
// Start a DHT bootstrap node on this laptop's LAN address, for a flood with no internet.
// DHT.bootstrapper refuses 0.0.0.0: other phones need a real address to dial.
import os from 'node:os'
import DHT from 'hyperdht'

const port = Number(process.env.PORT) || 49737
const host = Object.values(os.networkInterfaces()).flat().find((i) => i.family === 'IPv4' && !i.internal)?.address
if (!host) { console.error('Not on a local network'); process.exit(1) }

const node = DHT.bootstrapper(port, host)
await node.ready()
console.log(`Bootstrap node on ${host}:${port}`)
console.log(`Phones join with: node bin/board.js -b ${host}:${port}`)
