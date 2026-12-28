# Holdfast

An iPhone app (iOS 17.4+) that locks apps, categories and websites with Apple's
Screen Time API. Opening a lock means finishing a challenge you choose: wait, math, learn or move.

- As many as 48 locks, each always on, after a daily time limit, or on a schedule
- Wait: watch a timer, then tap Continue. Shows sourced quotes and lines the on-device AI writes in the spirit of historical figures
- Math: typed answers; a mistake costs a point and a pause, and brings a new problem
- Learn: Apple's on-device model teaches a topic, hides the lesson and grades your explanation
  (iOS 26 and Apple Intelligence). Plain code rejects short, copied, repeated or filler answers first
- The Learn tab has 14 categories of courses, four levels per topic, spaced reviews, a notebook, ranks and badges
- Your own notes: add PDFs, photos or text files; the text is read on the phone and becomes lessons, questions and reviews
- Move: steps from the motion sensor, squats and push-ups from the front camera
- If a challenge can't run, it becomes 10 hard math problems
- Custom challenge, session length and opens per day (3 unless you change it) for each lock
- Editing or deleting a lock takes a 10-second wait, and each wait allows one change
- Leaving the app or locking the phone cancels any challenge
- When it ends, the lock opens and Holdfast returns you to the app if it knows its link
- Friends (optional): share daily opens, walk-aways and opens left, plus badges, courses and lessons, through a Game Center leaderboard
- Focus sessions shut every lock for 5 minutes to 4 hours and can't be stopped early. Shortcuts and Siri can start one
- Screen time in hours by day, kind of app and app, drawn by Apple's report extension (`report.yml`, once Apple approves it)
- A weekly review of opens and walk-aways, and an optional daily lesson reminder
- Settings: light, afternoon, dark or automatic by time of day, plus a name and picture
- Breathing timer, optional intention and "walked away" count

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

## TestFlight

Pushing the `testflight` branch signs, builds and uploads as `com.dg21032.vault`, using the
`ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8` repo secrets. The job registers the app IDs and
stops with a list if Apple's portal still needs something. Two things only the account
holder can do there:

1. Get [Family Controls distribution](https://developer.apple.com/contact/request/family-controls-distribution)
   approved for the app and its three extensions.
2. Create the App Group `group.com.dg21032.vault` and select it on all four app IDs.

## App Store

Run the "App Store screenshots" workflow, then the `store` lane from the "App Store Connect setup" workflow. It fills in
the forms from `fastlane/store` and submits nothing. App privacy answers and EU trader status can only be given on the website.

## Limits set by iOS

- Each lock holds up to 50 individual apps and 50 sites; whole categories count separately.
- At most 8 different schedules, and 10 locks open at once.
- Deleting the app or turning off its Screen Time access removes every lock.

## Other folders

- `vault-app/`: an earlier app that keeps a Screen Time passcode for you.
- `web-vault/`: the same passcode idea as a web page.
