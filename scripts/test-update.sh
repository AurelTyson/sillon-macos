#!/bin/zsh
# Essaie une vraie mise à jour, de bout en bout, sans rien publier :
# une copie de l'app en version 1.0.0 trouve la 1.0.1 sur un serveur local, la vérifie et s'installe.
# L'app d'essai a son propre identifiant et une clé jetable : la vraie app et sa clé ne servent pas.
set -euo pipefail
cd "${0:A:h}/.."
source_app=".build/xcode/Build/Products/Release/Sillon.app"
[[ -d "$source_app" ]] || scripts/build.sh Release
work="$PWD/.build/essai-maj"; id="com.aureltyson.Sillon.essai"; port=8947
identity="A766EDC509259A21DF4A17CD2538DB9AA719E24F"
# L'app d'essai ne doit rien savoir d'un essai précédent : Sparkle ne cherche qu'une fois par jour.
forget() {
    defaults delete "$id" 2>/dev/null || true
    rm -rf "$HOME/Library/Caches/$id" "$HOME/Library/HTTPStorages/$id"
}
forget
rm -rf "$work"; mkdir -p "$work/serveur" "$work/neuve" "$work/installee"

cat > "$work/cle.swift" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try Data(key.rawRepresentation.base64EncodedString().utf8).write(to: URL(filePath: CommandLine.arguments[1]))
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
public="$(swift "$work/cle.swift" "$work/cle.txt")"

prepare() { # dossier version build
    local app="$work/$1/Sillon.app" plist="$work/$1/Sillon.app/Contents/Info.plist"
    ditto "$source_app" "$app"
    plutil -replace CFBundleIdentifier -string "$id" "$plist"
    plutil -replace CFBundleShortVersionString -string "$2" "$plist"
    plutil -replace CFBundleVersion -string "$3" "$plist"
    plutil -replace SUPublicEDKey -string "$public" "$plist"
    plutil -replace SUFeedURL -string "http://localhost:$port/appcast.xml" "$plist"
    codesign --force --sign "$identity" --options runtime "$app" 2>/dev/null
}
prepare installee 1.0.0 1
prepare neuve 1.0.1 2
ditto -c -k --sequesterRsrc --keepParent "$work/neuve/Sillon.app" "$work/serveur/Sillon-1.0.1.zip"
.build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast --ed-key-file "$work/cle.txt" \
    --download-url-prefix "http://localhost:$port/" "$work/serveur" > /dev/null
[[ "${1:-}" == --corrompue ]] && printf 'x' | dd of="$work/serveur/Sillon-1.0.1.zip" bs=1 seek=5000 conv=notrunc 2>/dev/null

python3 -m http.server $port --bind 127.0.0.1 --directory "$work/serveur" > "$work/serveur.log" 2>&1 & server=$!
"$work/installee/Sillon.app/Contents/MacOS/Sillon" -libraryFolder "$work/bibliotheque" \
    -SUEnableAutomaticChecks YES -SUAutomaticallyUpdate YES > "$work/app.log" 2>&1 & app=$!
cleanup() {
    kill $server 2>/dev/null || true
    kill $app 2>/dev/null || true
    forget
}
trap cleanup EXIT

read_version() { plutil -extract CFBundleShortVersionString raw "$work/installee/Sillon.app/Contents/Info.plist"; }
for _ in {1..50}; do grep -q "GET /Sillon-1.0.1.zip" "$work/serveur.log" && break; sleep 0.5; done
grep -q "GET /Sillon-1.0.1.zip" "$work/serveur.log" || { echo "✘ L'app n'a pas téléchargé la mise à jour"; cat "$work/serveur.log"; exit 1; }
echo "Téléchargée par l'app 1.0.0"
sleep 6 # vérification de la signature et préparation
kill $app; wait $app 2>/dev/null || true
for _ in {1..30}; do [[ "$(read_version)" == 1.0.1 ]] && break; sleep 0.5; done
version="$(read_version)"
if [[ "${1:-}" == --corrompue ]]; then
    [[ "$version" == 1.0.0 ]] && echo "✔ Archive altérée refusée, l'app reste en 1.0.0" || { echo "✘ Archive altérée installée !"; exit 1; }
else
    [[ "$version" == 1.0.1 ]] || { echo "✘ Toujours en $version"; exit 1; }
    codesign --verify --deep "$work/installee/Sillon.app" && echo "✔ Mise à jour installée : 1.0.0 → $version, signature valide"
fi
