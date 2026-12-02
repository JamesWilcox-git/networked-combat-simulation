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

I led the project as system designer and technical lead, and set up the workflow that built it: a team of AI coding
agents (Claude) working in parallel on one codebase and one live Studio place.

**The team**

- Seven agents with fixed roles: a lead for planning, review and integration, plus gameplay scripting, 3D modelling
  and animation, optics, visual effects, game feel, and UI.
- Each role owned specific folders in the repo and in the Studio place, and nothing else. Work crossed between roles
  only through written interface contracts: asset formats, the client-server protocol and the effects kit.
- Agents reported to the lead, not to me. The lead turned my direction into tasks, routed hand-offs, reviewed the
  work and brought me only the decisions that were mine to make.

**The rules it ran on**

- **One path to the main branch:** specialists never touched git. The lead committed everything, from a frozen
  snapshot of exactly what had been tested.
- **One path into the game:** every sync replaced the code in the place, ran all 59 test suites and parse-checked
  every script. One failure stopped it.
- **A shared place kept clean:** test objects lived in temporary per-agent folders and were cleared after every run,
  and nobody saved while another agent held a save lock.
- **Art gates:** no model was imported until it passed a gap check for floating parts and the lead approved a capture
  sheet from the angles a player sees it.
- **Human in the loop:** agents never entered play mode. I ran every playtest, and my notes became the next round of
  tasks.
- **Decisions that stick:** every correction I made became a standing written rule in the agents' shared memory, so a
  decision made once held in every later session.

**My part**

- Architecture: server-authoritative, game-agnostic, configured per game by profile.
- Requirements for every feature, and the art direction for every weapon.
- Test and evaluation: I playtested every build and signed off what shipped.

**Output:** 339 commits, about 81,000 lines of Luau, and 42,000 lines of Python tooling including 127 Blender build
scripts, for 56 weapons, gadgets, call-ins and vehicles.

**Tools:** Luau, Roblox Studio, Rojo, Blender (Python), Python with NumPy and Pillow, Claude Code.
