#!/bin/bash
# ship-ios.sh: build, test, screenshot, archive and upload a stamped iOS app. One command, two builders:
# Matt's Mac when it is awake (free), GitHub-hosted macOS otherwise (bills 10x on private repos).
#
# Usage (from the app repo root):  tools/ship-ios.sh <step> [--where auto|mac|gha] [--build N] [--yes-gha]
#   test     unit + UI tests on a simulator
#   shots    screenshot tests on a 6.9-inch simulator, then tools/aso.py frames them into appstore/screenshots/
#   archive  test, then a signed Release archive + exported .ipa (proves signing; nothing is uploaded)
#   upload   archive, then upload to TestFlight (needs the app record; tools/asc.py status <bundle> checks)
#   all      test + shots + upload
# --where auto (default): Mac if it answers ssh within 15 s, else GitHub. --yes-gha is required to spend
#   GitHub macOS minutes (the script prints an estimate first). Phone install: register the app once with
#   app-factory's `bin/factory phone-register`, then every push installs itself through the existing loop.
# Secrets: only key NAMES are printed. Never use an em dash (U+2014) anywhere.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
STEP="${1:-}"; shift || true
WHERE=auto; BN=""; YES_GHA=0
while [ $# -gt 0 ]; do
  case "$1" in
    --where) WHERE="$2"; shift 2 ;;
    --build) BN="$2"; shift 2 ;;
    --yes-gha) YES_GHA=1; shift ;;
    *) echo "unknown arg $1"; exit 2 ;;
  esac
done
case "$STEP" in test|shots|archive|upload|all) ;; *) sed -n '2,16p' "$0"; exit 2 ;; esac

MAC="${AF_MAC:-matthewturley@100.95.153.63}"
SSH="ssh -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=4 -i $HOME/.ssh/id_ed25519"
SLUG=$(python3 -c 'import json;print(json.load(open("app.json"))["slug"])')
BUNDLE=$(python3 -c 'import json;print(json.load(open("app.json"))["bundleId"])')
MBASE="cora-work/app-factory/$SLUG"
LABEL="com.turleydesigns.cora.appfactory"
say() { echo "[ship-ios $(date -u +%H:%M:%SZ)] $*"; }
mac() { $SSH "$MAC" "$@" < /dev/null; }

# keep generated files in sync with app.json before any build
python3 tools/gen-storekit.py . > /dev/null || exit 1
python3 tools/aso.py . > /dev/null || { say "app.json fails an App Store limit: python3 tools/aso.py . shows which"; exit 1; }

if [ "$WHERE" = auto ]; then
  if timeout 20 $SSH "$MAC" true < /dev/null 2>/dev/null; then WHERE=mac; else WHERE=gha; say "Mac asleep or away: falling back to GitHub-hosted macOS"; fi
fi

# ---------------- Mac ----------------
mac_sync() {
  mac "mkdir -p $MBASE ~/cora-work/app-factory/.keys" || return 1
  rsync -az --delete -e "$SSH" --exclude .git --exclude out --exclude dd --exclude node_modules \
    --exclude 'appstore/screenshots' --exclude '*.xcodeproj' "$ROOT/" "$MAC:$MBASE/" < /dev/null || return 1
  # the API key: copy the Mac's existing copy into Cora's folder once (never over the network)
  mac "k=~/cora-work/app-factory/.keys/AuthKey_9TJT2Q98FS.p8; [ -f \$k ] || { for s in ~/private_keys/AuthKey_9TJT2Q98FS.p8 ~/Documents/AuthKey_9TJT2Q98FS.p8; do [ -f \$s ] && cp \$s \$k && chmod 600 \$k && break; done; }; [ -f \$k ] && echo key=present || echo key=MISSING"
}

mac_wait() {  # step, max minutes
  local st i
  for i in $(seq 1 $(( $2 * 4 ))); do
    st=$(mac "cat $MBASE/out/$1.done 2>/dev/null || echo running" 2>/dev/null || echo unreachable)
    case "$st" in running|unreachable) sleep 15 ;; *) echo "$st"; return 0 ;; esac
  done
  echo timeout
}

mac_ssh_step() {  # test | shots: ssh-safe (ad hoc signing), detached so an ssh drop does not kill it
  mac "rm -f $MBASE/out/$1.done; cd $MBASE && nohup bash tools/mac-build.sh $1 > /dev/null 2>&1 &" || return 1
  local rc; rc=$(mac_wait "$1" 40)
  mac "grep -E 'Executed [0-9]+ test|\\*\\* TEST|error:|MAC_DISK_LOW' $MBASE/out/$1.log | tail -8"
  say "mac $1 exit=$rc"
  [ "$rc" = 0 ]
}

mac_gui_step() {  # archive | upload: codesign needs the login Keychain, so run in the GUI session via launchd
  local home plist
  home=$(mac 'echo $HOME') || return 1
  plist=$(mktemp)
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$home/$MBASE/tools/mac-build.sh</string><string>$1</string><string>$BN</string></array>
<key>RunAtLoad</key><true/>
<key>StandardOutPath</key><string>$home/$MBASE/out/launchd.log</string>
<key>StandardErrorPath</key><string>$home/$MBASE/out/launchd.log</string>
</dict></plist>
PLIST
  rsync -e "$SSH" "$plist" "$MAC:$MBASE/out-$LABEL.plist" < /dev/null; rm -f "$plist"
  mac "rm -f $MBASE/out/$1.done; launchctl bootout gui/\$(id -u)/$LABEL 2>/dev/null; launchctl bootstrap gui/\$(id -u) $MBASE/out-$LABEL.plist" || return 1
  local rc; rc=$(mac_wait "$1" 45)
  mac "launchctl bootout gui/\$(id -u)/$LABEL 2>/dev/null; grep -E 'MAC_DISK_LOW' $MBASE/out/$1.log; tail -6 $MBASE/out/$1.log"
  say "mac $1 exit=$rc"
  [ "$rc" = 0 ]
}

fetch_shots() {  # local raw dir
  mkdir -p "$1"
  case "$WHERE" in
    mac) rsync -az -e "$SSH" "$MAC:$MBASE/out/shots/" "$1/" < /dev/null ;;
  esac
  python3 tools/aso.py . --shots "$1" | tail -4
}

# ---------------- GitHub ----------------
gha() {  # steps
  local repo; repo=$(git remote get-url origin 2>/dev/null | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
  [ -n "$repo" ] || { say "no GitHub remote: run new-app with --github or add origin"; return 1; }
  local est=12; case "$1" in shots) est=18 ;; archive|upload) est=25 ;; esac
  local vis; vis=$(gh repo view "$repo" --json visibility --jq .visibility < /dev/null 2>/dev/null)
  if [ "$vis" = PUBLIC ]; then say "GitHub $repo is public: macOS minutes are free"
  else say "GitHub $repo is private: about $est macOS minutes = about $(( est * 10 )) of the monthly included minutes"; fi
  if [ "$YES_GHA" != 1 ] && [ "$vis" != PUBLIC ]; then say "re-run with --yes-gha to spend them (or wake the Mac)"; return 3; fi
  git push -q origin HEAD < /dev/null || return 1
  local before; before=$(gh run list -R "$repo" --workflow ios.yml --limit 1 --json databaseId --jq '.[0].databaseId // 0' < /dev/null)
  gh workflow run ios.yml -R "$repo" --ref "$(git rev-parse --abbrev-ref HEAD)" -f steps="$1" -f build_number="$BN" < /dev/null || return 1
  local id=""; for i in $(seq 1 30); do
    id=$(gh run list -R "$repo" --workflow ios.yml --limit 1 --json databaseId --jq '.[0].databaseId // 0' < /dev/null)
    [ "$id" != "$before" ] && [ "$id" != 0 ] && break; sleep 4
  done
  say "run https://github.com/$repo/actions/runs/$id"
  gh run watch "$id" -R "$repo" --exit-status --interval 30 < /dev/null > /dev/null; local rc=$?
  gh run view "$id" -R "$repo" --json jobs --jq '.jobs[] | .name + " " + .conclusion + " " + .startedAt + " " + .completedAt' < /dev/null
  if [ "$1" != test ]; then rm -rf out/gha-shots; gh run download "$id" -R "$repo" -n screenshots-raw -D out/gha-shots < /dev/null && python3 tools/aso.py . --shots out/gha-shots | tail -4; fi
  return $rc
}

# ---------------- run ----------------
say "$SLUG ($BUNDLE): $STEP on $WHERE"
if [ "$WHERE" = gha ]; then
  s=$STEP; [ "$s" = all ] && s=upload
  gha "$s"; exit $?
fi
mac_sync | sed 's/^/[mac] /' || exit 1
case "$STEP" in
  test) mac_ssh_step test ;;
  shots) mac_ssh_step shots && fetch_shots out/mac-shots ;;
  archive) mac_ssh_step test && mac_gui_step archive ;;
  upload) mac_ssh_step test && mac_gui_step upload ;;
  all) mac_ssh_step test && mac_ssh_step shots && fetch_shots out/mac-shots && mac_gui_step upload ;;
esac
rc=$?
[ "$STEP" = upload ] || [ "$STEP" = all ] && [ $rc = 0 ] && python3 tools/asc.py builds "$BUNDLE"
exit $rc
