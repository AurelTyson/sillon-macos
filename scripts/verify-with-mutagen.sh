#!/bin/zsh
# Écrit des tags avec Sillon, puis les fait relire par mutagen : un regard extérieur sur ce qu'on écrit.
set -e
cd "$(dirname "$0")/.."
swift build --package-path TagKit --product tagtool 2>&1 | tail -1
tool=TagKit/.build/debug/tagtool
work=$(mktemp -d)
trap 'rm -rf $work' EXIT
sips -s format jpeg -z 300 300 /System/Library/CoreServices/DefaultDesktop.heic --out $work/pochette.jpg >/dev/null 2>&1 || true
for file in TagKit/Tests/TagKitTests/Fixtures/*; do
    for version in --v23 --v24; do
        copy=$work/${version#--}-${file:t}
        cp $file $copy
        $tool ecrire $copy $version titre="Œuvre d’été 日本" artiste="Nina Orsel; Le Quai" album="Marée haute" piste=7 pistes=12 \
            disque=2 disques=3 date=2024-06-21 genre="Pop; Folk" commentaire="Ligne 1" paroles="La la" bpm=121 note=5 \
            compilation=1 compositeur="A. Tison" Perso="valeur libre" $([[ -f $work/pochette.jpg ]] && echo pochette=$work/pochette.jpg) >/dev/null
    done
done
uv run --quiet --with mutagen python - $work <<'PY'
import pathlib, sys
from mutagen import File
from mutagen.id3 import ID3
bad = 0
def check(name, what, got, wanted):
    global bad
    if got != wanted: bad += 1; print(f"✘ {name} : {what} = {got!r}, attendu {wanted!r}")
paths = [p for p in sorted(pathlib.Path(sys.argv[1]).iterdir()) if p.name != "pochette.jpg"]
for path in paths:
    audio = File(path); tags = audio.tags; kind = type(audio).__name__; name = path.name
    first = lambda key: (tags.get(key) or [None])[0]
    if kind == "FLAC":
        check(name, "titre", first("title"), "Œuvre d’été 日本"); check(name, "artistes", tags["artist"], ["Nina Orsel", "Le Quai"])
        check(name, "piste", (first("tracknumber"), first("tracktotal")), ("7", "12")); check(name, "libre", first("Perso"), "valeur libre")
        check(name, "images", [p.mime for p in audio.pictures], ["image/jpeg"])
    elif kind == "MP4":
        check(name, "titre", first("\xa9nam"), "Œuvre d’été 日本"); check(name, "artistes", tags["\xa9ART"], ["Nina Orsel", "Le Quai"])
        check(name, "piste", first("trkn"), (7, 12)); check(name, "disque", first("disk"), (2, 3)); check(name, "bpm", first("tmpo"), 121)
        check(name, "compilation", tags["cpil"], True); check(name, "libre", bytes(first("----:com.apple.iTunes:Perso")), b"valeur libre")
        check(name, "images", len(tags["covr"]), 1)
    else:
        v4 = name.startswith("v24"); check(name, "version", tags.version[1], 4 if v4 else 3)
        raw = ID3(path, translate=False) if kind == "MP3" else tags
        check(name, "titre", str(tags["TIT2"]), "Œuvre d’été 日本")
        check(name, "artistes", list(tags["TPE1"].text), ["Nina Orsel", "Le Quai"] if v4 else ["Nina Orsel; Le Quai"])
        check(name, "piste", str(tags["TRCK"]), "7/12"); check(name, "disque", str(tags["TPOS"]), "2/3")
        check(name, "date", str(tags["TDRC"]), "2024-06-21"); check(name, "libre", str(tags["TXXX:Perso"]), "valeur libre")
        check(name, "note", tags.getall("POPM")[0].rating, 255); check(name, "paroles", str(tags.getall("USLT")[0]), "La la")
        check(name, "commentaire", [c.text[0] for c in tags.getall("COMM") if not c.desc], ["Ligne 1"])
        check(name, "images", len(tags.getall("APIC")), 1)
        if "complet" in name:
            check(name, "chapitre", str(tags["CHAP:chp0"].sub_frames["TIT2"])[:10], "Chapitre é"); check(name, "privé", tags.getall("PRIV")[0].data, b"\x00\x01\x02prive")
print(f"{len(paths)} fichiers relus par mutagen, {bad} écart(s)")
sys.exit(bad > 0)
PY
