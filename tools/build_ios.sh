#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

xcodebuild -version
flutter --version
flutter pub get --enforce-lockfile
flutter build ios --release --no-codesign --no-pub

app=build/ios/iphoneos/Runner.app
plist="$app/Info.plist"
plutil -lint "$plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
number=$(plutil -extract CFBundleVersion raw "$plist")
executable=$(plutil -extract CFBundleExecutable raw "$plist")
test "$(plutil -extract CFBundleSupportedPlatforms.0 raw "$plist")" = iPhoneOS
lipo "$app/$executable" -verify_arch arm64
test -s "$app/Frameworks/App.framework/App"
test -s "$app/Frameworks/Flutter.framework/Flutter"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/Runner.app"
ipa="ComicViewer-$version+$number-ios-unsigned.ipa"
ditto -c -k --norsrc --keepParent "$stage/Payload" "$stage/$ipa"
unzip -tq "$stage/$ipa"
mkdir -p dist/ios
mv "$stage/$ipa" dist/ios/
cd dist/ios
shasum -a 256 "$ipa" > "$ipa.sha256"
cat "$ipa.sha256"
