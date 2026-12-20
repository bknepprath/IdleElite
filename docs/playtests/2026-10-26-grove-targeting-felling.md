# Grove targeting and felling validation

Local source validation on October 26, 2026. No phone installation or publishing performed for these changes.

## Behavior

- Walking chooses the nearest standing tree in ground-plane units, independent of spawn order
- Replacing a target clears its old detour; current chopping and unpaid falls remain attached
- Empty arenas wait and resume on regrowth
- Each contact rolls increasing felling odds; baseline Birch is 5/9/14/21/27/33/39/45/50 percent
- Axe level and Grip improve odds; tree strength reduces them; continued attempts reach a 50% cap
- Every contact shakes the trunk and plays its cue without drawing Miss
- Per-tree attempts survive saves, old damage migrates, and rewards/stamina remain exact-once after the fall

## Checks

- `scripts/tests/grove_felling.gd`: passed baseline probabilities, all strengths, axe/Grip scaling, cap, forced failed contacts, first-swing success, single roll per contact, save roundtrip/migration, unpaid falls, new-tree reset, stamina and rewards
- `scripts/tests/grove_nearest_tree.gd`: passed all six groves for depth-aware distance, non-standing exclusion, stale target/detour replacement, nearer availability, active chop/fall retention, post-harvest choice and waiting/regrowth
- Same test reached the actual mounted Birch Grove through the main scene's menu, tapped the arena and captured approach, chop, unsuccessful contact, successful fall, paid harvest and the Grip shop through real input
- `scripts/tests/groves_and_range.gd`: passed existing grove harvest, upgrades, stamina, persistence, respawn, cloud guards and paid slingshot restoration
- Activity database audit, activity database contracts and runtime asset paths passed

## Raw screenshots

All screenshots come from the same muted visible `res://scenes/main.tscn` run at 1080x1920. No crops, resizing or compositing.

`outputs/verification/grove-targeting-felling-oct26/`:

- `before-nearest-target.png`
- `approaching-nearest-tree.png`
- `chopping-nearest-tree.png`
- `contact-without-miss.png`
- `successful-roll-falling.png`
- `harvest-after-fall.png`
- `grip-felling-upgrade.png`
- `result.json` reports no failures

Logs: `.codex-tmp/grove-felling-oct26.log`, `.codex-tmp/grove-targeting-felling-oct26.log`, `.codex-tmp/groves-range-felling-oct26.log`.
