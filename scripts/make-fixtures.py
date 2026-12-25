# /// script
# dependencies = ["lameenc", "mutagen", "numpy", "pillow"]
# ///
"""Fabrique les fichiers audio des tests : uv run scripts/make-fixtures.py

Des sons d'une seconde, dans chaque format, dont les tags sont écrits par mutagen :
Sillon est ainsi vérifié contre un autre logiciel que lui-même.
"""
import io, pathlib, struct, subprocess, wave
import lameenc, numpy as np
from PIL import Image
from mutagen.id3 import (ID3, TIT2, TPE1, TALB, TRCK, TPOS, TCON, TDRC, TYER, TDAT, COMM, USLT, APIC, TXXX, POPM,
                         PRIV, WOAR, CHAP, CTOC, CTOCFlags, TOWN, TSSE, TCMP)
from mutagen.flac import FLAC, Picture
from mutagen.mp4 import MP4, MP4Cover, MP4FreeForm

out = pathlib.Path(__file__).parent.parent / "TagKit/Tests/TagKitTests/Fixtures"
out.mkdir(parents=True, exist_ok=True)
rate = 44100
t = np.arange(rate) / rate
sound = np.stack([np.sin(2 * np.pi * 440 * t), np.sin(2 * np.pi * 554 * t)], axis=1)
pcm = (sound * 9000).astype("<i2").tobytes()

def cover(color, size=64, kind="JPEG"):
    buffer = io.BytesIO()
    Image.new("RGB", (size, size), color).save(buffer, kind)
    return buffer.getvalue()

def mp3(name, vbr=False):
    encoder = lameenc.Encoder()
    encoder.set_channels(2); encoder.set_in_sample_rate(rate); encoder.set_quality(7); encoder.silence()
    if vbr: encoder.set_vbr(4); encoder.set_vbr_quality(4)
    else: encoder.set_bit_rate(64)
    path = out / name
    path.write_bytes(encoder.encode(pcm) + encoder.flush())
    return path

mp3("nu.mp3")
path = mp3("complet-v24.mp3", vbr=True)
tag = ID3()
tag.add(TIT2(encoding=3, text="Été à Montréal")); tag.add(TPE1(encoding=3, text=["Nina Orsel", "Le Quai"]))
tag.add(TALB(encoding=3, text="Marée haute")); tag.add(TRCK(encoding=3, text="3/12")); tag.add(TPOS(encoding=3, text="1/2"))
tag.add(TCON(encoding=3, text=["Pop", "Chanson"])); tag.add(TDRC(encoding=3, text="2021-05-14"))
tag.add(COMM(encoding=3, lang="fra", desc="", text="Un commentaire")); tag.add(COMM(encoding=0, lang="eng", desc="iTunNORM", text="0000"))
tag.add(USLT(encoding=3, lang="fra", desc="", text="Première ligne\nDeuxième ligne"))
tag.add(APIC(encoding=3, mime="image/jpeg", type=3, desc="Face", data=cover("teal")))
tag.add(APIC(encoding=3, mime="image/png", type=4, desc="", data=cover("orange", 32, "PNG")))
tag.add(TXXX(encoding=3, desc="CATALOGNUMBER", text="CAT-001")); tag.add(TXXX(encoding=3, desc="Humeur du jour", text="Joyeuse"))
tag.add(TOWN(encoding=3, text="Aurélien")); tag.add(POPM(email="quelquun@exemple.fr", rating=196, count=42))
tag.add(PRIV(owner="exemple.fr", data=b"\x00\x01\x02prive")); tag.add(WOAR("https://exemple.fr/nina"))
tag.add(CHAP(element_id="chp0", start_time=0, end_time=500, start_offset=0xFFFFFFFF, end_offset=0xFFFFFFFF, sub_frames=[TIT2(encoding=3, text="Chapitre é " + "x" * 150)]))
tag.add(CTOC(element_id="toc", flags=CTOCFlags.TOP_LEVEL | CTOCFlags.ORDERED, child_element_ids=["chp0"], sub_frames=[]))
tag.save(path, v2_version=4)

path = mp3("ancien-v23.mp3")
tag = ID3()
tag.add(TIT2(encoding=1, text="Кино ночью")); tag.add(TPE1(encoding=0, text="Björk Åse")); tag.add(TCON(encoding=0, text="(17)"))
tag.add(TYER(encoding=0, text="1998")); tag.add(TDAT(encoding=0, text="2503")); tag.add(TRCK(encoding=0, text="07")); tag.add(TCMP(encoding=0, text="1"))
tag.save(path, v2_version=3, v1=2)

# ID3v2.2 écrit à la main : trois lettres par cadre, comme les premiers iTunes.
def frame22(name, body): return name.encode() + struct.pack(">I", len(body))[1:] + body
body = frame22("TT2", b"\x00Vieux titre\x00") + frame22("TP1", b"\x00Vieil artiste\x00") + frame22("TRK", b"\x002/9\x00")
body += frame22("PIC", b"\x00JPG\x03\x00" + cover("navy"))
size = len(body)
header = b"ID3\x02\x00\x00" + bytes([(size >> 21) & 127, (size >> 14) & 127, (size >> 7) & 127, size & 127])
raw = (out / "nu.mp3").read_bytes()
(out / "antique-v22.mp3").write_bytes(header + body + raw)

# ID3v1 seul, latin-1.
v1 = b"TAG" + b"Seulement v1".ljust(30, b"\0") + "Édith".encode("latin-1").ljust(30, b"\0") + b"Album".ljust(30, b"\0") + b"1977" + b"Note".ljust(28, b"\0") + b"\0\x05" + bytes([8])
(out / "v1-seul.mp3").write_bytes(raw + v1)

source = out / "son.wav"
with wave.open(str(source), "wb") as file:
    file.setnchannels(2); file.setsampwidth(2); file.setframerate(rate); file.writeframes(pcm)
def convert(name, *arguments): subprocess.run(["afconvert", *arguments, str(source), str(out / name)], check=True)
convert("son.aiff", "-f", "AIFF", "-d", "BEI16")
convert("son.flac", "-f", "flac", "-d", "flac")
convert("son.m4a", "-f", "m4af", "-d", "aac", "-b", "64000")
convert("sans-perte.m4a", "-f", "m4af", "-d", "alac")

flac = FLAC(out / "son.flac")
flac["title"] = "Écume"; flac["artist"] = ["Nina Orsel", "Le Quai"]; flac["tracknumber"] = "4"; flac["tracktotal"] = "10"
flac["date"] = "2020"; flac["humeur"] = "calme"
picture = Picture(); picture.type = 3; picture.mime = "image/jpeg"; picture.data = cover("purple"); picture.width = picture.height = 64; picture.depth = 24
flac.add_picture(picture); flac.save()

m4a = MP4(out / "son.m4a")
m4a["\xa9nam"] = "Sirène"; m4a["\xa9ART"] = "Nina Orsel"; m4a["trkn"] = [(5, 11)]; m4a["disk"] = [(1, 0)]; m4a["tmpo"] = [98]; m4a["cpil"] = True
m4a["stik"] = [1]; m4a["----:com.apple.iTunes:ISRC"] = [MP4FreeForm(b"FRXXX2100001")]; m4a["----:com.exemple:Perso"] = [MP4FreeForm(b"valeur")]
m4a["covr"] = [MP4Cover(cover("crimson"), imageformat=MP4Cover.FORMAT_JPEG)]
m4a.save()

# Un M4A dont `moov` précède l'audio, sans place libre : le cas où il faut corriger les adresses des échantillons.
data = (out / "son.m4a").read_bytes()
atoms, offset = {}, 0
while offset < len(data):
    size, name = struct.unpack(">I4s", data[offset:offset + 8]); atoms.setdefault(name, (offset, size)); offset += size
moov = bytearray(data[atoms[b"moov"][0]:][:atoms[b"moov"][1]]); mdat = data[atoms[b"mdat"][0]:][:atoms[b"mdat"][1]]; ftyp = data[:atoms[b"ftyp"][1]]
shift = len(ftyp) + len(moov) - atoms[b"mdat"][0]
position = moov.find(b"stco") + 4
count = struct.unpack(">I", moov[position + 4:position + 8])[0]
for i in range(count):
    at = position + 8 + i * 4
    moov[at:at + 4] = struct.pack(">I", struct.unpack(">I", moov[at:at + 4])[0] + shift)
(out / "moov-devant.m4a").write_bytes(ftyp + bytes(moov) + mdat)
print("\n".join(f"{p.name}: {p.stat().st_size}" for p in sorted(out.iterdir())))
