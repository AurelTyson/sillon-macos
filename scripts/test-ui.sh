#!/bin/zsh
# Fait vivre la vraie app, sur des copies de la discothèque de démonstration, pour attraper ce que les tests ne voient pas :
# une vue qui arrête l'app en se dessinant. Deux copies parcourent les rubriques en enregistrant, quatre ouvrent
# les feuilles et les fenêtres, une par onglet de l'éditeur, dont une en anglais, et une choisit chaque ligne de la
# barre latérale. Une à deux minutes selon la charge du Mac, son coupé.
#
#   scripts/test-ui.sh [app]
set -uo pipefail
cd "${0:A:h}/.."
app="${1:-.build/xcode/Build/Products/Debug/Sillon.app}/Contents/MacOS/Sillon"
work=".build/epreuve"
[[ -d .build/demo ]] || { echo "Fabrique d'abord la discothèque de démonstration : uv run scripts/demo-library.py"; exit 1; }
rm -rf "$work"

# nom, scénario, onglet de l'éditeur, volet des réglages, langue
runs=(
    "barre-laterale epreuve-barre Tags writing fr"
    "rubriques-1 epreuve Tags writing fr"
    "rubriques-2 epreuve Images writing fr"
    "fenetres-tags epreuve-fenetres Tags writing fr"
    "fenetres-images epreuve-fenetres Images assistant fr"
    "fenetres-paroles epreuve-fenetres Paroles updates en"
    "fenetres-fichier epreuve-fenetres Fichier assistant fr"
)
for run in $runs; do
    read -r name scenario tab pane language <<< "$run"
    mkdir -p "$work/$name/bibliotheque"
    cp -cR .build/demo "$work/$name/musique"
    perl -e 'alarm 180; exec @ARGV' "$app" -capture "$PWD/$work/$name/fin.png" -scenario "$scenario" -style Light \
        -libraryFolder "$PWD/$work/$name/bibliotheque" -demo "$PWD/$work/$name/musique" \
        -ongletEditeur "$tab" -ongletReglages "$pane" -volume '<real>0</real>' \
        -AppleLanguages "($language)" -AppleLocale "${${language/en/en_US}/fr/fr_FR}" -ApplePersistenceIgnoreState YES \
        > "$work/$name/journal.txt" 2>&1 &
done
wait

failures=0
for run in $runs; do
    name="${run%% *}"; log="$work/$name/journal.txt"
    if grep -q "Épreuve : 0 morceaux en attente, 0 échecs" "$log" && ! grep -qE "Fatal|au lieu de|pas ouverte" "$log"; then
        echo "✔ $name : $(grep -c '^Étape' "$log") étapes"
    else
        echo "✘ $name :"; grep -E 'Fatal|Épreuve' "$log"; grep '^Étape' "$log" | tail -1
        failures=1
    fi
done
exit $failures
