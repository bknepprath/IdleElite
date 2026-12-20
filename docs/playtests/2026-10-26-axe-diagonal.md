# Axe angle and head fit

The shop and badge now present the axe at a 20-degree diagonal. The head is shortened from 185 to 160 authored units and rotated upward 20 degrees around its mount. The gem and sharpening bevel follow that same head transform. The first 36 shaft units are clipped under the mount without resizing the remaining handle, removing the top nub.

Component hit polygons and screen-space anchors follow the presentation and head transforms. The existing shop selection, prices and upgrade effects remain intact. Equipped axe scale remains 0.5 across all worker poses. The shared contact is (591.708,461.99); the resting head contact is (383,50.5) grounded at y600.

Validation uses the actual production main scene, menu and mounted grove. `axe_appearance_capture.gd` exercises all 40 purchases, exact resource payments, each rotated component target, save restoration, windup/contact/follow-through, all six rest poses and automatic recovery. Raw unmodified 1080x1920 frames and result manifest: `outputs/verification/axe-diagonal-oct26/fitted/`. The earlier directory without `fitted` still has the protruding nub and is superseded.

Local source only. No phone installation or publishing performed.
