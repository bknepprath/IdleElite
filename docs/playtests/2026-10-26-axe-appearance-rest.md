# Axe appearance and stamina rest

Local validation on October 26, 2026. No publishing or phone installation performed.

## Final behavior

Each purchased axe component independently determines its visible material in the shop, badge and equipped animation. Four material ranks and within-rank finish changes cover levels 0 through 8. Sharpening changes the fitted bevel. Gem level 0 is hidden. The solid head fitting and clean selection replace the rejected hollow mount and polka-dot markers.

At insufficient effective stamina the active worker rests upright on the equipped axe with a relaxed narrow stance, then raises a free mitten, wipes the brow and lowers it. The earlier hunched, wide-legged sheet and extended supporting arm were rejected. Six replacement frames use fixed foot registration and no frame-dependent scaling. Equipment has one authored 0.5 scale for every state and stays grounded while resting.

Walking/chop time and attempts pause while resting; trees keep regrowing. An already falling tree completes its visual fall and retains its unpaid reward. Sufficient stamina automatically resumes the activity and can settle that reward only once.

## Validation

- `axe_appearance_capture.gd` performs all 40 upgrades through actual shop buttons, validates exact resource deductions and component independence, selects every part and round-trips purchased state
- Same real-main test captures levels 0, 1, 4 and 8, the equipped windup/contact/follow-through, all six rest poses and automatic resume
- Rest assertions check frozen action time, position and attempts, no free harvests, active grove retention and normal fade-out after stopping
- `grove_felling.gd` passes probability/migration checks plus rest, fractional stamina thresholds, regrowth, pending fall persistence and exact-once recovery across all six groves
- Same test verifies all 17 equipment pose transforms use the fixed scale, the rest floor is y600 and the equipped contact matches shared stance geometry
- `groves_and_range.gd` passes existing grove/slingshot gameplay regressions
- Runtime asset path checks pass

Raw 1080x1920 production-main screenshots and test manifest: `outputs/verification/axe-upgrades-oct26/verified/`. Images are unmodified viewport captures. Rejected/iteration images remain in `initial`, `review`, `final` and `upright-revision`; use only `verified` for current evidence.

Art prompts, current masters and preparation provenance: `output/imagegen/axe-upgrades-oct26/`. Runtime parts: `assets/content/woodcutting/groves/axe-parts/`; rest atlas: `assets/content/woodcutting/groves/rest-grounded.png`. The built-in ImageGen tool produced the art. `scripts/art/prepare-axe-upgrades.py` extracts components and translates rest frames without resizing them.
