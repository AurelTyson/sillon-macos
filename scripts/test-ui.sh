#!/bin/zsh
# Reconnaît, applique, enregistre et fait défiler dans toutes les rubriques, sur trois copies de la discothèque de démonstration.
# Attrape ce que les tests ne voient pas : une vue qui arrête l'app en se dessinant.
#
#   scripts/test-ui.sh [app]
set -uo pipefail
cd "${0:A:h}/.."
app="${1:-.build/xcode/Build/Products/Debug/Sillon.app}/Contents/MacOS/Sillon"
work=".build/epreuve"
[[ -d .build/demo ]] || { echo "Fabrique d'abord la discothèque de démonstration : uv run scripts/demo-library.py"; exit 1; }
rm -rf "$work"
for copy in 1 2 3; do
    mkdir -p "$work/$copy/bibliotheque"
    cp -cR .build/demo "$work/$copy/musique"
    perl -e 'alarm 85; exec @ARGV' "$app" -capture "$PWD/$work/$copy/fin.png" -scenario epreuve -style Light \
        -libraryFolder "$PWD/$work/$copy/bibliotheque" -demo "$PWD/$work/$copy/musique" \
        -AppleLanguages "(fr)" -AppleLocale fr_FR -ApplePersistenceIgnoreState YES > "$work/$copy/journal.txt" 2>&1 &
done
wait
failures=0
for copy in 1 2 3; do
    if grep -q "Épreuve : 0 morceaux en attente, 0 échecs" "$work/$copy/journal.txt"; then
        echo "✔ Copie $copy : $(grep -o '[0-9]* morceaux reconnus' "$work/$copy/journal.txt"), toutes les rubriques parcourues"
    else
        echo "✘ Copie $copy :"; grep -E 'Fatal|Épreuve' "$work/$copy/journal.txt"; grep Étape "$work/$copy/journal.txt" | tail -1
        failures=1
    fi
done
exit $failures
