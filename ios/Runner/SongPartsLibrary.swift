import Foundation
import MornyeBackend
import audioplayers_darwin

/// The model of the backend, which takes songs apart for the player.
final class SongPartsLibrary: SongPartsModel {
    static func register() {
        audioplayers_darwin.SongParts.openModel = { path, sampleRate in
            SongPartsLibrary(path: path, sampleRate: sampleRate)
        }
    }

    private let parts: MornyeBackend.SongParts

    private init?(path: String, sampleRate: Int) {
        guard let rate = UInt32(exactly: sampleRate),
              let parts = try? MornyeBackend.SongParts.open(model: path, rate: rate)
        else { return nil }
        self.parts = parts
    }

    var isFed: Bool { parts.isFed() }

    func push(_ frames: UnsafeBufferPointer<Float>) { parts.push(frames: Data(buffer: frames)) }

    func end() { parts.end() }

    func next(hurry: Bool) -> [Float]? {
        parts.next(hurry: hurry).map { data in
            data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
    }

    func stop() { parts.stop() }
}
