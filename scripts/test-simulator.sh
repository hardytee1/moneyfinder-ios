#!/bin/bash
set -euo pipefail
if [[ $# -lt 1 ]]; then
    echo "Usage: scripts/test-simulator.sh <simulator UUID> [extra xcodebuild arguments]" >&2
    exit 2
fi
qa_simulator="$1"
shift
qa_root="$(cd "$(dirname "$0")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcrun simctl boot "$qa_simulator" 2>/dev/null || true
xcrun simctl bootstatus "$qa_simulator" -b
qa_fixture_dir="$(mktemp -d)"
trap 'rm -rf "$qa_fixture_dir"' EXIT
cp "$qa_root/MoneyFinderUITests/Fixtures/receipt.png" "$qa_fixture_dir/receipt.png"
xcrun simctl addmedia "$qa_simulator" "$qa_fixture_dir/receipt.png"
xcodebuild -project "$qa_root/MoneyFinder.xcodeproj" -scheme MoneyFinder \
    -destination "platform=iOS Simulator,id=$qa_simulator" \
    -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- "$@" test
