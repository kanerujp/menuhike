#!/bin/bash
# Builds and tests. Usage: ./build.sh [Debug|Release]
set -o pipefail; cd "$(dirname "$0")"
xcodebuild test -project MenuHike.xcodeproj -scheme MenuHike -derivedDataPath build/dd -destination 'platform=macOS' 2>&1 | grep -E "\.swift:[0-9]+:[0-9]+: |Executed|TEST (SUCC|FAIL)|BUILD FAILED" | sort -u
[ "${PIPESTATUS[0]}" = 0 ] || exit 1
xcodebuild build -project MenuHike.xcodeproj -scheme MenuHike -configuration "${1:-Debug}" -derivedDataPath build/dd -destination 'platform=macOS' 2>&1 | grep -E "\.swift:[0-9]+:[0-9]+: |\*\* BUILD" | sort -u
