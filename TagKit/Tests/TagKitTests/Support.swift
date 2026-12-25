import AVFoundation
import Foundation
import Testing
@testable import TagKit

/// Copie jetable d'un fichier de test.
struct Fixture {
    let url: URL

    init(_ name: String) throws {
        let source = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appending(path: name)
        let folder = FileManager.default.temporaryDirectory.appending(path: "TagKitTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appending(path: name)
        try FileManager.default.copyItem(at: source, to: url)
    }

    static let all = [
        "nu.mp3", "complet-v24.mp3", "ancien-v23.mp3", "antique-v22.mp3", "v1-seul.mp3",
        "son.wav", "son.aiff", "son.flac", "son.m4a", "sans-perte.m4a", "moov-devant.m4a",
    ]

    /// Le son décodé par macOS : il ne doit jamais changer quand on modifie les tags.
    static func samples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channel = try #require(buffer.floatChannelData)[0]
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }
}

/// Image unie, assez grosse pour déborder le rembourrage des tags.
func makeImage(side: Int, noisy: Bool = false) throws -> Data {
    var pixels = [UInt8](repeating: 180, count: side * side * 4)
    if noisy {
        var seed: UInt32 = 7
        for index in pixels.indices {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            pixels[index] = UInt8(seed >> 24)
        }
    }
    let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
    let image = try #require(CGImage(
        width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    ))
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}
