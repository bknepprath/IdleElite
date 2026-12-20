# Honey inventory box correction

Removed the Honey-specific 380 by 244 output and 330 by 244 input overrides, the compact holder construction and detached toggle rows. All three boxes use the shared 377 by 377 gather/harvest holder, with the default background, border, item artwork size and label styles. This is the same holder used by Scrapwood under Gather Fallen Branches.

Bottle and Use are children of their respective square holders. Inside those two boxes, the icon and count share a row and the button occupies the bottom row. The raw Honey box retains the unchanged default vertical stack. The group uses the shared connector, gap and inventory area constants. Scrolling accommodates its height.

`scripts/tests/honey_bottling_capture.gd` passed in the production main scene through the muted safe visible wrapper. It reached Gather Fallen Branches through game navigation and recorded its real Scrapwood holder, then compared all three Honey box dimensions against it. It checked button ancestry and containment, both actual toggle taps, raw and bottled harvest receipts, depleted-empty-bottle fallback and automatic consumption during a Building activity.

Raw 1080 by 1920 evidence is under `outputs/verification/honey-square-oct26/`. Key frames are `gather-square-reference.png`, `raw-honey-landed.png`, `bottles-unlocked-off.png`, `bottle-enabled-inside.png`, `outputs-use-off-inside.png` and `use-enabled.png`. No frames were cropped or resized.
