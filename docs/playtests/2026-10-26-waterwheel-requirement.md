# Waterwheel requirement

Fight the Current no longer displays its clearance count. Repair Waterwheel is covered by the existing timber project barrier until eight successful Current completions. The barrier names Fight the Current and shows the standard curved progress bar. Double tapping the bar opens the source activity through the existing project navigation.

The requirement reads the existing saved `production.wheel_clearance` value. It does not add a second progress counter, transferable resource or visible source badge. Partial clearance survives unchanged, and finished, started or already paid Waterwheel repairs retain access. Material costs, eight repair cycles, XP and the completed wheel's twelve-job queue remain unchanged.

Validation:

- Database contract and source audit passed
- `scripts/tests/production_paths.gd` passed
- Muted visible `scripts/tests/waterwheel_requirement_capture.gd` passed through `run-godot-safe.ps1 --visible-game`, running the production main scene
- Real navigation opened Building, scrolled to the blocked module and double tapped its progress bar to reach Fight the Current
- One successful live cycle advanced the requirement from four to five, with the returned bar updating from 50% to 62.5%
- Completing clearance removed the real barrier and revealed Repair Waterwheel
- Reload, finished-wheel and partial-repair compatibility checks passed
- Raw viewport PNGs are 1080 by 1920, with no cropping or resizing

Evidence under `outputs/verification/waterwheel-requirement-oct26/`: `waterwheel-blocked.png`, `fight-the-current.png`, `waterwheel-progress.png`, `waterwheel-unblocked.png`

Height correction: removed Fight the Current's `presentation` override, including the 420px face. It now uses the ordinary 360px face and 18px depth. The updated test checks its real card height and captures it directly beside Conquer Windmill Fear in the production Fighting list. Source navigation and live clearance still pass. The current raw 1080 by 1920 comparison is `outputs/verification/current-standard-height-oct26/fight-the-current.png`.
