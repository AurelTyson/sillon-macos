#!/bin/zsh
# Photographie Sillon dans plusieurs états, sur la discothèque de démonstration.
# Usage : scripts/capture.sh dossier scénario…
# Préfixe « sombre: » pour le mode sombre, suffixe « @Images » pour un onglet de l’éditeur.
set -uo pipefail
cd "${0:A:h}/.."
app="$PWD/.build/xcode/Build/Products/Debug/Sillon.app/Contents/MacOS/Sillon"
out="${1:A}"; shift
mkdir -p "$out"
for name in "$@"; do
    scenario="${name#sombre:}"
    style=Light; file="$scenario"
    tab=Tags
    [[ "$scenario" == *@* ]] && { tab="${scenario#*@}"; scenario="${scenario%@*}"; file="$scenario-${tab:l}"; }
    [[ "$name" == sombre:* ]] && { style=Dark; file="$file-sombre"; }
    # Chaque état a sa bibliothèque : ils peuvent tourner en même temps.
    library=".build/captures/$file"
    rm -rf "$library"; mkdir -p "$library"
    demo=(-demo "$PWD/.build/demo"); [[ "$scenario" == vide ]] && demo=()
    perl -e 'alarm 40; exec @ARGV' "$app" -capture "$out/$file.png" -scenario "$scenario" -style "$style" \
        -ongletEditeur "$tab" -libraryFolder "$PWD/$library" "${demo[@]}" -ApplePersistenceIgnoreState YES 2>/dev/null | grep Capture || echo "$file : échec" &
done
wait
