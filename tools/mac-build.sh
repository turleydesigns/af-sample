#!/bin/bash
# mac-build.sh: the Mac half of tools/ship-ios.sh. Runs ON MATT'S MAC inside ~/cora-work/app-factory/<slug>/.
#
# Usage: tools/mac-build.sh <test|shots|archive|upload> [build_number]
#   test     unit + UI tests on a private simulator (ad hoc signing, ssh-safe)
#   shots    the App Store screenshot tests on a 6.9-inch simulator -> out/shots/*.png (ssh-safe)
#   archive  signed Release archive + exported .ipa (needs the GUI login session: run through launchd)
#   upload   archive + export with destination=upload (TestFlight; needs the app record)
# Writes out/<step>.log and out/<step>.done (the exit code). Never touches other agents' simulators or
# DerivedData: everything lives under this folder. Never use an em dash (U+2014) anywhere.
set -uo pipefail
export PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
STEP="${1:?step}"; BN="${2:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/out"; DD="$ROOT/dd"
mkdir -p "$OUT"
LOG="$OUT/$STEP.log"; DONE="$OUT/$STEP.done"
rm -f "$DONE"
exec > "$LOG" 2>&1
KEY_ID="${ASC_KEY_ID:-9TJT2Q98FS}"; ISSUER="${ASC_ISSUER_ID:-69a6de76-0955-47e3-e053-5b8c7c11a4d1}"
KEYFILE="${ASC_KEY_PATH:-$HOME/cora-work/app-factory/.keys/AuthKey_$KEY_ID.p8}"
finish() { echo "$1" > "$DONE"; exit "$1"; }

cd "$ROOT/ios" || finish 2
SCHEME=$(python3 -c 'import json;print(json.load(open("app.json"))["target"])')
BUNDLE=$(python3 -c 'import json;print(json.load(open("app.json"))["bundleId"])')
xcodegen generate --quiet || finish 3

sim() {  # name devicetype-prefix -> udid (created once, reused)
  local name="$1" type="$2" udid rt
  udid=$(xcrun simctl list devices available | grep -F "$name (" | head -1 | grep -oE '[0-9A-F-]{36}')
  if [ -z "$udid" ]; then
    rt=$(xcrun simctl list runtimes available | grep -oE 'com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]+' | tail -1)
    dt=$(xcrun simctl list devicetypes | grep -F "$type (" | grep -oE 'com\.apple\.CoreSimulator\.SimDeviceType\.[A-Za-z0-9-]+' | tail -1)
    udid=$(xcrun simctl create "$name" "$dt" "$rt")
  fi
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b > /dev/null 2>&1 || true
  xcrun simctl status_override "$udid" --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 2>/dev/null || true
  echo "$udid"
}
ADHOC=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)

case "$STEP" in
  test)
    U=$(sim "AF iPhone 17 Pro" "iPhone 17 Pro")
    xcrun simctl uninstall "$U" "$BUNDLE" 2>/dev/null || true
    caffeinate -dimsu xcodebuild test -project "$SCHEME.xcodeproj" -scheme "$SCHEME" -destination "id=$U" \
      -derivedDataPath "$DD/sim" -skip-testing:"${SCHEME}UITests/ScreenshotTests" "${ADHOC[@]}"
    finish $? ;;
  shots)
    U=$(sim "AF iPhone 17 Pro Max" "iPhone 17 Pro Max")
    rm -rf "$OUT/shots"; mkdir -p "$OUT/shots"
    TEST_RUNNER_SHOTS_DIR="$OUT/shots" caffeinate -dimsu xcodebuild test -project "$SCHEME.xcodeproj" -scheme "$SCHEME" \
      -destination "id=$U" -derivedDataPath "$DD/sim-max" -only-testing:"${SCHEME}UITests/ScreenshotTests" "${ADHOC[@]}"
    finish $? ;;
  archive|upload)
    [ -n "$BN" ] || BN=$(date -u +%Y%m%d%H%M)
    # Signing identity: the Apple Account signed into Xcode on this Mac (Matt, Account Holder), which may use
    # cloud-managed distribution signing. The team API key 9TJT2Q98FS gets "Cloud signing permission error"
    # (checked on GitHub, Dec 23), so it is only used when ASC_SIGN_WITH_KEY=1 (e.g. after the key is given Admin).
    AUTH=(-allowProvisioningUpdates)
    if [ "${ASC_SIGN_WITH_KEY:-0}" = 1 ]; then
      [ -f "$KEYFILE" ] || { echo "API key file missing: $KEYFILE"; finish 4; }
      AUTH+=(-authenticationKeyPath "$KEYFILE" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER")
    fi
    rm -rf "$OUT/App.xcarchive" "$OUT/export"
    # unsigned archive, cloud-signed export: no new certificates (see the iOS workflow note)
    caffeinate -dimsu xcodebuild archive -project "$SCHEME.xcodeproj" -scheme "$SCHEME" -configuration Release \
      -destination 'generic/platform=iOS' -archivePath "$OUT/App.xcarchive" -derivedDataPath "$DD/device" \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= CURRENT_PROJECT_VERSION="$BN" || finish 5
    cp ExportOptions.plist "$OUT/ExportOptions.plist"
    [ "$STEP" = upload ] && /usr/libexec/PlistBuddy -c "Set :destination upload" "$OUT/ExportOptions.plist"
    xcodebuild -exportArchive -archivePath "$OUT/App.xcarchive" -exportOptionsPlist "$OUT/ExportOptions.plist" \
      -exportPath "$OUT/export" "${AUTH[@]}" || finish 6
    if [ "$STEP" = archive ]; then
      IPA=$(ls "$OUT/export"/*.ipa | head -1); rm -rf "$OUT/ipa"; mkdir -p "$OUT/ipa"; unzip -q "$IPA" -d "$OUT/ipa"
      codesign -dv "$OUT"/ipa/Payload/*.app 2>&1 | grep -E "Identifier|Authority|TeamIdentifier"
    fi
    echo "build number $BN"
    finish 0 ;;
  *) echo "usage: $0 test|shots|archive|upload [build]"; finish 2 ;;
esac
