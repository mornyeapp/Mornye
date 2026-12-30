import AVFoundation
import AudioToolbox

/// Takes songs apart further than the unit of the system can. The app brings
/// it along, as this plugin does not know its library.
public protocol SongPartsModel: AnyObject {
  /// Adds frames of a left and a right sample.
  func push(_ frames: UnsafeBufferPointer<Float>)
  /// Whether `next` can go on without more of the song.
  var isFed: Bool { get }
  /// The song ends after what was added.
  func end()
  /// The next frames of drums, bass and vocals, each left and right, or nil
  /// when more of the song is needed. `hurry` uses more of the processor.
  func next(hurry: Bool) -> [Float]?
  /// Ends a `next` on another thread within a moment.
  func stop()
}

public enum SongParts {
  /// Opens the model at a path for a song with so many samples a second.
  public static var openModel: ((_ path: String, _ sampleRate: Int) -> SongPartsModel?)?
}

/// The parts that are taken out of a song. What they leave is everything
/// else, so all of them always add up to the song.
enum SongPart: Int, CaseIterable {
  case voice, drums, bass
}

/// Takes one song apart from one place on.
protocol SongPartsEngine: AnyObject {
  /// Which of the parts it makes.
  var parts: [SongPart] { get }
  /// Seconds of the song it wants to hear before the first place needed.
  var warmUp: Double { get }
  /// Seconds the player may get past what is made before a new start is the
  /// quicker way: what is being made may still reach it.
  var lateness: Double { get }
  /// Seconds of song that tell whether the device is fast enough.
  var trial: Double { get }
  /// Seconds of the song a `next` works on at least, however few come out
  /// at the end of it.
  var piece: Double { get }
  /// How many frames later than the song its parts come.
  var delay: Int64 { get }
  /// Whether `next` can go on without more of the song.
  var isFed: Bool { get }

  /// Forgets everything before a new place in the song.
  func start() -> Bool
  func push(_ frames: [Float], count: Int)
  func end()
  /// Hands the next frames of every part and channel to `use` and returns
  /// how many they are: none when it was stopped, nil when it cannot go on.
  func next(hurry: Bool, _ use: (SongPart, _ channel: Int, UnsafePointer<Float>, _ stride: Int, _ count: Int) -> Void)
    -> Int?
  /// Ends a `next` on another thread.
  func stop()
}

/// The parts of a downloaded model.
final class ModelEngine: SongPartsEngine {
  let parts: [SongPart] = [.voice, .drums, .bass]
  let warmUp = 1.0
  let lateness = 6.0
  let trial = 13.0
  let piece = 6.8
  let delay: Int64 = 0
  var isFed: Bool { current?.isFed ?? true }

  private static let order: [SongPart] = [.drums, .bass, .voice]
  private let path: String
  private let sampleRate: Int
  private let channels: Int
  private let lock = NSLock()
  // Guarded by `lock`.
  private var model: SongPartsModel?
  private var stopped = false
  private var stereo: [Float] = []

  init(path: String, sampleRate: Double, channels: Int) {
    self.path = path
    self.sampleRate = Int(sampleRate)
    self.channels = channels
  }

  func start() -> Bool {
    // Opened before the old one goes, so the model stays in the memory.
    let next = SongParts.openModel?(path, sampleRate)
    lock.lock()
    model = next
    stopped = false
    lock.unlock()
    return next != nil
  }

  private var current: SongPartsModel? {
    lock.lock()
    defer { lock.unlock() }
    return model
  }

  func push(_ frames: [Float], count: Int) {
    guard let model = current else { return }
    if channels == 2 {
      frames.withUnsafeBufferPointer { model.push(UnsafeBufferPointer(rebasing: $0.prefix(count * 2))) }
      return
    }
    stereo.removeAll(keepingCapacity: true)
    for index in 0..<count {
      stereo.append(frames[index])
      stereo.append(frames[index])
    }
    stereo.withUnsafeBufferPointer { model.push($0) }
  }

  func end() { current?.end() }

  private var wasStopped: Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }

  func next(hurry: Bool, _ use: (SongPart, Int, UnsafePointer<Float>, Int, Int) -> Void) -> Int? {
    guard let frames = current?.next(hurry: hurry) else { return wasStopped ? 0 : nil }
    let width = Self.order.count * 2
    let count = frames.count / width
    frames.withUnsafeBufferPointer { frames in
      guard let base = frames.baseAddress, count > 0 else { return }
      for (index, part) in Self.order.enumerated() {
        for channel in 0..<channels { use(part, channel, base + index * 2 + channel, width, count) }
      }
    }
    return count
  }

  func stop() {
    lock.lock()
    stopped = true
    let model = self.model
    lock.unlock()
    model?.stop()
  }
}

/// The singer, by the sound isolation unit of the system.
final class IsolationEngine: SongPartsEngine {
  /// The high quality voice of the unit; the older one leaves most of a
  /// singer in the music.
  static let isSupported: Bool = {
    guard let unit = makeUnit(sampleRate: 44_100, channels: 2) else { return false }
    AudioUnitUninitialize(unit)
    AudioComponentInstanceDispose(unit)
    return true
  }()

  let parts: [SongPart] = [.voice]
  let warmUp = 0.4
  let lateness = 0.5
  let trial = 6.0
  let piece = 0.0
  let delay: Int64
  var isFed: Bool { ended || held >= Self.slice }

  private static let slice = 2048
  private let unit: AudioUnit
  private let channels: Int
  private let list: UnsafeMutableAudioBufferListPointer
  private let block: [UnsafeMutablePointer<Float>]
  private var time = AudioTimeStamp()
  private var ended = false
  /// The song on its way into the unit.
  private var samples: [[Float]]
  private var read = 0

  init?(sampleRate: Double, channels: Int) {
    guard let unit = Self.makeUnit(sampleRate: sampleRate, channels: channels) else { return nil }
    self.unit = unit
    self.channels = channels
    var latency = 0.0
    var size = UInt32(MemoryLayout<Double>.size)
    AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &latency, &size)
    delay = Int64((latency * sampleRate).rounded())
    samples = Array(repeating: [], count: channels)
    list = AudioBufferList.allocate(maximumBuffers: channels)
    block = (0..<channels).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: Self.slice) }
    time.mFlags = .sampleTimeValid
    var callback = AURenderCallbackStruct(
      inputProc: { context, _, _, _, frames, data in
        guard let data else { return kAudio_ParamError }
        Unmanaged<IsolationEngine>.fromOpaque(context).takeUnretainedValue()
          .pull(UnsafeMutableAudioBufferListPointer(data), Int(frames))
        return noErr
      }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
    AudioUnitSetProperty(
      unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
      UInt32(MemoryLayout<AURenderCallbackStruct>.size))
  }

  deinit {
    AudioUnitUninitialize(unit)
    AudioComponentInstanceDispose(unit)
    free(list.unsafeMutablePointer)
    for buffer in block { buffer.deallocate() }
  }

  private var held: Int { samples[0].count - read }

  func start() -> Bool {
    for channel in 0..<channels { samples[channel].removeAll(keepingCapacity: true) }
    read = 0
    ended = false
    time.mSampleTime = 0
    return AudioUnitReset(unit, kAudioUnitScope_Global, 0) == noErr
  }

  func push(_ frames: [Float], count: Int) {
    if read > 32_768 {
      for channel in 0..<channels { samples[channel].removeFirst(read) }
      read = 0
    }
    for channel in 0..<channels {
      samples[channel].reserveCapacity(samples[channel].count + count)
      for frame in 0..<count { samples[channel].append(frames[frame * channels + channel]) }
    }
  }

  func end() { ended = true }

  func next(hurry: Bool, _ use: (SongPart, Int, UnsafePointer<Float>, Int, Int) -> Void) -> Int? {
    for channel in 0..<channels {
      list[channel] = AudioBuffer(
        mNumberChannels: 1, mDataByteSize: UInt32(Self.slice * 4), mData: UnsafeMutableRawPointer(block[channel]))
    }
    var flags = AudioUnitRenderActionFlags()
    guard AudioUnitRender(unit, &flags, &time, 0, UInt32(Self.slice), list.unsafeMutablePointer) == noErr
    else { return nil }
    time.mSampleTime += Double(Self.slice)
    for channel in 0..<channels {
      guard let data = list[channel].mData?.assumingMemoryBound(to: Float.self) else { continue }
      use(.voice, channel, data, 1, Self.slice)
    }
    return Self.slice
  }

  func stop() {}

  /// Past the end of the song the unit hears silence.
  private func pull(_ list: UnsafeMutableAudioBufferListPointer, _ frames: Int) {
    let known = min(frames, held)
    for (channel, buffer) in list.enumerated() {
      guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
      for frame in 0..<known { data[frame] = samples[min(channel, channels - 1)][read + frame] }
      for frame in known..<max(known, frames) { data[frame] = 0 }
    }
    read += known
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
