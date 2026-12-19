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
    swift package resolve
    swift build -c release
    for config in debug release; do
        report="$out/$config.xml"
        swift test -c "$config" "${options[@]}" --xunit-output "$report"
        python3 - "$report" <<'PY'
import sys
import xml.etree.ElementTree as ET

cases = ET.parse(sys.argv[1]).findall(".//testcase")
passed = sum(all(case.find(tag) is None for tag in ("failure", "error", "skipped")) for case in cases)
print(f"{sys.argv[1]}: {passed} passed out of {len(cases)} XCTest cases")
if passed < 85:
    sys.exit("Expected at least the original 85 passing tests.")
PY
    done
} 2>&1 | tee "$out/core.log"
