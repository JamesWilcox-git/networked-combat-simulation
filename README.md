# Networked Combat Simulation

Server-authoritative first-person combat for Roblox, written in Luau.

<p align="center"><img src="media/pipeline-carbine.gif" width="720" alt="A carbine shown as a silhouette, as bare geometry, then textured"></p>

- The server decides every shot and hit. Clients fire instantly and draw their own effects.
- Hits are checked against each target's recorded poses from the last 0.5 s (lag compensation).
- Spread, bullet arcs and grenade flight are deterministic, shared by client and server.
- 56 weapons, gadgets, call-ins and vehicles, built by a scripted Blender pipeline.
- About 3,000 automated checks in 59 suites, plus server and client performance benches.
