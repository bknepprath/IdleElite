#!/bin/bash
# Builds the iPhone app. app-store/README.md walks through a whole release.
#
#   scripts/ios/build.sh check       what is still missing for an App Store release, then a
#                                    test of the parts of the game that differ on iPhone
#   scripts/ios/build.sh simulator   test build for the iPhone simulator
#   scripts/ios/build.sh project     test build as an Xcode project, to run on your iPhone
#   scripts/ios/build.sh archive     App Store build, saved as builds/ios/upload/IdleElite.ipa
#   scripts/ios/build.sh upload      App Store build, sent to App Store Connect
#
# Options for archive and upload:
#   --without-ads       release without AdMob IDs. The game then hides the ad bonus.
#   --without-online    release without firebase-leaderboard-config.json
#   --unsigned          archive only, to test the build on a Mac without an Apple account
#
# Signing uses the Apple account in Xcode. To use an App Store Connect API key instead,
# set ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
out="builds/ios"
project="$out/IdleElite.xcodeproj"
plist="$out/IdleElite/IdleElite-Info.plist"
packages="${GOOGLE_PACKAGES:-$root/.codex-tools/ios-packages}"
derived="$out/DerivedData"
sample_ads_app="ca-app-pub-3940256099942544~1458002511"

say() { printf '\n== %s\n' "$1"; }
fail() { echo "build: $1" >&2; exit 1; }

action="${1:-}"
[ $# -gt 0 ] && shift
without_ads=0 without_online=0 unsigned=0
for option in "$@"; do
	case "$option" in
		--without-ads) without_ads=1 ;;
		--without-online) without_online=1 ;;
		--unsigned) unsigned=1 ;;
		*) fail "Unknown option $option" ;;
	esac
done

config_value() { sed -nE "s/^const $1 := \"([^\"]*)\".*/\1/p" scripts/platform/ios_config.gd; }
team="$(config_value APPLE_TEAM_ID)"
app_store_id="$(config_value APP_STORE_ID)"
ads_app="$(config_value ADMOB_APP_ID)"
ads_unit="$(config_value ADMOB_REWARDED_UNIT)"
version="$(sed -nE 's/^config\/version="([^"]*)".*/\1/p' project.godot)"

problems=()
notes=()
check_release() {
	local sdk
	sdk="$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || true)"
	[ -n "$sdk" ] || problems+=("Xcode is missing. Install it from the Mac App Store and open it once.")
	[ -z "$sdk" ] || [ "${sdk%%.*}" -ge 26 ] || problems+=("Apple only accepts apps built with the iOS 26 SDK or later. This Xcode has $sdk.")
	if [ "$unsigned" -eq 0 ]; then
		[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || problems+=("APPLE_TEAM_ID is not set in scripts/platform/ios_config.gd. It is the 10-character ID under Membership at developer.apple.com/account.")
	fi
	if [ "$without_ads" -eq 1 ]; then
		[ -z "$ads_unit" ] || problems+=("--without-ads needs an empty ADMOB_REWARDED_UNIT in scripts/platform/ios_config.gd. It is what hides the ad bonus.")
	else
		[[ "$ads_app" =~ ^ca-app-pub-[0-9]{16}~[0-9]{10}$ ]] || problems+=("ADMOB_APP_ID is not set in scripts/platform/ios_config.gd. Create an iOS app in AdMob, or pass --without-ads.")
		[[ "$ads_unit" =~ ^ca-app-pub-[0-9]{16}/[0-9]{10}$ ]] || problems+=("ADMOB_REWARDED_UNIT is not set in scripts/platform/ios_config.gd. Create a rewarded unit for the iOS app in AdMob, or pass --without-ads.")
		case "$ads_app $ads_unit" in *3940256099942544*) problems+=("The AdMob IDs in scripts/platform/ios_config.gd are Google's test IDs. They earn nothing and are not allowed in a release.") ;; esac
		[ -z "$ads_app" ] || [ -z "$ads_unit" ] || [ "${ads_app%%~*}" = "${ads_unit%%/*}" ] || problems+=("ADMOB_APP_ID and ADMOB_REWARDED_UNIT belong to different AdMob accounts.")
		[ -z "$ads_unit" ] || ! grep -qF "$ads_unit" scripts/monetization/ad_bonus.gd || problems+=("ADMOB_REWARDED_UNIT is the Android unit. iPhone needs its own.")
	fi
	if [ ! -f firebase-leaderboard-config.json ] && [ "$without_online" -eq 0 ]; then
		problems+=("firebase-leaderboard-config.json is missing. Copy it from the PC that builds the Android app, or pass --without-online to release without chat and rankings.")
	fi
	[ -n "$app_store_id" ] || notes+=("APP_STORE_ID is empty, so the game hides its rating button. The ID exists once the app is created in App Store Connect.")
}

report() {
	[ ${#notes[@]} -eq 0 ] || printf 'Note: %s\n' "${notes[@]}"
	if [ ${#problems[@]} -gt 0 ]; then
		printf 'Missing: %s\n' "${problems[@]}"
		return 1
	fi
}

export_project() { # <debug|release>
	say "Exporting the game ($1)"
	mkdir -p "$out"
	# Without this file Godot treats its own previous export as game content.
	touch "$out/.gdignore"
	rm -rf "$project" "$out/IdleElite" "$out/IdleElite.pck" "$out/IdleElite.xcframework"
	GODOT_RUN_TIMEOUT_SECONDS="${GODOT_RUN_TIMEOUT_SECONDS:-1800}" ./run-godot-safe.sh --headless --path . \
		"--export-$1" "iOS App Store" "$project" > "$out/export.log" 2>&1 ||
		{ tail -30 "$out/export.log" >&2; fail "Godot could not export the game. Full log: $out/export.log"; }
	[ -f "$plist" ] && [ -f "$out/IdleElite.pck" ] || fail "The export is incomplete. Full log: $out/export.log"
	# Google's packages are added by addons/admob. An app without them crashes on launch.
	grep -q PoingGodotAdMobDeps "$project/project.pbxproj" || fail "Google's ad packages are missing from the Xcode project."

	# Godot writes an empty description for each permission the preset leaves blank.
	# App Store Connect rejects empty ones.
	local key
	for key in NSCameraUsageDescription NSMicrophoneUsageDescription NSPhotoLibraryUsageDescription; do
		[ -z "$(/usr/libexec/PlistBuddy -c "Print :$key" "$plist" 2>/dev/null)" ] || continue
		/usr/libexec/PlistBuddy -c "Delete :$key" "$plist" 2>/dev/null || true
		sed -i '' "/$key/d" "$out/IdleElite/en.lproj/InfoPlist.strings"
	done
	[ "$without_ads" -eq 1 ] || [ -z "$ads_app" ] || /usr/libexec/PlistBuddy -c "Set :GADApplicationIdentifier $ads_app" "$plist"
	# Every upload needs a higher build number. The time in UTC always is one.
	sed -i '' -E \
		-e "s/CURRENT_PROJECT_VERSION = [^;]*;/CURRENT_PROJECT_VERSION = ${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)};/" \
		-e "s/(DEVELOPMENT_TEAM|DevelopmentTeam) = 0000000000;/\1 = \"$team\";/" \
		-e 's/CODE_SIGN_IDENTITY = "Apple Distribution";/CODE_SIGN_IDENTITY = "Apple Development";/' \
		"$project/project.pbxproj"
}

xcode() { # <log name> <xcodebuild arguments>
	local log="$out/$1.log"
	shift
	xcodebuild -project "$project" -scheme IdleElite -derivedDataPath "$derived" \
		-clonedSourcePackagesDirPath "$packages" "$@" > "$log" 2>&1 ||
		{ grep -E 'error:|\*\* .* FAILED' "$log" | sort -u | head -20 >&2; fail "Xcode could not finish. Full log: $log"; }
}

account=()
if [ -n "${ASC_KEY_PATH:-}" ]; then
	account=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "${ASC_KEY_ID:?}" -authenticationKeyIssuerID "${ASC_ISSUER_ID:?}")
fi

# The things App Store Connect rejects or that would ship a broken app.
check_app() {
	local app="$1" info="$1/Info.plist" bad=() value
	read_info() { /usr/libexec/PlistBuddy -c "Print :$1" "$info" 2>/dev/null || true; }
	# Code that can ask for one of these needs a description, even if the game never asks.
	# Godot itself can ask for the microphone.
	for value in NSCameraUsageDescription:AVCaptureDevice NSMicrophoneUsageDescription:requestRecordPermission \
		NSPhotoLibraryUsageDescription:PHPhotoLibrary NSLocationWhenInUseUsageDescription:CLLocationManager; do
		! grep -aq "${value#*:}" "$app/IdleElite" || [ -n "$(read_info "${value%%:*}")" ] || bad+=("the app needs a ${value%%:*}")
	done
	! grep -aEq 'UsageDescription</key>[[:space:]]*<string></string>' <(plutil -convert xml1 -o - "$info" | tr -d '\n') || bad+=("Info.plist has an empty permission description")
	[ "$(read_info CFBundleShortVersionString)" = "$version" ] || bad+=("the version is $(read_info CFBundleShortVersionString), not $version")
	[ "$(read_info CFBundleIdentifier)" = com.idleelite.game ] || bad+=("the bundle ID is $(read_info CFBundleIdentifier)")
	value="$(read_info GADApplicationIdentifier)"
	[ -n "$value" ] || bad+=("GADApplicationIdentifier is empty; Google's SDK would crash the app")
	[ "$without_ads" -eq 1 ] || [ "$value" != "$sample_ads_app" ] || bad+=("the AdMob app ID is Google's sample")
	[ -f "$app/IdleElite.pck" ] || bad+=("the game data is missing")
	[ -f "$app/PrivacyInfo.xcprivacy" ] || bad+=("the privacy manifest is missing")
	[ "$(lipo -archs "$app/IdleElite")" = arm64 ] || bad+=("the app is built for $(lipo -archs "$app/IdleElite")")
	grep -aq IdleEliteConsent "$app/IdleElite" || bad+=("the ad consent bridge is missing")
	if [ ${#bad[@]} -gt 0 ]; then
		printf 'Problem: %s\n' "${bad[@]}" >&2
		fail "The app is not ready for the App Store."
	fi
	echo "Version $version, build $(read_info CFBundleVersion), iOS $(read_info MinimumOSVersion) or later, $(du -sh "$app" | cut -f1) installed"
}

case "$action" in
check)
	check_release
	report || exit 1
	say "Testing the iPhone version of the game"
	mkdir -p "$out"
	touch "$out/.gdignore"
	GODOT_RUN_TIMEOUT_SECONDS=300 ./run-godot-safe.sh --headless --path . --script res://scripts/tests/ios_app.gd > "$out/test.log" 2>&1 ||
		{ sed -n 's/^ios-app failures=/Problem: /p' "$out/test.log" >&2; fail "The test failed. Full log: $out/test.log"; }
	echo "Ready. Next: scripts/ios/build.sh upload"
	;;
simulator)
	export_project debug
	# Godot ships an Intel-only simulator library. setup-mac.sh --with-source builds one
	# for Apple silicon.
	engine=".codex-tools/godot-src/bin/libgodot.ios.template_debug.arm64.simulator.a"
	if [ "$(uname -m)" = arm64 ]; then
		[ -f "$engine" ] || fail "The simulator needs an engine built for Apple silicon. Run scripts/ios/setup-mac.sh --with-source."
		cp "$engine" "$out/IdleElite.xcframework/ios-arm64_x86_64-simulator/libgodot.a"
	fi
	say "Building for the simulator"
	xcode simulator -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
		ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO build
	app="$derived/Build/Products/Debug-iphonesimulator/IdleElite.app"
	echo "Built $app"
	echo "Start a simulator, then: xcrun simctl install booted '$app' && xcrun simctl launch booted com.idleelite.game"
	;;
project)
	export_project debug
	say "Fetching Google's packages"
	xcode packages -resolvePackageDependencies
	echo "Open $project in Xcode, connect your iPhone, choose it at the top and press Run."
	[ -n "$team" ] || echo "Xcode will ask for your team under Signing & Capabilities first."
	;;
archive|upload)
	[ "$action" = archive ] || [ "$unsigned" -eq 0 ] || fail "An unsigned app cannot be uploaded."
	check_release
	report || exit 1
	export_project release
	archive="$out/IdleElite.xcarchive"
	rm -rf "$archive" "$out/upload"
	say "Building the App Store version"
	if [ "$unsigned" -eq 1 ]; then
		xcode archive -configuration Release -destination 'generic/platform=iOS' -archivePath "$archive" CODE_SIGNING_ALLOWED=NO archive
	else
		xcode archive -configuration Release -destination 'generic/platform=iOS' -archivePath "$archive" -allowProvisioningUpdates ${account[@]+"${account[@]}"} archive
	fi
	check_app "$archive/Products/Applications/IdleElite.app"
	if [ "$unsigned" -eq 1 ]; then
		echo "Built $archive without a signature. It cannot be installed or uploaded."
		exit 0
	fi
	destination=export
	[ "$action" = upload ] && destination=upload
	options="$out/upload-options.plist"
	rm -f "$options"
	/usr/libexec/PlistBuddy -c "Add :method string app-store-connect" -c "Add :destination string $destination" \
		-c "Add :teamID string $team" -c "Add :uploadSymbols bool true" \
		-c "Add :manageAppVersionAndBuildNumber bool false" "$options" > /dev/null
	say "$([ "$action" = upload ] && echo "Sending it to App Store Connect" || echo "Signing it for the App Store")"
	xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$options" -exportPath "$out/upload" \
		-allowProvisioningUpdates ${account[@]+"${account[@]}"} > "$out/upload.log" 2>&1 ||
		{ grep -E 'error:|error =|ITMS|\*\* .* FAILED' "$out/upload.log" | sort -u | head -20 >&2; fail "Xcode could not finish. Full log: $out/upload.log"; }
	if [ "$action" = upload ]; then
		echo "Sent. The build appears under TestFlight in App Store Connect after Apple has processed it."
	else
		echo "Saved $out/upload/IdleElite.ipa"
	fi
	;;
*)
	awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"
	exit 1
	;;
esac
