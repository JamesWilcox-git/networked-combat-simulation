# Networked Combat Simulation

Server-authoritative first-person combat for Roblox, written in Luau.

<p align="center"><img src="media/pipeline-carbine.gif" width="720" alt="A carbine shown as a silhouette, as bare geometry, then textured"></p>

- The server decides every shot and hit. Clients fire instantly and draw their own effects.
- Hits are checked against each target's recorded poses from the last 0.5 s (lag compensation).
- Spread, bullet arcs and grenade flight are deterministic, shared by client and server.
- 56 weapons, gadgets, call-ins and vehicles, built by a scripted Blender pipeline.
- About 3,000 automated checks in 59 suites, plus server and client performance benches.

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

```mermaid
flowchart LR
    subgraph Client
        Input --> Weapon[Weapon controller]
        Weapon --> Fx[Prediction and effects]
    end
    subgraph Shared
        Sim[Spread, ballistics, grenade flight]
    end
    subgraph Server
        Gates[Budget, throttle, state gates] --> Validate[Shot validation]
        Validate --> History[(Pose history, 0.5 s)]
        Validate --> Damage
    end
    Weapon -- Fire / Hits --> Gates
    Damage -- confirms --> Fx
    Damage -- replicated effects --> Others[Other clients]
    Weapon -.-> Sim
    Validate -.-> Sim
```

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

I designed the system, set its direction, playtested every build and decided what shipped. The code and art were
written by AI coding agents (Claude) working in separate roles: gameplay code, 3D models and animation, effects, and
UI, with a lead agent reviewing their work. Nothing was merged without passing the full test suite in Studio.

**Tools:** Luau, Roblox Studio, Rojo, Blender (Python), Python with NumPy and Pillow.
