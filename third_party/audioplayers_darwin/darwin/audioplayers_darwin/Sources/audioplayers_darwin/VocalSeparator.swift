import AVFoundation
import AudioToolbox
import os

/// How loud each part of a song plays, 1 for the way it was mixed.
struct VocalLevels: Equatable {
  var voice = 1.0
  var music = 1.0

  var changesSong: Bool { voice < 1 || music < 1 }

  /// Sliders move evenly for the ear.
  static func gain(_ level: Double) -> Float { level.isFinite ? Float(pow(max(0, min(1, level)), 1.5)) : 1 }
}

/// Turns the singer or the music of one song down.
///
/// A worker decodes the song a second time, ahead of the player, and takes
/// the voice out of it with Apple's sound isolation unit. The item's tap
/// then mixes the song and that voice at the same place of the song, so the
/// sound stays in time with the lyrics although the unit is 0.13 s late.
///
/// `mix` runs on the render thread: it neither allocates nor waits.
final class VocalSeparator {
  enum State: String {
    /// Nothing asked for: the song plays as it is.
    case off
    /// The voice at this place is not there yet.
    case preparing
    case ready
    /// This song cannot be separated.
    case unavailable
    /// The device takes longer than the song lasts.
    case slow
  }

  /// The high quality voice of the unit; the older one leaves most of a
  /// singer in the music.
  static let supported: Bool = {
    guard #available(iOS 18.0, macOS 15.0, *) else { return false }
    guard let unit = makeUnit(sampleRate: 44_100, channels: 2) else { return false }
    AudioUnitUninitialize(unit)
    AudioComponentInstanceDispose(unit)
    return true
  }()

  private static let slice = 2048
  /// Seconds the worker stays ahead of the player, keeps behind it, and
  /// feeds the unit before the first place it needs.
  private static let ahead = 8.0
  private static let behind = 2.0
  private static let warmUp = 0.4
  /// Seconds of voice that have to be there before a jump lands.
  private static let margin = 0.15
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
  private var levels = VocalLevels()
  private var armed = false
  private var closed = false
  private var failure: State?
  private var playhead: Int64 = 0
  /// Where the player is about to jump, and until when to believe it. It
  /// plays on at the old place meanwhile, which must not call the worker back.
  private var jump: (to: Int64, until: Double)?
  /// The place of the newest jump: an older one stops waiting for its own.
  private var newest: Int64 = -1
  /// Where the song ends, once the worker got there: nobody sings after it.
  private var end = Int64.max
  /// The place the worker should start again from.
  private var restart: Int64?
  /// The voice held in `voice`, as positions in the song.
  private var from: Int64 = 0
  private var to: Int64 = 0
  private var sampleRate = 0.0
  private var channels = 0
  private var working = false
  private var download: URLSessionDownloadTask?
  private var downloaded: URL?

  // Allocated once by `configure`; written by the worker at places the
  // player has not reached.
  private var voice: [UnsafeMutablePointer<Float>] = []
  private var probe: UnsafeMutablePointer<Float>?
  private var capacity: Int64 = 0

  // Render thread only.
  /// What the song is multiplied by, and what of the voice is added to it.
  private var music: Float = 1
  private var added: Float = 0
  private var trim: Float = 1
  private var leaving = false
  private var expected: Int64 = .min
  private var seen = (from: Int64(0), to: Int64(0), end: Int64.max, voice: Float(1), music: Float(1), wanted: false)
  private var mismatches = 0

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
    for buffer in voice { buffer.deallocate() }
    probe?.deallocate()
  }

  /// Whether anything needs the voice. Call with the lock held.
  private var wanted: Bool { armed || levels.changesSong }

  /// `armed` prepares the voice while the sliders are open, before one moves.
  func set(levels: VocalLevels, armed: Bool) {
    lock.lock()
    self.levels = levels
    self.armed = armed
    lock.unlock()
    work()
  }

  /// Stops the worker for good.
  func close() {
    lock.lock()
    closed = true
    download?.cancel()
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
    capacity = Int64(((Self.ahead + Self.behind + 2) * sampleRate / step).rounded() * step)
    voice = (0..<channels).map { _ in Self.allocate(Int(capacity)) }
    probe = Self.allocate(Int(capacity) / Self.probeStep + 1)
    self.channels = channels
    self.sampleRate = sampleRate
    playhead = Int64(position * sampleRate)
    lock.unlock()
    work()
  }

  /// Whether the voice at `place` is known. Call with the lock held.
  private func holds(_ place: Int64) -> Bool {
    place >= from && (place < to || (to == end && place >= end))
  }

  var state: State {
    lock.lock()
    defer { lock.unlock() }
    if let failure { return failure }
    guard wanted else { return .off }
    return holds(playhead) ? .ready : .preparing
  }

  /// How loud the singer and the music are around `seconds`, from 0 to about
  /// 0.4, before the sliders turn them down.
  func loudness(at seconds: Double) -> (voice: Double, music: Double) {
    lock.lock()
    let (from, to, rate) = (self.from, self.to, sampleRate)
    lock.unlock()
    guard rate > 0, seconds.isFinite, let samples = voice.first, let probe else { return (0, 0) }
    let step = Int64(Self.probeStep)
    let end = Int64(seconds * rate) / step * step
    let start = end - Int64(rate * 0.05) / step * step
    guard start >= from, end <= to, end > start else { return (0, 0) }
    var sums: (voice: Float, music: Float) = (0, 0)
    for position in stride(from: start, to: end, by: Int(step)) {
      let sung = samples[Int(position % capacity)]
      let rest = probe[Int(position % capacity / step)] - sung
      sums.voice += sung * sung
      sums.music += rest * rest
    }
    let count = Float((end - start) / step)
    return (Double((sums.voice / count).squareRoot()), Double((sums.music / count).squareRoot()))
  }

  /// Waits a moment for the voice at `seconds`, so a jump in the song does
  /// not let the part through that was turned down.
  func prepare(at seconds: Double) async {
    guard let position = ask(for: seconds) else { return }
    work()
    for _ in 0..<50 {
      try? await Task.sleep(nanoseconds: 10_000_000)
      if answered(position) { return }
    }
  }

  /// The place to wait for, or nil when there is nothing to wait for.
  private func ask(for seconds: Double) -> Int64? {
    lock.lock()
    defer { lock.unlock() }
    guard failure == nil, !closed, levels.changesSong, sampleRate > 0, seconds.isFinite else { return nil }
    let position = Int64(max(0, seconds) * sampleRate)
    newest = position
    if holds(position), holds(position + Int64(sampleRate * Self.margin)) { return nil }
    restart = position
    playhead = position
    jump = (position, CACurrentMediaTime() + 1.5)
    return position
  }

  private func answered(_ position: Int64) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return failure != nil || closed || position != newest
      || (restart == nil && holds(position) && holds(position + Int64(sampleRate * Self.margin)))
  }

  // MARK: Render thread

  /// Mixes `frames` frames of the song from `start` at the levels asked for.
  func mix(_ list: UnsafeMutableAudioBufferListPointer, frames: Int, start: CMTime) {
    let count = Int64(frames)
    guard frames > 0, start.isNumeric, capacity > 0, list.count == voice.count else { return }
    let position = CMTimeConvertScale(
      start, timescale: CMTimeScale(sampleRate), method: .roundHalfAwayFromZero).value
    let jumped = position != expected
    expected = position + count
    var signal = false
    if lock.try() {
      let wanted = failure == nil && self.wanted
      let mixed = failure == nil ? levels : VocalLevels()
      seen = (from, to, end, VocalLevels.gain(mixed.voice), VocalLevels.gain(mixed.music), wanted)
      if let target = jump, abs(position - target.to) < Int64(sampleRate / 2) || CACurrentMediaTime() > target.until {
        jump = nil
      }
      leaving = jump != nil
      if !leaving { playhead = position }
      if wanted, !leaving, restart == nil,
        position < from || (to != end && position > to + Int64(sampleRate / 2))
      {
        restart = max(0, position)
        signal = true
      }
      lock.unlock()
    }
    if signal || seen.wanted { wake.signal() }

    guard seen.voice < 1 || seen.music < 1 || music < 1 || added != 0 || trim < 1 else { return }
    let first = max(position, seen.from, 0)
    let last = min(position + count, seen.to)
    let known = last > first && agrees(list, position: position, first: first, last: last)
    // Without the voice only the whole song can be turned down. Where the
    // voice ends early its share fades out before it does.
    let whole = known && (last == position + count || last == seen.end)
    var target = (music: seen.music, added: whole ? seen.voice - seen.music : 0)
    // The last blocks before a jump: silence rather than the singer.
    if leaving, !known { target = (0, 0) }
    if jumped || !known { added = whole ? target.added : 0 }
    if jumped { music = target.music }
    let start = known ? Int(first - position) : 0
    let length = known ? Int(last - first) : 0
    let slope = min(frames, 1024)
    let fade = whole ? min(length, 1024) : length
    var peak: Float = 0
    for (channel, buffer) in list.enumerated() {
      guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
      let samples = voice[channel]
      var place = Int(first % capacity)
      var (song, sung) = (music, added)
      let step = (
        song: (target.music - music) / Float(slope), sung: fade > 0 ? (target.added - added) / Float(fade) : 0
      )
      for index in 0..<frames {
        if index < slope { song += step.song } else { song = target.music }
        var value = data[index] * song
        if index >= start, index < start + length {
          if index - start < fade { sung += step.sung } else { sung = target.added }
          value += samples[place] * sung
          place += 1
          if place == Int(capacity) { place = 0 }
        }
        data[index] = value
        peak = max(peak, abs(value))
      }
    }
    music = target.music
    added = target.added
    limit(list, frames: frames, peak: peak)
  }

  /// The music alone can be louder than the song was with the singer in it.
  private func limit(_ list: UnsafeMutableAudioBufferListPointer, frames: Int, peak: Float) {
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

  private static func allocate(_ count: Int) -> UnsafeMutablePointer<Float> {
    let buffer = UnsafeMutablePointer<Float>.allocate(capacity: count)
    buffer.initialize(repeating: 0, count: count)
    return buffer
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
        Thread.current.name = "Mornye vocals"
        self?.run()
      }
    }
    wake.signal()
  }

  private func fail(_ state: State) {
    lock.lock()
    failure = state
    working = false
    lock.unlock()
  }

  private func run() {
    guard !live, let asset = localAsset() else {
      fail(.unavailable)
      return
    }
    guard let track = asset.tracks(withMediaType: .audio).first,
      let unit = Self.makeUnit(sampleRate: sampleRate, channels: channels)
    else {
      fail(.unavailable)
      return
    }
    let feed = Feed(channels: channels)
    feed.connect(unit)
    defer {
      AudioUnitUninitialize(unit)
      AudioComponentInstanceDispose(unit)
    }
    var latency = 0.0
    var size = UInt32(MemoryLayout<Double>.size)
    AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &latency, &size)
    var failures = 0
    while true {
      lock.lock()
      let start = restart ?? max(0, playhead)
      restart = nil
      from = start
      to = start
      end = .max
      let stop = closed || !wanted
      if stop { working = false }
      lock.unlock()
      if stop { return }
      AudioUnitReset(unit, kAudioUnitScope_Global, 0)
      switch separate(asset, track, unit, feed, delay: Int64((latency * sampleRate).rounded()), at: start) {
      case .again:
        failures = 0
      case .stopped:
        return
      case .slow:
        fail(.slow)
        return
      case .failed:
        // The system can take a reader away, as when the app leaves the
        // screen. A song it cannot read at all fails every time.
        failures += 1
        if failures > 4 {
          fail(.unavailable)
          return
        }
        Thread.sleep(forTimeInterval: 0.2 * Double(failures))
      }
    }
  }

  private enum Outcome { case again, stopped, slow, failed }

  /// Fills `voice` from `start` on, staying ahead of the player, until
  /// another place is asked for or nobody wants the voice.
  private func separate(
    _ asset: AVAsset, _ track: AVAssetTrack, _ unit: AudioUnit, _ feed: Feed, delay: Int64, at start: Int64
  ) -> Outcome {
    let scale = CMTimeScale(sampleRate)
    let begin = max(0, start - Int64(Self.warmUp * sampleRate))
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

    feed.clear()
    var ended = false
    // The place in the song of the next frame that enters the unit, and of
    // the next one that leaves it.
    var decoded: Int64 = -1
    var place: Int64 = 0
    var finish = Int64.max
    var time = AudioTimeStamp()
    time.mFlags = .sampleTimeValid
    let list = AudioBufferList.allocate(maximumBuffers: channels)
    let block = (0..<channels).map { _ in Self.allocate(Self.slice) }
    defer {
      free(list.unsafeMutablePointer)
      for buffer in block { buffer.deallocate() }
    }
    var busy = 0.0
    var made = 0

    while true {
      lock.lock()
      let stopped = closed || !wanted
      if stopped { working = false }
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
      if decoded >= 0, place - player > Int64(Self.ahead * sampleRate) {
        _ = wake.wait(timeout: .now() + 0.25)
        continue
      }
      let clock = CACurrentMediaTime()
      while !ended, feed.count < Self.slice {
        guard let sample = output.copyNextSampleBuffer() else {
          if reader.status == .failed || reader.status == .cancelled { return .failed }
          ended = true
          if decoded < 0 { place = start }
          finish = decoded < 0 ? start : decoded
          break
        }
        let at = CMTimeConvertScale(
          CMSampleBufferGetPresentationTimeStamp(sample), timescale: scale, method: .roundHalfAwayFromZero
        ).value
        if decoded < 0 {
          decoded = at
          place = at - delay
        }
        decoded += Int64(feed.append(sample))
      }
      if decoded < 0 { continue }
      feed.keep(in: probe, step: Int64(Self.probeStep), capacity: capacity, from: place + delay, frames: Self.slice)
      for channel in 0..<channels {
        list[channel] = AudioBuffer(
          mNumberChannels: 1, mDataByteSize: UInt32(Self.slice * 4), mData: UnsafeMutableRawPointer(block[channel]))
      }
      var flags = AudioUnitRenderActionFlags()
      guard AudioUnitRender(unit, &flags, &time, 0, UInt32(Self.slice), list.unsafeMutablePointer) == noErr
      else { return .failed }
      time.mSampleTime += Double(Self.slice)
      let next = place + Int64(Self.slice)
      let first = max(place, start)
      if next > first {
        for channel in 0..<channels {
          guard let data = list[channel].mData?.assumingMemoryBound(to: Float.self) else { continue }
          var index = Int(first % capacity)
          for frame in Int(first - place)..<Self.slice {
            voice[channel][index] = data[frame]
            index += 1
            if index == Int(capacity) { index = 0 }
          }
        }
        lock.lock()
        to = next
        from = max(from, next - capacity + Int64(sampleRate))
        lock.unlock()
      }
      place = next
      busy += CACurrentMediaTime() - clock
      made += Self.slice
      // Judged over a few seconds of song: one slow moment is no verdict.
      if made > Int(sampleRate * 6), busy > Double(made) / sampleRate * 0.8 { return .slow }
      if made > Int(sampleRate * 12) { (busy, made) = (busy / 2, made / 2) }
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
        .appendingPathComponent("mornye-vocals-\(UUID().uuidString)")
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

  private static func makeUnit(sampleRate: Double, channels: Int) -> AudioUnit? {
    guard #available(iOS 18.0, macOS 15.0, *) else { return nil }
    var description = AudioComponentDescription(
      componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
      componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
    guard let component = AudioComponentFindNext(nil, &description) else { return nil }
    var created: AudioUnit?
    guard AudioComponentInstanceNew(component, &created) == noErr, let unit = created else { return nil }
    var format = AudioStreamBasicDescription(
      mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
      mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
      mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0)
    let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    var maximum = UInt32(slice)
    let ready =
      AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, size) == noErr
      && AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, size) == noErr
      && AudioUnitSetProperty(
        unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maximum,
        UInt32(MemoryLayout<UInt32>.size)) == noErr
      && AudioUnitSetParameter(
        unit, kAUSoundIsolationParam_SoundToIsolate, kAudioUnitScope_Global, 0,
        AudioUnitParameterValue(kAUSoundIsolationSoundType_HighQualityVoice), 0) == noErr
      && AudioUnitSetParameter(
        unit, kAUSoundIsolationParam_WetDryMixPercent, kAudioUnitScope_Global, 0, 100, 0) == noErr
      && AudioUnitInitialize(unit) == noErr
    guard ready else {
      AudioComponentInstanceDispose(unit)
      return nil
    }
    return unit
  }
}

/// The decoded song on its way into the unit.
private final class Feed {
  private let channels: Int
  private var samples: [[Float]]
  private var read = 0

  init(channels: Int) {
    self.channels = channels
    samples = Array(repeating: [], count: channels)
  }

  var count: Int { samples[0].count - read }

  func clear() {
    for channel in 0..<channels { samples[channel].removeAll(keepingCapacity: true) }
    read = 0
  }

  func connect(_ unit: AudioUnit) {
    var callback = AURenderCallbackStruct(
      inputProc: { context, _, _, _, frames, data in
        guard let data else { return kAudio_ParamError }
        Unmanaged<Feed>.fromOpaque(context).takeUnretainedValue()
          .pull(UnsafeMutableAudioBufferListPointer(data), Int(frames))
        return noErr
      }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
    AudioUnitSetProperty(
      unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
      UInt32(MemoryLayout<AURenderCallbackStruct>.size))
  }

  /// Adds the interleaved frames of `sample` and returns how many they are.
  func append(_ sample: CMSampleBuffer) -> Int {
    if read > 32_768 {
      for channel in 0..<channels { samples[channel].removeFirst(read) }
      read = 0
    }
    guard let block = CMSampleBufferGetDataBuffer(sample) else { return 0 }
    let frames = CMBlockBufferGetDataLength(block) / (4 * channels)
    guard frames > 0 else { return 0 }
    var values = [Float](repeating: 0, count: frames * channels)
    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: frames * channels * 4, destination: &values)
    for channel in 0..<channels {
      samples[channel].reserveCapacity(samples[channel].count + frames)
      for frame in 0..<frames { samples[channel].append(values[frame * channels + channel]) }
    }
    return frames
  }

  /// Keeps every `step`-th sample of what is about to enter the unit.
  func keep(in probe: UnsafeMutablePointer<Float>?, step: Int64, capacity: Int64, from: Int64, frames: Int) {
    guard let probe else { return }
    var place = (from + step - 1) / step * step
    while place < from + Int64(frames) {
      let index = read + Int(place - from)
      if place >= 0 {
        probe[Int(place % capacity / step)] = index < samples[0].count ? samples[0][index] : 0
      }
      place += step
    }
  }

  /// Past the end of the song the unit hears silence.
  private func pull(_ list: UnsafeMutableAudioBufferListPointer, _ frames: Int) {
    let held = min(frames, count)
    for (channel, buffer) in list.enumerated() {
      guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
      for frame in 0..<held { data[frame] = samples[min(channel, channels - 1)][read + frame] }
      for frame in held..<max(held, frames) { data[frame] = 0 }
    }
    read += held
  }
}
