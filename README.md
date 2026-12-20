# Idle Elite
<!-- Idle Elite Godot docs: maintained for the Godot 4 mobile idle RPG. HTML references document current Godot systems, data, release work, and implementation plans. -->


A Godot 4 mobile idle RPG built around short sessions, table-driven activities, stamina rotation, mastery medals, offline progress, rewarded ads, and Android release builds.

Docs live in `docs/` and are maintained as Godot project references. Legacy HTML filenames are retained for link stability, but their contents should reflect the current Godot game. New agents should start with `docs/agent-onboarding-checklist.md`, `docs/agent-codebase-map.md`, `docs/main-gd-ownership-map.md`, `docs/ui-runtime-boundary-map.md`, `docs/activity-ui-boundary-map.md`, and `docs/generated-file-hygiene.md` before broad refactors.

## Unreleased

Run `.\scripts\test-production-paths.ps1` for tier rewards, Steal the Whole Street and the Spyglass. Run `.\scripts\test-rockslide.ps1` for upgrades and `.\scripts\test-stability-regressions.ps1` for Auto Eat after a save or resume.

## 0.8.2i browser saves

The [itch.io save fix](docs/patch-notes-0.8.2-tracker.md) uses the 0.8.1i web export as its comparison build.

## 0.8.1 preview

The [change tracker](docs/patch-notes-0.8.1-tracker.md) links to the draft notes. Run `scripts/test-production-paths.ps1` for arena gear, orchard harvests, stock targets, offline production and holiday dates. Run `scripts/test-save-hardening.ps1` for migrations and backup recovery.

When changing Queue, Workshop or XP lamp button colors or shapes, run `.\run-godot-safe.ps1 --headless --path . --script res://scripts/art/bake_activity_buttons.gd`. Include `assets/content/ui/activity-buttons.res` in the update. Append `-- --check` to compare the stored textures and mipmaps without rewriting them.

## Codex Loop

Agent and automation rules live in `AGENTS.md`. In short: never call `Godot.exe` directly; use `.\run-godot-safe.ps1` or scripts that delegate to it.

Run a quick headless smoke test:

```powershell
.\scripts\check-project.ps1
```

Run the broader whole-game validation sweep:

```powershell
.\scripts\test-everything.ps1
```

Run the crawler that stages major screens and clicks visible enabled buttons:

```powershell
.\scripts\test-button-census-clicks.ps1
```

Useful variants:

```powershell
.\scripts\test-everything.ps1 -List
.\scripts\test-everything.ps1 -Mode smoke
.\scripts\test-everything.ps1 -Aspect fishing,ui
.\scripts\test-everything.ps1 -Mode release -IncludeExternal
```

Run a one-shot headless launch through the shared Godot safety wrapper:

```powershell
.\scripts\run-game.ps1
```

## Current Game Loop

- Pick a skill from the skill list.
- Skill rows use their skill icons so the main menu scans like a phone game menu.
- Pick one of that skill's unlocked actions.
- The selected action's progress bar fills repeatedly.
- Every completed bar gives XP, cash, and optional resources.
- Skill levels unlock better actions.
- Save data is written to Godot's local `user://idle_elite_save.json`.

## Skill Direction

The game is now organized around a shared action system instead of bespoke activity scenes.

Each skill has:

- A level and XP total.
- A list of table-driven actions.
- Unlock levels for stronger actions.
- A single progress bar loop for the current action.
- Standard rewards per completed action.

## Starter Fighting Progression

The first playable combat ladder uses plain regular animals:

| Unlock | Enemy | Role |
| ---: | --- | --- |
| Fighting Lv. 1 | Chicken | Fast, cheap tutorial target |
| Fighting Lv. 2 | Rat | First stamina step-up |
| Fighting Lv. 3 | Rabbit | Evasive small animal |
| Fighting Lv. 5 | Goat | Durable farm animal |
| Fighting Lv. 7 | Cow | First heavy animal wall |
| Fighting Lv. 9 | Pig | Expanded farm ladder |
| Fighting Lv. 11 | Sheep | Woolly stamina check |
| Fighting Lv. 13 | Goose | Noisy midgame step |
| Fighting Lv. 15 | Emu | Fast animal wall |
| Fighting Lv. 18 | Boar | Wild animal tier |
| Fighting Lv. 21 | Horse | Large animal tier |
| Fighting Lv. 24 | Bull | Heavy farm tier |
| Fighting Lv. 28 | Bear | First apex animal |

## Monetization Path

The Android/AdMob launch path is tracked in `play-store/docs/launch-runbook.md`.

Current status:

- Debug builds use Google's rewarded test ad unit ID.
- Release builds require real AdMob IDs before rewarded ads are enabled.
- The in-game ad button grants the +10% XP boost only from the rewarded callback on device.
- The latest release App Bundle is generated with a versioned filename, for example `builds/android/idle-elite-release-v0.1.2-code3.aab`.
