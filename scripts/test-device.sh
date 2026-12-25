#!/bin/zsh
# Essaie la copie sur une vraie carte : une image disque en FAT32, montée le temps du test.
# Vérifie les noms, les fichiers cachés que macOS sème sur ces disques, et la carte pleine.
set -euo pipefail
cd "${0:A:h}/.."
work="$PWD/.build/essai-carte"; card="$work/carte"
[[ -d "$card" ]] && hdiutil detach -quiet -force "$card" 2>/dev/null || true
rm -rf "$work"; mkdir -p "$card"
hdiutil create -quiet -size 48m -fs "MS-DOS FAT32" -volname BALADEUR "$work/carte.dmg"
hdiutil attach -quiet -nobrowse -mountpoint "$card" "$work/carte.dmg"
trap 'hdiutil detach -quiet -force "$card" || true' EXIT
mount | grep -F "$card" | sed 's/.*(/Carte montée : (/'
# xcodebuild transmet au test les variables qui commencent par TEST_RUNNER_.
TEST_RUNNER_SILLON_DEVICE="$card" perl -e 'alarm 240; exec @ARGV' \
    xcodebuild test -project Sillon.xcodeproj -scheme Sillon -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode \
    -only-testing:SillonTests/DeviceTests > "$work/test.log" 2>&1 || result=1
grep -E '(✘|error:|Test run with|FAT32)' "$work/test.log" | sort -u
echo "Sur la carte :"; (cd "$card" && find . -type f -not -path './.fseventsd/*' | sort)
exit ${result:-0}
