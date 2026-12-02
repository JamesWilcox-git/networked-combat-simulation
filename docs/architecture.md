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
