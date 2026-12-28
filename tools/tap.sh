#!/bin/bash
# usage: tools/tap.sh build | core | more : builds Holdfast for a simulator once, then taps through it.
# `core` runs these and `more` runs everything else, so a new test can't be missed.
set -euo pipefail
core=(testTimerOpensTheLock testMathNeedsRightAnswers testLeavingCancelsTheTimer testNeverMindKeepsItLocked testMissingCameraOrAIMeansHardMathNotAFreePass testOpensRunOutAndCannotBeRaisedFreely testTheLockedAppsButtonGoesStraightToTheChallenge testFocusShutsEverything testChangingShapeKeepsWhatYouWereDoing)
id=$(xcrun simctl list devices available | grep -E 'iPhone 17 ' | tail -1 | grep -oE '[0-9A-F-]{36}')
common=(-project Holdfast.xcodeproj -scheme Holdfast -derivedDataPath build CODE_SIGNING_ALLOWED=NO ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO)
if [ "$1" = build ]; then
  xcrun simctl boot "$id" || true # starts up while the app builds
  exec xcodebuild build-for-testing "${common[@]}" -destination 'generic/platform=iOS Simulator'
fi
if [ "$1" = core ]; then flag=-only-testing; else flag=-skip-testing; fi
tests=()
for t in "${core[@]}"; do tests+=("$flag:HoldfastUITests/HoldfastUITests/$t"); done
# A second try, because these Macs stall.
exec xcodebuild test-without-building "${common[@]}" -destination "id=$id" "${tests[@]}" -retry-tests-on-failure -test-iterations 2
