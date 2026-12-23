#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p artifacts
out=$(mktemp -d "$PWD/artifacts/core.XXXXXX")

# With Swift 6.1, XCTest only emits its xUnit report with parallel execution.
options=(--parallel --num-workers 3)
if swift test --help | grep -- '--disable-swift-testing' >/dev/null; then
    options+=(--disable-swift-testing)
fi

{
    swift --version
    python3 Scripts/test_simulator.py
    python3 Scripts/test_report.py
    swift package resolve
    swift build -c release
    for config in debug release; do
        report="$out/$config.xml"
        swift test -c "$config" "${options[@]}" --xunit-output "$report"
        python3 Scripts/check_report.py "$report"
    done
} 2>&1 | tee "$out/core.log"
