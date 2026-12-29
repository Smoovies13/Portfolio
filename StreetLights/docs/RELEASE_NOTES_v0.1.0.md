# Street Lights v0.1.0 — Sprint 01 / Proof of Fun

Development source release · December 28, 2026

## Included
- Original procedural Maplewood Heights neighborhood and first-person controls.
- Character motor with exaggerated spring-driven limbs, visual flop/stumble reactions, and stable camera.
- Independently held prop-grab inputs, prop release/toss, and host-managed shared physics props.
- Solo practice and direct-IP ENet host/join (two-process loopback verified).
- Short standalone four-minute summer day; cooperate to return lost toys to the clubhouse, earn personal Street Cred, race to numbered homes at curfew, and receive end-of-day awards.
- Day-to-evening lighting with actual streetlight switch-on, clear local-home and clubhouse navigation markers, main menu, HUD, and results.
- No third-party game assets or external runtime dependencies.

## QA
Tested using Godot 4.8 standard edition in a headless environment:
- Project import and script checks passed.
- Integrated solo smoke test passed.
- Core smoke: 12 checks passed for starting a session, movement/mouse look, visual flop and recovery, prop acquisition/release/throw, cleanup/invalid address, and starting again.
- Round smoke: 11 checks passed for pickup, stash delivery, shared/individual goals, second player collection, disconnect recovery, curfew, home/score, results, reset, grounding, and title return.
- Two separate processes connected successfully via ENet loopback (UDP 24569).
- Headless world geometry/lighting checks succeeded.

Commands from the StreetLights directory:
```sh
godot --headless --editor --import --quit
godot --headless -- --qa-solo
godot --headless --script tests/core_smoke.gd
godot --headless --script tests/round_smoke.gd
# Start in separate terminals, host first:
godot --headless -- --qa-host
godot --headless -- --qa-client
```

## Known limits
This is source code for a playable prototype, not a finished game, demo, or Steam build. The exported Windows executable was not produced here because matching export templates were unavailable. A desktop graphical playtest, FPS benchmark, eight-player stress test, Internet NAT test, true articulated ragdoll/physical player grabs, proximity voice chat, relay and Steam integration, final character art and additional games (including hide-and-seek) remain future milestones. 
