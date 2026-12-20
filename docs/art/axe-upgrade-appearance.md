# Axe upgrade appearance

## Asset contract

Purpose: purchased Handle, Head, Grip, Sharpening and Gem levels independently change the equipped axe in the component shop, grove badge and worker animation. Selection alone must not equip a preview. Existing save keys, effects, prices, body frames, ground anchors and swing timing remain unchanged.

Format: transparent modular raster layers on one authored 512x512 canvas. Ranks cover level 0, levels 1–2, levels 3–5 and levels 6–8; each level also varies the part's material finish within its rank. Gem level 0 draws nothing. Sharpening polishes an authored portion of the generated head's bevel instead of adding a detached second edge. Thick black outlines and three color regions per material, no particles, text or glow.

Canonical assembly: visible shaft at x224, y106–462; head at (196,82), size210x160; grip at (192,318), size64x108; gem at (240,104), size48x48. The upper 36 units of shaft are clipped under the head without stretching the remaining handle art, removing the protruding nub. Head, gem and bevel share a -20-degree rotation about (224,125), lifting the blade. The shop and badge present the whole assembly at +20 degrees. Input polygons and component anchors follow both transforms. Handle under head, then grip, bevel polish and gem. Shop selection dots and empty sockets are removed. Worker equipment uses authored attachments and one 0.5 scale for every walk, chop and rest pose, independent of frame alpha bounds. The contact point on the worker's 640px canvas is (591.708,461.99). Rest equipment is grounded at y600 using its authored head contact, (383,50.5).

Style anchors: `assets/content/hub/hub-decor-sheet.png` and `assets/content/build/actions/06-build-market-stall.png` from the approved default set. Subject references: the existing `axe-upgrade.png`, `chop-grounded.png` and `walk-grounded.png`. Preserve the blue mitten hands and original character pixels.

Generation: built-in ImageGen. Prompts and raw generation provenance are stored under `output/imagegen/axe-upgrades-oct26/`; runtime assets live in `assets/content/woodcutting/groves/axe-parts/`.

## Rest animation revision

The first hunched, wide-legged rest sheet and its permanently extended supporting arm were rejected by Brian. Do not reuse it. The current six poses are upright, with a narrower relaxed stance, a supporting elbow beside the hip, and a free mitten that rises, wipes the brow, lowers and rests. The generated 3x2 sheet is cut and translated into six 640px cells without resizing the character frames. The front sole is grounded at (416,600). No head-based or alpha-based scaling is used. The equipment shader hides only the baked tool's region while preserving blue hands and their outlines, allowing the same purchased axe parts to appear in every pose.

Current generation masters: `exec-dea0025d-8bae-4572-ab58-c5eaff407095.png` (solid heads), `exec-dc3b469c-0dc3-42fd-8ae1-953275f3b8ad.png` (upright rest). Preparation is repeatable through `scripts/art/prepare-axe-upgrades.py`. Latest production evidence is recorded in `docs/playtests/2026-10-26-axe-appearance-rest.md`.
