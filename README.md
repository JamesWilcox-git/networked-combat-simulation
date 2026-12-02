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
