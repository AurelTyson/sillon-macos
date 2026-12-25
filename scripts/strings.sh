#!/bin/zsh
# Relève les textes du code, moteur compris, et met à jour le catalogue de traduction.
# Il reste à traduire ce qui est nouveau dans Sillon/Resources/Localizable.xcstrings : les tests le réclament.
set -euo pipefail
cd "${0:A:h}/.."
log=.build/strings.log
mkdir -p .build
xcodebuild build -project Sillon.xcodeproj -scheme Sillon -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath .build/strings SWIFT_EMIT_LOC_STRINGS=YES > "$log" 2>&1 || { grep -E "error:" "$log" | sort -u; exit 1; }
found=(.build/strings/Build/Intermediates.noindex/{Sillon,TagKit}.build/Debug/{Sillon,TagKit*}.build/Objects-normal/arm64/*.stringsdata(N))
xcrun xcstringstool sync Sillon/Resources/Localizable.xcstrings $(printf -- '--stringsdata %s ' $found)
