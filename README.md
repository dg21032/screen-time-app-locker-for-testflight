# screen-time-app-locker-for-testflight

Keeps an iPhone Screen Time passcode you don't know. Finish a challenge and a wait,
and it reads the passcode aloud, mixed with decoy digits, while you type it.

## TestFlight setup (once, all in a browser)

1. App Store Connect > Users and Access > Integrations: create a team API key with the
   Admin role and download it. Apple lets you download it only once.
2. GitHub repo > Settings > Secrets and variables > Actions: add the secrets `ASC_KEY_ID`,
   `ASC_ISSUER_ID` and `ASC_KEY_P8` (all the text in the .p8 file).
3. Push the `testflight` branch. The first run registers the app ID, then stops.
4. App Store Connect > Apps: add a new iOS app with bundle ID `com.dg21032.vault`.
5. Run the TestFlight workflow again to build and upload, then add yourself as an internal
   tester in App Store Connect > TestFlight. Keep the repo private.

## What else is here

- `web-vault/`: the same idea as a web page, hosted as a Claude artifact.
- `holdfast/`: a separate app that blocks apps itself with Apple's Screen Time API. It needs
  Apple's Family Controls approval for TestFlight. Its workflows don't run from this folder.
