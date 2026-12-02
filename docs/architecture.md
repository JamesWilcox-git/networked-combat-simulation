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
