#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode="${1:-all}"
case "$mode" in
  test|package|all) ;;
  *) echo 'Usage: bash build.sh [test|package|all]' >&2; exit 2 ;;
esac
derived="$PWD/build/DerivedData"
project=(-project JMGlass.xcodeproj -scheme JMGlass -derivedDataPath "$derived")
xcodebuild -version
plutil -lint JMGlass/Info.plist
if [[ "$mode" != package ]]; then
  device="${SIMULATOR_ID:-}"
  if [[ -z "$device" ]]; then
    device="$(xcrun simctl list devices available -j | python3 -c '
import json,sys,re
devices=json.load(sys.stdin)["devices"]
for runtime in sorted(devices, reverse=True):
    version=re.search(r"\.iOS-(\d+)",runtime)
    if not version or int(version[1]) < 26: continue
    for device in devices[runtime]:
        if device["name"].startswith("iPhone"):
            print(device["udid"])
            sys.exit(0)
sys.exit("Install an iOS 26+ simulator runtime with an iPhone device or set SIMULATOR_ID.")
')"
  fi
  xcodebuild "${project[@]}" -configuration Debug -destination "platform=iOS Simulator,id=$device" \
    -parallel-testing-enabled NO test
fi
if [[ "$mode" != test ]]; then
  xcodebuild "${project[@]}" -configuration Release -destination 'generic/platform=iOS' \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
  app="$derived/Build/Products/Release-iphoneos/JMGlass.app"
  test -x "$app/JMGlass"
  test -f "$app/Sample/catalog.json"
  xcrun lipo "$app/JMGlass" -verify_arch arm64
  for flag in UIFileSharingEnabled LSSupportsOpeningDocumentsInPlace; do
    test "$(plutil -extract "$flag" raw -o - "$app/Info.plist")" = true
  done
  mkdir -p "$PWD/build"
  stage="$(mktemp -d "$PWD/build/archive.XXXXXXXX")"
  mkdir "$stage/Payload"
  ditto "$app" "$stage/Payload/JMGlass.app"
  (cd "$stage" && ditto -c -k --keepParent Payload JMGlass-unsigned.ipa && \
    unzip -tq JMGlass-unsigned.ipa && shasum -a 256 JMGlass-unsigned.ipa > JMGlass-unsigned.ipa.sha256)
  echo "Unsigned device build: $stage/JMGlass-unsigned.ipa"
fi
