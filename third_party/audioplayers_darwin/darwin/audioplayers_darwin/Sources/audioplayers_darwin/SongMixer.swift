import AVFoundation
import os

/// How loud each part of a song plays, 1 for the way it was mixed.
struct PartLevels: Equatable {
  var voice = 1.0
  var drums = 1.0
  var bass = 1.0
  /// Everything else, and all of the music where only the voice is known.
  var other = 1.0

  var changesSong: Bool { min(voice, drums, bass, other) < 1 }

  /// What each [SongPart] is multiplied by, and the rest of the song.
  var gains: SIMD4<Float> { SIMD4(Self.gain(voice), Self.gain(drums), Self.gain(bass), Self.gain(other)) }

  /// Sliders move evenly for the ear.
  static func gain(_ level: Double) -> Float { level.isFinite ? Float(pow(max(0, min(1, level)), 1.5)) : 1 }
}

/// Turns parts of one song down.
///
/// A worker decodes the song a second time, ahead of the player, and lets an
/// engine take its parts out. The item's tap then mixes the song and those
/// parts at the same place of the song, so the sound stays in time with the
/// lyrics however late the parts come.
///
/// `mix` runs on the render thread: it neither allocates nor waits.
final class SongMixer {
  enum State: String {
    /// Nothing asked for: the song plays as it is.
    case off
    /// The parts at this place are not there yet.
    case preparing
    case ready
    /// This song cannot be taken apart.
    case unavailable
    /// The device takes longer than the song lasts.
    case slow
  }

  /// Seconds the worker stays ahead of the player and keeps behind it.
  private static let ahead = 10.0
  private static let behind = 2.0
  /// The longest an engine hands out at once.
  private static let piece = 8.0
  /// With less than this in hand the engine may use the whole processor.
  private static let hurry = 5.0
  /// Seconds of the parts that have to be there before a jump lands.
  private static let margin = 0.15
  /// A jump waits this long for the unit of the system, and for a model.
  private static let patience = (unit: 0.5, model: 1.5)
  /// Every n-th sample of the song is kept, to check both decodes agree.
  private static let probeStep = 16
  private static let largestDownload: Int64 = 400 << 20

  private let source: AVAsset
  private let live: Bool
  /// Where the song stood when this was made, in seconds.
  private let position: Double
  private let lock = NSLock()
  private let wake = DispatchSemaphore(value: 0)

  // Guarded by `lock`.
  private var levels = PartLevels()
  private var armed = false
  /// The model that takes the song apart; nil for the unit of the system.
  private var model: String?
  private var engine: SongPartsEngine?
  private var closed = false
  private var failure: State?
  private var playhead: Int64 = 0
  /// Where the player is about to jump, and until when to believe it. It
  /// plays on at the old place meanwhile, which must not call the worker back.
  private var jump: (to: Int64, until: Double, waits: Bool)?
  /// The place of the newest jump: an older one stops waiting for its own.
  private var newest: Int64 = -1
  /// Where the song ends, once the worker got there: nothing comes after it.
  private var end = Int64.max
  /// The place the worker should start again from.
  private var restart: Int64?
  /// Whether that is because the song overtook the worker.
  private var behind = false
  /// The place it was last asked for. It may start further on.
  private var asked: Int64 = 0
  /// How far the player may get past `to` before the worker starts again.
  private var late: Int64 = 0
  /// When a block of the song was last mixed.
  private var heard = 0.0
  /// What `rings` hold, as positions in the song, and how many of the parts.
  private var from: Int64 = 0
  private var to: Int64 = 0
  private var known = 1
  private var sampleRate = 0.0
  private var channels = 0
  private var working = false
  private var download: URLSessionDownloadTask?
  private var downloaded: URL?

  // Allocated once by `configure`; written by the worker at places the
  // player has not reached.
  /// Every channel of every [SongPart], in turn.
  private var rings: [UnsafeMutablePointer<Float>] = []
  private var probe: UnsafeMutablePointer<Float>?
  private var capacity: Int64 = 0

  // Render thread only.
  /// What the song is multiplied by, and what of each part is added to it.
  private var song: Float = 1
  private var added = SIMD4<Float>()
  private var trim: Float = 1
  private var leaving = false
  private var expected: Int64 = .min
  private var seen = (from: Int64(0), to: Int64(0), end: Int64.max, known: 1, gains: SIMD4<Float>(repeating: 1), wanted: false)
  private var mismatches = 0
  /// The song jumped, and the worker has not been looked at since.
  private var strayed = false

  /// `asset` is the one the player plays, now at `position` seconds. A live
  /// stream has no end to read ahead to.
  init(asset: AVAsset, live: Bool, position: Double) {
    source = asset
    self.live = live
    self.position = position.isFinite ? max(0, position) : 0
  }

  deinit {
    download?.cancel()
    if let downloaded { try? FileManager.default.removeItem(at: downloaded) }
    for ring in rings { free(ring) }
    free(probe)
  }

  /// Whether anything needs the parts. Call with the lock held.
  private var wanted: Bool { armed || levels.changesSong }

  /// `armed` prepares the parts while the sliders are open, before one moves.
  func set(levels: PartLevels, armed: Bool, model: String?) {
    lock.lock()
    self.levels = levels
    self.armed = armed
    if self.model != model {
      self.model = model
      // Another engine may manage what this one could not.
      failure = nil
      if working {
        restart = max(0, playhead)
        behind = false
        from = max(0, playhead)
        to = from
        engine?.stop()
      }
    }
    lock.unlock()
    work()
  }

  /// Stops the worker for good.
  func close() {
    lock.lock()
    closed = true
    download?.cancel()
    engine?.stop()
    lock.unlock()
    wake.signal()
  }

  /// The format of the tap. It is the same for the whole song.
  func configure(sampleRate: Double, channels: Int) {
    lock.lock()
    guard self.sampleRate == 0, !closed else {
      lock.unlock()
      return
    }
    guard sampleRate.isFinite, sampleRate > 0, channels == 1 || channels == 2 else {
      failure = .unavailable
      lock.unlock()
      return
    }
    let step = Double(Self.probeStep)
    let seconds = Self.ahead + Self.behind + 2 * Self.piece
    capacity = Int64((seconds * sampleRate / step).rounded() * step)
    // Parts no engine makes never take their memory.
    rings = (0..<channels * SongPart.allCases.count).map { _ in Self.allocate(Int(capacity)) }
    probe = Self.allocate(Int(capacity) / Self.probeStep + 1)
    self.channels = channels
    self.sampleRate = sampleRate
    playhead = Int64(position * sampleRate)
    lock.unlock()
    work()
  }

  /// Whether the parts at `place` are known. Call with the lock held.
  private func holds(_ place: Int64) -> Bool {
    place >= from && (place < to || (to == end && place >= end))
  }

  var state: State {
    lock.lock()
    defer { lock.unlock() }
    if let failure { return failure }
    guard wanted else { return .off }
    // Or made already and a moment ahead of the song.
    let near = to > from && playhead >= asked && playhead < from
    return near || holds(playhead) ? .ready : .preparing
  }

  /// How loud the voice, the drums, the bass and everything else are around
  /// `seconds`, from 0 to about 0.4, before the sliders turn them down.
  func loudness(at seconds: Double) -> SIMD4<Float> {
    lock.lock()
    let (from, to, rate, known) = (self.from, self.to, sampleRate, self.known)
    lock.unlock()
    var sums = SIMD4<Float>()
    guard rate > 0, seconds.isFinite, let probe else { return sums }
    let step = Int64(Self.probeStep)
    let end = Int64(seconds * rate) / step * step
    let start = end - Int64(rate * 0.05) / step * step
    guard start >= from, end <= to, end > start else { return sums }
    for position in stride(from: start, to: end, by: Int(step)) {
      var values = SIMD4<Float>()
      values[3] = probe[Int(position % capacity / step)]
      for part in 0..<known {
        values[part] = rings[part * channels][Int(position % capacity)]
        values[3] -= values[part]
      }
      sums += values * values
    }
    return (sums / Float((end - start) / step)).squareRoot()
  }

  /// Waits a moment for the parts at `seconds`, so a jump in the song does
  /// not let the part through that was turned down.
  func prepare(at seconds: Double) async {
    guard let position = ask(for: seconds) else { return }
    work()
    for _ in 0..<Int(position.patience * 100) {
      try? await Task.sleep(nanoseconds: 10_000_000)
      if answered(position.place) { return }
    }
  }

  /// The place to ask for and how long to wait for it, or nil when its parts
  /// are there. What comes too late anyway is not waited for.
  private func ask(for seconds: Double) -> (place: Int64, patience: Double)? {
    lock.lock()
    defer { lock.unlock() }
    guard failure == nil, !closed, levels.changesSong, sampleRate > 0, seconds.isFinite else { return nil }
    let position = Int64(max(0, seconds) * sampleRate)
    newest = position
    if holds(position), holds(position + Int64(sampleRate * Self.margin)) { return nil }
    restart = position
    behind = false
    playhead = position
    let patience = model == nil ? Self.patience.unit : Self.patience.model
    let waits = model == nil || Self.lag.seconds <= patience
    jump = (position, CACurrentMediaTime() + patience + 1, waits)
    engine?.stop()
    return (position, waits ? patience : 0)
  }

  private func answered(_ position: Int64) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return failure != nil || closed || position != newest
      || (restart == nil && holds(position) && holds(position + Int64(sampleRate * Self.margin)))
  }

  /// How far ahead of `asked` to start, so that the first parts are not late:
  /// a playing song goes on while they are made. Call with the lock held.
  private func lead() -> Int64 {
    guard model != nil, CACurrentMediaTime() - heard < 0.5, jump?.waits != true else { return 0 }
    return Int64(Self.lag.seconds * 0.9 * sampleRate)
  }

  /// How long a model took for its first parts the last time. Kept from song
  /// to song.
  private final class Lag {
    private let lock = NSLock()
    private var value = 1.0

    var seconds: Double {
      get { lock.lock(); defer { lock.unlock() }; return value }
      set { lock.lock(); defer { lock.unlock() }; value = min(newValue, 12) }
    }
  }

  private static let lag = Lag()

  /// How fast an engine works. Kept when it starts anew, which is what
  /// falling behind leads to.
  private struct Pace {
    private var busy = 0.0
    private var made = 0.0
    private var hurried = 0.0
    /// How many times longer a piece without hurry takes, 0 until known.
    private var ease = 0.0

    /// Seconds to have in hand before a piece may take its time: it cannot
    /// be hurried later. The first is tried with nearly all there ever is.
    var reserve: Double {
      max(SongMixer.hurry, ease > 0 ? hurried * ease * 1.5 : min(hurried * 4, SongMixer.ahead - 0.5))
    }

    /// Counts a piece that took `seconds` for `song` seconds of the song.
    mutating func count(_ seconds: Double, for song: Double, hurry: Bool) {
      guard hurry else {
        if hurried > 0 { ease = max(1, seconds / hurried) }
        return
      }
      hurried = seconds
      busy += seconds
      made += song
    }

    /// Whether the device cannot keep up, judged over `trial` seconds of the
    /// song: one slow moment is no verdict.
    mutating func isSlow(over trial: Double) -> Bool {
      guard made > trial else { return false }
      if busy > made * 0.8 { return true }
      if made > trial * 2 { (busy, made) = (busy / 2, made / 2) }
      return false
    }
  }

  // MARK: Render thread

  /// Mixes `frames` frames of the song from `start` at the levels asked for.
  func mix(_ list: UnsafeMutableAudioBufferListPointer, frames: Int, start: CMTime) {
    let count = Int64(frames)
    guard frames > 0, start.isNumeric, capacity > 0, list.count == channels else { return }
    let position = CMTimeConvertScale(
      start, timescale: CMTimeScale(sampleRate), method: .roundHalfAwayFromZero).value
    let jumped = position != expected
    expected = position + count
    if jumped { strayed = true }
    var signal = false
    if lock.try() {
      let wanted = failure == nil && self.wanted
      seen = (from, to, end, known, failure == nil ? levels.gains : SIMD4(repeating: 1), wanted)
      if let target = jump, abs(position - target.to) < Int64(sampleRate / 2) || CACurrentMediaTime() > target.until {
        jump = nil
      }
      leaving = jump != nil
      if !leaving { playhead = position }
      heard = CACurrentMediaTime()
      if wanted, !leaving, restart == nil {
        // A song on its way to where the parts begin needs no other start.
        let waiting = to == from && position >= asked - Int64(sampleRate / 4)
        let passed = to != end && position > to + late
        if strayed && position < from && !waiting || passed {
          restart = max(0, position)
          behind = passed && !strayed
          signal = true
        }
        strayed = false
      }
      lock.unlock()
    }
    if signal || seen.wanted { wake.signal() }

    guard seen.gains.min() < 1 || song < 1 || added != SIMD4() || trim < 1 else { return }
    let first = max(position, seen.from, 0)
    let last = min(position + count, seen.to)
    let known = last > first && agrees(list, position: position, first: first, last: last)
    // Without the parts only the whole song can be turned down. Where they
    // end early their share fades out before they do.
    let whole = known && (last == position + count || last == seen.end)
    var target = (song: seen.gains[3], added: SIMD4<Float>())
    if whole { for part in 0..<seen.known { target.added[part] = seen.gains[part] - target.song } }
    // The last blocks before a jump: silence rather than the singer.
    if leaving, !known { target = (0, SIMD4()) }
    if jumped || !known { added = target.added }
    if jumped { song = target.song }
    let slope = min(frames, 1024)
    let step = (target.song - song) / Float(slope)
    for buffer in list {
      guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
      var gain = song
      for index in 0..<slope {
        gain += step
        data[index] *= gain
      }
      if target.song != 1 { for index in slope..<max(slope, frames) { data[index] *= target.song } }
    }
    if known {
      let (offset, length) = (Int(first - position), Int(last - first))
      let fade = whole ? min(length, 1024) : length
      for part in 0..<seen.known where added[part] != 0 || target.added[part] != 0 {
        for (channel, buffer) in list.enumerated() {
          guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
          add(
            rings[part * channels + channel], at: first, to: data + offset, frames: length,
            gain: (added[part], target.added[part]), fade: fade)
        }
      }
    }
    song = target.song
    added = target.added
    limit(list, frames: frames)
  }

  /// Adds a part from `place` on, its gain moving over the first `fade`
  /// frames.
  private func add(
    _ ring: UnsafeMutablePointer<Float>, at place: Int64, to data: UnsafeMutablePointer<Float>, frames: Int,
    gain: (from: Float, to: Float), fade: Int
  ) {
    let step = (gain.to - gain.from) / Float(fade)
    var value = gain.from
    var index = 0
    var place = Int(place % capacity)
    while index < frames {
      let count = min(frames - index, Int(capacity) - place)
      for _ in 0..<count {
        if index < fade { value += step } else { value = gain.to }
        data[index] += ring[place] * value
        index += 1
        place += 1
      }
      place = 0
    }
  }

  /// Some parts alone can be louder than the song was with all of them.
  private func limit(_ list: UnsafeMutableAudioBufferListPointer, frames: Int) {
    var peak: Float = 0
    for buffer in list {
      guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
      for index in 0..<frames { peak = max(peak, abs(data[index])) }
    }
    let ceiling: Float = 0.985
    let needed = peak > ceiling ? ceiling / peak : 1
    let next = needed < trim ? needed : min(needed, trim + Float(Double(frames) / sampleRate))
    guard trim < 1 || next < 1 else { return }
    defer { trim = next }
    let ramp = min(frames, 64)
    let step = (next - trim) / Float(ramp)
    for buffer in list {
      guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
      var value = trim
      for index in 0..<frames {
        if index < ramp { value += step } else { value = next }
        data[index] = max(-1, min(1, data[index] * value))
      }
    }
  }

  /// Whether the player and the worker decoded the same sound here. A file
  /// whose times differ would get a voice added instead of taken out.
  private func agrees(
    _ list: UnsafeMutableAudioBufferListPointer, position: Int64, first: Int64, last: Int64
  ) -> Bool {
    guard let probe, let data = list[0].mData?.assumingMemoryBound(to: Float.self) else { return false }
    let step = Int64(Self.probeStep)
    var place = (first + step - 1) / step * step
    var error: Float = 0
    var energy: Float = 0
    while place < last {
      let song = data[Int(place - position)]
      let difference = song - probe[Int(place % capacity / step)]
      error += difference * difference
      energy += song * song
      place += step
    }
    // Quiet places tell nothing.
    guard energy > 1e-5 else { return true }
    if error <= energy * 0.1 {
      mismatches = 0
      return true
    }
    // One block after a jump may differ: the player's decoder starts there.
    mismatches += 1
    if mismatches > 20, lock.try() {
      failure = .unavailable
      lock.unlock()
    }
    return false
  }

  // MARK: Worker

  /// Zeros, whose memory is taken when it is written.
  private static func allocate(_ count: Int) -> UnsafeMutablePointer<Float> {
    guard let memory = calloc(count, MemoryLayout<Float>.stride) else { fatalError("no memory for a song") }
    return memory.bindMemory(to: Float.self, capacity: count)
  }

  /// Starts the worker when there is something to do, or wakes it.
  private func work() {
    lock.lock()
    let start = !working && !closed && failure == nil && sampleRate > 0 && wanted
    if start { working = true }
    lock.unlock()
    if start {
      Thread.detachNewThread { [weak self] in
        Thread.current.qualityOfService = .userInitiated
        Thread.current.name = "Mornye song parts"
        self?.run()
      }
    }
    wake.signal()
  }

  /// Ends the worker. False when it was asked for something new meanwhile,
  /// but another place makes no device faster with the same `model`.
  private func fail(_ state: State, model: String?) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    engine = nil
    if restart != nil, !closed, state != .slow || model != self.model { return false }
    restart = nil
    failure = state
    working = false
    return true
  }

  private func newEngine(_ model: String?) -> SongPartsEngine? {
    guard let model else { return IsolationEngine(sampleRate: sampleRate, channels: channels) }
    return ModelEngine(path: model, sampleRate: sampleRate, channels: channels)
  }

  private func run() {
    let asset = live ? nil : localAsset()
    let track = asset?.tracks(withMediaType: .audio).first
    var failures = 0
    var made: (model: String?, engine: SongPartsEngine)?
    var pace = Pace()
    while true {
      lock.lock()
      let began = CACurrentMediaTime()
      asked = restart ?? max(0, playhead)
      let start = asked + lead()
      restart = nil
      behind = false
      from = start
      to = start
      end = .max
      let model = self.model
      let stop = closed || !wanted
      if stop {
        working = false
        engine = nil
      }
      lock.unlock()
      if stop { return }
      if made == nil || made?.model != model {
        made = newEngine(model).map { (model, $0) }
        pace = Pace()
      }
      guard let asset, let track, let current = made?.engine, current.start() else {
        made = nil
        if fail(.unavailable, model: model) { return }
        continue
      }
      lock.lock()
      engine = current
      known = current.parts.count
      late = Int64(current.lateness * sampleRate)
      lock.unlock()
      switch separate(asset, track, current, at: start, since: began, &pace) {
      case .again:
        failures = 0
      case .stopped:
        return
      case .slow:
        if fail(.slow, model: model) { return }
      case .failed:
        // The system can take a reader away, as when the app leaves the
        // screen. A song it cannot read at all fails every time.
        failures += 1
        if failures > 4, fail(.unavailable, model: model) { return }
        Thread.sleep(forTimeInterval: 0.2 * Double(min(failures, 5)))
      }
    }
  }

  private enum Outcome { case again, stopped, slow, failed }

  /// Fills `rings` from `start` on, staying ahead of the player, until
  /// another place is asked for or nobody wants the parts.
  private func separate(
    _ asset: AVAsset, _ track: AVAssetTrack, _ engine: SongPartsEngine, at start: Int64, since began: Double,
    _ pace: inout Pace
  ) -> Outcome {
    let scale = CMTimeScale(sampleRate)
    let begin = max(0, start - Int64(engine.warmUp * sampleRate))
    guard
      let reader = try? AVAssetReader(asset: asset)
    else { return .failed }
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate,
        AVNumberOfChannelsKey: channels, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
      ])
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { return .failed }
    reader.add(output)
    reader.timeRange = CMTimeRange(start: CMTime(value: begin, timescale: scale), end: .positiveInfinity)
    guard reader.startReading() else { return .failed }
    defer { reader.cancelReading() }

    var ended = false
    // The place in the song of the next frame that enters the engine, and
    // of the next one that leaves it.
    var decoded: Int64 = -1
    var place: Int64 = 0
    var finish = Int64.max
    var frames: [Float] = []
    var first = true

    while true {
      lock.lock()
      let stopped = closed || !wanted
      if stopped {
        working = false
        self.engine = nil
      }
      let again = restart != nil
      let player = playhead
      lock.unlock()
      if stopped { return .stopped }
      if again { return .again }
      if place >= finish {
        lock.lock()
        to = max(from, finish)
        end = to
        lock.unlock()
        wake.wait()
        continue
      }
      let held = Double(place - player) / sampleRate
      if decoded >= 0, held > Self.ahead {
        _ = wake.wait(timeout: .now() + 0.25)
        continue
      }
      // What is about to be replaced, told before it is.
      lock.lock()
      from = max(from, place + Int64((Self.piece + 1) * sampleRate) - capacity)
      lock.unlock()
      let clock = CACurrentMediaTime()
      while !ended, !engine.isFed {
        guard let sample = output.copyNextSampleBuffer() else {
          if reader.status == .failed || reader.status == .cancelled { return .failed }
          ended = true
          engine.end()
          if decoded < 0 { place = start }
          finish = decoded < 0 ? start : decoded
          break
        }
        if decoded < 0 {
          decoded = CMTimeConvertScale(
            CMSampleBufferGetPresentationTimeStamp(sample), timescale: scale, method: .roundHalfAwayFromZero
          ).value
          place = decoded - engine.delay
        }
        let count = read(sample, into: &frames)
        keep(frames, count: count, from: decoded)
        engine.push(frames, count: count)
        decoded += Int64(count)
      }
      if place >= finish { continue }
      let hurry = held < pace.reserve
      let next = engine.next(hurry: hurry) { part, channel, data, stride, count in
        let skipped = Int(max(0, min(Int64(count), start - place)))
        let ring = rings[part.rawValue * channels + channel]
        var index = Int((place + Int64(skipped)) % capacity)
        for frame in skipped..<count {
          ring[index] = data[frame * stride]
          index += 1
          if index == Int(capacity) { index = 0 }
        }
      }
      guard let next else { return .failed }
      // Stopped for a place that was asked for, or that is long gone.
      if next == 0, engine.isFed { return .again }
      place += Int64(next)
      if place > start {
        lock.lock()
        if restart == nil {
          to = place
          if first, model != nil {
            let moved = jump == nil ? Double(playhead - asked) / sampleRate : 0
            Self.lag.seconds = max(moved, CACurrentMediaTime() - began)
          }
          first = false
        } else if behind, first, model != nil {
          // Or the next start would be too late just the same.
          Self.lag.seconds = max(Self.lag.seconds, CACurrentMediaTime() - began)
        }
        lock.unlock()
      }
      let worth = max(engine.piece, Double(next) / sampleRate)
      pace.count(CACurrentMediaTime() - clock, for: worth, hurry: hurry)
      if hurry, pace.isSlow(over: engine.trial) { return .slow }
    }
  }

  /// Copies the interleaved frames of `sample` and returns how many they are.
  private func read(_ sample: CMSampleBuffer, into frames: inout [Float]) -> Int {
    guard let block = CMSampleBufferGetDataBuffer(sample) else { return 0 }
    let count = CMBlockBufferGetDataLength(block) / (4 * channels)
    guard count > 0 else { return 0 }
    if frames.count < count * channels { frames = [Float](repeating: 0, count: count * channels) }
    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * channels * 4, destination: &frames)
    return count
  }

  /// Keeps every `probeStep`-th sample of what is about to be taken apart.
  private func keep(_ frames: [Float], count: Int, from: Int64) {
    guard let probe else { return }
    let step = Int64(Self.probeStep)
    var place = max(0, (from + step - 1) / step * step)
    while place < from + Int64(count) {
      probe[Int(place % capacity / step)] = frames[Int(place - from) * channels]
      place += step
    }
  }

  /// The song as a file. A song from the network is fetched once more: only
  /// files can be read ahead.
  private func localAsset() -> AVAsset? {
    guard let url = (source as? AVURLAsset)?.url else { return source }
    if url.isFileURL { return source }
    if let downloaded { return Self.asset(at: downloaded) }
    let done = DispatchSemaphore(value: 0)
    var file: URL?
    let task = URLSession.shared.downloadTask(with: url) { temporary, response, _ in
      defer { done.signal() }
      guard let temporary else { return }
      if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return }
      let name = (response?.suggestedFilename as NSString?)?.pathExtension ?? ""
      let kept = FileManager.default.temporaryDirectory
        .appendingPathComponent("mornye-parts-\(UUID().uuidString)")
        .appendingPathExtension(url.pathExtension.isEmpty ? name : url.pathExtension)
      do {
        try FileManager.default.moveItem(at: temporary, to: kept)
        file = kept
      } catch {}
    }
    lock.lock()
    download = task
    let stop = closed
    lock.unlock()
    if stop { return nil }
    task.resume()
    while done.wait(timeout: .now() + 0.5) == .timedOut {
      if task.countOfBytesReceived > Self.largestDownload || task.countOfBytesExpectedToReceive > Self.largestDownload {
        task.cancel()
      }
    }
    lock.lock()
    downloaded = file
    download = nil
    lock.unlock()
    return file.map(Self.asset(at:))
  }

  private static func asset(at url: URL) -> AVAsset {
    AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
  }
}
