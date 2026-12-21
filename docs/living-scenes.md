# Living scenes

Living scenes replace plain activity cards with a small world: a worker, props that change with every success, something to tap, upgrades and a goal. They exist so that no skill shows more than two plain activities in a row.

## The rule

- At most two plain activities in a row on every skill page. `scripts/tests/scene_rule.gd` fails when that breaks.
- Plain means a normal card, a combo card or a Fishing area. Living scenes, groves, orchard, firepit, converters, arenas, the street, the rockslide and the slingshot range break a run.
- Levels 1 to 3 may show three plain activities, because players are still learning the card. Only Fighting uses that.
- Tier banners, one-time heists and seasonal events do not count.

## How a scene works

A scene is a normal activity with a `scene` block in `docs/activity-database.json` and `"presentation": {"stage": "scene"}`. The standard cycle still pays XP, stamina, success, medals, berries, missions, the queue and time away. The scene adds state on top.

- `scripts/scenes/scene_rules.gd` holds the rules and state of one scene. No drawing, no nodes.
- `scripts/scenes/scene_runtime.gd` owns all scenes: completions, taps, upgrades, background time, saves. It also reads the drawing files in the background after the start, so opening a page doesn't stall the game.
- `scripts/scenes/scene_stage.gd` is the shared face: header, stats, worker, taps, upgrade row.
- `scripts/scenes/stages/<kind>.gd` draws one kind. `pictures(id)` lists what it draws, so the page can load it before the card appears.
- `scripts/scenes/scene_art.gd` lists every sprite in the sheets of `assets/content/scenes/`.

The backdrop comes from `background` in the database. Climb, tower and timelines paint their own world over it.

Every success or miss, live or while away, goes through `SceneRules.advance()`. A success that finishes something pays extra XP (`bonus_xp`), so live play and time away earn by the same rules.

Every level of an upgrade has to be worth its price. What a success does too much starts the next round, and a fraction of a material waits for a later payout. `advance()` rounds the step, so five times 1.4 is exactly 7 on the card and nothing is left of a felled tree. An `xp` level must raise the XP on the card by at least one, so early activities have fewer and bigger levels.

A goal has to stay within reach. Without upgrades, at the success listed in the database, neither the first goal nor the largest one may take more than 35 minutes. `slip` decides that in duels and climbs: at 40% success, a miss that costs a whole step keeps players from ever reaching the first mark.

### Wide cards

The world is 900 units wide and stays in the middle of the card. On desktop the card is wider, so the world goes on at both sides:

- `west()` and `east()` are the edges of the card. Ground, water and everything that walks in or out uses them instead of 0 and 900. `across()` moves something from edge to edge in a loop.
- The backdrop stays as it is behind the world and goes on mirrored beyond it. Keep the sun and everything else that exists only once in its middle third.

### A picture that is always up to date

A scene goes on without its picture: somebody scrolls away, plays something else or closes the game. A stage keeps a few values of its own for its animations, so it has to notice that.

- `scene.revision` counts every change. When a stage comes back into view, or when more happened than it was told about, `scene_stage.gd` calls `sync_world()`. That function shows the scene as it is now, without any movement. Set everything there that the stage remembers between two frames.
- `on_event()` only animates a change that somebody is watching.
- Quick players have their next success while a finished goal is still being shown. A stage with a long show says so with `finale()`. The success counts at once, the show runs to its end with a full goal bar, and then the stage catches up.
- While bars, a lock or the queue selection cover the card, no button of the scene takes a tap.

`living_scenes.gd` does all of this with every scene and compares the picture with one that was opened a moment ago.

### Growth

What a scene adds to the XP or stamina on its card is not part of the numbers the game caches. `growth()` in the runtime returns it, and the card's refresh key contains it. So a scene that grows thousands of times during a night away never makes the game work out everything else again.

### Modes

| Mode | What a success does | What a miss does |
|---|---|---|
| `round` | One step. The last step finishes the round | Nothing |
| `duel` | Pulls the opponent closer | Loses ground |
| `wave` | Clears one attacker | One gets through. Too many end the wave |
| `climb` | Gains height without end. Marks are checkpoints, and each one is a goal | Slips back, never below the last mark |
| `stock` | Empties a slot that filled by itself | Nothing |
| `search` | Opens one spot and finds something | Nothing |
| `rest` | Recovers stamina and builds comfort | Cannot miss |
| `timelines` | Cuts the chosen tree | Nothing |
| `builders` | Every builder helps to build the next one | Nothing |
| `tank` | Brings a new fish closer | Nothing |
| `praise` | Builds confidence | Halves confidence |

`stock` slots also fill while the game is closed or another activity runs. Comfort fades slowly when nobody rests.

### Saves

`scenes` in the save file, keyed by `skill:activity`. Only values that differ from a fresh scene are written. Unknown activities stay in the save, and so do upgrade levels that this version does not sell. They just do not count. Finished rounds, best heights, upgrades and finds count as permanent progress in the cloud-save guard.

Players whose save is older than the scenes find a new scene open when they already unlocked something after it. Everybody else unlocks it like any other activity.

### Adding a scene

1. Give the activity a `scene` block. The [database contract](activity-database-contract.md) lists the fields.
2. Reuse a kind with a new entry in its `SKINS` or `LOOKS`, or add a kind that extends `scene_stage.gd`. Never put the same kind next to itself.
3. Run `scripts/tests/living_scene_rules.gd`, `scripts/tests/scene_rule.gd` and `scripts/tests/living_scenes.gd`. The second one also checks upgrades, bonuses and how long a goal takes. The last one plays every scene in the real game. Set `LIVING_SCENES=skill:id` to play only the new one.
4. Capture the scene in the visible game: resting, during a hit and right after a finished goal.

## Art

Most props are cut from the owner's own full-size artwork in the repository history (`docs/art-source/asset-sources/blue-guy-action-art-review` and `tmp/imagegen/category-expansion-100-each`, both removed from the current tree). New props are drawn as SVG with one black stroke and three tones.
