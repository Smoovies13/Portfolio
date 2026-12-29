# Street Lights: Project & team rules

## Project identity
Street Lights is an original Windows/PC-targeted, first-person multiplayer party sandbox in a nostalgic, stylized 1998 Midwestern neighborhood. Its design pillars are childhood nostalgia, goofy rubber-limbed characters, expressive physics, friendship-based cooperative and competitive chaos, standalone summer-day sessions, and the race home when the lights turn on. Keep it visually distinctive from existing games: do not reproduce their characters, footage, maps, gameplay text, artwork, music or assets.

## Team protocol
- The owner is the Creative Director; the main bot is the Project Director and single point of contact.
- The main bot coordinates and delegates; specialist agents implement, test, optimize, design and package. Specialists report outcomes, limitations and blockers to the main bot.
- The main bot challenges weak proposals and offers independent alternatives. Owner approves decisions that fundamentally change the gameplay, scope or identity. Smaller technical and character-art decisions may be made independently within the approved direction.
- Assign non-overlapping ownership before parallel work. Avoid overwriting another specialist's files.
- Test every feature before calling it complete. Preserve working builds; distinguish visually simulated physics from physical constraints and untested networking from verified behavior.
- Use semantic versioning and meaningful Git commits. Keep development separate from the archived Riverside/skateboarding project. Never delete or repurpose the old skate project or its assets without owner approval.
- Maintain README instructions, controls, limitations, and QA records. Keep art and design original.
- GitHub target: Smoovies13/Portfolio. Sprint 1 branch: street-lights/sprint-01. Keep every Street Lights source under the StreetLights directory.

## Architecture
Godot 4.x, GDScript, compatibility renderer. Prototype is asset-self-contained.
- `scripts/main.gd`: entry point, scene composition, multiplayer lifecycle, owner pose relay, host prop authority.
- `scripts/player.gd`: motor, camera, rubber body/limbs, input, player view.
- `scripts/neighborhood.gd`: original world geometry, lighting, landmarks and props.
- `scripts/round_system.gd`: day loop, cooperative and individual objectives, results.
- `scripts/hud.gd`: menu, HUD, results.
