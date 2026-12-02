# Networked Combat Simulation

Server-authoritative first-person combat for Roblox, written in Luau.

<p align="center"><img src="media/pipeline-carbine.gif" width="720" alt="A carbine shown as a silhouette, as bare geometry, then textured"></p>

- The server decides every shot and hit. Clients fire instantly and draw their own effects.
- Hits are checked against each target's recorded poses from the last 0.5 s (lag compensation).
- Spread, bullet arcs and grenade flight are deterministic, shared by client and server.
- 56 weapons, gadgets, call-ins and vehicles, built by a scripted Blender pipeline.
- About 3,000 automated checks in 59 suites, plus server and client performance benches.

## Gameplay

<p align="center"><img src="media/gameplay-sniper.gif" width="720" alt="Scoped .50 cal shot on a target dummy at 300 studs"></p>
<p align="center"><sub>.50 cal at 300 studs: scoped shot, server-confirmed hit, ragdoll.</sub></p>

<p align="center"><img src="media/gameplay-napalm-minigun.webp" width="720" alt="Napalm run called in with the designator, then the minigun"></p>
<p align="center"><sub>Napalm run marked with the designator, then the minigun from the armory wall.</sub></p>

## Arsenal

<p align="center">
<img src="media/turntable-carbine.gif" width="280" alt="Carbine">
<img src="media/turntable-50cal.gif" width="280" alt=".50 cal sniper rifle">
<img src="media/turntable-belt-fed-mg.gif" width="280" alt="Belt-fed machine gun">
<img src="media/turntable-minigun.gif" width="280" alt="Minigun">
<img src="media/turntable-rocket-launcher.gif" width="280" alt="Rocket launcher">
<img src="media/turntable-revolver.gif" width="280" alt="Revolver">
<img src="media/turntable-tank.gif" width="280" alt="Tank">
<img src="media/turntable-attack-heli.gif" width="280" alt="Attack helicopter">
<img src="media/turntable-transport-heli.gif" width="280" alt="Transport helicopter">
</p>

![Arsenal](media/arsenal.png)

## Architecture

<p align="center"><img src="media/architecture.svg" width="900" alt="Client, server and shared layers"></p>

Shot validation, the deterministic simulation, the performance benches, the tests and the asset pipeline are covered
in [docs/architecture.md](docs/architecture.md).

## Code samples

The full source is private. These files are from it, unchanged apart from comments.

| File | What it shows |
| --- | --- |
| [Spread.lua](samples/shared/Spread.lua) | Seeded spread and shotgun patterns, identical on client and server |
| [Bullet.lua](samples/shared/Bullet.lua) | Closed-form bullet arcs and the server's hit-claim checks |
| [GrenadeSim.lua](samples/shared/GrenadeSim.lua) | Fixed-step grenade flight with bounces, friction and rolling |
| [Springs.lua](samples/client/Springs.lua) | Exact damped springs for camera and HUD motion |
| [HitHighlight.lua](samples/client/HitHighlight.lua) | A hit highlight whose strength follows recent damage |
| [BulletSelfTest.lua](samples/tests/BulletSelfTest.lua) | Client frame stepping against the server's closed form, and the claim rules |
| [build_lineup.py](samples/tools/build_lineup.py) | Silhouette and colour look-alike scoring for the art pipeline |

## How it was built

I built this project in Roblox Studio using a multi-agent architecture where six worker agents reported to a lead
agent that handed out tasks from an implementation plan I devised. The agents followed a specialized set of rules for
Roblox development, used custom skills I designed for modeling and animation, and communicated with Studio via an MCP
server. Each completed feature was tracked via Git, and ran through a test suite as well as human-in-the-loop testing
before being shipped.

- **Architecture:** a server-authoritative client-server model with client-side prediction and lag-compensated hit
  validation. Spread, ballistics and grenade flight are deterministic shared code, so client and server compute the
  same result without trusting client state. The core is game-agnostic, configured per title through config profiles
  and a versioned API.
- **Team and interfaces:** I decomposed the work into seven roles with exclusive ownership of their source and asset
  paths: integration and review, gameplay, 3D modelling and animation, optics, visual effects, game feel, and UI.
  Roles integrated through written interface contracts: the asset schema (rig attachments, animation markers), the
  client-server request protocol and a data-driven effects kit.
- **Requirements:** I specified each feature's behaviour and acceptance criteria, from server-side hit validation to
  the downed and revive state rules and recoil modelled as spread bloom rather than aim movement, plus the art
  direction for every weapon.
- **Test and evaluation:** human-in-the-loop playtesting of every build. Findings were logged as defects and tuning
  changes and fed into the next iteration, and nothing shipped without my sign-off.
- **Verification:** every integration was gated on about 3,000 automated checks across 59 suites, script parse checks
  and server and client performance budgets. New art was gated on silhouette-overlap and colour-distance checks plus a
  visual review before import.
- **Output:** 339 commits, about 81,000 lines of Luau, and 42,000 lines of Python tooling including 127 Blender build
  scripts, for 56 weapons, gadgets, call-ins and vehicles.

**Tools:** Luau, Roblox Studio, Rojo, Blender (Python), Python with NumPy and Pillow, Claude Code.

## More work

[Voxel Engine](https://github.com/JamesWilcox-git/Voxel-Engine): a streamed, server-authoritative voxel engine for
Roblox, with worker-thread generation, baked block meshes and a quadtree far-terrain renderer.
