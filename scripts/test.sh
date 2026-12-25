#!/bin/zsh
# Lance en parallèle les tests du moteur, ceux de l'app et SwiftLint.
set -uo pipefail
cd "${0:A:h}/.."
mkdir -p .build
(cd TagKit && swift test) > .build/test-tagkit.log 2>&1 & engine=$!
xcodebuild test -project Sillon.xcodeproj -scheme Sillon -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath .build/xcode > .build/test-app.log 2>&1 & app=$!
swiftlint lint --quiet > .build/swiftlint.log 2>&1 & lint=$!
result=0
wait $engine || result=1
echo "Moteur : $(grep -E 'Test run with' .build/test-tagkit.log | tail -1)"
grep -E '(✘|error:)' .build/test-tagkit.log | sort -u
wait $app || result=1
echo "App : $(grep -E 'Test run with' .build/test-app.log | tail -1)"
grep -E '(✘|error:)' .build/test-app.log | sort -u
wait $lint || result=1
echo "SwiftLint : $(grep -c . .build/swiftlint.log) avertissement(s)"
cat .build/swiftlint.log
exit $result
