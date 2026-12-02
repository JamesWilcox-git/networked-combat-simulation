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

I led the project as system designer and technical lead. The implementation was done by a team of AI coding agents
(Claude) that I organised and directed the way a lead runs an engineering team.

- **Architecture:** I set the system's shape: server-authoritative, game-agnostic, configured per game by profile,
  with every rule enforced on the server.
- **Team and interfaces:** I split the work into seven roles with clear ownership: integration and review, gameplay
  code, 3D modelling and animation, optics, visual effects, game feel, and UI. Roles handed work to each other through
  written interface contracts: asset formats, the client-server protocol and the effects kit.
- **Requirements:** I set the requirements for every feature, from shot validation and the downed and revive rules to
  recoil that never moves the aim, and the art direction for every weapon.
- **Test and evaluation:** I playtested every build, logged what was wrong, and turned each round of notes into the
  next round of work. Nothing shipped without my sign-off.
- **Verification:** every change had to pass the full automated suite (about 3,000 checks) in Studio, and new art had
  to pass a look-alike check and a visual review before import.
- **Output:** 339 commits, about 81,000 lines of Luau, and 42,000 lines of Python tooling including 127 Blender build
  scripts, for 56 weapons, gadgets, call-ins and vehicles.

**Tools:** Luau, Roblox Studio, Rojo, Blender (Python), Python with NumPy and Pillow, Claude Code.
