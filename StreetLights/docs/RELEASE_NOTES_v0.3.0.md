# Street Lights v0.3.0 — Sprint 03 / Kick the Can

Development source release · Sprint 03

## Playable additions
- **Kick the Can:** a separate timed activity after Hide & Seek. The host assigns a guard, teleports them to the marked can, gives runners a grace period, and validates Q tags against sender, role, range, aim, cooldown and solid-cover line of sight. Captured runners are teleported to their marked jail slots with a maximum 10-second hold. A free runner can kick the can in range and sight to immediately free all prisoners, score Street Cred, and add to shared rescue totals. Repeated captures are limited by release immunity. Guard win, free-runner survival, mid-game joins, guard departure, curfew and reset are handled.
- **Random early-day events:** the host chooses one seeded event and replicates its phase. Sprinkler Chaos activates a wet lawn with player-motor traction effects; Toy Rush doubles personal Street Cred for delivered toys. The shared toy count and regular deadline remain unchanged. These events and the two multiplayer activities do not overlap.
- **Character identity:** eight original cartoon profiles with distinct 1990s clothing, colors, hair and faces; expressive standing animations and recognizable transient ragdolls. No cosmetic-selection menu yet.
- **Original game audio:** locally synthesized non-musical sound effects for movement, surfaces, jumping/impact, props/contact, tag, can kick, flops and curfew. Afternoon and evening ambience blends with the clock. No soundtrack or recorded spoken parent voice is bundled.
- **Neighborhood polish:** added facade/roof/yard detail, cars, road and utility scenery, dusk fireflies, can/jail anchors, sprinkler visual water trajectories and wet traction area.
- **HUD and network:** contextual Q prompts, role timer, jail release timer, rescue tally and award results; full round-state snapshots now use reliable ENet transport at 2 Hz plus immediate transitions instead of oversized unreliable packets. Stable first-person controls, prop grabbing, physical flops, shoves/tugs, solo practice, Hide & Seek, toys, curfew, and experimental opt-in proximity voice remain supported.

## Tests recorded
- Godot 4.8 project import and script checks; solo integrated and core movement/physical-ragdoll/interaction/identity/audio/traction checks.
- Existing round lifecycle (11) and Hide & Seek (22) smoke assertions passed.
- 36 Kick the Can / event assertions passed: real physics-ray occlusion for capture and kick, sender/role eligibility, grace, actual positional jail, score, cooperative release, bounded auto-release, recapture immunity, role/event/snapshot state, late join, guard win, runner survival, disconnect and curfew.
- Two-process ENet tests passed for ordinary pose/contact, Hide & Seek (actual tag and role/results), and Kick the Can (client requested a capture; host verified it, teleported to jail, and synchronized guard win). Cooperative rescue with three participants was exercised in the host-side smoke test, **not** an actual three-machine network playtest.
- Neighborhood smoke: 81 checks passed, including 19 interactive props, valid can and all eight jail spawns, sprinkler FX/traction/limits, footstep surfaces, dusk and accessibility.
- Experimental voice synthetic and bidirectional two-process relay tests retained. No microphone, audible speaker/headphone quality or WAN/NAT validation.
- Source helper for Windows (tools/StreetLights.cmd) and export preset included; Windows runtime of the helper or exported game not tested.

Run the test commands listed in README. The 4-minute day, solo, player-hosted direct-IP testing and prior game mechanics remain intact.

## Known limits
No Windows executable was produced here. Matching Godot 4.8 export templates were absent; the official archive (~1.3 GB) was reachable by HTTPS metadata but denied a strictly bounded byte-range fetch. Use the included Windows helper with Godot 4.8 installed, or open project.godot and press F5. Desktop graphical/game-feel playtest, full FPS benchmark, eight-player load, 3+ player network-rescue playtest, real microphones, audible audio quality and Internet relay/NAT remain future QA. This is a trusted-friends, owner-replicated root-pose prototype, not a hardened public server. Voice is unencrypted opt-in PCM, not for sensitive conversations. Ragdoll limb transforms simulate locally, not deterministic authoritative per-bone physics. Full active-ragdoll locomotion, vehicles, AI, additional maps/games, final art and Steam integration remain future work.
