import AVFoundation

// Feeds a generated song to the mixer block by block, as the tap does. What
// the unit hears as a voice does not matter here: the parts have to fit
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

/// Hands out fixed shares of the song, a few seconds at a time.
final class ShareModel: SongPartsModel {
  static let shares: [Float] = [0.5, 0.25, 0.1]
  static var opened = 0
  /// Seconds of the song in a piece, and seconds a piece takes.
  static var piece = 3.0
  static var work = 0.03
  private let piece = Int(rate * ShareModel.piece) * 2
  private let work = ShareModel.work
  private let lock = NSLock()
  private var song: [Float] = []
  private var ended = false
  private var stopped = false

  init() { Self.opened += 1 }

  func push(_ frames: UnsafeBufferPointer<Float>) { song += frames }
  var isFed: Bool { ended || song.count >= piece }
  func end() { ended = true }
  func stop() { lock.withLock { stopped = true } }

  func next(hurry: Bool) -> [Float]? {
    let done = CACurrentMediaTime() + work
    while CACurrentMediaTime() < done {
      usleep(1_000)
      if lock.withLock({ stopped }) { return nil }
    }
    guard isFed, !song.isEmpty else { return nil }
    let count = min(song.count, piece) / 2
    var frames: [Float] = []
    frames.reserveCapacity(count * 6)
    for index in 0..<count {
      for share in Self.shares { frames += [song[index * 2] * share, song[index * 2 + 1] * share] }
    }
    song.removeFirst(count * 2)
    return frames
  }
}

final class Player {
  let song: [[Float]]
  let mixer: SongMixer
  private let list = AudioBufferList.allocate(maximumBuffers: 2)
  private let block = (0..<2).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: frames) }

  init(_ song: [[Float]], url: URL, live: Bool = false) {
    self.song = song
    mixer = SongMixer(asset: AVURLAsset(url: url), live: live, position: 0)
    mixer.configure(sampleRate: rate, channels: 2)
  }

  /// Plays one block of the song from `position` and returns it.
  @discardableResult
  func play(at position: Int) -> [[Float]] {
    for channel in 0..<2 {
      for index in 0..<frames { block[channel][index] = song[channel][position + index] }
      list[channel] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(frames * 4), mData: block[channel])
    }
    mixer.mix(list, frames: frames, start: CMTime(value: Int64(position), timescale: CMTimeScale(rate)))
    return (0..<2).map { Array(UnsafeBufferPointer(start: block[$0], count: frames)) }
  }

  func waitUntilReady() {
    for _ in 0..<1000 where mixer.state == .preparing { usleep(5_000) }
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

func levels(voice: Double, music: Double) -> PartLevels {
  PartLevels(voice: voice, drums: music, bass: music, other: music)
}

@main
struct SongMixerTests {
  static func main() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("vocals-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let song = makeSong()
    try write(song, to: url)
    try await testModel(song, url)
    guard IsolationEngine.isSupported else {
      print("SKIP this system has no sound isolation for a singer")
      return
    }

    let whole = Player(song, url: url)
    whole.mixer.set(levels: PartLevels(), armed: true, model: nil)
    check(difference(whole.playThrough(to: 3), { song[$0][$1] }) == 0, "the whole song is changed")
    whole.mixer.close()

    let music = Player(song, url: url)
    music.mixer.set(levels: levels(voice: 0, music: 1), armed: false, model: nil)
    let instruments = music.playThrough(to: 6)
    let singer = Player(song, url: url)
    singer.mixer.set(levels: levels(voice: 1, music: 0), armed: false, model: nil)
    let voice = singer.playThrough(to: 6)
    check(difference(instruments, { song[$0][$1] }) > 0.01, "nothing was taken out of the song")
    check(difference(instruments, { song[$0][$1] - voice[$0][$1] }) < 1e-5, "the parts do not add up to the song")

    let both = Player(song, url: url)
    both.mixer.set(levels: levels(voice: 0.5, music: 0.5), armed: false, model: nil)
    let gain = PartLevels.gain(0.5)
    check(difference(both.playThrough(to: 2), { song[$0][$1] * gain }) < 1e-5, "equal levels are not one gain")
    both.mixer.close()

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
      await music.mixer.prepare(at: target)
      let waited = CACurrentMediaTime() - started
      playing.cancel()
      await playing.value
      waits.append(Int(waited * 1000))
      check(waited < 0.45, "a jump to \(target) s waited \(waited) s for the voice")
      check(music.mixer.state == .ready, "the voice is not there after a jump to \(target) s")
      let heard = music.mixer.loudness(at: target + 0.1)
      check(heard.sum() > 0.01, "nothing is prepared after a jump to \(target) s")
    }
    music.mixer.close()
    singer.mixer.close()

    // Something else than the file holds must be left alone.
    let other = Player(song.map { $0.map { -$0 } }, url: url)
    other.mixer.set(levels: levels(voice: 0, music: 1), armed: false, model: nil)
    let untouched = other.playThrough(to: 4)
    check(difference(untouched, { -song[$0][$1] }) == 0, "a different song was mixed with the voice")
    check(other.mixer.state == .unavailable, "a different song still counts as ready")

    let live = Player(song, url: url, live: true)
    live.mixer.set(levels: levels(voice: 0, music: 0.5), armed: false, model: nil)
    check(difference(live.playThrough(to: 1), { song[$0][$1] }) == 0, "a live stream is changed")
    check(live.mixer.state == .unavailable, "a live stream counts as ready")

    print("PASS the unit: exact parts, one gain, jumps after \(waits) ms, foreign and live sound untouched")
  }

  /// Every part of a downloaded model has its own level.
  static func testModel(_ song: [[Float]], _ url: URL) async throws {
    SongParts.openModel = { path, _ in path == "shares" ? ShareModel() : nil }
    let player = Player(song, url: url)
    let wanted = PartLevels(voice: 0, drums: 1, bass: 0.5, other: 0.25)
    player.mixer.set(levels: wanted, armed: false, model: "shares")
    let gains = wanted.gains
    let share = 0.5 * gains[1] + 0.25 * gains[2] + 0.1 * gains[0] + 0.15 * gains[3]
    check(difference(player.playThrough(to: 7), { song[$0][$1] * share }) < 1e-5, "the parts have wrong levels")
    let heard = player.mixer.loudness(at: 6.5)
    let whole = heard.sum()
    for (part, share) in [0.1, 0.5, 0.25, 0.15].enumerated() {
      check(abs(heard[part] / whole - Float(share)) < 1e-3, "part \(part) shows a wrong loudness")
    }

    // A jump ends the piece that is being made for the old place.
    let started = CACurrentMediaTime()
    await player.mixer.prepare(at: 18)
    check(CACurrentMediaTime() - started < 0.4, "a jump waited too long for the model")
    check(player.mixer.state == .ready, "the parts are not there after a jump")
    let there = player.play(at: Int(18 * rate))
    check(there[0].last == song[0][Int(18 * rate) + frames - 1] * share, "the parts are not at their place")

    // Without the model the song is left alone, and it can come back.
    player.mixer.set(levels: wanted, armed: false, model: "gone")
    player.waitUntilReady()
    check(player.mixer.state == .unavailable, "a missing model counts as ready")
    player.mixer.set(levels: wanted, armed: false, model: "shares")
    player.waitUntilReady()
    check(player.mixer.state == .ready, "the model does not come back")
    let opened = ShareModel.opened
    player.mixer.close()
    usleep(400_000)
    check(ShareModel.opened == opened, "a closed mixer goes on")
    try await testLateModel(song, url, wanted, share)
    print("PASS a model: four levels, a jump, late pieces, and a model that goes and comes back")
  }

  /// A model that needs half of the song's time for a piece. The song plays
  /// whole until the first piece is there, and once the mixer knows how long
  /// that takes, without a hole after it.
  static func testLateModel(_ song: [[Float]], _ url: URL, _ wanted: PartLevels, _ share: Float) async throws {
    (ShareModel.piece, ShareModel.work) = (6.8, 3.6)
    let player = Player(song, url: url)
    player.mixer.set(levels: wanted, armed: false, model: "shares")
    /// Plays at the speed of a song and returns when the parts were first
    /// heard, and how often they were missing after that.
    func listen(from: Double, to: Double) async -> (first: Double?, holes: Int) {
      var (first, holes): (Double?, Int) = (nil, 0)
      let began = CACurrentMediaTime()
      for position in stride(from: Int(from * rate), to: Int(to * rate) - frames, by: frames) {
        let ahead = began + Double(position) / rate - from - CACurrentMediaTime()
        if ahead > 0 { try? await Task.sleep(nanoseconds: UInt64(ahead * 1e9)) }
        let output = player.play(at: position)
        let there = abs(output[1][frames - 1] - song[1][position + frames - 1] * share) < 1e-5
        if there, first == nil { first = Double(position) / rate - from }
        if !there, first != nil { holes += 1 }
      }
      return (first, holes)
    }
    let start = await listen(from: 0, to: 9)
    check((start.first ?? 99) < 4 && start.holes < 12, "a slow model started at \(start)")
    let opened = ShareModel.opened
    let asked = CACurrentMediaTime()
    await player.mixer.prepare(at: 15)
    check(CACurrentMediaTime() - asked < 0.1, "a jump waits for what comes too late")
    let jumped = await listen(from: 15, to: 25.8)
    check((jumped.first ?? 99) < 4 && jumped.holes == 0, "a slow model came back at \(jumped)")
    check(ShareModel.opened == opened + 1, "the model started \(ShareModel.opened - opened) times for one jump")
    check(player.mixer.state == .ready, "a slow model is given up")
    player.mixer.close()

    // One the song always overtakes: it is told after two pieces, however
    // often the worker starts again.
    ShareModel.work = 5.6
    let lame = Player(song, url: url)
    lame.mixer.set(levels: wanted, armed: false, model: "shares")
    var position = 0
    for _ in 0..<600 where lame.mixer.state != .slow {
      lame.play(at: position)
      position += frames
      if position + frames > song[0].count { position = 0 }
      usleep(23_000)
    }
    check(lame.mixer.state == .slow, "a model that is too slow ends as \(lame.mixer.state)")
    lame.mixer.close()
    (ShareModel.piece, ShareModel.work) = (3, 0.03)
  }
}
