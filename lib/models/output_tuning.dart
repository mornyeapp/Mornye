import 'package:flutter/foundation.dart';

/// How samples are written for an output. [auto] takes the smallest format
/// that holds the song.
enum OutputSampleFormat {
  auto(0),
  pcm16(16),
  pcm24(24),
  pcm32(32),
  float32(32);

  const OutputSampleFormat(this.bits);

  final int bits;
}

/// How AAudio opens the device.
enum AAudioSharing { exclusive, shared }

/// What AAudio tunes a shared stream for. An exclusive one is always low
/// latency, which Android asks of it.
enum AAudioPerformance { lowLatency, none, powerSaving }

/// The values people set by hand for each way out. Every default leaves the
/// choice to the app, as it was before there was one.
@immutable
class OutputTuning {
  const OutputTuning({
    this.trackFormat = OutputSampleFormat.auto,
    this.trackBufferMs = 0,
    this.usbBits = 0,
    this.usbBufferMs = 0,
    this.usbQueueMs = 0,
    this.usbTransferMs = 0,
    this.usbGentleFilter = false,
    this.aaudioSharing = AAudioSharing.exclusive,
    this.aaudioPerformance = AAudioPerformance.lowLatency,
    this.aaudioFormat = OutputSampleFormat.auto,
    this.aaudioBursts = 0,
    this.computerFormat = OutputSampleFormat.auto,
    this.computerRate = 0,
    this.computerBufferMs = 0,
    this.computerDeviceBufferMs = 0,
    this.computerFilterTaps = 0,
  });

  /// Reads saved settings; a value this version does not offer becomes its
  /// default.
  factory OutputTuning.fromJson(Object? json) {
    if (json is! Map) return const OutputTuning();
    int number(String key, List<int> choices) {
      final value = json[key];
      return value is num && choices.contains(value) ? value.toInt() : 0;
    }

    T named<T extends Enum>(String key, List<T> values) => values.firstWhere(
      (value) => value.name == json[key],
      orElse: () => values.first,
    );

    return OutputTuning(
      trackFormat: named('trackFormat', trackFormats),
      trackBufferMs: number('trackBufferMs', trackBuffers),
      usbBits: number('usbBits', usbDepths),
      usbBufferMs: number('usbBufferMs', usbBuffers),
      usbQueueMs: number('usbQueueMs', usbQueues),
      usbTransferMs: number('usbTransferMs', usbTransfers),
      usbGentleFilter: json['usbGentleFilter'] == true,
      aaudioSharing: named('aaudioSharing', AAudioSharing.values),
      aaudioPerformance: named('aaudioPerformance', AAudioPerformance.values),
      aaudioFormat: named('aaudioFormat', OutputSampleFormat.values),
      aaudioBursts: number('aaudioBursts', aaudioBurstCounts),
      computerFormat: named('computerFormat', computerFormats),
      computerRate: number('computerRate', computerRates),
      computerBufferMs: number('computerBufferMs', computerBuffers),
      computerDeviceBufferMs: number(
        'computerDeviceBufferMs',
        computerDeviceBuffers,
      ),
      computerFilterTaps: number('computerFilterTaps', computerFilters),
    );
  }

  // The first of every list is the app's own choice.
  static const trackFormats = [
    OutputSampleFormat.auto,
    OutputSampleFormat.pcm16,
    OutputSampleFormat.float32,
  ];
  static const trackBuffers = [0, 250, 500, 1000, 2000];
  static const usbDepths = [0, 24, 32];
  static const usbBuffers = [0, 100, 250, 500, 1000, 2000];
  static const usbQueues = [0, 3000, 5000, 10000];
  static const usbTransfers = [0, 16, 32, 64, 128];
  static const aaudioBurstCounts = [0, 1, 2, 3, 4, 8, 16];
  static const computerFormats = [
    OutputSampleFormat.auto,
    OutputSampleFormat.pcm16,
    OutputSampleFormat.pcm32,
    OutputSampleFormat.float32,
  ];
  static const computerRates = [
    0,
    44100,
    48000,
    88200,
    96000,
    176400,
    192000,
    352800,
    384000,
  ];
  static const computerBuffers = [0, 50, 100, 400, 1000, 2000];
  static const computerDeviceBuffers = [0, 5, 10, 20, 50, 100, 200];
  static const computerFilters = [0, 8, 24, 32];

  /// Android's ordinary output, through the app's own engine.
  final OutputSampleFormat trackFormat;
  final int trackBufferMs;

  /// The smallest word both USB ways write; a song is padded, never cut.
  final int usbBits;

  /// The buffer of Android's track to a USB DAC.
  final int usbBufferMs;

  /// Direct USB: audio decoded ahead, and how much of it the bus has.
  /// The driver takes 64 KiB at once, so the first has no short choice.
  final int usbQueueMs;
  final int usbTransferMs;

  /// A resampling filter that starts to fall earlier and rings less.
  final bool usbGentleFilter;

  final AAudioSharing aaudioSharing;
  final AAudioPerformance aaudioPerformance;
  final OutputSampleFormat aaudioFormat;

  /// The device buffer in bursts, the pieces the hardware takes at once.
  final int aaudioBursts;

  /// Computers while the output is exclusive, through libmpv.
  final OutputSampleFormat computerFormat;
  final int computerRate;
  final int computerBufferMs;
  final int computerDeviceBufferMs;
  final int computerFilterTaps;

  OutputTuning copyWith({
    OutputSampleFormat? trackFormat,
    int? trackBufferMs,
    int? usbBits,
    int? usbBufferMs,
    int? usbQueueMs,
    int? usbTransferMs,
    bool? usbGentleFilter,
    AAudioSharing? aaudioSharing,
    AAudioPerformance? aaudioPerformance,
    OutputSampleFormat? aaudioFormat,
    int? aaudioBursts,
    OutputSampleFormat? computerFormat,
    int? computerRate,
    int? computerBufferMs,
    int? computerDeviceBufferMs,
    int? computerFilterTaps,
  }) => OutputTuning(
    trackFormat: trackFormat ?? this.trackFormat,
    trackBufferMs: trackBufferMs ?? this.trackBufferMs,
    usbBits: usbBits ?? this.usbBits,
    usbBufferMs: usbBufferMs ?? this.usbBufferMs,
    usbQueueMs: usbQueueMs ?? this.usbQueueMs,
    usbTransferMs: usbTransferMs ?? this.usbTransferMs,
    usbGentleFilter: usbGentleFilter ?? this.usbGentleFilter,
    aaudioSharing: aaudioSharing ?? this.aaudioSharing,
    aaudioPerformance: aaudioPerformance ?? this.aaudioPerformance,
    aaudioFormat: aaudioFormat ?? this.aaudioFormat,
    aaudioBursts: aaudioBursts ?? this.aaudioBursts,
    computerFormat: computerFormat ?? this.computerFormat,
    computerRate: computerRate ?? this.computerRate,
    computerBufferMs: computerBufferMs ?? this.computerBufferMs,
    computerDeviceBufferMs:
        computerDeviceBufferMs ?? this.computerDeviceBufferMs,
    computerFilterTaps: computerFilterTaps ?? this.computerFilterTaps,
  );

  Map<String, Object> toJson() => {
    'trackFormat': trackFormat.name,
    'trackBufferMs': trackBufferMs,
    'usbBits': usbBits,
    'usbBufferMs': usbBufferMs,
    'usbQueueMs': usbQueueMs,
    'usbTransferMs': usbTransferMs,
    'usbGentleFilter': usbGentleFilter,
    'aaudioSharing': aaudioSharing.name,
    'aaudioPerformance': aaudioPerformance.name,
    'aaudioFormat': aaudioFormat.name,
    'aaudioBursts': aaudioBursts,
    'computerFormat': computerFormat.name,
    'computerRate': computerRate,
    'computerBufferMs': computerBufferMs,
    'computerDeviceBufferMs': computerDeviceBufferMs,
    'computerFilterTaps': computerFilterTaps,
  };

  @override
  bool operator ==(Object other) =>
      other is OutputTuning && mapEquals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hashAll(toJson().values);
}

/// The saved form of [OutputTuning] inside the app's settings.
Map<String, Object> outputTuningToJson(OutputTuning tuning) => tuning.toJson();
