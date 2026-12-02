# Architecture

## Overview

The system is split into three layers, each loaded into its own Roblox container.

| Layer | Runs on | Holds |
| --- | --- | --- |
| shared | server and every client | weapon definitions, config, and the pure simulation code both sides must agree on: spread, ballistics, grenade flight, damage falloff |
| server | server | authoritative state: health, ammo, hits, kills, downed players, vehicles, call-ins |
| client | each player | input, the first-person viewmodel, prediction, effects, HUD |

314 Luau modules (about 81,000 lines), plus about 42,000 lines of Python tooling for the art pipeline.

A game installs it, picks a config profile, and talks to it through a small API on each side. Nothing in the
system is tied to one game's map, teams or rules.

## Networking

- Clients send every request through one remote as a `kind` and a small payload: `Fire`, `Hits`, `Reload`, `Equip`,
  `Melee`, `Throw`, `Deploy`, `CallIn` and so on (about 20 kinds).
- Every request passes the same gates in the same order: a per-player request budget, the kind's own throttle,
  state blocks (seated in a vehicle, downed, placing a deployable), then its handler.
- The server confirms results to the shooter (hit, damage, kill) and replicates effects to everyone else. Observers
  draw other players' shots with the same shared maths, so tracers line up with what the server decided.

## Shot validation

The client fires immediately and draws its own effects. The server decides what happened.

1. **Rate.** A token bucket refilling at 1.1x the weapon's fire rate absorbs network jitter without allowing
   faster fire.
2. **Origin.** A shot has to start near the shooter's character, allowing for the fastest legal movement.
3. **Spread.** The server gives each equipped weapon a random seed. Shot *n*'s offset inside the cone is a pure
   function of (seed, *n*) ([Spread.lua](../samples/shared/Spread.lua)), so the server rebuilds the direction instead
   of trusting it, and the claimed cone must be at least the server's own floor for that weapon and movement.
4. **Hits.** A claimed hit is accepted only if the server's own ray enters the claimed body part in one of the
   target's recorded poses from the last 0.5 s (lag compensation), with no world geometry in between. The hit point,
   distance and headshot come from the server's ray, never from the claim.
5. **Ballistic rounds.** Rounds fly a closed-form arc ([Bullet.lua](../samples/shared/Bullet.lua)). The client
   claims (shot, pellet, part, flight time). The server rebuilds the arc point at that time, checks the timing is
   physically possible, checks the target's recorded pose lies on the arc, and traces the arc for walls.

## Deterministic simulation

Anything both sides need to agree on is computed by shared pure functions, not engine physics.

- **Spread and shotgun patterns:** an integer hash on (seed, shot, pellet). The 32-bit multiply is split into 16-bit
  halves so it stays exact in double precision.
- **Bullets:** a closed-form arc, so the shooter, observers and server trace the same curve at any frame rate. The
  self-test steps a round at random frame lengths and checks the client's hit point is within 0.02 studs of the
  server's ([BulletSelfTest.lua](../samples/tests/BulletSelfTest.lua)).
- **Grenades:** fixed 120 Hz steps with sphere casts, restitution, friction and rolling
  ([GrenadeSim.lua](../samples/shared/GrenadeSim.lua)). The server's grenade and every client's copy reach the same
  state at the same flight time.
- **Feedback springs:** each step solves the damped spring exactly, so there is no integrator drift at any frame rate
  ([Springs.lua](../samples/client/Springs.lua)).

## Performance

Two benches run with every test pass and fail when a budget is exceeded.

- **Server:** 24 and 32 players over 8 s of 60 Hz frames: a crowd with a quarter of it downed, four vehicles driving,
  a mounted gunner firing into the crowd, three air strikes landing and four smoke screens. Every server step is
  timed.
- **Client:** one client in a 32-player fight with everyone else's shots arriving at 220 per second. The HUD and each
  effect layer are timed separately.

Hot paths avoid allocation. The pose history is a fixed ring buffer per character, and raycast filters are cached and
rebuilt only when a character spawns or leaves.

## Testing

- About 3,000 checks in 59 suites run inside Roblox Studio in edit mode, with no play session: game rules,
  simulation, validation, UI layout, asset contracts and the benches.
- Each sync to the test place replaces the code, runs every suite and parse-checks every script. One failing check
  stops the sync.
- Tests that need objects in the world build them under a temporary folder and remove them in a protected cleanup,
  so a test never leaves anything in the place.

## Asset pipeline

- Weapons, vehicles and their animations are built by Python scripts in Blender: geometry, pixel-art texture atlases
  at 16 texels per stud, and first- and third-person animation clips.
- An exporter writes meshes, rigs, clips and atlases. A Studio importer loads them over a local HTTP server, uploads
  the textures and builds the in-game models. Uploads are keyed by a content hash, so only changed images upload
  again.
- Checks run on the exports. The silhouette lineup scores every pair of weapons in a class by silhouette overlap and
  colour distance, so no two guns read alike ([build_lineup.py](../samples/tools/build_lineup.py)).
- HUD icons, menu renders and the images in this repo are rendered from the same exports.
