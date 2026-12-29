# Street Lights · v0.2.0
*One more game before Mom calls.*

An original 1998-style neighborhood party sandbox: cooperative toy collection, hide-and-seek, individual bragging rights, floppy physical comedy, and a race home when the street lights come on. This is a **development prototype**, not a polished or Steam-ready release.

## Run locally
1. Install Godot 4.8 (standard edition); open `project.godot` in Project Manager.
2. Press F5 to run the project. (F6 runs whichever scene you have open.)
3. Choose Solo Practice or host/join a private lobby. The prototype day lasts four real minutes. Collect toys by approaching them, bank them at the clubhouse, and get to your assigned home before curfew ends.
4. With two or more participants, hide-and-seek starts during the day. The seeker closes their eyes during the hiding period; hiders scatter. During the hunt the seeker approaches/aims at a hider and presses **Q** to tag. Players receive different Street Cred bonuses based on their role and results. Solo Practice skips this activity.
5. Try the trampoline and hiding routes, grab and toss props, and nudge your friends. Use Esc to open the menu; the neighborhood clock continues.

## Controls
| Control | Action |
| --- | --- |
| W A S D | Move |
| Mouse | Look |
| Shift | Sprint |
| Space | Jump |
| Ctrl | Crouch |
| Hold left / right mouse | Extend hand and grab an aimed physics prop within reach; when aimed at a nearby player, attempt a short tug |
| Release mouse | Drop held prop |
| F | Toss held prop(s) |
| E | Shove a nearby player in your line of sight |
| Q | Tag a nearby, visible hider during the seek phase (seeker only) |
| R | Perform a physical flop |
| V | Push-to-talk (only after opting into voice in a network session) |
| Esc | Show menu / resume |

The first-person controller keeps the camera unrolled and standing movement responsive. Upright limbs use procedural spring animation. A flop temporarily creates **15 dynamic rigid bodies connected by 14 constrained ConeTwist joints** with actual collision, gravity and momentum; locomotion resumes after a short recovery. This is a **passive ragdoll transition**, not a continuous joint-motor active ragdoll. Remote peers simulate the joint pose locally while the owner replicates the character root. Individual bone transforms are not authoritative or deterministically synchronized.

Player tugs and shoves are host-approved short impulses, not indefinite grabs. The host checks range, direction, obstruction, cooldown and immunity; the victim regains control automatically. No permanent character damage or elimination comes from a shove.

## Multiplayer
- Host creates an ENet direct-IP lobby (default UDP 24560). Run the same version on every machine; this version's network protocol is different from Sprint 1.
- LAN peers use the host's local IP and UDP port. The host sees their address and a copy-address button in the menu. Join accepts bare IP/hostname with a separate port, or pasted `host:port` text; malformed numeric IPs and port values are rejected. Hostname DNS lookup is asynchronous and there is a connection timeout.
- Loopback 127.0.0.1 works only on the host machine. Internet play may need UDP port forwarding, firewall permission and the host's public IP. No automatic public port mapping, relay, UPnP, NAT traversal, or Steam invites are implemented.
- Up to eight slots. Player poses are owner-replicated; round scoring, tagging, player interaction approvals, and prop state are host-managed. This is suitable only for trusted private testing with friends; it is not a secure or hardened public-lobby implementation.
- **Experimental proximity voice:** disabled by default each session. Opt in through the menu, then hold V during gameplay to talk. Voice is relayed by the host to other opting-in nearby players (approx. 19 game meters), with distance attenuation and optional local per-player mute. Voice uses unencrypted, ephemeral mono PCM; no recordings are saved by the game. Hardware input/output and live conversational quality have not been confirmed in the headless environment. Use a private lobby with trusted friends and your system's microphone permission controls.
- Continuous active-ragdoll locomotion, physical long-duration player grabbing, vehicles, neighborhood AI, final authored art and audio, Steam infrastructure, and additional childhood games are future work.

## Windows export
A Godot Windows Desktop export preset is included. From the Godot editor install matching **Godot 4.8 export templates** (Editor → Manage Export Templates), open Project → Export, select Windows Desktop, and export a release executable. CLI alternative, with templates installed: create the intended output directory and run `godot --headless --path . --export-release "Windows Desktop" ../builds/StreetLights.exe`. Source delivery alone does not imply a Windows executable was produced.

## Developer smoke tests
Run from this directory:
```sh
godot --headless --editor --import --quit
godot --headless -- --qa-solo
godot --headless --script res://tests/core_smoke.gd
godot --headless --script res://tests/round_smoke.gd
godot --headless --script res://tests/hide_seek_smoke.gd
godot --headless --script res://tests/voice_smoke.gd
godot --headless --script res://tests/neighborhood_smoke.gd
```
For two-process local ENet smoke tests, launch each pair quickly in two terminals. The first verifies movement relay, pasted address and replicated shove; the second verifies a complete network hide-and-seek/tag cycle with shortened QA-only timing:
```sh
godot --headless -- --qa-host
godot --headless -- --qa-client
# Separate test after both exit:
godot --headless -- --qa-hide-host
godot --headless -- --qa-hide-client
# Synthetic bidirectional proximity voice (separate port):
godot --headless --script tests/voice_network.gd -- host
godot --headless --script tests/voice_network.gd -- client
```
These QA flags use loopback UDP ports 24569 and 24570 and print `STREET_LIGHTS_QA ... pass=true/false` before exiting. They test real transport on the development machine, not cross-router Internet connectivity or real microphone hardware. The core/round smoke scripts also cover input, physical flop/recovery, prop throw, trampoline launch, address rejection, DNS cancellation, collection/banking, curfew, results, and session reset. Graphical playtesting and performance tuning on target hardware remain necessary.
