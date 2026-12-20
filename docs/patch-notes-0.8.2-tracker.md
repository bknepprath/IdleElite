# Idle Elite 0.8.2i

[itch.io notes](../play-store/docs/release-notes-0.8.2-itch.txt)

## Save recovery

Godot can verify a save in memory while the browser is still writing it to IndexedDB. A replacement iframe can then open an earlier version. The browser now writes one synchronous gameplay checkpoint before requesting the filesystem sync. On boot, the game checks the existing files first and accepts only a newer checkpoint with a valid checksum, matching profile, reset and repair history, and no loss of permanent progress. It uses the whole snapshot so spent resources stay spent.

Credentials and profile data come from the verified save. A missing filesystem may recover only unclaimed guest gameplay on itch.io. Account changes and imports retire outgoing checkpoints. Older tabs check ownership before saving, including during page exit.

When a rotating backup wins, the game keeps `idle_elite_save.recovery.json` for that browser session. Previously the engine could list the file, then lose it before the IndexedDB transaction read it. A later clean boot from the primary retires the recovery file.

## Verification

Run `scripts/test-save-hardening.ps1` and `node --test scripts/tests/web_save_owner.test.cjs`. Run `node scripts/tests/web_save_durability.test.cjs <previous-web-directory> <new-web-directory>` with actual unpacked web exports. Repeat with `ABORT_USERFS=1` to abort the browser transaction. These tests use a temporary muted browser with local fixtures and external requests blocked.

## Player recovery

Keep any tab showing the missing progress open. In that tab use Settings > Save backups > Download backup. Keep the JSON file private. Download a separate copy of the current game before using Restore backup in the same menu. A checkpoint cannot reconstruct a session that ended before the fix if no copy survived.
