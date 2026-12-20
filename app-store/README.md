# Release Idle Elite on iPhone

Part 1 is done once. Parts 2 to 4 are the first release. Part 5 is every update after that.

- [listing.md](listing.md): text to paste into App Store Connect
- [answers.md](answers.md): answers to Apple's privacy, age and country questions
- [screenshots](screenshots): ready to upload, eight for each of two iPhone sizes

`scripts/ios/build.sh check` lists what is still missing at any point.

## 1. Set up once

### Apple

1. Join the [Apple Developer Program](https://developer.apple.com/programs/enroll/) (99 USD a year). If you join as an individual, the App Store shows your legal name as the seller. To show WeSkillNow instead, it must be a registered company with a D-U-N-S number.
2. Install Xcode on the Mac, open it once, and sign in under Xcode > Settings > Accounts.
3. Run `scripts/ios/setup-mac.sh` in this project. It downloads the right Godot version and prepares the project.
4. Copy your Team ID from [Membership details](https://developer.apple.com/account) into `APPLE_TEAM_ID` in `scripts/platform/ios_config.gd`.
5. Register the app under [Identifiers](https://developer.apple.com/account/resources/identifiers/list): + > App IDs > App. Description `Idle Elite`, explicit Bundle ID `com.idleelite.game`. Leave every capability off.
6. In [App Store Connect](https://appstoreconnect.apple.com/apps), choose + > New App: iOS, `Idle Elite`, English (U.S.), the Bundle ID from step 5, SKU `idle-elite`, Full Access.
7. Open the new app > App Information. Copy the number called Apple ID into `APP_STORE_ID` in the same file. It turns on "Rate Idle Elite".

### Ads

The Android IDs do not work on iPhone.

1. In [AdMob](https://apps.admob.com), choose Apps > Add app > iOS. Say it is not in a store yet.
2. Create a Rewarded ad unit for it.
3. Copy the app ID (with a `~`) into `ADMOB_APP_ID` and the unit ID (with a `/`) into `ADMOB_REWARDED_UNIT`.
4. Under Privacy & messaging, publish the European regulations message for the iPhone app. Without it, players in Europe get no ads. Add the US states message too. Do not create the IDFA message, because the game never asks to track players.

To release before AdMob is ready, add `--without-ads` to the build. The game then hides Ad Bonus.

### Chat and rankings

1. Copy `firebase-leaderboard-config.json` from the PC that builds the Android app into this folder. Git ignores it, so it is not in the repository.
2. On that PC, pull this version of the project and publish the database rules and web pages:

   ```powershell
   .\scripts\deploy-firebase-leaderboard-rules.ps1 -ProjectId idle-elite
   firebase deploy --only hosting --project idle-elite
   ```

Do this before you submit. "Delete my account" needs the new rules, and App Review tries it. The Android build check also stops until the live rules match. Read `public/privacy.html` first, because it is your legal text, and set its date to the day you publish it.

## 2. Try it on your iPhone

Run `scripts/ios/build.sh project`, open `builds/ios/IdleElite.xcodeproj` in Xcode, connect the iPhone, choose it at the top and press Run. This build shows Google's test ads but uses the real chat and rankings.

Check these on the phone, because the simulator can't show them properly:

- It runs smoothly, and it doesn't get hot or drain the battery while training.
- Sound works, and the silent switch mutes it.
- Ad Bonus plays a test ad and gives the bonus. It unlocks with your fifth bronze medal, after about ten minutes.
- Claim a username, send a chat message, then delete the account in Settings > Privacy & chat > Delete account / data. Try it once more with an account that is at least a day old.
- Close the game for ten minutes and come back. Training continued.

## 3. Send it to Apple

1. Run `scripts/ios/build.sh check`, then `scripts/ios/build.sh upload`.
2. In App Store Connect, open the app's TestFlight tab. When Apple has processed the build, add yourself as an internal tester and play it from the TestFlight app. This is exactly what players will get, with real ads. Don't tap your own ads.
3. Fill in the version page from [listing.md](listing.md) and upload both screenshot folders.
4. Fill in App Information, App Privacy, Pricing and Availability from [answers.md](answers.md).
5. Under App Review Information, enter your name, phone number and email, and paste the review notes.
6. Choose the build, then Add for Review and Submit for Review.

If Apple rejects it, the reason is in App Review in the sidebar. You can reply there.

## 4. After it goes live

1. In AdMob, open the iPhone app > App settings and link it to its App Store page. Until Google has reviewed the app, it serves few or no ads. Google says linking takes one or two days and the review two or three more.
2. Check chat reports every day. Apple expects you to answer them in good time. [The moderation guide](../play-store/docs/account-deletion-and-moderation.md) explains how.

## 5. Later updates

1. Raise `config/version` in `project.godot`.
2. Run `scripts/ios/build.sh check`, then `scripts/ios/build.sh upload`. The build number is set for you.
3. In App Store Connect, press + next to iOS App, write What's New, choose the build and submit.

To move to another Godot version:

1. Put the version and its three checksums at the top of `scripts/ios/setup-mac.sh`, then run it with `--with-source`.
2. Take `poing-godot-admob-ios-v<version>.zip` from the [AdMob plugin's releases](https://github.com/poingstudios/godot-admob-plugin/releases) and replace `ios/plugins/poing-godot-admob` with its files.
3. Run `scripts/ios/build-native-plugin.sh`.

## What is different on iPhone

| | iPhone |
|---|---|
| Google login and cloud save | Left out. Apple would then also require Sign in with Apple. Progress stays on the phone and in its backups. |
| Ads | Never personalized, so the game needs no tracking permission. They earn less than personalized ads. |
| Account deletion | In the game and immediate. Apple requires that. |
| Chat and usernames | Offensive words are masked. Apple requires a filter. |
| GameAnalytics | Left out |
| Reminder notifications | Left out |
| Screen | iPhone only, upright |

## Without an iPhone

Run `scripts/ios/setup-mac.sh --with-source` once, then `scripts/ios/build.sh simulator`. The last line it prints installs and starts the game. Xcode 27 shows simulators in its Device Hub app, which replaced Simulator. The game runs much slower there than on a phone.

To see the consent form that players in Europe get:

```bash
SIMCTL_CHILD_IDLE_ELITE_CONSENT_EEA=1 xcrun simctl launch booted com.idleelite.game
```

## If the upload fails

- **Invalid Signature:** one developer reports this with Godot 4.7.2 and Xcode 27.1, and nobody has posted a fix ([thread](https://forum.godotengine.org/t/146665)). This project uses Godot 4.7.1. First thing to try: Xcode > Settings > Accounts > Manage Certificates > + > Apple Distribution, then upload again.
- **The build number was already used:** wait a minute and run it again.
- **The version is closed:** that version is already on the App Store. Raise `config/version`.
