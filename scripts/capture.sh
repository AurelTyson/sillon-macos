#!/bin/zsh
# Photographie Sillon dans plusieurs états, sur la discothèque de démonstration.
# Usage : scripts/capture.sh dossier scénario…
# Préfixe « sombre: » pour le mode sombre, suffixe « @Images » pour un onglet de l’éditeur.
# LANGUE=en scripts/capture.sh … pour l'anglais.
set -uo pipefail
cd "${0:A:h}/.."
app="$PWD/.build/xcode/Build/Products/Debug/Sillon.app/Contents/MacOS/Sillon"
out="${1:A}"; shift
language="${LANGUE:-fr}"
mkdir -p "$out"

# « ranger » part d'une copie de la discothèque en vrac, « baladeur » d'une carte FAT32 (image disque) montée le temps des captures.
image="$PWD/.build/captures/carte.dmg"; card=/Volumes/BALADEUR
mess_up() {
    rm -rf "$1"; mkdir -p "$1/Téléchargements" "$1/Clé USB"
    local n=0 track
    for track in .build/demo/**/*(.); do
        n=$((n + 1)); local folder="Téléchargements"; ((n % 3 == 0)) && folder="Clé USB"
        cp "$track" "$1/$folder/${(l:3::0:)n}_${${track:t}// /_}"
    done
}
if [[ "$*" == *baladeur* ]]; then
    [[ -d "$card" ]] && { echo "Un volume BALADEUR est déjà monté."; exit 1; }
    mkdir -p "${image:h}"; rm -f "$image"
    hdiutil create -quiet -size 256m -fs "MS-DOS FAT32" -volname BALADEUR "$image"
    hdiutil attach -quiet -noautoopen "$image"
    trap 'hdiutil detach -quiet -force "$card"' EXIT
fi
for name in "$@"; do
    scenario="${name#sombre:}"
    style=Light; file="$scenario"
    tab=Tags
    [[ "$scenario" == *@* ]] && { tab="${scenario#*@}"; scenario="${scenario%@*}"; file="$scenario-${tab:l}"; }
    [[ "$name" == sombre:* ]] && { style=Dark; file="$file-sombre"; }
    # Chaque état a sa bibliothèque : ils peuvent tourner en même temps.
    library=".build/captures/$file"
    rm -rf "$library"; mkdir -p "$library"
    demo=(-demo "$PWD/.build/demo"); [[ "$scenario" == vide || "$scenario" == didacticiel* ]] && demo=()
    [[ "$scenario" == ranger* ]] && { mess_up "$library-vrac/Musique"; demo=(-demo "$PWD/$library-vrac/Musique"); }
    perl -e 'alarm 40; exec @ARGV' "$app" -capture "$out/$file.png" -scenario "$scenario" -style "$style" \
        -ongletEditeur "$tab" -ongletReglages "$tab" -libraryFolder "$PWD/$library" "${demo[@]}" \
        -AppleLanguages "($language)" -AppleLocale "${${language/en/en_US}/fr/fr_FR}" -ApplePersistenceIgnoreState YES 2>/dev/null | grep Capture || echo "$file : échec" &
done
wait
