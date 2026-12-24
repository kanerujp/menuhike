#!/bin/bash
# Makes the version to give to people: signed, checked by Apple, in a disk image. Usage: ./release.sh
# Needs a "Developer ID Application" certificate in the keychain and its account signed in to Xcode.
set -euo pipefail; cd "$(dirname "$0")"
identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
[ -n "$identity" ] || { echo "No Developer ID Application certificate"; exit 1; }
team=${identity##*(}; team=${team%)}
./build.sh Release
out=build/release; archive=$out/MenuHike.xcarchive; rm -rf $out; mkdir -p $out/image
# The project itself stays unsigned, so anyone can build it.
xcodebuild archive -quiet -project MenuHike.xcodeproj -scheme MenuHike -destination 'generic/platform=macOS' -archivePath $archive -derivedDataPath build/dd-release \
    CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$team" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS=--timestamp
plutil -create xml1 $out/export.plist
for pair in method=developer-id destination=upload signingStyle=manual "signingCertificate=Developer ID Application" "teamID=$team"; do
    plutil -insert "${pair%%=*}" -string "${pair#*=}" $out/export.plist
done
xcodebuild -exportArchive -archivePath $archive -exportOptionsPlist $out/export.plist -exportPath $out/upload > $out/upload.log 2>&1 || { tail -20 $out/upload.log; exit 1; }
echo "Sent to Apple. Waiting for the result, up to two hours…"
for _ in $(seq 360); do
    if xcodebuild -exportNotarizedApp -archivePath $archive -exportPath $out/image > $out/notarized.log 2>&1; then break; fi
    grep -q "is processing" $out/notarized.log || { cat $out/notarized.log; exit 1; }
    sleep 20
done
app=$out/image/MenuHike.app
xcrun stapler validate -q $app; spctl -a -t exec $app
version=$(plutil -extract CFBundleShortVersionString raw $app/Contents/Info.plist)
ln -s /Applications $out/image/Applications
dmg=build/MenuHike-$version.dmg; rm -f "$dmg"
hdiutil create -quiet -volname "Menu Hike" -srcfolder $out/image -fs APFS -format ULFO "$dmg"
codesign -s "$identity" --timestamp "$dmg"
echo "DONE $dmg"; shasum -a 256 "$dmg"
