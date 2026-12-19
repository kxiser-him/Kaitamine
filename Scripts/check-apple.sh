#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

xcodebuild -version
xcodegen version
xcodegen generate
project=(-project JBApp.xcodeproj -scheme JBApp)

# Compile the device SDK separately. Only the Simulator test run launches an app.
xcodebuild "${project[@]}" -configuration Release \
    -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

# Simulator model names and installed runtimes vary across Xcode runner images.
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys

choices = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-(\d+(?:-\d+)*)", runtime)
    if not match:
        continue
    version = tuple(map(int, match[1].split("-")))
    if version < (16,):
        continue
    for device in devices:
        model = device.get("deviceTypeIdentifier", device["name"]).split(".")[-1]
        if model.startswith("iPhone") and device.get("isAvailable") and device.get("udid"):
            choices.append((version, device["name"], device["udid"]))
if not choices:
    sys.exit("No available iPhone Simulator. Install an iOS 16 or newer runtime and create an iPhone in Xcode.")
version, name, udid = max(choices)
print("Testing on", name, "iOS", ".".join(map(str, version)), udid, file=sys.stderr)
print(udid)
')

xcodebuild "${project[@]}" -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" test
