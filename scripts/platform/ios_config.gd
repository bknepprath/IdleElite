extends RefCounted
## Everything the iPhone release needs to be told, in one file.
##
## scripts/ios/build.sh reads the four values below as well, so keep each one on its
## own line. None of them is secret. A blank value switches its feature off.

## Apple Developer > Membership details > Team ID. Ten characters. Only the build uses it.
const APPLE_TEAM_ID := ""
## App Store Connect > Idle Elite > App Information > Apple ID. Digits only.
## Turns on "Rate Idle Elite".
const APP_STORE_ID := ""
## AdMob > Idle Elite (iOS) > App settings > App ID. Has a "~" in it.
const ADMOB_APP_ID := ""
## AdMob > Idle Elite (iOS) > Ad units > Rewarded. Has a "/" in it.
## Turns on Ad Bonus.
const ADMOB_REWARDED_UNIT := ""

## Google's public sample unit. Debug builds always use it, so testing on a real
## phone can never count as invalid traffic on the live unit.
const TEST_REWARDED_UNIT := "ca-app-pub-3940256099942544/1712485313"
## "1" makes a desktop run behave like the iPhone app. For tests.
const FORCE_ENV := "IDLE_ELITE_FORCE_IOS"

static func is_ios() -> bool:
	return OS.get_name() == "iOS" or OS.get_environment(FORCE_ENV) == "1"

static func rewarded_ad_unit_id() -> String:
	return TEST_REWARDED_UNIT if OS.is_debug_build() else ADMOB_REWARDED_UNIT

static func ad_bonus_offered() -> bool:
	return not is_ios() or not rewarded_ad_unit_id().is_empty()

static func rating_url() -> String:
	return "" if APP_STORE_ID.is_empty() else "https://apps.apple.com/app/id%s?action=write-review" % APP_STORE_ID
