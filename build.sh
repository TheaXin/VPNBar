#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=build/VPNBar.app
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
args=()
if [[ -n "${SWIFT_OVERLAY:-}" ]]; then args=(-vfsoverlay "$SWIFT_OVERLAY"); fi
for arch in arm64 x86_64; do
  xcrun swiftc -target "$arch-apple-macosx14.0" ${args[@]+"${args[@]}"} main.swift Subscription.swift Settings.swift Dashboard.swift Activity.swift Monitor.swift Policy.swift Routing.swift Summary.swift -o "build/VPNBar-$arch"
done
xcrun lipo -create build/VPNBar-arm64 build/VPNBar-x86_64 -output "$out/Contents/MacOS/VPNBar"
cp Info.plist "$out/Contents/"
cp read.js close.js "$out/Contents/Resources/"
codesign --force --sign - "$out"
codesign --verify --strict "$out"
"$out/Contents/MacOS/VPNBar" --test
ditto -c -k --norsrc --keepParent "$out" build/VPNBar-v0.5.1-macOS-universal.zip
(cd build && shasum -a 256 VPNBar-v0.5.1-macOS-universal.zip > SHA256SUMS)
