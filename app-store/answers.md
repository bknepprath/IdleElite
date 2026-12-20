# Answers for App Store Connect

These describe version 0.8.1 with ads and online features. Check them again when the game collects something new or gets new content.

## App Privacy

**Do you or your third-party partners collect data from this app?** Yes.

Select these ten data types. For every one of them, **used for tracking?** is No.

| Data type | Linked to the player | Purposes | Why |
|---|---|---|---|
| User ID | Yes | App Functionality | Online account and username |
| Gameplay Content | Yes | App Functionality | Scores in the rankings |
| Other User Content | Yes | App Functionality | Chat messages and reports |
| Device ID | Yes | Third-Party Advertising, Developer's Advertising or Marketing, Analytics | Google ads |
| Coarse Location | Yes | Third-Party Advertising, Developer's Advertising or Marketing, Analytics, App Functionality | Google ads, from the IP address |
| Product Interaction | Yes | Third-Party Advertising, Developer's Advertising or Marketing, Analytics, App Functionality | Google ads |
| Advertising Data | Yes | Third-Party Advertising, Developer's Advertising or Marketing, Analytics | Google ads |
| Performance Data | No | Third-Party Advertising, Developer's Advertising or Marketing, Analytics, App Functionality | Google ads |
| Other Diagnostic Data | No | Third-Party Advertising, Developer's Advertising or Marketing, Analytics | Google ads |
| Crash Data | No | Analytics | Google ads |

For a release without ads, select only the first three.

Tracking is No because the game never asks for permission to track, so Google's SDK cannot read the advertising identifier, and every iPhone ad is requested as non-personalized. Google's own manifest marks Device ID as used for tracking, for apps that do ask. If you ever turn on personalized ads, this answer changes, and the app then has to ask for permission.

The ad rows come from the privacy manifest inside Google's SDK 12.14.0 and its [disclosure page](https://developers.google.com/admob/ios/privacy/data-disclosure).

## Age rating

These answers give **13+**.

| Question | Answer |
|---|---|
| Parental Controls, Age Assurance | No |
| Unrestricted Web Access | No |
| User-Generated Content | Yes |
| Social Media | No |
| Messaging and Chat | Yes |
| Shared Location | No |
| Advertising | Yes |
| Profanity or Crude Humor | None |
| Horror/Fear Themes | None |
| Alcohol, Tobacco, or Drug Use or References | None |
| Dating and Relationships | None |
| Medical or Treatment Information | None |
| Health or Wellness Topics | No |
| Mature or Suggestive Themes | Infrequent (cartoon stealing) |
| Sexual Content or Nudity, Graphic Sexual Content | None |
| Cartoon or Fantasy Violence | Frequent |
| Realistic Violence, Prolonged Graphic Violence | None |
| Guns or Other Weapons | Infrequent |
| Gambling, Simulated Gambling | None |
| Contests | Frequent (rankings) |
| Loot Boxes | No (drops are random, but nothing is sold) |
| Age Categories and Override | Not Applicable |

## Everything else

| Question | Answer |
|---|---|
| Price | Free |
| Availability | All countries except China mainland and Vietnam. Both require a government licence for games. |
| Content Rights | You decide. If any music, sound, font or picture was made by someone else, answer Yes and confirm that you may use it. Two activity names borrow from other stories: Fight R.O.U.S.es (The Princess Bride) and Fight Ent (The Lord of the Rings). Renaming them is the safe choice. |
| EU trader status | You decide. Apple lists ad income as a sign of being a trader. Traders must show an address or P.O. box, phone number and email on the EU store page. If you don't want that, leave out the 27 EU countries. |
| Digital Goods and Services, if it appears | No. The game sells nothing. |
| Sign-in required for review | No |
| Export compliance | Not asked. The app declares that it only uses standard encryption (HTTPS). |
| Made for Kids | No |
