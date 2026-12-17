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
  -destination "platform=iOS Simulator,name=iPhone 18 Pro,OS=${IOS_VERSION}"
  -derivedDataPath "$DERIVED_DATA"
  CODE_SIGN_IDENTITY= CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
)

mkdir -p build
case "$TASK" in
  Debug|Release)
    xcodebuild build "${args[@]}" -configuration "$TASK" ONLY_ACTIVE_ARCH=YES \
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

xcodebuild test "${args[@]}" -testLanguage ja -testRegion JP \
  -resultBundlePath build/TestResults.xcresult -enableCodeCoverage YES \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 420 \
  | tee build/test.log | awk '/^Test Case|^Test Suite|^Executed|error:|TEST (SUCCEEDED|FAILED)/ {print; fflush()}'
