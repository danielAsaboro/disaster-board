# Disaster Board

During a flood, people post who is missing, who is safe and where help is. There is no server and no internet needed: every phone keeps a full copy of the board, and posts spread whenever any two phones meet. A phone that met both sides carries posts between people who never met each other (store-and-forward).

```bash
npm install
npm test
```

## What this demonstrates

**The problem.** Lagos floods every rainy season, and when it does, power and mobile data go first. People look for family through WhatsApp forwards and screenshots that nobody can update. This board keeps missing, safe and help posts on every phone, and posts move whenever two phones meet, so a phone that walks from one shelter to another carries the news with it.

**How it uses the stack.**

- **Autobase** in optimistic mode: a stranger with only the board key can post, and `apply()` lets them in as a writer on their first valid post. The rules (validation, 500 posts per phone, only the creator names the board) run inside `apply()` on every peer.
- **Hyperbee** is the view, with `post/`, `status/` and `name/` indexes. Matching a safe report to a missing one is a prefix scan. The extension is on for cold reads.
- **Hyperdrive** stores photos by content hash, and phones relay other people's photos by walking the view's diff.
- **Corestore** holds every core on the phone, the photo drive on its own namespace, and the network identity on a namespace reserved for it.
- **HyperDHT and Hyperswarm** find phones on the board's topic. `npm run lan-bootstrap` runs a DHT bootstrap node on a laptop for a LAN with no internet.

**Runs on** macOS and Linux as a CLI (Node), and on iPhone and iPad as a native SwiftUI app (Waterline) with `lib/board.js` in a Bare worklet.

**Tests.** 13 tests, 31 asserts, all passing, including two phones syncing over a private DHT testnet.

```bash
npm install
npm test
```

**Lessons applied** from my Holepunch video scripts:

- [`2838543`](https://github.com/danielAsaboro/disaster-board/commit/283854309ec058668a5762049d205cd2dfc09859) Open the view with the Hyperbee extension on (Hyperbee script, 44:45)
- [`3dc9fcd`](https://github.com/danielAsaboro/disaster-board/commit/3dc9fcd61aba302ea0fcbfab0898b88e7ce60c70) Derive the phone's network identity on a namespace of its own (Corestore script, 12:59). Phones from before this get a new DHT key.

## Try it on two terminals

Terminal 1 starts a board and prints its key:

```bash
node bin/board.js -s ./data/amaka
```

Terminal 2 joins it with that key:

```bash
node bin/board.js -s ./data/tunde -k <board key>
```

Then type into either one:

```
missing Ada Obi @ Ikorodu -- last seen near the market
safe obi ada @ Mile 12 camp
help boat @ Ajegunle jetty -- 2 canoes, call 0803...
list missing
matches
found 3fa1c2.0 -- with her aunt at Mile 12
status
```

`matches` pairs a missing report with a safe report under the same name, whatever the word order, case or accents.

### With no internet at all

Hyperswarm finds peers through a DHT, and the public DHT is unreachable offline. On a LAN with no internet (a phone hotspot, a camp router), one laptop runs a private DHT and every device points at it:

```bash
npm run lan-bootstrap
```

```bash
node bin/board.js -s ./data/amaka -b <laptop ip>:49737
```

`test/swarm.test.js` runs exactly this on localhost.

## How it works

| Piece | File | Job |
|---|---|---|
| Corestore | `lib/board.js` | Holds every Hypercore on this phone: its own posts and everyone else's it has seen |
| Autobase (optimistic) | `lib/board.js` | Merges every phone's log into one order that all phones agree on |
| Hyperbee | `lib/board.js` `open()` | The view: posts and indexes you can query |
| Hyperswarm | `lib/board.js` `ready()` | Finds other phones on the board's topic and replicates |
| Validation | `lib/schema.js` | Rules for a post, checked before appending and again on every peer |

**Anyone can post, nobody approves.** A normal Autobase only accepts writers that an existing writer has added. Nobody is around to approve people mid-flood, so the board turns on Autobase's `optimistic` mode (see `autobase/README.md` in the Holepunch clone). A phone that isn't a writer yet appends its post as optimistic; when `apply()` sees a valid first post from a stranger, it calls `host.addWriter(key, { indexer: false })`, and that phone becomes an ordinary writer. Invalid posts never get in, on any phone, because `apply()` runs the same check everywhere.

**Post ids can't be forged.** A post's id is `<author core key>.<position in that core>`. The block is signed by the author's core, so nobody else can make a post with that id or overwrite one.

**Spam has a ceiling.** `apply()` counts posts per writer in the view and ignores anything past 500. The count lives in the view, so every peer cuts off at the same post.

**The view is rebuilt, not edited.** When a phone meets a peer with older posts, Autobase may reorder history and rerun `apply()`. That's why `apply()` only touches the view: it's undone and redone safely. Statuses ("missing" becoming "found") are applied in that agreed order, so all phones end up the same.

**View layout (Hyperbee keys):**

```
post/<id>                    the post, with its updates
status/<status>/<id>         -> id   (list everyone missing, safe, found)
name/<normalized name>/<id>  -> id   (match safe reports to missing ones)
writer/<author key>          -> post count (spam ceiling)
```

## What the tests prove

`test/board.test.js` connects boards directly, so each test controls who meets whom:

- A stranger with only the board key can post.
- Posts hop through a phone that met both sides, in both directions.
- Two strangers sync even if the board's creator is never around.
- A safe report matches a missing one under the same name.
- Anyone can mark a person found, and every list updates.
- Invalid posts from a modified client are ignored by every peer.

`test/swarm.test.js` does the same over a real Hyperswarm on a private DHT.

## Known issue

Running two copies on one laptop against a single-node private DHT, the first connection sometimes stalls on one side for about 12 seconds, then Hyperswarm reconnects and everything syncs. I reproduced it with a bare Hypercore and no board code, so it sits in the connection layer, not here. It hasn't been tried on two separate devices yet. If you see it, give the peers 15 seconds.

## Next milestones

1. **A real UI.** A Pear desktop app (or the `hello-pear-react-native` template for phones) on top of `lib/board.js`. The `Board` class is the whole API: `missing`, `safe`, `help`, `update`, `list`, `matches`, and an `update` event.
2. **Photos.** A Hyperblobs core per phone for faces and places. Replicate thumbnails first and originals only on Wi-Fi, so text never waits behind media.
3. **Phone to phone with no router.** `ble-swarm` gives the same Noise connections over Bluetooth, so `base.replicate(conn)` works unchanged. It's marked experimental.
4. **Trusted responders.** Red Cross or LASEMA laptops as indexers, so `signedLength` moves and order becomes final. Strangers stay non-indexing writers.
5. **A blind peer at the command centre.** It keeps an encrypted copy online for when every phone is asleep or dead.
6. **Moderation.** Hiding a false report needs a rule everyone's `apply()` can enforce, for example "a responder key can hide a post".

## iPad and iPhone app (UI pass)

`ios/` is the native app, branded **Waterline**: someone standing above the waterline. Right now it runs on mock data in `ios/app/Shared/Store.swift`, so every screen and state can be designed before the P2P layer is wired back in. The bridge to `lib/board.js` (a Bare worklet) waits in `ios/bridge/`.

```bash
cd ios && xcodegen generate && open DisasterBoard.xcodeproj
```

Screens: welcome, join (scan or paste a key, with a bad-key error), start a board, share its QR code, name and permissions, then four tabs. **Board** lists missing, safe and found people, with possible matches at the top. **Help** lists boats, shelter, food, water, medical help and charging. **Nearby** shows the phones in range and how many posts are waiting to go out. **You** holds settings. Posting shows where the post really is: saved on this phone, or already with phones nearby.

Every state can be opened at launch in debug builds: `-onboarded YES`, `-tab help|nearby|you`, `-previewLoad loading|empty|failed`, `-previewSync alone|searching|syncing`, `-compose YES`. The same switches are under You > Preview states. Screenshots are in `docs/screens/`.

`swift ios/scripts/make-icon.swift <out.png>` redraws the app icon.
