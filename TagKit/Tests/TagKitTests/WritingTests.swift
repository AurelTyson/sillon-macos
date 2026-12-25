import Foundation
import Testing
@testable import TagKit

@Suite("Écriture")
struct WritingTests {
    /// Une valeur différente dans chaque champ connu.
    private static func everything(from tags: AudioTags) -> AudioTags {
        var tags = tags
        for field in TagField.allCases {
            switch field {
            case .compilation: tags[field] = "1"
            case .rating: tags[field] = "5"
            case .date, .originalDate: tags[field] = "1987-11-30"
            case .website: tags[field] = "https://exemple.fr/a"
            case _ where field.isNumeric: tags[field] = "6"
            case .lyrics: tags[field] = "Œuvre à “chanter”\nそして"
            default: tags[field] = "Valeur « \(field.rawValue) » œ 日本"
            }
        }
        return tags
    }

    @Test("Chaque champ se relit tel qu'écrit, dans chaque format", arguments: Fixture.all)
    func everyField(name: String) throws {
        let url = try Fixture(name).url
        let sound = try Fixture.samples(url)
        let wanted = Self.everything(from: try TagFile.read(url).tags)
        let written = try TagFile.write(wanted, to: url).tags
        for field in TagField.allCases {
            // ID3v2.3 n'a de place que pour l'année d'origine.
            let isYearOnly = field == .originalDate && written[field] == "1987"
            #expect(written[field] == wanted[field] || isYearOnly, "\(name) : \(field.rawValue)")
        }
        #expect(written.extras == wanted.extras)
        #expect(written.binaries == wanted.binaries)
        #expect(written.artworks == wanted.artworks)
        #expect(try Fixture.samples(url) == sound)
    }

    @Test("Effacer tous les champs", arguments: Fixture.all)
    func clearEverything(name: String) throws {
        let url = try Fixture(name).url
        let sound = try Fixture.samples(url)
        // `iTunSMPB` dit où commence vraiment le son d'un AAC : l'effacer changerait la lecture.
        let technical = try TagFile.read(url).tags.extras.filter { $0.key.hasSuffix("iTunSMPB") }
        let written = try TagFile.write(AudioTags(extras: technical), to: url, options: WriteOptions(id3v1: .remove)).tags
        #expect(written == AudioTags(extras: technical), "\(name) : \(written)")
        #expect(try Fixture.samples(url) == sound)
    }

    @Test("Une grosse pochette, puis son retrait", arguments: Fixture.all)
    func bigArtwork(name: String) throws {
        let url = try Fixture(name).url
        let sound = try Fixture.samples(url)
        let vault = ArtworkVault()
        let image = try makeImage(side: 400, noisy: true)
        #expect(image.count > 100_000)
        var tags = try TagFile.read(url).tags
        let before = tags
        tags.artworks = [vault.store(image)]
        let written = try TagFile.write(tags, to: url, vault: vault).tags
        #expect(written.cover?.width == 400)
        #expect(written.cover?.mime == "image/png")
        #expect(TagFile.artworkData(written.artworks[0], in: url, vault: ArtworkVault()) == image)
        #expect(try Fixture.samples(url) == sound)

        // L'ancienne image a été gardée au moment où elle quittait le fichier : on peut revenir en arrière.
        let restored = try TagFile.write(before, to: url, vault: vault).tags
        #expect(restored == before)
        #expect(try Fixture.samples(url) == sound)
    }

    @Test("Ne changer qu'un champ laisse tout le reste intact")
    func untouchedFrames() throws {
        let url = try Fixture("complet-v24.mp3").url
        let before = try #require(ID3Tag(Bytes(Data(contentsOf: url))))
        var tags = before.tags
        tags[.album] = "Autre album"
        try TagFile.write(tags, to: url)
        let after = try #require(ID3Tag(Bytes(Data(contentsOf: url))))
        #expect(after.frames.map(\.id) == before.frames.map(\.id))
        for (old, new) in zip(before.frames, after.frames) where old.id != "TALB" { #expect(old == new) }
    }

    @Test("Passer d'ID3v2.4 à 2.3 et retour garde les données")
    func versionChange() throws {
        let url = try Fixture("complet-v24.mp3").url
        let before = try TagFile.read(url).tags
        let v23 = try TagFile.write(before, to: url, options: WriteOptions(id3Version: .v23))
        #expect(v23.info.tagKinds == "ID3v2.3")
        #expect(v23.tags[.date] == "2021-05-14")
        #expect(v23.tags[.artist] == before[.artist])
        #expect(v23.tags.artworks == before.artworks)
        let v24 = try TagFile.write(v23.tags, to: url, options: WriteOptions(id3Version: .v24))
        #expect(v24.info.tagKinds == "ID3v2.4")
        for field in TagField.allCases { #expect(v24.tags[field] == before[field]) }
        #expect(v24.tags.binaries.map(\.key) == before.binaries.map(\.key))
    }

    @Test("Champs libres : modifier, ajouter, retirer", arguments: ["complet-v24.mp3", "son.flac", "son.m4a"])
    func extras(name: String) throws {
        let url = try Fixture(name).url
        var tags = try TagFile.read(url).tags
        let index = try #require(tags.extras.firstIndex { $0.value == "Joyeuse" || $0.value == "calme" || $0.value == "valeur" })
        tags.extras[index].value = "Changée"
        tags.extras.append(ExtraField(key: "Nouveau", value: "42 – été"))
        var written = try TagFile.write(tags, to: url).tags
        #expect(written.extras.contains { $0.value == "Changée" })
        #expect(written.extras.contains { $0.key.hasSuffix("Nouveau") && $0.value == "42 – été" })
        written.extras = []
        #expect(try TagFile.write(written, to: url).tags.extras.isEmpty)
    }

    @Test("Retirer une donnée privée sans toucher aux chapitres")
    func binaries() throws {
        let url = try Fixture("complet-v24.mp3").url
        var tags = try TagFile.read(url).tags
        tags.binaries.removeAll { $0.key == "PRIV" }
        #expect(Set(try TagFile.write(tags, to: url).tags.binaries.map(\.key)) == ["CHAP", "CTOC"])
    }

    @Test("La note garde le compteur d'écoutes")
    func rating() throws {
        let url = try Fixture("complet-v24.mp3").url
        var tags = try TagFile.read(url).tags
        tags.stars = 2
        try TagFile.write(tags, to: url)
        let frame = try #require(ID3Tag(Bytes(Data(contentsOf: url)))?.frames.first { $0.id == "POPM" })
        #expect(frame.payload.suffix(5) == [64, 0, 0, 0, 42])
        #expect(frame.payload.hasPrefix("quelquun@exemple.fr"))
    }

    @Test("ID3v1 suit la règle choisie")
    func id3v1Policy() throws {
        let url = try Fixture("nu.mp3").url
        var tags = AudioTags()
        tags[.title] = "Un titre très long qui dépasse trente caractères"
        #expect(try TagFile.write(tags, to: url).info.tagKinds == "ID3v2.3")
        #expect(try TagFile.write(tags, to: url, options: WriteOptions(id3v1: .always)).info.tagKinds == "ID3v2.3, ID3v1")
        #expect(try TagFile.write(tags, to: url).info.tagKinds == "ID3v2.3, ID3v1")
        #expect(try TagFile.write(tags, to: url, options: WriteOptions(id3v1: .remove)).info.tagKinds == "ID3v2.3")
    }

    @Test("Dates, droits et fichiers voisins")
    func fileAttributes() throws {
        let url = try Fixture("nu.mp3").url
        let past = Date(timeIntervalSince1970: 1_000_000_000)
        let path = url.path(percentEncoded: false)
        try FileManager.default.setAttributes([.modificationDate: past, .creationDate: past, .posixPermissions: 0o640], ofItemAtPath: path)
        var tags = AudioTags()
        tags[.title] = "Daté"
        try TagFile.write(tags, to: url, options: WriteOptions(keepModificationDate: true))
        var attributes = try FileManager.default.attributesOfItem(atPath: path)
        #expect(attributes[.modificationDate] as? Date == past)
        #expect(attributes[.creationDate] as? Date == past)
        #expect(attributes[.posixPermissions] as? Int == 0o640)
        tags[.title] = "Maintenant"
        try TagFile.write(tags, to: url)
        attributes = try FileManager.default.attributesOfItem(atPath: path)
        #expect(try #require(attributes[.modificationDate] as? Date).timeIntervalSinceNow > -60)
        #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == ["nu.mp3"])
    }

    @Test("Un fichier en lecture seule est refusé et reste intact")
    func readOnly() throws {
        let url = try Fixture("complet-v24.mp3").url
        let before = try Data(contentsOf: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path(percentEncoded: false))
        #expect(throws: TagError.readOnly) { try TagFile.write(AudioTags(), to: url) }
        #expect(try Data(contentsOf: url) == before)
    }

    @Test("Cent écritures de suite ne font pas gonfler le fichier")
    func repeatedWrites() throws {
        let url = try Fixture("moov-devant.m4a").url
        let sound = try Fixture.samples(url)
        var tags = try TagFile.read(url).tags
        for round in 0..<100 {
            tags[.title] = String(repeating: "é", count: round % 37)
            tags = try TagFile.write(tags, to: url).tags
        }
        let size = try Data(contentsOf: url).count
        #expect(size < 9339 + 4096)
        #expect(try Fixture.samples(url) == sound)
    }
}
