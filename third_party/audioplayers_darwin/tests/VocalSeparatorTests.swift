import AVFoundation

// Feeds a generated song to the separator block by block, as the tap does.
// What the unit hears as a voice does not matter here: the parts have to fit
// together exactly and stay at their place in the song.

let rate = 44_100.0
let frames = 4096
let seconds = 26.0

func check(_ condition: Bool, _ message: String) {
  if condition { return }
  print("FAIL \(message)")
  exit(1)
}

func makeSong() -> [[Float]] {
  let count = Int(rate * seconds)
  return [0, 1].map { channel in
    (0..<count).map { index in
      let time = Double(index) / rate
      let pitch = 180 + 24 * sin(2 * .pi * 0.7 * time)
      let sung = (1...12).reduce(0.0) { $0 + sin(2 * .pi * pitch * Double($1) * time) / Double($1) }
      let beat = exp(-(time * 2).truncatingRemainder(dividingBy: 1) * 9) * sin(2 * .pi * 55 * time)
      return Float(0.09 * sung + 0.25 * beat + 0.05 * sin(2 * .pi * (channel == 0 ? 660 : 880) * time))
    }
  }
}

func write(_ song: [[Float]], to url: URL) throws {
  let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
  let settings: [String: Any] = [
    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
    AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
  ]
  let file = try AVAudioFile(forWriting: url, settings: settings)
  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(song[0].count))!
  buffer.frameLength = buffer.frameCapacity
  for channel in 0..<2 {
    for index in 0..<song[0].count { buffer.floatChannelData![channel][index] = song[channel][index] }
  }
  try file.write(from: buffer)
}

final class Player {
  let song: [[Float]]
  let separator: VocalSeparator
  private let list = AudioBufferList.allocate(maximumBuffers: 2)
  private let block = (0..<2).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: frames) }

  init(_ song: [[Float]], url: URL, live: Bool = false) {
    self.song = song
    separator = VocalSeparator(asset: AVURLAsset(url: url), live: live, position: 0)
    separator.configure(sampleRate: rate, channels: 2)
  }

  /// Plays one block of the song from `position` and returns it.
  @discardableResult
  func play(at position: Int) -> [[Float]] {
    for channel in 0..<2 {
      for index in 0..<frames { block[channel][index] = song[channel][position + index] }
      list[channel] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(frames * 4), mData: block[channel])
    }
    separator.mix(list, frames: frames, start: CMTime(value: Int64(position), timescale: CMTimeScale(rate)))
    return (0..<2).map { Array(UnsafeBufferPointer(start: block[$0], count: frames)) }
  }

  func waitUntilReady() {
    for _ in 0..<1000 where separator.state == .preparing { usleep(5_000) }
  }

  /// Plays from the start, slowly enough for the worker to stay ahead.
  func playThrough(to end: Double) -> [[Float]] {
    var result: [[Float]] = [[], []]
    waitUntilReady()
    for position in stride(from: 0, to: Int(end * rate) - frames, by: frames) {
      usleep(12_000)
      let output = play(at: position)
      for channel in 0..<2 { result[channel] += output[channel] }
    }
    return result
  }
}

func difference(_ a: [[Float]], _ b: (Int, Int) -> Float) -> Float {
  var worst: Float = 0
  // The first blocks ramp from the whole song to the levels.
  for channel in 0..<2 { for index in (frames * 2)..<a[0].count { worst = max(worst, abs(a[channel][index] - b(channel, index))) } }
  return worst
}

@main
struct VocalSeparatorTests {
  static func main() async throws {
    guard VocalSeparator.supported else {
      print("SKIP this system has no sound isolation for a singer")
      return
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("vocals-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let song = makeSong()
    try write(song, to: url)

    let whole = Player(song, url: url)
    whole.separator.set(levels: VocalLevels(), armed: true)
    check(difference(whole.playThrough(to: 3), { song[$0][$1] }) == 0, "the whole song is changed")
    whole.separator.close()

    let music = Player(song, url: url)
    music.separator.set(levels: VocalLevels(voice: 0, music: 1), armed: false)
    let instruments = music.playThrough(to: 6)
    let singer = Player(song, url: url)
    singer.separator.set(levels: VocalLevels(voice: 1, music: 0), armed: false)
    let voice = singer.playThrough(to: 6)
    check(difference(instruments, { song[$0][$1] }) > 0.01, "nothing was taken out of the song")
    check(difference(instruments, { song[$0][$1] - voice[$0][$1] }) < 1e-5, "the parts do not add up to the song")

    let both = Player(song, url: url)
    both.separator.set(levels: VocalLevels(voice: 0.5, music: 0.5), armed: false)
    let gain = VocalLevels.gain(0.5)
    check(difference(both.playThrough(to: 2), { song[$0][$1] * gain }) < 1e-5, "equal levels are not one gain")
    both.separator.close()

    // Forward past what is prepared, then back before what is kept. The
    // player goes on at the old place while the new one is prepared.
    var waits: [Int] = []
    for (old, target) in [(6.0, 21.0), (22.0, 1.0)] {
      let playing = Task.detached {
        for index in 0..<100 where !Task.isCancelled {
          music.play(at: Int(old * rate) + index * 512)
          usleep(10_000)
        }
      }
      let started = CACurrentMediaTime()
      await music.separator.prepare(at: target)
      let waited = CACurrentMediaTime() - started
      playing.cancel()
      await playing.value
      waits.append(Int(waited * 1000))
      check(waited < 0.45, "a jump to \(target) s waited \(waited) s for the voice")
      check(music.separator.state == .ready, "the voice is not there after a jump to \(target) s")
      let heard = music.separator.loudness(at: target + 0.1)
      check(heard.voice + heard.music > 0.01, "nothing is prepared after a jump to \(target) s")
    }
    music.separator.close()
    singer.separator.close()

    // Something else than the file holds must be left alone.
    let other = Player(song.map { $0.map { -$0 } }, url: url)
    other.separator.set(levels: VocalLevels(voice: 0, music: 1), armed: false)
    let untouched = other.playThrough(to: 4)
    check(difference(untouched, { -song[$0][$1] }) == 0, "a different song was mixed with the voice")
    check(other.separator.state == .unavailable, "a different song still counts as ready")

    let live = Player(song, url: url, live: true)
    live.separator.set(levels: VocalLevels(voice: 0, music: 0.5), armed: false)
    check(difference(live.playThrough(to: 1), { song[$0][$1] }) == 0, "a live stream is changed")
    check(live.separator.state == .unavailable, "a live stream counts as ready")

    print("PASS vocals: exact parts, one gain, jumps after \(waits) ms, foreign and live sound untouched")
  }
}
