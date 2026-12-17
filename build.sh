#!/bin/bash
# Builds and tests. Usage: ./build.sh [Debug|Release]
set -o pipefail; cd "$(dirname "$0")"
xcodebuild test -project MenuHike.xcodeproj -scheme MenuHike -derivedDataPath build/dd -destination 'platform=macOS' 2>&1 | grep -E "\.swift:[0-9]+:[0-9]+: |Executed|TEST (SUCC|FAIL)|BUILD FAILED" | sort -u
[ "${PIPESTATUS[0]}" = 0 ] || exit 1
xcodebuild build -project MenuHike.xcodeproj -scheme MenuHike -configuration "${1:-Debug}" -derivedDataPath build/dd -destination 'platform=macOS' 2>&1 | grep -E "\.swift:[0-9]+:[0-9]+: |\*\* BUILD" | sort -u
[ "${PIPESTATUS[0]}" = 0 ] || exit 1
# Every string in the code needs a Japanese entry in Localizable.xcstrings, and the table should hold nothing unused.
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; cp MenuHike/Localizable.xcstrings "$T/"
args=(); while IFS= read -r f; do args+=(--stringsdata "$f"); done < <(find "build/dd/Build/Intermediates.noindex/MenuHike.build/${1:-Debug}/MenuHike.build" -name '*.stringsdata')
xcrun xcstringstool sync "$T/Localizable.xcstrings" "${args[@]}" && python3 -I - "$T/Localizable.xcstrings" <<'P'
import json, sys
table = json.load(open(sys.argv[1]))["strings"]
bad = [f"untranslated: {k}" for k, v in table.items() if k and "ja" not in v.get("localizations", {})]
bad += [f"unused: {k}" for k, v in table.items() if v.get("extractionState") == "stale"]
print("\n".join(bad) or f"STRINGS OK ({len(table) - ('' in table)})"); sys.exit(bool(bad))
P
