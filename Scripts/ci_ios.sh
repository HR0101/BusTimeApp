#!/bin/bash
set -euo pipefail

# 通常UIから除外するテストは、同じリストで別ジョブに割り当てる。
inquiry=(
  BusTimeAppUITests/BusTimeAppUITests/testTimetableReportSubmitsInAppAndShowsReceipt
  BusTimeAppUITests/BusTimeAppUITests/testSettingsInquiryPreservesDraftWhenOffline
  BusTimeAppUITests/BusTimeAppUITests/testInquiryRemainsUsableAtLargestTextSize
)
# iOS 27.0 では通常UIが時間切れになるため、負荷の高いテストを分離する。
suite=BusTimeAppUITests/BusTimeAppUITests
accessibility=(
  "$suite/testKeyControlsRemainUsableAtLargestTextSize"
  "$suite/testTimetableCellsRemainTappableAtLargestTextSize"
  "$suite/testPrimaryControlsHaveAccessibilityLabels"
  "$suite/testAccessibilityAudit"
)
locales=(
  "$suite/testSupportedLocalesAndCaptureSnapshots"
  "$suite/testEnglishTimeHasASpaceAndOpensTheSystemPicker"
  "$suite/testRightToLeftLayoutKeepsPrimaryControlsUsable"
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
  for test_id in "$@"; do args+=("-$flag-testing:$test_id"); done
}

mkdir -p build
case "$TASK" in
  Debug|Release)
    xcodebuild build "${args[@]}" -destination "platform=iOS Simulator,name=iPhone 18 Pro,OS=${IOS_VERSION}" -configuration "$TASK" ONLY_ACTIVE_ARCH=YES \
      | tee "build/$TASK.log" | tail -20
    exit 0
    ;;
  Unit) args+=(-only-testing:BusTimeAppTests) ;;
  Launch) args+=("-only-testing:$launch") ;;
  Report) args+=("-only-testing:${inquiry[0]}") ;;
  Offline) args+=("-only-testing:${inquiry[1]}") ;;
  LargeText) args+=("-only-testing:${inquiry[2]}") ;;
  UIAccessibility) select_tests only "${accessibility[@]}" ;;
  UILocales) select_tests only "${locales[@]}" ;;
  UITrips) select_tests only "${trips[@]}" ;;
  UI)
    args+=(-only-testing:BusTimeAppUITests "-skip-testing:$launch")
    select_tests skip "${inquiry[@]}"
    if [[ $IOS_VERSION == 27.0 ]]; then
      select_tests skip "${accessibility[@]}" "${locales[@]}" "${trips[@]}"
    fi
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
xcodebuild build-for-testing "${args[@]}" -jobs 2 COMPILER_INDEX_STORE_ENABLE=NO \
  2>&1 | tee build/build-for-testing.log | tail -20

run_tests() {
  xcodebuild test-without-building "${args[@]}" \
    -resultBundlePath build/TestResults.xcresult \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 420 \
    2>&1 | tee build/test.log | awk '/^Test Case|^Test Suite|^Executed|error:|TEST (SUCCEEDED|FAILED)/ {print; fflush()}'
}

# GitHub の専用ランナーでは、集計・成果物保存前に端末のリソースを解放する。
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  trap 'xcrun simctl shutdown "$udid" || echo "::warning::Simulator cleanup failed"' EXIT
fi
xcrun simctl bootstatus "$udid" -b
run_tests || {
  status=$?
  # 起動タイムアウト、または起動確認済みの端末を Xcode が見失った場合だけ。
  if [[ $TASK == Unit ]] || ! awk -v status="$status" '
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
  xcrun simctl bootstatus "$udid" -b
  run_tests
}
