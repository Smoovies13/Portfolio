# Street Lights v0.2.0 — Sprint 02 / Neighborhood Chaos

Development source release · December 28, 2026

## What changed since v0.1.0
- **Real multiplayer Hide & Seek.** A host-managed timed activity automatically starts with two or more connected kids early in the four-minute summer day. A rotating seeker gets a 12-second closed-eye/locked-control grace, then up to 50 seconds to find hiders. Q tags a nearby, visible hider in the seeker's aim cone; the host checks sender identity, role, range, collision-space line of sight and cooldown. Found players can collect toys right away. Successful tags, surviving hiders and finding the entire group earn Street Cred. Mid-activity joins do not silently change roles. The activity handles disconnects, resets and curfew.
- **Physical flops.** Temporary jointed rigid-body ragdoll rigs replace the earlier visual-only flop behavior. The standing capsule motor remains predictable and the first-person camera does not spin with the ragdoll.
- **Social physics.** E shoves and mouse-button tugs can interact with nearby players using host validation and cooldowns; prop grab/release/throw remains supported.
- **Map interactions.** Added trampoline bounce, crouch-height hideouts, tunnel, sight-blocking hedges, fence-crossing ramps and rolling tires, alongside the original neighborhood, toy routes and home markers.
- **Proximity voice (experimental).** Voice is opt-in, defaults off each session and uses hold V to talk. The host filters bounded PCM frames by consent, sender, rate and nearby player distance (19m radius); per-peer mute and global disable are available. No audio is written to disk.
- **HUD and connectivity.** Hide & Seek phase/role/timer, blind seeker countdown, expanded awards, voice consent/mutes/status, copyable LAN host IP and clearer address/port handling.
- **Preserved loop.** Solo practice, shared toys, personal points, day/evening lighting, race home, results and independent restart still work.

## QA
Godot 4.8 headless:
- Project import and script checks.
- Solo integrated smoke and core controller/physical-flop, prop-interaction and session lifecycle checks.
- 11 round regression checks passed.
- 22 Hide & Seek checks passed, including actual physics-ray wall occlusion, grace, cooldown, role/sender restrictions, range, aim, late join, disconnect, awards, curfew and snapshot state.
- Two-process ENet direct-IP loopback for basic connection, player pose and social-contact action; separate accelerated Hide & Seek loopback verified role/tag/result synchronization.
- Neighborhood geometry/route/lighting smoke.
- Synthetic voice checks for consent, frame size/sample handling, rate limits, recipient range, mute, playback generator creation and session reset. Separate real two-process ENet test passed bidirectional synthetic PCM relay, both opt-out directions, mute, distance exclusion, no self playback and consent cleanup. Neither test uses a physical microphone or validates audible hardware playback.
- HUD layout size checks in the 1280×720 viewport, including the pause menu with seven voice mute controls. Headless sizing is not a visual playtest.

Commands are in the project README.

## Known limits
The Windows export preset is included; no Windows executable was generated because matching Godot 4.8 export templates are unavailable here. Import `project.godot` in Godot to play the source. Desktop graphical quality/performance, 8-player load, physical microphone/audio playback, WAN latency/NAT, and Steam integration remain unverified. Voice uses experimental unencrypted PCM in private direct-IP sessions; it is not intended for public servers or sensitive conversations. Player positions remain owner-replicated in a trusted-friends prototype. Per-bone ragdoll outcomes are not authoritative network physics, and continuous active-ragdoll locomotion is not implemented. Final authored art, music, vehicles, AI, and additional minigames remain future milestones.
