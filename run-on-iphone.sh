#!/bin/bash
# Mac only. Generates the project for your Apple account and opens it in Xcode.
# Usage: ./run-on-iphone.sh com.yourname.holdfast TEAMID
set -euo pipefail
cd "$(dirname "$0")"
[ $# -eq 2 ] || { sed -n '3,4s/^# //p' "$0"; exit 1; }
command -v xcodegen >/dev/null || brew install xcodegen
BUNDLE_ID="$1" TEAM_ID="$2" xcodegen generate
open Holdfast.xcodeproj
