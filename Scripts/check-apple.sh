#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p artifacts
out=$(mktemp -d "$PWD/artifacts/apple.XXXXXX")

run() {
    local step="$1"
    shift
    "$@" 2>&1 | tee "$out/$step.log"
}

run xcode xcodebuild -version
run swift swift --version
run xcodegen xcodegen version
run generate xcodegen generate
project=(-project JBApp.xcodeproj -scheme JBApp -derivedDataPath "$PWD/DerivedData")
run resolve xcodebuild "${project[@]}" -resolvePackageDependencies
run destinations xcodebuild "${project[@]}" -showdestinations
xcrun simctl list devices available -j > "$out/devices.json" 2> "$out/simctl.log" || {
    cat "$out/simctl.log" >&2
    exit 1
}

# Use a concrete iPhone available to both CoreSimulator and this scheme.
udid=$(python3 Scripts/select_simulator.py "$out/devices.json" "$out/destinations.log")
simulator=("${project[@]}" -configuration Debug -destination "platform=iOS Simulator,id=$udid")
run simulator-build xcodebuild "${simulator[@]}" -resultBundlePath "$out/Build.xcresult" build-for-testing
run simulator-tests xcodebuild "${simulator[@]}" -resultBundlePath "$out/Tests.xcresult" test-without-building
# An unsigned compile against the device SDK cannot validate device execution.
run iphone-build xcodebuild "${project[@]}" -configuration Release \
    -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -resultBundlePath "$out/Device.xcresult" build

# Preserve only a genuine iPhone build. A simulator bundle cannot be installed on a phone.
app="$PWD/DerivedData/Build/Products/Release-iphoneos/JBApp.app"
plist="$app/Info.plist"
test "$(plutil -extract DTPlatformName raw "$plist")" = iphoneos
executable=$(plutil -extract CFBundleExecutable raw "$plist")
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")
test -x "$app/$executable"
run architecture xcrun lipo -verify_arch arm64 "$app/$executable"
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
mkdir "$staging/Payload"
ditto "$app" "$staging/Payload/JBApp.app"
ipa="$out/KaiSideloading-$version-$build-unsigned.ipa"
(cd "$staging" && /usr/bin/zip -qrX "$ipa" Payload)
run ipa-check unzip -tq "$ipa"
(cd "$out" && shasum -a 256 ./*.ipa > SHA256SUMS)
echo "Unsigned device archive for development. Apple signing is required: $ipa"
