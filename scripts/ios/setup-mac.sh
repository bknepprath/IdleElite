#!/bin/bash
# Gets a Mac ready to build the iPhone app. Run it again any time: it skips what is done.
# Everything goes into .codex-tools, which git ignores.
#
#   scripts/ios/setup-mac.sh                 Godot and its iPhone template (1.5 GB download)
#   scripts/ios/setup-mac.sh --with-source   also Godot's source, and from it the engine for
#                                            the simulator on Apple silicon (slow to build).
#                                            App Store builds do not need it.
set -euo pipefail

# app-store/README.md says what else to change with the version.
# Godot publishes the checksums in SHA512-SUMS.txt next to each download.
godot=4.7.1
editor_sum=a5c6443e193829de9a3237b57ef5e01c23839888900e241543da0dd4bac1050125e19469f0cca9a9958ac346070d98cab8e5d6aee16b181c6d06cda86bd07224
templates_sum=afcc83d8d3d298038f19c58744a0d660fa75dd4baa33cb55d1011bb2565a2a8c2381728924564cb909e37c205a23f21b521b23bd057993afd43ae4da0b2f9d47
source_sum=27bab3cba3963bd19dcb8d7684e48ddf3c9623ccc94bad23f6f1ada8cf55596178f2aa60508e62172b707c88401efd3c4b8f10245a1adbbcd32599d0fb961c47

root="$(cd "$(dirname "$0")/../.." && pwd)"
tools="$root/.codex-tools"
downloads="$tools/downloads"
editor="$tools/godot-$godot"
templates="$editor/editor_data/export_templates/$godot.stable"
source_dir="$tools/godot-src"
scons="$tools/scons-venv/bin/scons"

say() { printf '\n== %s\n' "$1"; }
fail() { echo "setup-mac: $1" >&2; exit 1; }

with_source=0
case "${1:-}" in
	"") ;;
	--with-source) with_source=1 ;;
	*) awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"; exit 1 ;;
esac

[ "$(uname -s)" = Darwin ] || fail "The iPhone app can only be built on a Mac."
sdk="$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || true)"
[ -n "$sdk" ] || fail "Xcode is missing or not selected. Install it from the Mac App Store and open it once. If it is installed, run: sudo xcode-select -s /Applications/Xcode.app"
[ "${sdk%%.*}" -ge 26 ] || fail "Apple only accepts apps built with the iOS 26 SDK or later. This Xcode has $sdk."

fetch() { # <folder URL> <file> <SHA-512 from Godot's SHA512-SUMS.txt>
	local file="$downloads/$2"
	matches() { echo "$3  $file" | shasum -a 512 -c --status 2>/dev/null; }
	[ -f "$file" ] && matches "$@" && return
	say "Downloading $2"
	mkdir -p "$downloads"
	curl -fL --retry 3 -o "$file" "$1/$2"
	matches "$@" || fail "$2 does not match the checksum Godot published. Run this again."
}

builds="https://github.com/godotengine/godot-builds/releases/download/$godot-stable"
if [ ! -x "$editor/Godot.app/Contents/MacOS/Godot" ]; then
	fetch "$builds" "Godot_v$godot-stable_macos.universal.zip" "$editor_sum"
	mkdir -p "$editor"
	ditto -xk "$downloads/Godot_v$godot-stable_macos.universal.zip" "$editor"
	# Makes Godot keep its settings and templates in this folder instead of ~/Library.
	touch "$editor/._sc_"
fi
if [ ! -f "$templates/version.txt" ]; then
	fetch "$builds" "Godot_v$godot-stable_export_templates.tpz" "$templates_sum"
	mkdir -p "$templates"
	unzip -oqj "$downloads/Godot_v$godot-stable_export_templates.tpz" templates/ios.zip -d "$templates"
	unzip -oqj "$downloads/Godot_v$godot-stable_export_templates.tpz" templates/version.txt -d "$templates"
fi

if [ "$with_source" -eq 1 ]; then
	# Godot skips a folder with a .gdignore, whatever it says. This one says which version is here.
	if [ "$(cat "$source_dir/.gdignore" 2>/dev/null)" != "$godot" ]; then
		fetch "https://github.com/godotengine/godot/releases/download/$godot-stable" "godot-$godot-stable.tar.xz" "$source_sum"
		rm -rf "$source_dir"
		mkdir -p "$source_dir"
		tar -xJf "$downloads/godot-$godot-stable.tar.xz" -C "$source_dir" --strip-components=1
		# The simulator cannot read the game's textures in hardware, so Godot unpacks them.
		# This check of its own then rejects some sizes, and those pictures turn black.
		sed -i '' '/ERR_FAIL_COND(dst_ofs % 8 != 0);/d' "$source_dir/modules/astcenc/image_compress_astcenc.cpp"
		echo "$godot" > "$source_dir/.gdignore"
	fi
	if [ ! -x "$scons" ]; then
		python3 -m venv "$tools/scons-venv"
		"$tools/scons-venv/bin/pip" install -q "scons==4.9.1"
	fi
	say "Building the simulator engine"
	(cd "$source_dir" && BUILD_NAME=official GODOT_VERSION_STATUS=stable "$scons" "-j$(sysctl -n hw.ncpu)" \
		platform=ios target=template_debug arch=arm64 simulator=yes)
fi

if [ ! -d "$root/.godot/imported" ]; then
	say "Importing the game's pictures and sounds"
	"$root/run-godot-safe.sh" --headless --path "$root" --import
fi

say "This Mac is ready"
echo "Next: scripts/ios/build.sh check"
