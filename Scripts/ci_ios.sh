#!/bin/bash
set -euo pipefail

# 通常UIから除外するテストは、同じリストで別ジョブに割り当てる。
inquiry=(
  BusTimeAppUITests/BusTimeAppUITests/testTimetableReportSubmitsInAppAndShowsReceipt
  BusTimeAppUITests/BusTimeAppUITests/testSettingsInquiryPreservesDraftWhenOffline
  BusTimeAppUITests/BusTimeAppUITests/testInquiryRemainsUsableAtLargestTextSize
)
# 両OSで同じテスト構成にする。未分類の新規テストは UI で実行する。
suite=BusTimeAppUITests/BusTimeAppUITests
accessibility=(
  "$suite/testKeyControlsRemainUsableAtLargestTextSize"
  "$suite/testTimetableCellsRemainTappableAtLargestTextSize"
  "$suite/testPrimaryControlsHaveAccessibilityLabels"
  "$suite/testAccessibilityAudit"
)
trips=(
  "$suite/testTripFilter"
  "$suite/testDateAndArrivalRecommendation"
  "$suite/testTimetableOpensNearTheNextBusAndPreservesManualScroll"
  "$suite/testReminderExplainsWhenItsAlertTimeHasPassed"
)
launch=BusTimeAppUITests/BusTimeAppUITestsLaunchTests
args=(
  -project BusTimeApp.xcodeproj -scheme BusTimeApp
  -derivedDataPath "$DERIVED_DATA"
  CODE_SIGN_IDENTITY= CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
)

select_tests() {
  local flag=$1 test_id
  shift
  if [[ $flag == only ]]; then minimum=$#; fi
  for test_id in "$@"; do args+=("-$flag-testing:$test_id"); done
}

# 現在のxcresultの件数を下限にし、新規テストを自動的に含める。
mkdir -p build
case "$TASK" in
  Debug|Release)
    xcodebuild build "${args[@]}" -destination "platform=iOS Simulator,name=iPhone 18 Pro,OS=${IOS_VERSION}" -configuration "$TASK" ONLY_ACTIVE_ARCH=YES \
      | tee "build/$TASK.log" | tail -20
    exit 0
    ;;
  Smoke)
    minimum=178
    args+=(-only-testing:BusTimeAppTests
           "-only-testing:$suite/testMainTabsSwitchBetweenHomeAndTimetable"
           "-only-testing:$suite/testNextBusTimeAndNotificationAreVisibleWithoutScrolling")
    if grep -q 'func testTimetableShowsNextServiceOnClosedDay' BusTimeAppUITests/BusTimeAppUITests.swift; then
      args+=("-only-testing:$suite/testTimetableShowsNextServiceOnClosedDay")
      minimum=179
    fi
    ;;
  Unit) minimum=176; args+=(-only-testing:BusTimeAppTests) ;;
  Launch) minimum=6; args+=("-only-testing:$launch") ;;
  Inquiry) select_tests only "${inquiry[@]}" ;;
  UIAccessibility) select_tests only "${accessibility[@]}" ;;
  UITrips) select_tests only "${trips[@]}" ;;
  UI)
    minimum=6
    args+=(-only-testing:BusTimeAppUITests "-skip-testing:$launch")
    select_tests skip "${inquiry[@]}" "${accessibility[@]}" "${trips[@]}"
    ;;
  *) echo "Unknown task: $TASK" >&2; exit 1 ;;
esac

# bootstatus と xcodebuild は同一のシミュレーターを使う。
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
runtime = "com.apple.CoreSimulator.SimRuntime.iOS-" + sys.argv[1].replace(".", "-")
for device in json.load(sys.stdin)["devices"].get(runtime, []):
    if device["name"] == "iPhone 18 Pro":
        print(device["udid"])
        break
else:
    sys.exit(f"No available iPhone 18 Pro for {runtime}")
' "$IOS_VERSION")
args+=(-destination "platform=iOS Simulator,id=$udid" -destination-timeout 180
       -testLanguage ja -testRegion JP -enableCodeCoverage YES)

# コンパイルとシミュレーター起動の負荷を重ねない。再試行でも同一バイナリを使う。
echo "[$SECONDS s] build-for-testing: $TASK / iOS $IOS_VERSION"
xcodebuild build-for-testing "${args[@]}" -jobs 2 COMPILER_INDEX_STORE_ENABLE=NO \
  2>&1 | tee build/build-for-testing.log | tail -20

run_tests() {
  echo "[$SECONDS s] test-without-building: $TASK"
  xcodebuild test-without-building "${args[@]}" \
    -resultBundlePath build/TestResults.xcresult \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 420 \
    2>&1 | tee build/test.log | awk '/^Test Case|^Test Suite|^Executed|error:|TEST (EXECUTE )?(SUCCEEDED|FAILED)/ {print; fflush()}'
}

# GitHub の専用ランナーでは、集計・成果物保存前に端末のリソースを解放する。
cleanup_simulator() {
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    xcrun simctl shutdown "$udid" || echo "::warning::Simulator cleanup failed"
  fi
}
trap cleanup_simulator EXIT
boot_device() {
  echo "[$SECONDS s] bootstatus: $udid"
  python3 - "$udid" <<'PYTHON'
import subprocess, sys

try:
    result = subprocess.run(["xcrun", "simctl", "bootstatus", sys.argv[1], "-b"], timeout=360)
except subprocess.TimeoutExpired:
    print("::warning::Simulator boot timed out after 360 seconds", file=sys.stderr)
    sys.exit(124)
sys.exit(result.returncode)
PYTHON
}

# 端末起動とテスト実行を合わせて再試行は1回まで。
retried=false
boot_device || {
  status=$?
  [[ $status == 124 ]] || exit "$status"
  retried=true
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "⚠️ $TASK (iOS $IOS_VERSION) の端末起動が6分を超えたため、1回だけ再起動します。" >> "$GITHUB_STEP_SUMMARY"
  fi
  xcrun simctl shutdown "$udid" || echo "::warning::simctl shutdown failed"
  boot_device
}
run_tests || {
  status=$?
  # 起動タイムアウト、または起動確認済みの端末を Xcode が見失った場合だけ。
  if [[ $retried == true || $TASK == Unit ]] || ! awk -v status="$status" '
    /^[[:space:]]*\{ platform:macOS, .*name:My Mac, error:/ { next }
    /error:/ {
      if (/Failed to launch .*Timed out while launching application via Xcode/) launches++
      else if (/xcodebuild: error: Unable to find a device matching the provided destination specifier/) missing++
      else other++
    }
    /^Test Case .* started/ { started++ }
    /^Test Case .* failed / { failures++ }
    END {
      timeout = (status == 65 && launches > 0 && !missing && launches == failures)
      unavailable = (status == 70 && missing == 1 && !launches && !started && !failures)
      exit !(!other && (timeout || unavailable))
    }
  ' build/test.log; then
    exit "$status"
  fi
  echo "::warning::Xcode launch or destination error ($status); retrying $TASK once"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "⚠️ $TASK (iOS $IOS_VERSION) で起動または端末認識に失敗 (exit $status)。初回ログは build-logs 内の launch-timeout.log に保存し、1回だけ再試行します。" >> "$GITHUB_STEP_SUMMARY"
  fi
  mv build/test.log build/launch-timeout.log
  if [[ -d build/TestResults.xcresult ]]; then
    mv build/TestResults.xcresult build/LaunchTimeout.xcresult
  fi
  # 既に停止していれば shutdown は失敗する。次の bootstatus で起動を検証する。
  xcrun simctl shutdown "$udid" || echo "::warning::simctl shutdown failed; checking boot status"
  boot_device
  run_tests
}

# 端末を解放してから件数と結果を検証する。対象名の誤りで0件成功するのを防ぐ。
trap - EXIT
cleanup_simulator
echo "[$SECONDS s] xcresult: $TASK"
xcrun xcresulttool get test-results summary --path build/TestResults.xcresult |
  python3 -c '
import json, sys
result = json.load(sys.stdin)
# testLaunch は1メソッドを複数のUI設定で実行する。集計の直下はメソッド数。
passed = result["passedTests"]
if sys.argv[1] == "Launch":
    passed = sum(config["passedTests"] for config in result["devicesAndConfigurations"])
skipped = result["skippedTests"]
print(sys.argv[1], passed, "passed,", skipped, "skipped")
if result["result"] != "Passed" or passed == 0 or passed + skipped < int(sys.argv[2]) or result["failedTests"]:
    sys.exit("Unexpected XCTest result or too few passing tests")
' "$TASK" "$minimum"

if [[ $TASK == Smoke ]]; then
  for selection in "${args[@]}"; do
    if [[ $selection == -only-testing:BusTimeAppUITests/* ]]; then
      grep -F " ${selection##*/}]' passed" build/test.log >/dev/null || exit 1
    fi
  done
fi
