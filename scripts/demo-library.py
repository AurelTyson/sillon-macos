# /// script
# dependencies = ["lameenc", "mutagen", "numpy", "pillow"]
# ///
"""Discothèque de démonstration : uv run scripts/demo-library.py [dossier]

Artistes, albums, pochettes et musiques entièrement inventés et fabriqués par ce script.
Une partie est bien rangée, l'autre en désordre comme dans la vraie vie.
"""
import colorsys, io, math, pathlib, random, shutil, sys
import lameenc, numpy as np
from PIL import Image, ImageDraw, ImageFilter
from mutagen.id3 import ID3, TIT2, TPE1, TPE2, TALB, TRCK, TPOS, TCON, TDRC, COMM, USLT, APIC, TXXX, POPM, TCOM, TPUB, TBPM, TKEY, TCOP, PRIV, TSRC

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).parent.parent / ".build/demo")
if root.exists(): shutil.rmtree(root)
rate = 22050

ALBUMS = [
    # artiste, album, année, genre, label, teinte, motif, titres
    ("Nina Orsel", "Marée haute", 2021, "Pop", "Quai Nord", 0.52, "vagues",
     ["Écume", "Le Phare", "Sirène", "Été à Montréal", "Les Grandes Eaux", "Sel", "Dernier ferry"]),
    ("Les Volets Clos", "Rue des Tilleuls", 2018, "Chanson", "Atelier 12", 0.09, "soleil",
     ["Persiennes", "Café froid", "Madame Olga", "Le Troisième étage", "Dimanche", "Bal au 14"]),
    ("Kōbō Station", "Night Circuit", 2023, "Electronic", "Voltage Records", 0.80, "grille",
     ["Boot Sequence", "Neon Rain", "夜の回路", "Overclock", "Sleep Mode", "Kernel Panic", "Reboot", "Last Train Home"]),
    ("Trio Vesper", "Blue Hour Sessions", 1998, "Jazz", "Lanterne", 0.62, "cercles",
     ["Blue Hour", "Walking Rue Mouffetard", "Seven Steps Down", "Vesper", "Smoke & Brass"]),
    ("Grand Large", "Terres neuves", 2015, "Folk", "Quai Nord", 0.33, "montagnes",
     ["Cap Diamant", "La Route du sel", "Terres neuves", "Vent debout", "Aurore", "Le Retour"]),
    ("Mirador", "Signal perdu", 2009, "Rock", "Béton Brut", 0.99, "rayons",
     ["Antenne", "Signal perdu", "Zone blanche", "Larsen", "Fréquence fantôme", "Bruit rose"]),
]

def cover(hue, motif, title, artist, size=900):
    random.seed(title)
    def color(h, s, v): return tuple(int(c * 255) for c in colorsys.hsv_to_rgb(h % 1, s, v))
    dark, mid, light, accent = color(hue, .75, .22), color(hue, .7, .55), color(hue + .04, .35, .95), color(hue + .45, .65, .98)
    ys = np.linspace(0, 1, size)[:, None, None]
    base = (np.array(mid) * (1 - ys) + np.array(dark) * ys) * np.ones((size, size, 3))
    image = Image.fromarray(base.astype("uint8")); draw = ImageDraw.Draw(image, "RGBA")
    if motif == "vagues":
        draw.ellipse((size * .55, size * .14, size * .82, size * .41), fill=accent + (255,))
        for i in range(9):
            y0 = size * (.42 + i * .068)
            points = [(x, y0 + math.sin(x / size * math.pi * (3 + i * .4) + i) * size * .025) for x in range(0, size + 10, 10)]
            draw.polygon(points + [(size, size), (0, size)], fill=color(hue + i * .012, .75, .72 - i * .065) + (235,))
    elif motif == "soleil":
        for i in range(8, 0, -1):
            r = size * .055 * i; draw.ellipse((size * .5 - r, size * .42 - r, size * .5 + r, size * .42 + r), fill=color(hue - i * .008, .55 + i * .04, 1 - i * .07) + (255,))
        for i in range(12): draw.rectangle((0, size * (.64 + i * .03), size, size * (.64 + i * .03) + size * .014), fill=dark + (210,))
    elif motif == "grille":
        draw.rectangle((0, size * .55, size, size), fill=color(hue - .06, .9, .12) + (255,))
        for i in range(-14, 15): draw.line((size * .5 + i * size * .02, size * .55, size * .5 + i * size * .16, size), fill=accent + (220,), width=3)
        for i in range(10): y = size * (.55 + .45 * (i / 10) ** 2); draw.line((0, y, size, y), fill=accent + (220,), width=3)
        r = size * .2; draw.ellipse((size * .5 - r, size * .52 - 2 * r, size * .5 + r, size * .52), fill=light + (255,))
    elif motif == "cercles":
        for i in range(16):
            r = random.uniform(.05, .28) * size; x, y = random.uniform(0, 1) * size, random.uniform(.05, .8) * size
            draw.ellipse((x - r, y - r, x + r, y + r), fill=color(hue + random.uniform(-.08, .08), .5, random.uniform(.5, 1)) + (90,), outline=light + (120,), width=2)
    elif motif == "montagnes":
        draw.ellipse((size * .16, size * .12, size * .36, size * .32), fill=light + (255,))
        for i in range(5):
            y0 = size * (.38 + i * .12); points = [(0, size), (0, y0)]
            for x in range(0, size + 90, 90): points.append((x, y0 + random.uniform(-.09, .05) * size))
            draw.polygon(points + [(size, size)], fill=color(hue + .02 * i, .6, .66 - i * .12) + (255,))
    else:
        for i in range(0, 360, 12): draw.pieslice((-size * .5, -size * .4, size * 1.5, size * 1.6), i, i + 6, fill=color(hue, .85, .85) + (255,))
        r = size * .19; draw.ellipse((size * .5 - r, size * .6 - r, size * .5 + r, size * .6 + r), fill=dark + (255,))
    image = image.filter(ImageFilter.GaussianBlur(.6)); buffer = io.BytesIO(); image.save(buffer, "JPEG", quality=90)
    return buffer.getvalue()

SCALES = [[0, 3, 5, 7, 10], [0, 2, 4, 7, 9], [0, 2, 3, 7, 8]]
def music(seed, seconds, bpm):
    """Une petite boucle : basse, arpège et battement. Rien de fameux, mais ça se lit."""
    random.seed(seed); total = int(seconds * rate); out = np.zeros(total, dtype=np.float32)
    beat = 60 / bpm; scale = random.choice(SCALES); base = 110 * 2 ** (random.randint(0, 9) / 12)
    chords = [random.choice(scale[:4]) for _ in range(4)]
    def add(start, freq, length, volume, harmonics):
        i = int(start * rate); n = min(int(length * rate), total - i)
        if n <= 0: return
        t = np.arange(n) / rate; envelope = np.minimum(1, t * 90) * np.exp(-t * 3.2 / length)
        out[i:i + n] += volume * envelope * sum(np.sin(2 * np.pi * freq * h * t) / h ** 1.4 for h in harmonics)
    step, bar = 0, beat * 4
    while step * beat / 2 < seconds:
        start = step * beat / 2; chord = chords[int(start / bar) % 4]; intensity = .45 + .55 * math.sin(math.pi * min(1, start / seconds)) ** .6
        if step % 4 == 0: add(start, base / 2 * 2 ** (chord / 12), beat * 1.9, .30 * intensity, (1, 2, 3))
        if step % 8 == 0: add(start, 55, .22, .5 * intensity, (1,))
        add(start, base * 2 * 2 ** ((chord + random.choice(scale)) / 12), beat * .9, .16 * intensity, (1, 2, 4))
        step += 1
    fade = int(rate * 2); out[-fade:] *= np.linspace(1, 0, fade)
    return (np.clip(out * .8, -1, 1) * 30000).astype("<i2").tobytes()

def encode(path, seed, seconds, bpm, bitrate):
    encoder = lameenc.Encoder(); encoder.set_channels(1); encoder.set_in_sample_rate(rate); encoder.set_bit_rate(bitrate); encoder.set_quality(7); encoder.silence()
    path.parent.mkdir(parents=True, exist_ok=True); path.write_bytes(encoder.encode(music(seed, seconds, bpm)) + encoder.flush())

keys = ["Am", "C", "Dm", "G", "Em", "F", "Bm", "A"]
count = 0
for artist, album, year, genre, label, hue, motif, titles in ALBUMS:
    art = cover(hue, motif, album, artist)
    for number, title in enumerate(titles, 1):
        random.seed(album + title); seconds, bpm = random.uniform(95, 260), random.randint(78, 138)
        path = root / artist / f"{year} - {album}" / f"{number:02d} - {title.replace('/', '-')}.mp3"
        encode(path, title, seconds, bpm, 64); count += 1
        tag = ID3(); add = tag.add
        add(TIT2(3, title)); add(TPE1(3, artist)); add(TPE2(3, artist)); add(TALB(3, album)); add(TRCK(3, f"{number}/{len(titles)}"))
        add(TCON(3, genre)); add(TDRC(3, str(year))); add(TPUB(3, label)); add(TBPM(3, str(bpm))); add(TKEY(3, random.choice(keys)))
        add(TCOM(3, artist)); add(TPOS(3, "1/1")); add(TCOP(3, f"{year} {label}")); add(APIC(3, "image/jpeg", 3, "", art))
        add(TSRC(3, f"FRQ0{year % 100:02d}{count:05d}"))
        if random.random() < .6: add(POPM("Windows Media Player 9 Series", random.choice([128, 196, 196, 255])))
        if number == 1: add(USLT(3, "fra", "", f"{title}, premier couplet\nPosé là pour l’exemple\n\nEt puis le refrain\nQui revient, qui revient")); add(TXXX(3, "CATALOGNUMBER", f"{label[:3].upper()}-{year}")); add(TXXX(3, "Studio", "La Grange")); add(COMM(3, "fra", "", "Édition de démonstration"))
        tag.save(path, v2_version=4 if hue > .5 else 3)

# Le dossier en vrac : noms bavards, champs absents, accents cassés, doublons.
messy = root / "À ranger"
def loose(name, tags, seconds=None, art=None):
    global count
    random.seed(name); path = messy / name; encode(path, tags.get("_seed", name), seconds or random.uniform(90, 240), random.randint(80, 130), 64); count += 1
    tag = ID3()
    for frame, kind in (("t", TIT2), ("a", TPE1), ("al", TALB), ("n", TRCK), ("g", TCON), ("d", TDRC)):
        if frame in tags: tag.add(kind(3, tags[frame]))
    if "c" in tags: tag.add(COMM(3, "eng", "", tags["c"])); tag.add(PRIV("telechargeur.exemple", b"\1\2\3\4"))
    if art: tag.add(APIC(3, "image/jpeg", 3, "", art))
    if len(tag): tag.save(path)
for n, title in enumerate(["Demain matin", "La Gare", "Rien ne presse", "Aux abris", "Contre-jour"], 1):
    loose(f"{n:02d} - Paul Verneuil - {title}.mp3", {})
loose("mirador_-_antenne_(live).mp3", {"t": "ANTENNE (LIVE)", "a": "MIRADOR", "c": "Téléchargé sur exemple.fr"})
loose("mirador_-_larsen_(live).mp3", {"t": "LARSEN (LIVE)", "a": "MIRADOR", "c": "Téléchargé sur exemple.fr"})
loose("track07.mp3", {"t": "L’Ã©tÃ© indigo", "a": "Les  Volets Clos", "g": "chanson"})
loose("track08.mp3", {"t": "ForÃªt", "a": "Les Volets Clos ", "g": "Chanson"})
loose("orsel feat quai.mp3", {"t": "Duo pour un hiver", "a": "Nina Orsel feat. Paul Verneuil", "al": "Marée haute"})
random.seed("Marée haute" + "Écume"); same = random.uniform(95, 260)
loose("Ecume (copie).mp3", {"t": "Écume", "a": "Nina Orsel", "_seed": "Écume"}, same)
print(f"{count} morceaux dans {root}")
