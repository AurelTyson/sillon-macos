import Foundation
import Testing
@testable import TagKit

@Suite("Lecture de tags écrits par d'autres logiciels")
struct ReadingTests {
    @Test("Un ID3v2.4 complet")
    func fullID3v24() throws {
        let (tags, info) = try TagFile.read(Fixture("complet-v24.mp3").url)
        #expect(tags[.title] == "Été à Montréal")
        #expect(tags.list(.artist) == ["Nina Orsel", "Le Quai"])
        #expect(tags[.artist] == "Nina Orsel; Le Quai")
        #expect(tags[.trackNumber] == "3")
        #expect(tags[.trackTotal] == "12")
        #expect(tags[.discNumber] == "1")
        #expect(tags[.genre] == "Pop; Chanson")
        #expect(tags[.date] == "2021-05-14")
        #expect(tags.year == 2021)
        #expect(tags[.comment] == "Un commentaire")
        #expect(tags[.lyrics] == "Première ligne\nDeuxième ligne")
        #expect(tags[.catalogNumber] == "CAT-001")
        #expect(tags[.website] == "https://exemple.fr/nina")
        #expect(tags.stars == 4)
        #expect(tags.artworks.map(\.kind) == [.frontCover, .backCover])
        #expect(tags.artworks.map(\.width) == [64, 32])
        #expect(tags.cover?.caption == "Face")
        #expect(Set(tags.extras.map(\.key)) == ["COMM:iTunNORM:eng", "TXXX:Humeur du jour", "TOWN"])
        #expect(Set(tags.binaries.map(\.key)) == ["PRIV", "CHAP", "CTOC"])
        #expect(info.isVariableBitrate)
        #expect(info.tagKinds == "ID3v2.4")
        #expect(abs(info.duration - 1) < 0.1)
    }

    @Test("Un ID3v2.3 avec cyrillique, genre numéroté et date en deux cadres")
    func id3v23() throws {
        let (tags, info) = try TagFile.read(Fixture("ancien-v23.mp3").url)
        #expect(tags[.title] == "Кино ночью")
        #expect(tags[.artist] == "Björk Åse")
        #expect(tags[.genre] == "Rock")
        #expect(tags[.date] == "1998-03-25")
        #expect(tags[.trackNumber] == "07")
        #expect(tags.isCompilation)
        #expect(info.tagKinds == "ID3v2.3, ID3v1")
        #expect(info.bitrate == 64)
    }

    @Test("Un ID3v2.2 des premiers iTunes")
    func id3v22() throws {
        let tags = try TagFile.read(Fixture("antique-v22.mp3").url).tags
        #expect(tags[.title] == "Vieux titre")
        #expect(tags[.trackTotal] == "9")
        #expect(tags.cover?.mime == "image/jpeg")
        #expect(tags.cover?.width == 64)
    }

    @Test("Un ID3v1 seul")
    func id3v1() throws {
        let tags = try TagFile.read(Fixture("v1-seul.mp3").url).tags
        #expect(tags[.title] == "Seulement v1")
        #expect(tags[.artist] == "Édith")
        #expect(tags[.date] == "1977")
        #expect(tags[.trackNumber] == "5")
        #expect(tags[.genre] == "Jazz")
    }

    @Test("Un FLAC")
    func flac() throws {
        let (tags, info) = try TagFile.read(Fixture("son.flac").url)
        #expect(tags[.title] == "Écume")
        #expect(tags.list(.artist).count == 2)
        #expect(tags[.trackTotal] == "10")
        #expect(tags.cover?.kind == .frontCover)
        #expect(tags.extras.contains(ExtraField(key: "humeur", value: "calme")))
        #expect(info.sampleRate == 44100)
        #expect(info.channels == 2)
        #expect(info.bitDepth == 16)
        #expect(abs(info.duration - 1) < 0.01)
    }

    @Test("Un M4A", arguments: ["son.m4a", "moov-devant.m4a"])
    func m4a(name: String) throws {
        let (tags, info) = try TagFile.read(Fixture(name).url)
        #expect(tags[.title] == "Sirène")
        #expect(tags[.trackNumber] == "5")
        #expect(tags[.trackTotal] == "11")
        #expect(tags[.discTotal].isEmpty)
        #expect(tags[.bpm] == "98")
        #expect(tags[.isrc] == "FRXXX2100001")
        #expect(tags.isCompilation)
        #expect(tags.artworks.count == 1)
        #expect(tags.extras.contains(ExtraField(key: "stik", value: "1")))
        #expect(tags.extras.contains(ExtraField(key: "----:com.exemple:Perso", value: "valeur")))
        #expect(info.format == .aac)
        #expect(info.sampleRate == 32000)
        #expect(abs(info.duration - 1) < 0.2)
    }

    @Test("Les formats sans tags donnent quand même leurs caractéristiques")
    func technicalInfo() throws {
        let wav = try TagFile.read(Fixture("son.wav").url)
        #expect(wav.tags.isEmpty)
        #expect(wav.info.bitrate == 1411)
        #expect(abs(wav.info.duration - 1) < 0.01)
        let aiff = try TagFile.read(Fixture("son.aiff").url).info
        #expect(aiff.sampleRate == 44100)
        #expect(abs(aiff.duration - 1) < 0.01)
        let alac = try TagFile.read(Fixture("sans-perte.m4a").url).info
        #expect(alac.format == .alac)
        #expect(alac.bitDepth == 16)
    }

    @Test("Un fichier qui n'est pas de l'audio est refusé")
    func notAudio() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp3")
        try Data(repeating: 0x41, count: 5000).write(to: url)
        #expect(throws: TagError.unsupportedFormat) { try TagFile.read(url) }
        #expect(throws: TagError.missingFile) { try TagFile.read(url.appendingPathExtension("absent")) }
    }

    @Test("Genres historiques", arguments: [
        ("(17)", ["Rock"]), ("(4)Eurodisco", ["Eurodisco"]), ("8", ["Jazz"]), ("(51)(39)", ["Techno-Industrial", "Noise"]),
        ("Bossa nova", ["Bossa nova"]), ("(RX)", ["Remix"]), ("(inconnu)", ["(inconnu)"]),
    ])
    func genres(text: String, expected: [String]) {
        #expect(ID3Genres.resolve(text) == expected)
    }
}
