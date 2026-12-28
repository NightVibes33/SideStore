#!/bin/bash
set -euo pipefail
ROOT="$GITHUB_WORKSPACE"
OUT="$ROOT/upgrade-results"
SCRIPTS="$ROOT/candidate/scripts/tests/upgrade-simulator"
UDID="$(cat "$RUNNER_TEMP/created-smoke-uuid")"
test "$UDID" = "$SMOKE_UDID"
test "$(git -C "$ROOT/baseline" rev-parse HEAD)" = 75ea9febb88748af3208eee8847e3ab754f04346
test "$(git -C "$ROOT/candidate" rev-parse HEAD)" = "$GITHUB_SHA"
printf 'baseline=%s\ncandidate=%s\nsimulator=%s\n' "$(git -C "$ROOT/baseline" rev-parse HEAD)" "$GITHUB_SHA" "$UDID" > "$OUT/identity.txt"
mkdir -p "$OUT/screenshots"
export UPGRADE_FIXTURE_MODE="$RUNNER_TEMP/upgrade-fixture-mode"
echo normal > "$UPGRADE_FIXTURE_MODE"
python3 "$SCRIPTS/fixture-server.py" > "$OUT/fixture-requests.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for i in {1..30}; do curl -fsS http://127.0.0.1:8765/health >/dev/null && break || sleep 1; done
curl -fsS http://127.0.0.1:8765/health >/dev/null
if ! ruby -e 'require "xcodeproj"'; then gem install --user-install xcodeproj --no-document; fi
for tree in baseline candidate; do
  if [ "$tree" = baseline ]; then
    mkdir -p "$ROOT/baseline/scripts/tests/upgrade-simulator"
    cp "$SCRIPTS/UpgradeSmoke.swift" "$ROOT/baseline/scripts/tests/upgrade-simulator/UpgradeSmoke.swift"
  fi
  (cd "$ROOT/$tree"; ruby "$SCRIPTS/add-test-target.rb")
done
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
build() {
  local stage="$1"
  xcodebuild build-for-testing -project "$ROOT/$stage/AltStore.xcodeproj" -scheme DisposableUpgradeSmoke \
    -sdk iphonesimulator -destination "platform=iOS Simulator,id=$UDID" \
    -configuration Release -derivedDataPath "$RUNNER_TEMP/$stage-build" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES EXCLUDED_ARCHS=x86_64 \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ORG_IDENTIFIER=com.SideStore \
    2>&1 | tee "$OUT/$stage-build.log"
}
app_path() {
  python3 - "$RUNNER_TEMP/$1-build/Build/Products/Release-iphonesimulator" <<'PY'
import sys, pathlib, plistlib
candidates=[]
for p in pathlib.Path(sys.argv[1]).glob("*.app"):
    d=plistlib.loads((p/"Info.plist").read_bytes())
    if d.get("CFBundleExecutable")=="SideStore": candidates.append(p)
assert len(candidates)==1,candidates
print(candidates[0])
PY
}
bundle_id() { /usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$1/Info.plist"; }
test_phase() {
  local tree="$1" method="$2" label="$3" rc=0
  xcodebuild test-without-building -project "$ROOT/$tree/AltStore.xcodeproj" -scheme DisposableUpgradeSmoke \
    -sdk iphonesimulator -destination "platform=iOS Simulator,id=$UDID" \
    -configuration Release -derivedDataPath "$RUNNER_TEMP/$tree-build" \
    -resultBundlePath "$OUT/$label.xcresult" -parallel-testing-enabled NO \
    -maximum-test-execution-time-allowance 3600 \
    -only-testing:DisposableUpgradeSmoke/DisposableUpgradeSmoke/"$method" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES EXCLUDED_ARCHS=x86_64 \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ORG_IDENTIFIER=com.SideStore \
    2>&1 | tee "$OUT/$label-test.log" || rc=$?
  xcrun simctl io "$UDID" screenshot "$OUT/screenshots/$label-final.png" || true
  test "$rc" -eq 0
  xcrun xcresulttool get test-results summary --path "$OUT/$label.xcresult" > "$OUT/$label-summary.json"
  python3 - "$OUT/$label-summary.json" <<'PY'
import json,sys
s=json.load(open(sys.argv[1]))
assert s["passedTests"]==1 and s["failedTests"]==0 and s["skippedTests"]==0,s
print(s)
PY
}
build baseline
old="$(app_path baseline)"
bundle="$(bundle_id "$old")"
xcrun simctl install "$UDID" "$old"
test_phase baseline test01PopulatePublishedRelease baseline
# Verify all 120 real fixture metadata paths were requested by the production UI.
python3 - "$OUT/fixture-requests.log" <<'PY'
import re,sys
s=open(sys.argv[1]).read()
ids={int(x) for x in re.findall(r"GET normal /source/(\d+)\.json",s)}
assert ids==set(range(1,121)),f"loaded {len(ids)} source feeds"
assert "/never-install.ipa" not in s,"unexpected binary request"
PY
# Mark only the disposable application's data container to prove in-place upgrade.
# Do not seed or modify real Source/Favorites/theme data; the normal UI did that.
xcrun simctl terminate "$UDID" "$bundle" || true
old_data="$(xcrun simctl get_app_container "$UDID" "$bundle" data)"
printf '%s\n' "$GITHUB_RUN_ID" > "$old_data/upgrade-regression-sentinel.txt"
build candidate
new="$(app_path candidate)"
test "$(bundle_id "$new")" = "$bundle"
# Deliberately no uninstall, erase or replacement of user data.
xcrun simctl install "$UDID" "$new"
new_data="$(xcrun simctl get_app_container "$UDID" "$bundle" data)"
test "$(cat "$new_data/upgrade-regression-sentinel.txt")" = "$GITHUB_RUN_ID"
echo "Verified same bundle ID and preserved disposable data container" | tee -a "$OUT/identity.txt"
echo unavailable > "$UPGRADE_FIXTURE_MODE"
test_phase candidate test02VerifyUpgradeWithUnavailableFeed upgraded-unavailable-feed
test "$(cat "$(xcrun simctl get_app_container "$UDID" "$bundle" data)/upgrade-regression-sentinel.txt")" = "$GITHUB_RUN_ID"
echo slow > "$UPGRADE_FIXTURE_MODE"
test_phase candidate test03SlowRefreshAndSort slow-refresh
test "$(cat "$(xcrun simctl get_app_container "$UDID" "$bundle" data)/upgrade-regression-sentinel.txt")" = "$GITHUB_RUN_ID"
grep -q '^GET slow /source/' "$OUT/fixture-requests.log"
if grep -F '/never-install.ipa' "$OUT/fixture-requests.log"; then exit 1; fi
echo 'PASS: real in-place simulator upgrade, synthetic 120-feed metadata, source identity/sort, Favorites, theme and relaunch; unavailable and delayed local feed behavior. Not physical-device testing.' | tee "$OUT/result.txt"
