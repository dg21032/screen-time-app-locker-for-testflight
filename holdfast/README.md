# Holdfast

An iPhone app (iOS 17.4+) that locks apps, categories and websites with Apple's
Screen Time API. Opening a lock means waiting for a time you choose.

- As many as 48 locks, each always on, after a daily time limit, or on a schedule
- Custom wait, session length and opens per day for each lock
- Editing or deleting a lock takes the same wait as opening it
- Breathing timer, optional intention, daily goal, streak, and "walked away" count

`LockCore` holds the rules and tests (`swift test --package-path LockCore`),
`Shared/Engine.swift` applies them to iOS, and `Extensions` contains the background
monitor and the lock screen shown over blocked apps.

## Run it on your own iPhone

Needs a Mac with Xcode 26.5 or later and a paid Apple Developer Program membership.
It doesn't need Family Controls distribution approval, TestFlight or App Store Connect.

1. In Xcode > Settings > Accounts, sign in with your Apple account.
2. Connect the iPhone and turn on Settings > Privacy & Security > Developer Mode.
3. Run `./run-on-iphone.sh com.yourname.holdfast TEAMID` (the Team ID is under
   Membership details at <https://developer.apple.com/account>).
4. Pick your iPhone at the top of Xcode and press Run. Xcode registers the phone,
   App IDs, App Group and signing for you.

The app keeps working unplugged. Press Run again when its development profile expires.

## TestFlight setup (optional, once)

Pick a bundle ID, e.g. `com.yourname.holdfast`, and use it everywhere below.

1. Join the Apple Developer Program.
2. As the Account Holder, request Family Controls distribution at
   <https://developer.apple.com/contact/request/family-controls-distribution>.
   Apple's docs say to submit the request for the extensions too. TestFlight
   builds need this approval.
3. At <https://developer.apple.com/account/resources/identifiers> create the App Group
   `group.<bundle id>`, then four App IDs: `<bundle id>`, and the same with `.monitor`,
   `.shieldconfig` and `.shieldaction`. Enable App Groups (select the group) and
   Family Controls (Distribution) on all four.
4. In App Store Connect, create a new iOS app using `<bundle id>`.
5. In App Store Connect, under Users and Access > Integrations, create a team API key
   with the Admin role.
6. In the GitHub repo, under Settings > Secrets and variables > Actions, add
   - variables: `BUNDLE_ID`, `TEAM_ID`
   - secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (the whole .p8 file),
     `MATCH_PASSWORD` (any long password; keep a copy)

Then push to the `testflight` branch to build and upload. Keep the repo private.

## Limits set by iOS

- Each lock holds up to 50 individual apps and 50 sites; whole categories count separately.
- At most 8 different schedules, and 10 locks open at once.
- Deleting the app or turning off its Screen Time access removes every lock.
