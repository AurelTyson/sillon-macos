#!/bin/zsh
# Rassemble les licences des paquets contenus dans l'app. macOS affiche Credits.rtf dans « À propos de Sillon ».
# À relancer quand un paquet change, après une compilation : scripts/licenses.sh
set -euo pipefail
cd "${0:A:h}/.."
checkouts=".build/xcode/SourcePackages/checkouts"
# Seulement ceux que l'app contient : le SDK MCP en télécharge d'autres, dont elle ne se sert pas.
packages=(Sparkle swift-sdk Yams swift-log swift-system swift-crypto)
{
    print "Sillon se sert des logiciels libres ci-dessous. Merci à leurs auteurs."
    for package in $packages; do
        print "\n\n———  $package  ———\n"
        cat $checkouts/$package/LICENSE*
        for notice in $checkouts/$package/NOTICE*(N); do print; cat $notice; done
    done
} | textutil -stdin -format txt -inputencoding UTF-8 -convert rtf -font Helvetica -fontsize 10 -output Sillon/Resources/Credits.rtf
echo "Licences de ${#packages} paquets dans Sillon/Resources/Credits.rtf"
