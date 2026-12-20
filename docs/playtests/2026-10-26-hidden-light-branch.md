# Hidden light branch

Owner requested removing Explore Dark Passage and hiding its unused Beeswax, Candle and Lantern activities on October 26. Source entries now use `enabled: false`. Materials and recipe definitions remain available internally; active catalogs, source links and queues omit the branch.

The owner explicitly accepts discarding removed prototype progress. The attempted special mastery preservation and refund handling were removed. Normal load filtering clears retired mastery/running actions and discards unfinished retired recipes/jobs. Unrelated inventory and active queue work use their existing behavior.

`retired_light_branch.gd` passes catalog absence, stale-action rejection, inactive queue filtering, discarded prototype progress, unchanged inventory, active queue completion, reload and malformed-state checks. `production_paths.gd` passes remaining production accounting and compatibility tests. Activity database/asset checks passed.

`retired_light_branch_capture.gd` reaches actual Thieving and Building pages from `res://scenes/main.tscn`, checks the real lazy plan and mounted cards, and taps Shape Bottles' Glass input to reach Melt Sand. Result has no failures. Raw unmodified 1080x1920 captures: `outputs/verification/retired-light-branch-oct26/`.

No phone installation or publication performed.
