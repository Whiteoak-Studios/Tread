# Changelog

Every notable change to Tread is recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Under Wally's version rules a `0.x` minor is its own line, so `fadeluc-123/tread@0.1.0` takes any 0.1.x, and 0.2.0 is a new line a game moves to by changing its pin.

0.1.0 is Tread's first release, so its entry lists everything a game gets. The README documents each item. It is released before every benchmark gate passes, so Frontier Zero can start on it, and the gates and tests still open are listed below and carried into 0.2.0.

## [0.1.0] - 2026-11-29

### Added

#### Movement and authority

- Server-authoritative movement: the client sends input and never its position, the server steps every player's commands through one shared deterministic step, and its result is the truth. Server simulation is the authority model this release ships.
- Client prediction and reconciliation: the owning client runs the same step, moves at once, and on a mismatch resets to the server's state and replays its unconfirmed input, with a visual offset that eases the correction away.
- Kinematic collision on engine casts or the game's own four collision functions: sweeps that slide, step up and snap to the ground, a box hull standing and crouched, depenetration, and players blocking each other.
- The movement modes and postures: walk, sprint, crouch, jump, fall and land, swimming, ladders, the mantle, moving platforms, an optional crouch slide, downed, and the staff modes Noclip and Parked.
- `rules`, the game's function inside the shared step that sets the speed cap and what is allowed, and the game's own declared fields on each command, which Tread packs, checks and repeats without reading.
- `character:teleport(at)`, the one teleport, with the optional `prestream` hook, and `client:onTeleported(facing)` on the player's own client.
- `server:setGravity(gravity)`, which changes gravity on the server, every client and every later joiner from the next tick.

#### Replication

- Per-viewer relevancy with the game's distance bands, `tiers.bands` and `tiers.edges`, each a rate it aims for and a floor, and a per-viewer byte budget.
- Optional levers, each off when left out: the crowd cap `tiers.crowd`, the out-of-view rate `tiers.outOfView`, records sent as changes `relay.changes`, a reveal's recent past `relay.past`, the 5 B acknowledgment `owner.checks`, the relay on Actor workers `relay.workers` with `relay.timeout`, `relay.clocks` and `relay.split`, and the frame caps `antiEsp.whole`, `npcs.budget`, `relay.budget` and `tiers.underLoad`.
- `character:setZoomed(on)`, which has a scoped player sent at the first band's rates.
- Remote interpolation with an adaptive delay, riders on platforms, and spectate for moderators through `server:spectate`, with its copies and catch-up.

#### Anti-ESP

- Server-side culling: an enemy anti-ESP can't see is held back at any distance, teammates are always sent, and its rays aim at the game's points for each posture through `antiEsp.aim`.
- A hidden enemy's body stays on the viewer's screen frozen where it was last seen until the server shows it again.
- A culled enemy's footsteps the viewer could hear arrive as entries on the relay, raised through `client:onFootstep`.

#### Hits, sleepers, NPCs and bodies

- A lag-compensation history with `server:sampleAt` and `server:rewindFor`, procedural hit shapes that tilt with the lean and the aim pitch, and bullets in flight on the shooter's timeline.
- Sleepers as static puppets with `sleeper:moveTo(at)`, whose fall each client draws, NPC bodies stepped from server-issued commands, and bodies left by `character:die(push)`.

#### Rigs

- Client-built pooled rigs driven by an AnimationController with no Humanoid, ragdolls, animation level of detail, and first person through a copy of the player's own body drawn `firstPerson.back` studs behind the world rig.
- Optional per-frame caps on the client, `perFrame` and `pool.spare`.

#### Reading the server and recording

- `server:stats()`, Tread's aggregate numbers for a game to read about once a second, with `frame`, Tread's own time on the server's main thread each Heartbeat, so a game reads Tread's real cost in live server frame time.
- `server:onReport`, one signal for every flag and counted event, for the game's cheat score.
- The recording taps, `observe`, `observeWithheld`, `onCommand`, `onReliable`, `snapshot` and `keyframe`, clip playback through `client:play`, and `Tread.decode` for tools.

#### Package

- Tread's own Volt scope, `ReplicatedStorage.Volt.Tread`, compiled from `Schemas/Tread.volt` with Volt 0.1.0, its generated modules shipped inside the package. A game installs its own Volt on the 0.1 line under the alias `Volt`.
- No runtime dependency.
- Every key of the three settings tables checked at start, naming the first one missing or wrong, and types for luau-lsp's new type checker re-exported from the package root.

### Gates this release meets

Each gate ran on a live server of Tread's development experience on 2026-11-29, with Mike as the one real player beside up to 299 server-side bots. No server with 150 real players has been measured. For this release Mike reset the lines of G1, G3, G5 and G8 from those live readings, and 0.2.0 works toward the original lines.

| Gate | 0.1.0 line | Live reading | Original line |
|---|---|---|---|
| G1 collision | 0 overlapping end positions; 25 µs average and 75 µs p99 a step | 0 of 200,000 fixture walks; 22.38 µs average and 72.47 µs p99 over 158,753 steps on the ground | 60 µs p99 |
| G3 server load | Tread's p95 11.0 ms a frame in a city and 12.0 ms in a fight; server FPS p10 at least 55 | worst seeds 10.563 and 11.762 ms; FPS p10 56.27 to 59.48 | 4.5 ms and 7.5 ms, and the whole server's p95 under 15 ms |
| G4 bandwidth | 64 KB/s down in a city, 96 in a fight; no floor violations; 3.5 KB/s up | p95 at most 6,964 and 9,464 B/s; 0 records cut; 1,299.83 B/s up at most | the same |
| G5 client | 3.0 ms p95 of remote-character work a frame on Mike's PC | 2.863 to 2.926 ms over six seeds | 2 ms |
| G8 anti-ESP | 2 ms p95 a frame; 91 late reveals a viewer-hour | 1.987 ms at worst; 49.94 to 90.57 a viewer-hour over three seeds | under 1 late reveal a player-hour |
| G9 sleepers and spectate | anti-ESP's 2 ms with 2,000 sleepers; 2 KB/s per spectating moderator | 1.994 ms at p99; 0.92 to 1.06 KB/s | the same |

### Open, carried into 0.2.0

- G0, remote calls: no passing live reading.
- G2, parity: no live reading. Its run needs at least 10 minutes of real play on a fresh server.
- G6, cheats: not judged. In the lag-switch bots' run the crouch-loss bots stood uncrouched for 3, 3 and 2 ticks where they should read 0, and some freeze and stall recoveries were slow or missing. Neither cause is traced.
- G7, hits: no passing live reading. Its runs at 50, 100 and 200 ms of ping are still to come. A live smoke at 12 ms of ping read 100.0%, 61.2%, 76.7% and 69.5% agreement in its four cases, where Studio read 98.1% or more, and the cause is untraced.
- G10, scale: no pass line. At 300 players the server ran 12.12 to 12.8 Heartbeats a second.
- The 67 acceptance tests: none is marked passed.
- The playtest with real people has not run.
- The custom-terrain runs, G0's Actor batch, G1 on the custom terrain and G8 through its heightfield, run in Frontier Zero after this release, and a fix they call for ships as a Tread patch.
- The second rig mode, a single skinned mesh moved by its bones, comes in a later release.
- 27 `Whiteoak TODO` comments in `src/` mark deferred work.
- Tested on Mike's Windows PC only. Phones and every other platform are unmeasured.
