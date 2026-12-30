import Darwin
import Foundation
import audioplayers_darwin

/// The model of the backend library, which takes songs apart for the player.
final class SongPartsLibrary: SongPartsModel {
  static func register() {
    SongParts.openModel = { path, sampleRate in SongPartsLibrary(path: path, sampleRate: sampleRate) }
  }

  /// The functions of crates/desktop/src/ffi.rs.
  private struct Functions {
    let open: @convention(c) (UnsafePointer<CChar>, UInt32) -> UnsafeMutableRawPointer?
    let push: @convention(c) (UnsafeMutableRawPointer, UnsafePointer<Float>, Int) -> Void
    let isFed: @convention(c) (UnsafeMutableRawPointer) -> Bool
    let end: @convention(c) (UnsafeMutableRawPointer) -> Void
    let next: @convention(c) (UnsafeMutableRawPointer, Bool, UnsafeMutablePointer<UnsafePointer<Float>?>) -> Int64
    let stop: @convention(c) (UnsafeMutableRawPointer) -> Void
    let close: @convention(c) (UnsafeMutableRawPointer) -> Void

    init?() {
      guard let folder = Bundle.main.privateFrameworksURL,
        let library = dlopen(folder.appendingPathComponent("libmornye_desktop.dylib").path, RTLD_LAZY),
        let open = dlsym(library, "mornye_song_parts_open"),
        let push = dlsym(library, "mornye_song_parts_push"),
        let isFed = dlsym(library, "mornye_song_parts_is_fed"),
        let end = dlsym(library, "mornye_song_parts_end"),
        let next = dlsym(library, "mornye_song_parts_next"),
        let stop = dlsym(library, "mornye_song_parts_stop"),
        let close = dlsym(library, "mornye_song_parts_close")
      else { return nil }
      self.open = unsafeBitCast(open, to: type(of: self.open))
      self.push = unsafeBitCast(push, to: type(of: self.push))
      self.isFed = unsafeBitCast(isFed, to: type(of: self.isFed))
      self.end = unsafeBitCast(end, to: type(of: self.end))
      self.next = unsafeBitCast(next, to: type(of: self.next))
      self.stop = unsafeBitCast(stop, to: type(of: self.stop))
      self.close = unsafeBitCast(close, to: type(of: self.close))
    }
  }

  private static let functions = Functions()

  private let library: Functions
  private let parts: UnsafeMutableRawPointer

  private init?(path: String, sampleRate: Int) {
    guard let library = Self.functions, let rate = UInt32(exactly: sampleRate),
      let parts = library.open(path, rate)
    else { return nil }
    self.library = library
    self.parts = parts
  }

  deinit { library.close(parts) }

  var isFed: Bool { library.isFed(parts) }

  func push(_ frames: UnsafeBufferPointer<Float>) {
    guard let base = frames.baseAddress else { return }
    library.push(parts, base, frames.count / 2)
  }

  func end() { library.end(parts) }

  func next(hurry: Bool) -> [Float]? {
    var frames: UnsafePointer<Float>?
    let count = library.next(parts, hurry, &frames)
    guard count >= 0, let frames else { return nil }
    return Array(UnsafeBufferPointer(start: frames, count: Int(count) * 6))
  }

  func stop() { library.stop(parts) }
}
