# screen-time-app-locker-for-testflight

Keeps an iPhone Screen Time passcode you don't know. Finish a challenge and a wait,
and it reads the passcode aloud, mixed with decoy digits, while you type it.

## TestFlight setup (once, all in a browser)

1. <https://developer.apple.com/account/resources/identifiers>: add an App ID with an
   explicit bundle ID such as `com.yourname.vault`. It needs no extra capabilities.
2. <https://appstoreconnect.apple.com/apps>: add a new iOS app with that bundle ID.
3. App Store Connect > Users and Access > Integrations: create a team API key with the
   Admin role and download it. Apple lets you download it only once.
4. GitHub repo > Settings > Secrets and variables > Actions:
   - variables: `BUNDLE_ID`, `TEAM_ID` (Membership details in your developer account)
   - secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (all the text in the .p8 file),
     `MATCH_PASSWORD` (any long password; save a copy)

Pushing the `testflight` branch builds and uploads. Then add yourself as an internal
tester in App Store Connect > TestFlight. Keep the repo private.

## What else is here

- `web-vault/`: the same idea as a web page, hosted as a Claude artifact.
- `holdfast/`: a separate app that blocks apps itself with Apple's Screen Time API. It needs
  Apple's Family Controls approval for TestFlight. Its workflows don't run from this folder.
