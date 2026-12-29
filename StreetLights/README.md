# Street Lights · v0.1.0
*One more game before Mom calls.*

An original 1998-style neighborhood party sandbox, combining cooperative toy collection, individual bragging rights, toy-like physics and a race home when the street lights come on. This is a **development prototype**, not a polished game or Steam release.

## Run locally
1. Install Godot 4.8 (standard edition); open `project.godot` in Project Manager.
2. Press F5 to run the project. (F6 runs whichever scene you have open.)
3. Choose Solo Practice or host/join a private lobby. A prototype day lasts four real minutes. Collect toys by approaching them, bank them at the neighborhood stash, and make it to your assigned home before curfew ends.
4. Use Esc to open the pause/menu. In a multiplayer session the world and clock continue.

## Controls
| Control | Action |
| --- | --- |
| W A S D | Move |
| Mouse | Look |
| Shift | Sprint |
| Space | Jump |
| Ctrl | Crouch |
| Hold left / right mouse | Extend left / right hand and grab an aimed physics prop within reach |
| Release mouse | Drop that hand's held prop |
| F | Toss held props |
| R | Trigger a silly flop/stumble |
| Esc | Show menu / resume |

The first-person controller has a stable camera and procedurally spring-driven limbs. A teammate sees your animated full cartoon avatar. This version's flops are **visual reactions and temporary movement changes**, not a joint-based active ragdoll yet.

## Multiplayer
- Host creates an ENet direct-IP lobby, default UDP 24560. Host and friends must run the same source/version.
- LAN peers use the host's local IP and port. Loopback 127.0.0.1 works only on the host machine.
- Remote Internet play may need UDP port forwarding, firewall permission and the host's public IP. Relay, UPnP, NAT traversal and Steam invitations are not built yet.
- Prototype supports up to eight slots. Player poses are owner-replicated and world props/round scoring are host-managed. This is suitable for trusted testing with friends; it is not hardened against malicious clients.
- Voice chat, true independent physical player grabbing, jointed ragdolls, vehicles, neighborhood AI, final authored art, music, and more childhood minigames are future work.

## Windows export
A Godot Windows Desktop export preset is included. From the Godot editor install matching **Godot 4.8 export templates** (Editor → Manage Export Templates), open Project → Export, select Windows Desktop, and export a release executable. CLI alternative, with templates installed: create the intended output directory and run `godot --headless --path . --export-release "Windows Desktop" ../builds/StreetLights.exe`. Source delivery alone does not imply a Windows executable was produced.

## Developer smoke tests
Run from this directory:
```sh
godot --headless --editor --import --quit
godot --headless -- --qa-solo
godot --headless --script res://tests/core_smoke.gd
godot --headless --script res://tests/round_smoke.gd
```
For a two-process local ENet smoke test, launch:
```sh
godot --headless -- --qa-host
# In a second terminal immediately after:
godot --headless -- --qa-client
```
These QA flags run short noninteractive smoke tests on loopback UDP 24569 and print `STREET_LIGHTS_QA ... pass=true/false` before exiting. They test boot, player spawning and LAN connection; they are not an exhaustive playtest or Internet multiplayer proof. The core and round smoke scripts also exercise input and recovery, a rigid-body grab/throw, rejection of malformed join addresses, collection/banking, home curfew, results and session reset.
