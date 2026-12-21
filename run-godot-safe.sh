#!/bin/bash
# macOS counterpart of run-godot-safe.ps1. Same rules:
#   - at most 4 Godot processes on the machine, waiting for a free slot
#   - headless unless --visible-game is passed; never the editor or project manager
#   - headless runs get a throwaway user:// so tests can never touch a real save
#   - nothing started here is left running afterwards
#   - a headless run that writes a file of more than 200 MB is stopped (exit 153), because
#     a test that repeats one error for minutes would fill the disk with its log
#
# Usage: ./run-godot-safe.sh [--visible-game] [--preview-audio] <godot arguments>
#   --visible-game                 show the game window; silent unless --preview-audio is given
#   --allow-4k-reference-capture   with --visible-game: open the archived 2160 x 3840 project
#   GODOT_BIN                      Godot executable (default: the one from scripts/ios/setup-mac.sh)
#   GODOT_RUN_TIMEOUT_SECONDS      stop the run after this many seconds (exit 124)
#   GODOT_SLOT_WAIT_SECONDS        how long to wait for a free slot (default 300)
#   GODOT_MAX_PROCESSES            1 to 4 (default 4)
#   IDLE_ELITE_TEST_USER_DATA_DIR  use this folder as the user data root
set -u

project_root="$(cd "$(dirname "$0")" && pwd)"
max_godots="${GODOT_MAX_PROCESSES:-4}"
wait_seconds="${GODOT_SLOT_WAIT_SECONDS:-300}"
run_timeout="${GODOT_RUN_TIMEOUT_SECONDS:-0}"
poll_seconds=5

fail() { echo "run-godot-safe: $1" >&2; exit "${2:-1}"; }

case "$max_godots" in [1-4]) ;; *) fail "GODOT_MAX_PROCESSES must be between 1 and 4." ;; esac

godot_version="$(sed -n 's/^godot=//p' "$project_root/scripts/ios/setup-mac.sh" 2>/dev/null)"
godot_bin=""
for candidate in "${GODOT_BIN:-}" "$project_root/.codex-tools/godot-$godot_version/Godot.app/Contents/MacOS/Godot"; do
	if [ -n "$candidate" ] && [ -x "$candidate" ]; then godot_bin="$candidate"; break; fi
done
[ -n "$godot_bin" ] || fail "Godot was not found. Run scripts/ios/setup-mac.sh or set GODOT_BIN."

visible_game=0
preview_audio=0
allow_4k=0
export_run=0
headless_given=0
launch_root="$PWD"
previous=""
args=()
for arg in "$@"; do
	case "$arg" in
		--visible-game) visible_game=1; continue ;;
		--preview-audio) preview_audio=1; continue ;;
		--allow-4k-reference-capture) allow_4k=1; continue ;;
		--editor|-e|--project-manager|-p) fail "Refusing to launch the Godot editor or project manager." ;;
		--headless) headless_given=1 ;;
		--export-*) export_run=1 ;;
		--path=*) launch_root="${arg#--path=}" ;;
	esac
	[ "$previous" = "--path" ] && launch_root="$arg"
	previous="$arg"
	args+=("$arg")
done

if [ "$allow_4k" -eq 1 ] && [ "$visible_game" -eq 0 ]; then
	fail "--allow-4k-reference-capture requires --visible-game."
fi
if [ "$allow_4k" -eq 0 ] && [ -f "$launch_root/project.godot" ] &&
	grep -qE '^window/size/viewport_width=2160' "$launch_root/project.godot"; then
	fail "Refusing to launch the archived 2160 x 3840 project."
fi

if [ "$visible_game" -eq 0 ] && [ "$headless_given" -eq 0 ]; then
	args=("--headless" ${args[@]+"${args[@]}"})
fi

# Previews stay silent even if another audio driver was asked for.
if [ "$visible_game" -eq 1 ] && [ "$preview_audio" -eq 0 ]; then
	quiet=()
	skip=0
	for arg in ${args[@]+"${args[@]}"}; do
		if [ "$skip" -eq 1 ]; then skip=0; continue; fi
		case "$arg" in
			--audio-driver) skip=1; continue ;;
			--audio-driver=*) continue ;;
		esac
		quiet+=("$arg")
	done
	args=(${quiet[@]+"${quiet[@]}"} "--audio-driver" "Dummy")
fi

# Exports never run game code. Every other headless run gets its own user://, which
# Godot for macOS places under $HOME/Library/Application Support.
remove_user_data=""
godot_home="$HOME"
if [ -n "${IDLE_ELITE_TEST_USER_DATA_DIR:-}" ]; then
	mkdir -p "$IDLE_ELITE_TEST_USER_DATA_DIR"
	godot_home="$IDLE_ELITE_TEST_USER_DATA_DIR"
elif [ "$visible_game" -eq 0 ] && [ "$export_run" -eq 0 ]; then
	remove_user_data="$(mktemp -d "${TMPDIR:-/tmp}/idle-elite-godot-user.XXXXXX")"
	godot_home="$remove_user_data"
fi

running_godots() { pgrep -x Godot 2>/dev/null | wc -l | tr -d ' '; }

gate="${TMPDIR:-/tmp}/idle-elite-godot-launch-gate"
gate_held=0
release_gate() { [ "$gate_held" -eq 1 ] && rm -f "$gate/pid" && rmdir "$gate" 2>/dev/null; gate_held=0; }
crash_pattern='handle_crash: Program crashed|Program crashed with signal|END OF C\+\+ BACKTRACE'
crash_log="$(mktemp "${TMPDIR:-/tmp}/godot-safe.XXXXXX")"
godot_pid=""
cleanup() {
	release_gate
	if [ -n "$godot_pid" ] && kill -0 "$godot_pid" 2>/dev/null; then
		kill "$godot_pid" 2>/dev/null; sleep 1; kill -9 "$godot_pid" 2>/dev/null
	fi
	rm -f "$crash_log"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

deadline=$(( $(date +%s) + wait_seconds ))
while :; do
	if mkdir "$gate" 2>/dev/null; then
		gate_held=1
		echo $$ > "$gate/pid"
		if [ "$(running_godots)" -lt "$max_godots" ]; then break; fi
		release_gate
		echo "There are already $(running_godots) Godot processes running. Waiting..." >&2
	else
		owner="$(cat "$gate/pid" 2>/dev/null || true)"
		# A gate whose owner is gone was left by an interrupted run.
		if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then rm -rf "$gate"; continue; fi
	fi
	[ "$(date +%s)" -lt "$deadline" ] || fail "No Godot slot opened within $wait_seconds seconds." 75
	sleep "$poll_seconds"
done

(
	if [ "$visible_game" -eq 0 ] && [ "$export_run" -eq 0 ]; then ulimit -f $((200 * 1024)); fi # bash counts in KB
	HOME="$godot_home" exec "$godot_bin" ${args[@]+"${args[@]}"}
) > >(tee >(grep -E "$crash_pattern" > "$crash_log")) 2>&1 &
godot_pid=$!
sleep 0.3
release_gate

timed_out=0
if [ "$run_timeout" -gt 0 ]; then
	stop_at=$(( $(date +%s) + run_timeout ))
	while kill -0 "$godot_pid" 2>/dev/null; do
		if [ "$(date +%s)" -ge "$stop_at" ]; then
			timed_out=1
			kill "$godot_pid" 2>/dev/null; sleep 2; kill -9 "$godot_pid" 2>/dev/null
			break
		fi
		sleep 0.5
	done
fi
wait "$godot_pid" 2>/dev/null
exit_code=$?
sleep 0.2

if [ "$timed_out" -eq 1 ]; then
	echo "Godot did not finish within $run_timeout seconds and was stopped." >&2
	exit_code=124
elif [ "$exit_code" -eq 153 ]; then
	echo "Godot was stopped because it wrote a file of more than 200 MB." >&2
elif [ "$exit_code" -eq 0 ] && [ -s "$crash_log" ]; then
	exit_code=139
fi
if kill -0 "$godot_pid" 2>/dev/null; then
	echo "Godot process $godot_pid is still running and will be stopped." >&2
	[ "$exit_code" -eq 0 ] && exit_code=125
fi
if [ -n "$remove_user_data" ] && [ "$exit_code" -eq 0 ]; then rm -rf "$remove_user_data"; fi
exit "$exit_code"
