# Street Lights · v0.3.0
*One more game before Mom calls.*

An original 1998-style neighborhood party sandbox: cooperative toy collection, hide-and-seek, Kick the Can, random neighborhood events, individual bragging rights, floppy physical comedy, and a race home when the street lights come on. This is a **development prototype**, not a polished or Steam-ready release.

## Run locally
1. Install Godot 4.8 (standard edition); open `project.godot` in Project Manager.
2. Press F5 to run the project. (F6 runs whichever scene you have open.)
3. Choose Solo Practice or host/join a private lobby. The prototype day lasts four real minutes. Collect toys by approaching them, bank them at the clubhouse, and get to your assigned home before curfew ends.
4. Each afternoon schedules one early random event: **Sprinkler Chaos** makes the park lawn slippery, or **Toy Rush** doubles personal Street Cred for banking toys. Sprint-turning on the wet lawn can cause a flop. Events and hunts do not overlap.
5. With two or more participants, **Hide & Seek** starts during the day: 12 seconds to hide, then up to 50 seconds to seek. Aim at a nearby visible hider and press Q to tag.
6. **Kick the Can** follows when enough daylight remains. The guard gets a short countdown, then can aim at and capture nearby runners using Q. Prisoners are sent to jail for at most 10 seconds. A free runner faces the can nearby and presses Q to release everyone sooner. If all runners are captured or time expires, the game ends and all kids are freed. Jailbreaks need at least three players; late joiners can collect toys while games run. Solo skips both multiplayer activities.
7. Try the trampoline and hiding routes, grab and toss props, nudge your friends, and make it home at curfew. Esc opens the menu, but the neighborhood clock continues.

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
| Q | Context action: tag a visible hider (seeker), capture a runner (can guard), or kick the nearby can (free runner) |
| R | Perform a physical flop |
| V | Push-to-talk (only after opting into voice in a network session) |
| Esc | Show menu / resume |

Eight hand-built original cartoon identities (Pip, Scout, Nico, Jules, Benny, Kit, Ozzy and Rory) are assigned deterministically by lobby slot. Each has a distinct 90s outfit/palette, hairstyle, face and chunky sneakers. Standing heads blink and react to motion; ragdolls keep their recognizable outfits/faces. First-person arms and shoes remain visible. Custom outfit selection is not implemented yet.

The first-person controller keeps the camera unrolled and standing movement responsive. Upright limbs use procedural spring animation. A flop temporarily creates **15 dynamic rigid bodies connected by 14 constrained ConeTwist joints** with actual collision, gravity and momentum; locomotion resumes after a short recovery. This is a **passive ragdoll transition**, not a continuous joint-motor active ragdoll. Remote peers simulate the joint pose locally while the owner replicates the character root. Individual bone transforms are not authoritative or deterministically synchronized.

Sprinkler traction modifies actual motor acceleration, and the trampoline launches the player with a physical jump. Recovery tests check the ragdoll's ground-clearance search.

Player tugs and shoves are host-approved short impulses, not indefinite grabs. The host checks range, direction, obstruction, cooldown and immunity; the victim regains control automatically. No permanent character damage or elimination comes from a shove.

## Multiplayer
- Host creates an ENet direct-IP lobby (default UDP 24560). Run the same version on every machine; this version's network protocol is different from previous versions.
- LAN peers use the host's local IP and UDP port. The host sees their address and a copy-address button in the menu. Join accepts bare IP/hostname with a separate port, or pasted `host:port` text; malformed numeric IPs and port values are rejected. Hostname DNS lookup is asynchronous and there is a connection timeout.
- Loopback 127.0.0.1 works only on the host machine. Internet play may need UDP port forwarding, firewall permission and the host's public IP. No automatic public port mapping, relay, UPnP, NAT traversal, or Steam invites are implemented.
- Up to eight slots. Player poses are owner-replicated; round scoring, activity roles, jail teleports, tagging/kicking, player interaction approvals, and prop state and seeded event state are host-managed. Full round snapshots are sent reliably at 2 Hz plus immediate transitions, with faster pose traffic separate. This is suitable only for trusted private testing with friends; it is not a secure or hardened public-lobby implementation.
- **Experimental proximity voice:** disabled by default each session. Opt in through the menu, then hold V during gameplay to talk. Voice is relayed by the host to other opting-in nearby players (approx. 19 game meters), with distance attenuation and optional local per-player mute. Voice uses unencrypted, ephemeral mono PCM; no recordings are saved by the game. Hardware input/output and live conversational quality have not been confirmed in the headless environment. Use a private lobby with trusted friends and your system's microphone permission controls.
- Continuous active-ragdoll locomotion, physical long-duration player grabbing, vehicles, neighborhood AI, final art polish, Steam infrastructure, and additional childhood games are future work.

## Audio
Original procedural non-musical sound effects are synthesized by the game: surface-specific footsteps, jump/impact/flop, spring bounce, wet slip, can clang, tag, prop/tug/shove cues, and a curfew electrical-switch buzz. Ambient afternoon insects fade into evening crickets. No copyrighted songs, recorded voices, or external audio assets are bundled. The parent's spoken curfew call is deferred; the curfew cue is sound plus HUD/lighting. Audio buffers and playback lifecycle were tested headlessly, not speakers/headphones or audible mix quality.

## Windows play/export
A Windows source helper is included at `tools/StreetLights.cmd`. On a Windows PC with **Godot 4.8 stable** installed, run from the StreetLights directory (replace the sample path with your actual Godot console executable):
```bat
tools\StreetLights.cmd play "C:\Godot\Godot_v4.8-stable_win64_console.exe"
tools\StreetLights.cmd export "C:\Godot\Godot_v4.8-stable_win64_console.exe"
```
The helper imports the source, then runs it or exports to `builds/StreetLights_v0.3.0.exe`. It checks the usual local template folder and won't overwrite an existing versioned executable. If the helper is unsuitable, open `project.godot` in Godot and press F5. The batch helper has not been executed on Windows in this development environment.

A Godot Windows Desktop export preset is included. From the Godot editor install matching **Godot 4.8 export templates** (Editor → Manage Export Templates), open Project → Export, select Windows Desktop, and export a release executable. CLI alternative, with templates installed: create the intended output directory and run `godot --headless --path . --export-release "Windows Desktop" ../builds/StreetLights.exe`. No actual Windows executable was produced in this environment: the matching template was not installed and the official large archive rejected the bounded HTTPS range request. Source delivery alone does not imply a Windows executable was produced.

## Developer smoke tests
Run from this directory:
```sh
godot --headless --editor --import --quit
godot --headless -- --qa-solo
godot --headless --script res://tests/core_smoke.gd
godot --headless --script res://tests/round_smoke.gd
godot --headless --script res://tests/hide_seek_smoke.gd
godot --headless --script res://tests/kick_can_smoke.gd
godot --headless --script res://tests/voice_smoke.gd
godot --headless --script res://tests/neighborhood_smoke.gd
```
For two-process local ENet smoke tests, launch each pair quickly in two terminals. The first verifies movement relay, pasted address and replicated shove; the second verifies a complete network hide-and-seek/tag cycle, and the third verifies a client action request validated by the server and the resulting host-approved jail teleport/guard win. Timing is shortened for QA only:
```sh
godot --headless -- --qa-host
godot --headless -- --qa-client
# Separate test after both exit:
godot --headless -- --qa-hide-host
godot --headless -- --qa-hide-client
# Separate Kick the Can capture/jail/network test:
godot --headless -- --qa-can-host
godot --headless -- --qa-can-client
# Synthetic bidirectional proximity voice (separate port):
godot --headless --script tests/voice_network.gd -- host
godot --headless --script tests/voice_network.gd -- client
```
These QA flags use loopback UDP ports 24569, 24570 and 24571 and print `STREET_LIGHTS_QA ... pass=true/false` before exiting. They test real transport on the development machine, not cross-router Internet connectivity or real microphone hardware. The core/round smoke scripts also cover input, physical flop/recovery, prop throw, trampoline launch, address rejection, DNS cancellation, collection/banking, curfew, results, session reset, distinct character identities, PCM audio, and wet-zone traction. The Kick the Can script checks guard eligibility, jail, actual physics-ray capture/kick occlusion, kicks/rescues, timers and multiplayer round state. Two-peer transport tests verify capture/jail/guard win; the three-participant rescue interaction is host-side tested in the smoke test, not a three-machine playtest. Graphical playtesting and performance tuning on target hardware remain necessary.
