#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
flags=()
if [[ -n "${SWIFT_OVERLAY:-}" ]]; then flags=(-vfsoverlay "$SWIFT_OVERLAY"); fi
xcrun swiftc ${flags[@]+"${flags[@]}"} Activity.swift Tests/Activity/main.swift -o build/activity-test
build/activity-test "$@"
