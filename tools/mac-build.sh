#!/bin/bash
# mac-build.sh: the Mac half of tools/ship-ios.sh. Runs ON MATT'S MAC inside ~/cora-work/app-factory/<slug>/.
#
# Usage: tools/mac-build.sh <test|shots|archive|upload> [build_number]
#   test     unit + UI tests on a private simulator (ad hoc signing, ssh-safe)
#   shots    the App Store screenshot tests on a 6.9-inch simulator -> out/shots/*.png (ssh-safe)
#   archive  signed Release archive + exported .ipa (needs the GUI login session: run through launchd)
#   upload   archive + export with destination=upload (TestFlight; needs the app record)
#   check    dry run: disk guard + this app's own simulator (create/reuse, boot, shut down, erase), no build
# Writes out/<step>.log and out/<step>.done (the exit code). Never touches other agents' simulators or
# DerivedData: everything lives under this folder. Each app gets its OWN simulator "<App> iPhone 17 Pro Max"
# (never shared, so parallel apps cannot tap each other's UI). Before building it needs >= 4 GB free on
# /System/Volumes/Data (else it deletes only this app's dd/, rechecks, then exits 7 with MAC_DISK_LOW). After a
# successful run it deletes this app's dd/ (and the big archive) and erases (not deletes) its simulator.
# It never deletes anything outside ~/cora-work. Never use an em dash (U+2014) anywhere.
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
SIM_UDID=""
# Only ever delete under ~/cora-work/<something>/ (this app's own folder).
safe_rm() { case "$1" in "$HOME"/cora-work/?*) rm -rf "$1" ;; *) echo "refusing to delete outside ~/cora-work: $1" ;; esac; }
cleanup_sim() {  # always shut this app's simulator down; erase its data only after a successful run
  [ -n "$SIM_UDID" ] || return 0
  xcrun simctl shutdown "$SIM_UDID" > /dev/null 2>&1 || true
  [ "$1" = 0 ] && xcrun simctl erase "$SIM_UDID" > /dev/null 2>&1
  return 0
}
finish() {
  local rc="$1"
  if [ "$rc" = 0 ]; then
    # results are in out/ (logs, shots, export/*.ipa): drop the heavy build output so a finished app holds none
    safe_rm "$DD"; safe_rm "$OUT/App.xcarchive"; safe_rm "$OUT/ipa"
  fi
  cleanup_sim "$rc"
  echo "$rc" > "$DONE"; exit "$rc"
}
free_kb() { df -k /System/Volumes/Data | awk 'NR==2{print $4}'; }
need_kb=$(( ${AF_MIN_FREE_GB:-4} * 1024 * 1024 ))
if [ "$(free_kb)" -lt "$need_kb" ]; then
  echo "disk low ($(( $(free_kb) / 1048576 )) GB free): deleting only this app's dd/"
  safe_rm "$DD"
  if [ "$(free_kb)" -lt "$need_kb" ]; then
    echo "MAC_DISK_LOW: $(( $(free_kb) / 1048576 )) GB free on /System/Volumes/Data, need ${AF_MIN_FREE_GB:-4} GB. Free space outside ~/cora-work, then retry."
    echo 7 > "$DONE"; exit 7
  fi
fi

cd "$ROOT/ios" || finish 2
SCHEME=$(python3 -c 'import json;print(json.load(open("app.json"))["target"])')
BUNDLE=$(python3 -c 'import json;print(json.load(open("app.json"))["bundleId"])')
APPNAME=$(python3 -c 'import json;j=json.load(open("app.json"));print(j.get("name") or j["target"])')
[ "$STEP" = check ] || xcodegen generate --quiet || finish 3

sim() {  # devicetype-prefix -> udid of this app's own simulator "<App> <type>" (created once, reused)
  local type="$1" name="$APPNAME $1" udid rt
  udid=$(xcrun simctl list devices available | grep -F "$name (" | head -1 | grep -oE '[0-9A-F-]{36}')
  if [ -z "$udid" ]; then
    rt=$(xcrun simctl list runtimes available | grep -oE 'com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]+' | tail -1)
    dt=$(xcrun simctl list devicetypes | grep -F "$type (" | grep -oE 'com\.apple\.CoreSimulator\.SimDeviceType\.[A-Za-z0-9-]+' | tail -1)
    udid=$(xcrun simctl create "$name" "$dt" "$rt")
  fi
  # everything but the final echo must stay off stdout: the caller captures it as the simulator id
  xcrun simctl boot "$udid" > /dev/null 2>&1 || true
  xcrun simctl bootstatus "$udid" -b > /dev/null 2>&1 || true
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 > /dev/null 2>&1 || true
  echo "$udid"
}
ADHOC=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)

case "$STEP" in
  check)
    U=$(sim "iPhone 17 Pro Max"); SIM_UDID="$U"; echo "simulator: $APPNAME iPhone 17 Pro Max = $U"
    echo "free GB: $(( $(free_kb) / 1048576 ))"
    finish 0 ;;
  test)
    U=$(sim "iPhone 17 Pro Max"); SIM_UDID="$U"
    xcrun simctl uninstall "$U" "$BUNDLE" 2>/dev/null || true
    caffeinate -dimsu xcodebuild test -project "$SCHEME.xcodeproj" -scheme "$SCHEME" -destination "id=$U" \
      -derivedDataPath "$DD/sim" -skip-testing:"${SCHEME}UITests/ScreenshotTests" "${ADHOC[@]}"
    finish $? ;;
  shots)
    U=$(sim "iPhone 17 Pro Max"); SIM_UDID="$U"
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
  *) echo "usage: $0 test|shots|archive|upload|check [build]"; finish 2 ;;
esac
