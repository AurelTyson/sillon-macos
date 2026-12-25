#!/bin/zsh
# Prépare une version à publier : app compilée, archive signée pour Sparkle et flux de mises à jour.
# Ne publie rien : les commandes à lancer ensuite s'affichent à la fin.
#
#   scripts/release.sh 1.1.0
#
# La notarisation se sert du profil « sillon », créé une fois par « xcrun notarytool store-credentials sillon --team-id A6GX9BV832 ».
# NOTARY_PROFILE en choisit un autre.
set -euo pipefail
cd "${0:A:h}/.."

version="${1:?Usage : scripts/release.sh 1.1.0}"
[[ "$version" =~ '^[0-9]+\.[0-9]+(\.[0-9]+)?$' ]] || { echo "Version attendue sous la forme 1.2.3"; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Des changements ne sont pas dans git : commite-les d'abord."; exit 1; }
build="$(git rev-list --count HEAD)"
repository="AurelTyson/sillon-macos"
out="dist/$version"
notes="docs/versions/$version.md"
[[ -f "$notes" ]] || { echo "Il manque les nouveautés de cette version : $notes"; exit 1; }
rm -rf "$out"; mkdir -p "$out"

echo "→ Compilation de Sillon $version ($build)"
archive=".build/Sillon.xcarchive"
rm -rf "$archive" .build/export
xcodebuild archive -project Sillon.xcodeproj -scheme Sillon -configuration Release -derivedDataPath .build/xcode \
    -archivePath "$archive" MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" > .build/release.log 2>&1 \
    || { grep error: .build/release.log | sort -u; exit 1; }

profile="${NOTARY_PROFILE:-sillon}"
if security find-identity -v -p codesigning | grep -q "Developer ID Application.*(A6GX9BV832)"; then
    echo "→ Signature Developer ID"
    cat > .build/export.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>method</key><string>developer-id</string><key>teamID</key><string>A6GX9BV832</string><key>signingCertificate</key><string>Developer ID Application</string></dict></plist>
PLIST
    xcodebuild -exportArchive -archivePath "$archive" -exportPath .build/export -exportOptionsPlist .build/export.plist >> .build/release.log 2>&1 \
        || { grep error: .build/release.log | sort -u; exit 1; }
    app=".build/export/Sillon.app"
    echo "→ Notarisation"
    ditto -c -k --keepParent "$app" .build/notarisation.zip
    # Le statut fait foi, pas le code de sortie : un refus doit afficher ses raisons.
    xcrun notarytool submit .build/notarisation.zip --keychain-profile "$profile" --wait | tee .build/notarisation.log || true
    if ! grep -q "status: Accepted" .build/notarisation.log; then
        echo "✘ Apple a refusé l'app :"
        xcrun notarytool log "$(awk '/ id:/ { print $2; exit }' .build/notarisation.log)" --keychain-profile "$profile"
        exit 1
    fi
    xcrun stapler staple "$app"
    # Ce que dira macOS à quelqu'un qui télécharge l'app.
    spctl --assess --type execute --verbose=2 "$app"
else
    echo "⚠︎ Pas de certificat Developer ID : cette version ne s'ouvrira sans avertissement que sur ce Mac."
    app="$archive/Products/Applications/Sillon.app"
fi
codesign --verify --deep --strict "$app"

echo "→ Archive et flux"
ditto -c -k --sequesterRsrc --keepParent "$app" "$out/Sillon-$version.zip"
cp "$notes" "$out/Sillon-$version.md"
# macOS demande une fois l'accès à la clé « sillon » du trousseau.
.build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast --account sillon --embed-release-notes \
    --download-url-prefix "https://github.com/$repository/releases/download/v$version/" \
    --link "https://github.com/$repository" "$out"
rm "$out/Sillon-$version.md"
# Sans la bonne clé, generate_appcast avertit seulement, et l'app refuserait la mise à jour.
grep -q 'sparkle:edSignature=' "$out/appcast.xml" || { echo "✘ Flux non signé : rien à publier. Vérifie la clé « sillon » du trousseau."; rm -rf "$out"; exit 1; }

cat <<FIN

Prêt dans $out. Pour publier :
  git tag v$version && git push origin main v$version
  gh release create v$version $out/* --title "Sillon $version" --notes-file $notes
FIN
