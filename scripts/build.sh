#!/bin/zsh
# Compile Sillon. Usage : scripts/build.sh [Debug|Release]
set -euo pipefail
cd "${0:A:h}/.."
configuration="${1:-Debug}"
log=".build/xcodebuild-$configuration.log"
mkdir -p .build
if xcodebuild build -project Sillon.xcodeproj -scheme Sillon -configuration "$configuration" \
    -derivedDataPath .build/xcode > "$log" 2>&1; then
    grep -E "^/.*warning:" "$log" | sort -u || true
    echo "App prête : .build/xcode/Build/Products/$configuration/Sillon.app"
else
    grep -E "error:" "$log" | sort -u
    exit 1
fi
