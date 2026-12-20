#!/bin/bash
# Run only committed main from the upstream repository. Never check out a PR here.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export GIT_TERMINAL_PROMPT=0
mode=${1:-nightly}
case "$mode" in nightly|release) ;; *) exit 2 ;; esac
root="$HOME/Library/Caches/BusTimeApp-CI"
mkdir -p "$root"
cd "$root"
mkdir running || { echo "Check $root/running before retrying"; exit 1; }
device=
cleanup_device() {
  if [[ -n "$device" ]]; then
    xcrun simctl shutdown "$device" || true
    xcrun simctl delete "$device" || true
    device=
  fi
}
cleanup() {
  status=$?
  trap - EXIT
  cleanup_device
  if [[ $status != 0 ]]; then
    echo "$(date) $mode ${sha:-unknown} FAILED" > "$root/last-status"
    /usr/bin/osascript -e 'display notification "CI failed. See ~/Library/Caches/BusTimeApp-CI" with title "BusTimeApp"' || true
  fi
  cd "$root"
  rm -rf "$root/running/source"
  rmdir "$root/running"
  exit "$status"
}
trap cleanup EXIT
git clone -q --depth=1 --single-branch --branch main https://github.com/HR0101/BusTimeApp.git running/source
cd running/source
sha=$(git rev-parse HEAD)
if [[ "$mode" == nightly && -f "$root/nightly-passed" && $(cat "$root/nightly-passed") == "$sha" ]]; then
  echo "Already checked $sha"
  exit 0
fi
out="$root/$mode"
mkdir -p "$out"
echo "$sha" > "$out/revision"
echo "$(date) $mode $sha RUNNING" > "$root/last-status"
exec >"$out/run.log" 2>&1
flags=(-scheme BusTimeApp -derivedDataPath "$root/DerivedData" CODE_SIGNING_ALLOWED=NO
       SWIFT_TREAT_WARNINGS_AS_ERRORS=YES)
xcodebuild build-for-testing "${flags[@]}" -destination 'generic/platform=iOS Simulator' \
  -jobs 2 ARCHS=arm64 -enableCodeCoverage YES
run_os() {
  local os=$1 model=$2 tag="$1-$2"
  local result="$out/$tag.xcresult"
  device=$(xcrun simctl create "BusTimeApp CI $tag" "com.apple.CoreSimulator.SimDeviceType.$model" \
    "com.apple.CoreSimulator.SimRuntime.iOS-${os/./-}") || return 1
  rm -rf "$result"
  xcodebuild test-without-building "${flags[@]}" -destination "platform=iOS Simulator,id=$device" \
    -testLanguage ja -testRegion JP -parallel-testing-enabled NO -enableCodeCoverage YES \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 420 \
    -resultBundlePath "$result" > "$out/$tag.log" 2>&1 || return 1
  xcrun xcresulttool get test-results summary --path "$result" | python3 -c '
import json,sys
s=json.load(sys.stdin)
print(sys.argv[1], s["result"], s["passedTests"], s["skippedTests"])
if (s["result"]!="Passed" or s["failedTests"] or s["skippedTests"] or s["passedTests"]<194
    or s["devicesAndConfigurations"][0]["device"]["osVersion"]!=sys.argv[1]):
    sys.exit(1)
' "$os" || return 1
  xcrun xccov view --report "$result" > "$out/$tag.coverage"
}
failed=0
for os in 18.0 26.0 27.2 27.3; do
  run_os "$os" iPhone-16-Pro || failed=1
  cleanup_device
done
if [[ $mode == release ]]; then
  run_os 18.0 iPhone-SE-3rd-generation || failed=1
  cleanup_device
  run_os 27.3 iPhone-18-Pro-Max || failed=1
  cleanup_device
  xcodebuild archive "${flags[@]}" -destination 'generic/platform=iOS' -configuration Release \
    -archivePath "$out/BusTimeApp-$sha.xcarchive"
fi
[[ $failed == 0 ]] || exit 1
echo "$sha" > "$root/$mode-passed"
echo "$(date) $mode $sha PASSED" > "$root/last-status"
