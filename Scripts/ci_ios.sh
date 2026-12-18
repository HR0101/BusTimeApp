#!/bin/bash
set -euo pipefail

# 通常UIから除外するテストは、同じリストで別ジョブに割り当てる。
inquiry=(
  BusTimeAppUITests/BusTimeAppUITests/testTimetableReportSubmitsInAppAndShowsReceipt
  BusTimeAppUITests/BusTimeAppUITests/testSettingsInquiryPreservesDraftWhenOffline
  BusTimeAppUITests/BusTimeAppUITests/testInquiryRemainsUsableAtLargestTextSize
)
launch=BusTimeAppUITests/BusTimeAppUITestsLaunchTests
args=(
  -project BusTimeApp.xcodeproj -scheme BusTimeApp
  -derivedDataPath "$DERIVED_DATA"
  CODE_SIGN_IDENTITY= CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
)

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
  UI)
    args+=(-only-testing:BusTimeAppUITests "-skip-testing:$launch")
    for test_id in "${inquiry[@]}"; do args+=("-skip-testing:$test_id"); done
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
args+=(-destination "platform=iOS Simulator,id=$udid")

run_tests() {
  xcodebuild test "${args[@]}" -testLanguage ja -testRegion JP \
    -resultBundlePath build/TestResults.xcresult -enableCodeCoverage YES \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 420 \
    2>&1 | tee build/test.log | awk '/^Test Case|^Test Suite|^Executed|error:|TEST (SUCCEEDED|FAILED)/ {print; fflush()}'
}

xcrun simctl bootstatus "$udid" -b
run_tests || {
  status=$?
  # XCTest の起動タイムアウトだけなら、再起動後に一度だけ再試行する。
  if [[ $TASK == Unit || $status != 65 ]] || ! awk '
    /error:/ {
      if (/Failed to launch .*Timed out while launching application via Xcode/) launches++
      else other++
    }
    /^Test Case .* failed / { failures++ }
    END { exit !(launches > 0 && !other && launches == failures) }
  ' build/test.log; then
    exit "$status"
  fi
  echo "::warning::Xcode launch timed out; retrying $TASK once"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "⚠️ $TASK (iOS $IOS_VERSION) で起動タイムアウト。初回ログは build-logs 内の launch-timeout.log に保存し、1回だけ再試行します。" >> "$GITHUB_STEP_SUMMARY"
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
