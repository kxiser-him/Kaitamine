#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p artifacts
out=$(mktemp -d "$PWD/artifacts/core.XXXXXX")
{
    swift --version
    python3 Scripts/test_simulator.py
    swift package resolve
    swift build -c release
    swift test --xunit-output "$out/debug.xml"
    swift test -c release --xunit-output "$out/release.xml"
} 2>&1 | tee "$out/core.log"
