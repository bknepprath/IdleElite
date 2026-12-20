#!/bin/bash
# Rebuilds ios/plugins/idle-elite-consent from ios/native/idle_elite_consent.mm.
#
# The built libraries are committed, so this is only needed after changing that source
# or moving to another Godot version. It compiles against Godot's own headers, which
# have to be the exact version the game is exported with.
#
# Usage: scripts/ios/build-native-plugin.sh
#   GODOT_SOURCE     Godot source folder (default: .codex-tools/godot-src)
#   GOOGLE_PACKAGES  folder with Google's Swift packages (default: .codex-tools/ios-packages,
#                    filled by scripts/ios/build.sh)
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
source_dir="${GODOT_SOURCE:-$root/.codex-tools/godot-src}"
packages="${GOOGLE_PACKAGES:-$root/.codex-tools/ios-packages}"
plugin="$root/ios/plugins/idle-elite-consent"
fail() { echo "build-native-plugin: $1" >&2; exit 1; }

[ -f "$source_dir/core/object/class_db.h" ] || fail "Godot's source is not at $source_dir. Run scripts/ios/setup-mac.sh --with-source."
[ -f "$source_dir/core/disabled_classes.gen.h" ] || fail "Godot's generated headers are missing. Run scripts/ios/setup-mac.sh --with-source."
ads="$(find "$packages/artifacts" -type d -name GoogleMobileAds.xcframework 2>/dev/null | head -1)"
ump="$(find "$packages/artifacts" -type d -name UserMessagingPlatform.xcframework 2>/dev/null | head -1)"
[ -n "$ads" ] && [ -n "$ump" ] || fail "Google's packages are not in $packages. Run scripts/ios/build.sh once first."

work="$(mktemp -d "${TMPDIR:-/tmp}/idle-elite-consent.XXXXXX")"
trap 'rm -rf "$work"' EXIT

compile() { # <debug|release> <sdk> <arch> <slice folder> <minimum version flag>
	local config="$1" sdk="$2" arch="$3" slice="$4" minimum="$5"
	local out="$work/$config/$sdk-$arch"
	mkdir -p "$out"
	# The same settings Godot's own SCons build uses. They decide the layout of Godot's
	# classes, so they have to match.
	local flags=(-std=gnu++17 -fno-exceptions -fobjc-arc -fblocks -fvisibility=hidden -O2
		-DNDEBUG -DIOS_ENABLED -DAPPLE_EMBEDDED_ENABLED -DUNIX_ENABLED -DCOREAUDIO_ENABLED
		-DGLES3_ENABLED -DTHREADS_ENABLED -DOVERRIDE_ENABLED -Wno-ambiguous-macro)
	# Error messages name their source file. Keep this Mac's folders out of them.
	flags+=("-ffile-prefix-map=$source_dir/=godot/" "-ffile-prefix-map=$root/=")
	[ "$config" = debug ] && flags+=(-DDEBUG_ENABLED)
	[ "$sdk" = iphonesimulator ] && flags+=(-DIOS_SIMULATOR)
	xcrun --sdk "$sdk" clang++ "${flags[@]}" -arch "$arch" "$minimum" \
		-I"$source_dir" -I"$source_dir/platform/ios" -F"$ads/$slice" -F"$ump/$slice" \
		-c "$root/ios/native/idle_elite_consent.mm" -o "$out/consent.o"
	xcrun --sdk "$sdk" libtool -static -o "$out/libidle-elite-consent.a" "$out/consent.o"
}

rm -rf "$plugin"
mkdir -p "$plugin"
for config in debug release; do
	compile "$config" iphoneos arm64 ios-arm64 -miphoneos-version-min=15.0
	compile "$config" iphonesimulator arm64 ios-arm64_x86_64-simulator -mios-simulator-version-min=15.0
	compile "$config" iphonesimulator x86_64 ios-arm64_x86_64-simulator -mios-simulator-version-min=15.0
	mkdir -p "$work/$config/simulator"
	lipo -create "$work/$config"/iphonesimulator-*/libidle-elite-consent.a -output "$work/$config/simulator/libidle-elite-consent.a"
	xcodebuild -create-xcframework \
		-library "$work/$config/iphoneos-arm64/libidle-elite-consent.a" \
		-library "$work/$config/simulator/libidle-elite-consent.a" \
		-output "$plugin/idle-elite-consent.$config.xcframework" > /dev/null
done
find "$plugin" -name '*.a' -exec lipo -info {} \;
