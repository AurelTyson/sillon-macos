# /// script
# dependencies = ["mcp>=2", "mutagen"]
# ///
"""Essaie le serveur MCP de Sillon comme le ferait un assistant : uv run scripts/test-mcp.py [Sillon.app]

Lance la vraie app avec « --mcp » sur une copie de la discothèque de démonstration, et lui parle avec le SDK Python officiel :
un autre code que le nôtre lit nos réponses, et mutagen relit les fichiers écrits.
"""
import asyncio, json, pathlib, re, shutil, sys, time
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client
from mutagen.id3 import ID3

root = pathlib.Path(__file__).resolve().parent.parent
app = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else root / ".build/xcode/Build/Products/Debug/Sillon.app")
work = root / ".build/essai-mcp"
demo = root / ".build/demo"
if not demo.exists(): sys.exit("Il manque la discothèque de démonstration : uv run scripts/demo-library.py")
shutil.rmtree(work, ignore_errors=True)
shutil.copytree(demo, work / "Musique")
library = work / "Bibliothèque" / "library.json"
library.parent.mkdir()
library.write_text(json.dumps({
    "tracks": [], "playlists": [], "smartPlaylists": [], "recipes": [], "ignoredPaths": [], "folders": [(work / "Musique").as_uri() + "/"],
}))
before = library.read_bytes()
bad = 0

def check(what, passed, detail=""):
    global bad
    bad += not passed
    print(f"{'✔' if passed else '✘'} {what}{'' if passed else f' : {detail}'}")

def arguments(language):
    return ["-libraryFolder", str(library.parent), "-AppleLanguages", f"({language})", "--mcp"]

async def english():
    program = StdioServerParameters(command=str(app / "Contents/MacOS/Sillon"), args=arguments("en"))
    async with stdio_client(program) as streams, ClientSession(*streams) as session:
        hello = await session.initialize()
        texts = [hello.instructions, *(json.dumps(tool.model_dump(mode="json"), ensure_ascii=False) for tool in (await session.list_tools()).tools)]
        left = [text for text in texts if re.search(r"[«»À-ÖØ-öø-ÿ]| (les|des|une|dans) ", text)]
        check("En anglais, il ne reste pas de français", "Start with search_library" in texts[0] and not left, left)
        result = await session.call_tool("read_tags", {"paths": ["/etc/hosts"]})
        check("Les erreurs aussi sont en anglais", "Not in Sillon's library" in result.content[0].text, result.content[0].text)

async def main():
    program = StdioServerParameters(command=str(app / "Contents/MacOS/Sillon"), args=arguments("fr"))
    start = time.time()
    async with stdio_client(program) as streams, ClientSession(*streams) as session:
        hello = await session.initialize()
        check(f"Connecté à {hello.server_info.title} {hello.server_info.version}, protocole {hello.protocol_version}, en {time.time() - start:.1f} s", True)
        tools = (await session.list_tools()).tools
        check(f"{len(tools)} outils : {', '.join(tool.name for tool in tools)}", len(tools) == 7)

        async def call(tool, **arguments):
            result = await session.call_tool(tool, arguments)
            return result.structured_content, result.is_error, result.content[0].text if result.content else ""

        found, failed, text = await call("search_library", query="marée haute")
        check(f"{found['total']} morceaux trouvés pour « marée haute »", not failed and found["total"] > 0, text)
        check("Le texte dit la même chose que les données", json.loads(text) == found)
        path = found["tracks"][0]["path"]
        size = pathlib.Path(path).stat().st_mtime_ns

        change = [{"paths": [path], "fields": {"genre": "Essai é 日本", "rating": 5}}]
        preview, failed, text = await call("edit_tags", changes=change)
        check("L'aperçu n'écrit rien", not failed and not preview["applied"] and pathlib.Path(path).stat().st_mtime_ns == size, text)
        written, failed, text = await call("edit_tags", changes=change, apply=True)
        check("L'écriture est relue par mutagen", not failed and str(ID3(path)["TCON"]) == "Essai é 日本", text)

        genre = written["changes"][0]["fields"]["genre"]["before"]
        await call("edit_tags", changes=[{"paths": [path], "fields": {"genre": genre}}], apply=True)
        check("L'ancienne valeur se remet", str(ID3(path).get("TCON", "")) == genre, ID3(path).get("TCON"))

        _, failed, text = await call("read_tags", paths=["/etc/hosts"])
        check("Un fichier hors de la bibliothèque est refusé", failed, text)
        _, failed, text = await call("edit_tags", changes="n'importe quoi")
        check("Une demande mal formée ne fait pas tomber le serveur", failed, text)
        made, failed, text = await call("create_playlist", name="Essai", paths=[track["path"] for track in found["tracks"]])
        check("La playlist est sur le disque", not failed and pathlib.Path(made["path"]).read_text().startswith("#EXTM3U"), text)
        check("La bibliothèque de l'app n'est pas touchée", library.read_bytes() == before)

asyncio.run(asyncio.wait_for(main(), 60))
asyncio.run(asyncio.wait_for(english(), 30))
shutil.rmtree(work)
sys.exit(bad > 0)
