import Foundation
import Testing
@testable import TagKit

@Suite("Traitement par lot")
struct BatchTests {
    private func item(_ path: String = "/Musique/Album/01 - titre.mp3", _ values: [TagField: String] = [:]) -> BatchItem {
        var tags = AudioTags()
        for (field, value) in values { tags[field] = value }
        return BatchItem(id: UUID(), tags: tags, url: URL(filePath: path))
    }

    @Test("Retrouver les champs dans un nom de fichier", arguments: [
        ("{piste} - {artiste} - {titre}", "/M/03 - Nina Orsel - Écume.mp3", [TagField.trackNumber: "3", .artist: "Nina Orsel", .title: "Écume"]),
        ("{artiste}/{annee} - {album}/{piste} {titre}", "/M/Nina/2021 - Marée/07 Le Phare.mp3",
         [.artist: "Nina", .date: "2021", .album: "Marée", .trackNumber: "7", .title: "Le Phare"]),
        ("{piste}. {titre}", "/M/12._Deux_mots.mp3", [.trackNumber: "12", .title: "Deux_mots"]),
        ("{ignorer} - {titre}", "/M/xyz - Bon titre.mp3", [.title: "Bon titre"]),
    ])
    func fileNameToTags(pattern: String, path: String, expected: [TagField: String]) {
        let stem = URL(filePath: path).deletingPathExtension().path(percentEncoded: false)
        #expect(NamePattern(pattern).match(stem) == expected)
    }

    @Test("Un nom qui ne suit pas le modèle ne change rien")
    func noMatch() {
        let before = item("/M/n'importe quoi.mp3", [.title: "Garde-moi"])
        #expect(BatchEngine().run([.readFileName(pattern: "{piste} - {artiste} - {titre}")], on: [before]) == [before])
    }

    @Test("Renommer d'après les tags, sans caractère interdit ni doublon")
    func rename() {
        let values: [TagField: String] = [.title: "AC/DC : live", .artist: "Nina", .trackNumber: "3", .album: ".Caché"]
        let result = BatchEngine().run(
            [.rename(pattern: "{album}/{piste} - {titre}")],
            on: [item("/M/a.mp3", values), item("/M/b.mp3", values), item("/M/c.flac", values)]
        )
        #expect(result.map { $0.url.path(percentEncoded: false) } == [
            "/M/Caché/03 - AC-DC - live.mp3", "/M/Caché/03 - AC-DC - live (2).mp3", "/M/Caché/03 - AC-DC - live.flac",
        ])
    }

    @Test("Un modèle vide ou sans valeur ne renomme pas")
    func emptyRename() {
        let before = item("/M/a.mp3")
        #expect(BatchEngine().run([.rename(pattern: "{titre}")], on: [before]) == [before])
        #expect(NamePattern("{truc} {titre}").unknownTokens == ["truc"])
        #expect(NamePattern("{piste:3}").text(for: item("/a.mp3", [.trackNumber: "7"]).tags, fileName: "") == "007")
    }

    @Test("Rechercher et remplacer")
    func replace() {
        let before = item("/M/a.mp3", [.title: "Chanson (Remastered 2011)", .artist: "remastered band"])
        let regex = BatchOperation.replace(fields: [.title], find: #"\s*\(remastered (\d+)\)"#, with: " [$1]", isRegex: true, matchesCase: false)
        #expect(BatchEngine().run([regex], on: [before])[0].tags[.title] == "Chanson [2011]")
        let plain = BatchOperation.replace(fields: [], find: "Remastered", with: "$1", isRegex: false, matchesCase: true)
        let result = BatchEngine().run([plain], on: [before])[0].tags
        #expect(result[.title] == "Chanson ($1 2011)")
        #expect(result[.artist] == "remastered band")
        #expect(BatchEngine.expression("(", isRegex: true, matchesCase: false) == nil)
    }

    @Test("Casse", arguments: [
        (LetterCase.title, "l'été À la PLAGE (don't stop)", "L'Été À La Plage (Don't Stop)"),
        (.sentence, "« LE GRAND BLEU »", "« Le grand bleu »"),
        (.upper, "œuvre", "ŒUVRE"), (.lower, "ÉTÉ", "été"), (.title, "2nd avenue", "2nd Avenue"),
    ])
    func letterCase(style: LetterCase, text: String, expected: String) {
        #expect(style.apply(text) == expected)
    }

    @Test("Numéroter en repartant à chaque album")
    func numbering() {
        let items = [item("/M/a.mp3", [.album: "A"]), item("/M/b.mp3", [.album: "A"]), item("/M/c.mp3", [.album: "B"])]
        let perAlbum = BatchEngine().run([.number(start: 1, digits: 2, setsTotal: true, restartsPerAlbum: true)], on: items)
        #expect(perAlbum.map { $0.tags[.trackNumber] } == ["01", "02", "01"])
        #expect(perAlbum.map { $0.tags[.trackTotal] } == ["2", "2", "1"])
        let all = BatchEngine().run([.number(start: 5, digits: 1, setsTotal: false, restartsPerAlbum: false)], on: items)
        #expect(all.map { $0.tags[.trackNumber] } == ["5", "6", "7"])
    }

    @Test("Nettoyage")
    func cleanup() {
        var options = CleanupOptions()
        options.replacesUnderscores = true
        options.movesFeaturing = true
        options.stripsLeadingZeros = true
        let before = item("/M/a.mp3", [.title: "  LâÃ©tÃ©  Ã  la_mer ", .artist: "Nina Orsel feat. Le Quai", .trackNumber: "04"])
        var broken = before
        broken.tags[.title] = "  Ã‰tÃ©   Ã\u{A0} la_mer "
        let tags = BatchEngine().run([.cleanup(options)], on: [broken])[0].tags
        #expect(tags[.title] == "Été à la mer (feat. Le Quai)")
        #expect(tags[.artist] == "Nina Orsel")
        #expect(tags[.trackNumber] == "4")
        // Un texte sain qui contient « Â » ou « à » reste tel quel.
        #expect(TextCleaner.repairAccents("ÂGE D’OR à voir") == "ÂGE D’OR à voir")
    }

    @Test("Champ composé d'autres champs, copie et échange")
    func setAndSwap() {
        let before = item("/M/a.mp3", [.title: "Nina", .artist: "Écume", .date: "2021-05-14"])
        let result = BatchEngine().run(
            [.swap(.title, .artist), .set(field: .album, value: "{artiste} ({annee})"), .copy(from: .artist, to: .albumArtist)],
            on: [before]
        )[0].tags
        #expect(result[.title] == "Écume")
        #expect(result[.album] == "Nina (2021)")
        #expect(result[.albumArtist] == "Nina")
    }
}

@Suite("Listes M3U")
struct M3UTests {
    private let folder = URL(filePath: "/Users/moi/Musique/Listes", directoryHint: .isDirectory)
    private var playlist: M3U {
        M3U(name: "Été", entries: [
            .init(url: URL(filePath: "/Users/moi/Musique/Nina/Écume.mp3"), title: "Écume", artist: "Nina", duration: 200.6),
            .init(url: URL(filePath: "/Volumes/Clé/x.mp3"), title: "Loin", duration: 10),
        ])
    }

    @Test("Chemins relatifs, titres et durées")
    func render() {
        let text = String(decoding: playlist.rendered(in: folder, options: .init()), as: UTF8.self)
        #expect(text == """
        #EXTM3U
        #PLAYLIST:Été
        #EXTINF:201,Nina - Écume
        ../Nina/Écume.mp3
        #EXTINF:10,Loin
        /Volumes/Clé/x.mp3

        """)
    }

    @Test("Variante pour Windows en Latin-1")
    func windows() {
        let data = playlist.rendered(in: folder, options: .init(format: .m3u, isExtended: false, forWindows: true))
        #expect(String(data: data, encoding: .isoLatin1)?.hasPrefix("..\\Nina\\Écume.mp3\r\n") == true)
    }

    @Test("Avec une marque, l'UTF-8 s'annonce, les accents sont composés et la première ligne n'est pas un morceau")
    func mark() {
        let list = M3U(name: "Été", entries: [.init(url: URL(filePath: "/Users/moi/Musique/Nina/E\u{301}cume.mp3"))])
        let data = list.rendered(in: folder, options: .init(format: .m3u, isExtended: false, forWindows: true, hasMark: true))
        #expect(data == Data([0xEF, 0xBB, 0xBF] + "#EXTM3U\r\n..\\Nina\\\u{C9}cume.mp3\r\n".utf8))
        #expect(M3U(data: data, name: "x", folder: folder).entries.count == 1)
    }

    @Test("Relire ce qu'on écrit", arguments: M3U.Options.Format.allCases, M3U.Options.Paths.allCases)
    func roundTrip(format: M3U.Options.Format, paths: M3U.Options.Paths) {
        for forWindows in [false, true] {
            let options = M3U.Options(format: format, paths: paths, forWindows: forWindows)
            let read = M3U(data: playlist.rendered(in: folder, options: options), name: "x", folder: folder)
            #expect(read.name == "Été")
            #expect(read.entries.map(\.title) == ["Écume", "Loin"])
            #expect(read.entries.map(\.artist) == ["Nina", ""])
            #expect(read.entries.map { $0.url.path(percentEncoded: false) } == ["/Users/moi/Musique/Nina/Écume.mp3", "/Volumes/Clé/x.mp3"])
        }
    }

    @Test("Un nom de fichier qui commence par un dièse")
    func hash() {
        let list = M3U(name: "", entries: [.init(url: folder.appending(path: "#1.mp3"))])
        let read = M3U(data: list.rendered(in: folder, options: .init()), name: "x", folder: folder)
        #expect(read.entries.map(\.url.lastPathComponent) == ["#1.mp3"])
    }
}
