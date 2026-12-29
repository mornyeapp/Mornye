import 'dart:math' as math;
import 'dart:typed_data';

enum EqualizerFilterType {
  peak('peak'),
  lowShelf('lowshelf'),
  highShelf('highshelf');

  const EqualizerFilterType(this.nativeName);

  /// The name in saved settings and in the native configuration.
  final String nativeName;
}

/// One filter of the parametric equalizer: a second order section from the
/// Audio EQ Cookbook (https://www.w3.org/TR/audio-eq-cookbook/).
class EqualizerFilter {
  const EqualizerFilter({
    this.type = EqualizerFilterType.peak,
    this.frequency = 1000,
    this.gain = 0,
    this.q = 1,
    this.enabled = true,
  });

  static const minFrequency = 20.0, maxFrequency = 20000.0;
  static const maxGain = 24.0;
  static const minQ = 0.1, maxQ = 20.0;

  /// The Q of a shelf that names none: the steepest without overshoot.
  static const shelfQ = 0.707;

  final EqualizerFilterType type;
  final double frequency, gain, q;
  final bool enabled;

  static const _tenOverLn10 = 10 / math.ln10;

  /// Gain in dB at [hz], from the analog prototype. The digital filter
  /// differs only close to half the sample rate.
  double responseAt(double hz) {
    if (!enabled || gain == 0) return 0;
    final a = math.pow(10, gain / 40).toDouble();
    return _responseAtPrepared(hz, a, a * a, 1 / (q * q), 1 / frequency);
  }

  double _responseAtPrepared(
    double hz,
    double a,
    double a2,
    double invQ2,
    double invFrequency,
  ) {
    final w = hz * invFrequency;
    final w2 = w * w;
    switch (type) {
      case EqualizerFilterType.peak:
        final diff = 1 - w2;
        final pass = diff * diff;
        final w2InvQ2 = w2 * invQ2;
        return _tenOverLn10 *
            math.log((pass + a2 * w2InvQ2) / (pass + w2InvQ2 / a2));
      case EqualizerFilterType.lowShelf:
      case EqualizerFilterType.highShelf:
        final damping = a * w2 * invQ2;
        final dLow = a - w2;
        final dHigh = 1 - a * w2;
        final low = dLow * dLow + damping;
        final high = dHigh * dHigh + damping;
        final ratio = type == EqualizerFilterType.lowShelf
            ? low / high
            : high / low;
        return _tenOverLn10 * math.log(a2 * ratio);
    }
  }

  EqualizerFilter copyWith({
    EqualizerFilterType? type,
    double? frequency,
    double? gain,
    double? q,
    bool? enabled,
  }) => EqualizerFilter(
    type: type ?? this.type,
    frequency: frequency ?? this.frequency,
    gain: gain ?? this.gain,
    q: q ?? this.q,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {
    'type': type.nativeName,
    'frequency': frequency,
    'gain': gain,
    'q': q,
    'enabled': enabled,
  };

  /// Null for an entry that is not a filter. Values are brought into range.
  static EqualizerFilter? fromJson(Object? json) {
    if (json is! Map) return null;
    final frequency = json['frequency'], gain = json['gain'], q = json['q'];
    if (frequency is! num || gain is! num || q is! num) return null;
    if (!frequency.isFinite || !gain.isFinite || !q.isFinite) return null;
    return EqualizerFilter(
      type: EqualizerFilterType.values.firstWhere(
        (type) => type.nativeName == json['type'],
        orElse: () => EqualizerFilterType.peak,
      ),
      frequency: frequency.toDouble().clamp(minFrequency, maxFrequency),
      gain: gain.toDouble().clamp(-maxGain, maxGain),
      q: q.toDouble().clamp(minQ, maxQ),
      enabled: json['enabled'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EqualizerFilter &&
      other.type == type &&
      other.frequency == frequency &&
      other.gain == gain &&
      other.q == q &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(type, frequency, gain, q, enabled);
}

/// Portable EQ settings: a graphic equalizer of fixed bands, or the
/// [filters] of a parametric one while [parametric] is set. Gains are
/// independent of the system volume.
class EqualizerSettings {
  const EqualizerSettings({
    this.enabled = false,
    this.parametric = false,
    this.filters = const [],
    this.correction = const [],
    this.gains = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.preamp = 0,
    this.bass = 0,
    this.treble = 0,
    this.balance = 0,
    this.autoHeadroom = true,
    this.limiter = true,
    this.compressor = false,
    this.threshold = -18,
    this.ratio = 3,
    this.attack = 10,
    this.release = 150,
  });

  static const bandCounts = [5, 10, 15, 31];

  /// The most parametric filters kept.
  static const maxFilters = 20;

  final bool enabled, autoHeadroom, limiter, compressor;

  /// Whether [filters] shape the sound in place of [gains], [bass] and
  /// [treble], which are kept for the way back.
  final bool parametric;
  final List<EqualizerFilter> filters;

  /// The headphones' own correction, which plays under the listener's sound.
  /// It belongs to the output, so it is never saved or shared with these
  /// settings.
  final List<EqualizerFilter> correction;
  final List<double> gains;
  final double preamp, bass, treble, balance;
  final double threshold, ratio, attack, release;

  static const _centers = <int, List<double>>{
    5: [63, 250, 1000, 4000, 16000],
    10: [31.25, 62.5, 125, 250, 500, 1000, 2000, 4000, 8000, 16000],
    15: [
      25,
      40,
      63,
      100,
      160,
      250,
      400,
      630,
      1000,
      1600,
      2500,
      4000,
      6300,
      10000,
      16000,
    ],
    31: [
      20,
      25,
      31.5,
      40,
      50,
      63,
      80,
      100,
      125,
      160,
      200,
      250,
      315,
      400,
      500,
      630,
      800,
      1000,
      1250,
      1600,
      2000,
      2500,
      3150,
      4000,
      5000,
      6300,
      8000,
      10000,
      12500,
      16000,
      20000,
    ],
  };

  List<double> get frequencies => frequenciesOf(gains.length);

  /// The frequency in the middle of each of [bands] bands.
  static List<double> frequenciesOf(int bands) => _centers[bands]!;

  /// Tone controls merge into the graphic curve, identically on both OSes.
  List<double> get effectiveGains => [
    for (var i = 0; i < gains.length; i++)
      (gains[i] +
              bass / (1 + math.pow(frequencies[i] / 180, 2)) +
              treble / (1 + math.pow(5000 / frequencies[i], 2)))
          .clamp(-24.0, 24.0),
  ];

  /// Gain in dB at [hz] of the listener's own curve: the filters together, or
  /// the bands with the tone controls.
  double responseAt(double hz) => parametric
      ? filters.fold(0.0, (sum, filter) => sum + filter.responseAt(hz))
      : gainAt(hz, includeTone: true);

  /// Gain in dB at [hz] of the headphones' [correction].
  double correctionAt(double hz) =>
      correction.fold(0.0, (sum, filter) => sum + filter.responseAt(hz));

  static final Float64List _peakGridHz = Float64List.fromList([
    for (var step = 0; step <= 240; step++)
      20.0 * math.pow(2, step / 24).toDouble(),
  ]);

  static List<EqualizerFilter>? _lastPeakFilters;
  static double _lastPeakValue = 0;

  static List<EqualizerFilter>? _lastCorrection;
  static Float64List _lastCorrectionCurve = Float64List(0);

  /// [correction] on the peak grid.
  Float64List get _correctionCurve {
    if (!identical(correction, _lastCorrection)) {
      _lastCorrectionCurve = sampleFilters(correction, _peakGridHz);
      _lastCorrection = correction;
    }
    return _lastCorrectionCurve;
  }

  /// The highest point of the listener's curve and the correction together,
  /// or of the correction alone without [own].
  double _correctedPeak({required bool own}) {
    final corrected = _correctionCurve;
    final gains = !own
        ? null
        : parametric
        ? sampleParametricResponse(_peakGridHz)
        : _bandCurve();
    var peak = 0.0;
    for (var i = 0; i < corrected.length; i++) {
      peak = math.max(peak, corrected[i] + (gains?[i] ?? 0));
    }
    return peak;
  }

  /// The bands with the tone controls on the peak grid.
  Float64List _bandCurve() {
    final values = effectiveGains;
    return Float64List.fromList([
      for (final hz in _peakGridHz) _between(values, hz),
    ]);
  }

  /// Evaluates the combined parametric response across [frequenciesHz].
  Float64List sampleParametricResponse(List<double> frequenciesHz) =>
      sampleFilters(filters, frequenciesHz);

  /// The gain of [filters] together across [frequenciesHz], preparing each
  /// active filter's constants once instead of per sample point.
  static Float64List sampleFilters(
    List<EqualizerFilter> filters,
    List<double> frequenciesHz,
  ) {
    final total = Float64List(frequenciesHz.length);
    for (final filter in filters) {
      if (!filter.enabled || filter.gain == 0) continue;
      final a = math.pow(10, filter.gain / 40).toDouble();
      final a2 = a * a;
      final invQ2 = 1 / (filter.q * filter.q);
      final invFreq = 1 / filter.frequency;
      for (var i = 0; i < frequenciesHz.length; i++) {
        total[i] += filter._responseAtPrepared(
          frequenciesHz[i],
          a,
          a2,
          invQ2,
          invFreq,
        );
      }
    }
    return total;
  }

  /// The highest point of the parametric curve, looked for on a grid of 24
  /// points an octave and at every filter's own frequency.
  double get _filterPeak {
    if (identical(filters, _lastPeakFilters)) return _lastPeakValue;
    var activeCount = 0;
    for (final filter in filters) {
      if (filter.enabled && filter.gain != 0) activeCount++;
    }
    if (activeCount == 0) {
      _lastPeakFilters = filters;
      _lastPeakValue = 0;
      return 0;
    }
    final gridLen = _peakGridHz.length;
    final totals = Float64List(gridLen + filters.length);
    for (final filter in filters) {
      if (!filter.enabled || filter.gain == 0) continue;
      final a = math.pow(10, filter.gain / 40).toDouble();
      final a2 = a * a;
      final invQ2 = 1 / (filter.q * filter.q);
      final invFreq = 1 / filter.frequency;
      for (var i = 0; i < gridLen; i++) {
        totals[i] += filter._responseAtPrepared(
          _peakGridHz[i],
          a,
          a2,
          invQ2,
          invFreq,
        );
      }
      for (var j = 0; j < filters.length; j++) {
        totals[gridLen + j] += filter._responseAtPrepared(
          filters[j].frequency,
          a,
          a2,
          invQ2,
          invFreq,
        );
      }
    }
    var peak = 0.0;
    for (var i = 0; i < totals.length; i++) {
      if (totals[i] > peak) peak = totals[i];
    }
    _lastPeakFilters = filters;
    _lastPeakValue = peak;
    return peak;
  }

  /// How far the input is lowered to make room. The headphones' correction
  /// always gets its room, as the listener never set its boosts.
  double get headroom {
    final double peak;
    if (correction.isNotEmpty) {
      peak = _correctedPeak(own: autoHeadroom);
    } else if (!autoHeadroom) {
      return 0;
    } else {
      peak = parametric ? _filterPeak : effectiveGains.fold(0.0, math.max);
    }
    return peak.clamp(0.0, 24.0);
  }

  double get inputGain => (preamp - headroom).clamp(-48.0, 12.0);

  /// The song without this equalizer, about as loud as with it, so a
  /// comparison is not won by the louder one. The bands and the correction
  /// keep their number, which an engine needs to change over without a click.
  EqualizerSettings get bypassed {
    var level = 0.0;
    const from = 72, to = 200; // 160 Hz to 6.4 kHz on the peak grid
    final own = parametric
        ? sampleParametricResponse(_peakGridHz)
        : _bandCurve();
    final corrected = _correctionCurve;
    for (var i = from; i < to; i++) {
      level += own[i] + corrected[i];
    }
    return EqualizerSettings(
      enabled: enabled,
      parametric: parametric,
      // A gain of 0 would leave the filter out; this one is not heard.
      filters: [for (final filter in filters) filter.copyWith(gain: 0.001)],
      gains: List.filled(gains.length, 0),
      correction: [for (final filter in correction) filter.copyWith(gain: 0)],
      preamp: (inputGain + level / (to - from)).clamp(-24.0, 0.0),
      autoHeadroom: false,
      limiter: limiter,
    );
  }

  EqualizerSettings copyWith({
    bool? enabled,
    bool? parametric,
    List<EqualizerFilter>? filters,
    List<EqualizerFilter>? correction,
    List<double>? gains,
    double? preamp,
    double? bass,
    double? treble,
    double? balance,
    bool? autoHeadroom,
    bool? limiter,
    bool? compressor,
    double? threshold,
    double? ratio,
    double? attack,
    double? release,
  }) => EqualizerSettings(
    enabled: enabled ?? this.enabled,
    parametric: parametric ?? this.parametric,
    filters: filters == null
        ? this.filters
        : List.unmodifiable(filters.take(maxFilters)),
    correction: correction ?? this.correction,
    gains: gains == null ? this.gains : List.unmodifiable(gains),
    preamp: preamp ?? this.preamp,
    bass: bass ?? this.bass,
    treble: treble ?? this.treble,
    balance: balance ?? this.balance,
    autoHeadroom: autoHeadroom ?? this.autoHeadroom,
    limiter: limiter ?? this.limiter,
    compressor: compressor ?? this.compressor,
    threshold: threshold ?? this.threshold,
    ratio: ratio ?? this.ratio,
    attack: attack ?? this.attack,
    release: release ?? this.release,
  );

  EqualizerSettings withBandCount(int count) {
    if (!bandCounts.contains(count)) throw const FormatException('Band count');
    final next = EqualizerSettings(gains: List.filled(count, 0));
    return copyWith(gains: [for (final hz in next.frequencies) gainAt(hz)]);
  }

  /// A preset carries a sound; headroom, limiting, compression and balance
  /// stay as the listener set them.
  EqualizerSettings withToneOf(EqualizerSettings preset) => copyWith(
    parametric: preset.parametric,
    // A graphic preset leaves the listener's filters for the way back.
    filters: preset.parametric ? preset.filters : null,
    gains: preset.gains,
    preamp: preset.preamp,
    bass: preset.bass,
    treble: preset.treble,
  );

  double gainAt(double hz, {bool includeTone = false}) =>
      _between(includeTone ? effectiveGains : gains, hz);

  /// [values], one a band, at [hz].
  double _between(List<double> values, double hz) {
    final centers = frequencies;
    if (hz <= centers.first) return values.first;
    for (var index = 1; index < centers.length; index++) {
      if (hz <= centers[index]) {
        final fraction =
            math.log(hz / centers[index - 1]) /
            math.log(centers[index] / centers[index - 1]);
        return values[index - 1] +
            (values[index] - values[index - 1]) * fraction;
      }
    }
    return values.last;
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'parametric': parametric,
    'filters': [for (final filter in filters) filter.toJson()],
    'gains': gains,
    'preamp': preamp,
    'bass': bass,
    'treble': treble,
    'balance': balance,
    'autoHeadroom': autoHeadroom,
    'limiter': limiter,
    'compressor': compressor,
    'threshold': threshold,
    'ratio': ratio,
    'attack': attack,
    'release': release,
  };

  /// The configuration a native equalizer takes. Its `filters` are the
  /// parametric ones, with the bands sent flat, and the [correction].
  ///
  /// An engine that has bands alone sets [bandsOnly]: the correction then
  /// comes as part of the finest set of bands.
  Map<String, dynamic> toNative({bool bandsOnly = false}) {
    final folds = bandsOnly && correction.isNotEmpty;
    return {
      ...toJson(),
      'frequencies': folds
          ? _centers[31]
          : parametric
          ? _centers[10]
          : frequencies,
      'gains': folds
          ? _foldedGains()
          : parametric
          ? List.filled(10, 0.0)
          : effectiveGains,
      'inputGain': inputGain,
      'filters': folds || (!parametric && correction.isEmpty)
          ? null
          : [
              if (parametric)
                for (final filter in filters)
                  if (filter.enabled && filter.gain != 0) _native(filter),
              for (final filter in correction) _native(filter),
            ],
    };
  }

  static Map<String, dynamic> _native(EqualizerFilter filter) => {
    'type': filter.type.nativeName,
    'frequency': filter.frequency,
    'gain': filter.gain,
    'q': filter.q,
  };

  /// The listener's curve and the correction as the gains of 31 bands, each
  /// the average over the third of an octave it covers.
  List<double> _foldedGains() {
    const steps = 2;
    final around = [
      for (var step = -steps; step <= steps; step++)
        math.pow(2, step / (steps * 6)).toDouble(),
    ];
    final values = effectiveGains;
    double averageAround(double center) {
      var sum = 0.0;
      for (final factor in around) {
        final hz = center * factor;
        sum +=
            correctionAt(hz) +
            (parametric ? responseAt(hz) : _between(values, hz));
      }
      return (sum / around.length).clamp(-24.0, 24.0);
    }

    return [for (final center in _centers[31]!) averageAround(center)];
  }

  /// [filters] with their shelves drawn by wide peaks a third of an octave
  /// apart, for an engine that has no shelves.
  static List<EqualizerFilter> asPeaks(List<EqualizerFilter> filters) {
    final shelves = [
      for (final filter in filters)
        if (filter.type != EqualizerFilterType.peak) filter,
    ];
    final centers = _centers[31]!;
    final wanted = sampleFilters(shelves, centers);
    // Wide enough to leave no dips between two of them.
    final width = math.pow(2, .9);
    final q = math.sqrt(width) / (width - 1);
    var peaks = [
      for (final (i, hz) in centers.indexed)
        EqualizerFilter(frequency: hz, gain: wanted[i], q: q),
    ];
    // Neighbours reach into each other; half steps settle the sum.
    for (var round = 0; round < 20; round++) {
      final sum = sampleFilters(peaks, centers);
      peaks = [
        for (final (i, peak) in peaks.indexed)
          peak.copyWith(
            gain: (peak.gain + (wanted[i] - sum[i]) / 2).clamp(-24.0, 24.0),
          ),
      ];
    }
    return [
      for (final filter in filters)
        if (filter.type == EqualizerFilterType.peak) filter,
      for (final peak in peaks)
        if (peak.gain.abs() >= .05) peak,
    ];
  }

  factory EqualizerSettings.fromJson(Map<String, dynamic> json) {
    double number(String key, double fallback, double min, double max) {
      final value = json[key];
      if (value is! num || !value.isFinite) return fallback;
      return value.toDouble().clamp(min, max);
    }

    final raw = json['gains'];
    if (raw is! List ||
        !bandCounts.contains(raw.length) ||
        raw.any((v) => v is! num || !v.isFinite)) {
      throw const FormatException('Invalid equalizer bands');
    }
    final filters = json['filters'];
    return EqualizerSettings(
      enabled: json['enabled'] == true,
      parametric: json['parametric'] == true,
      filters: List.unmodifiable(
        (filters is List ? filters : const <Object?>[])
            .map(EqualizerFilter.fromJson)
            .nonNulls
            .take(maxFilters),
      ),
      gains: List.unmodifiable(
        raw.map((v) => (v as num).toDouble().clamp(-15.0, 15.0)),
      ),
      preamp: number('preamp', 0, -24, 12),
      bass: number('bass', 0, -12, 12),
      treble: number('treble', 0, -12, 12),
      balance: number('balance', 0, -1, 1),
      autoHeadroom: json['autoHeadroom'] != false,
      limiter: json['limiter'] != false,
      compressor: json['compressor'] == true,
      threshold: number('threshold', -18, -60, 0),
      ratio: number('ratio', 3, 1, 20),
      attack: number('attack', 10, 1, 100),
      release: number('release', 150, 20, 1000),
    );
  }
}

class EqualizerPreset {
  const EqualizerPreset(this.name, this.settings);
  final String name;
  final EqualizerSettings settings;

  Map<String, dynamic> toJson() => {
    'name': name,
    'settings': settings.toJson(),
  };

  factory EqualizerPreset.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final settings = json['settings'];
    if (name is! String ||
        name.trim().isEmpty ||
        name.length > 80 ||
        settings is! Map) {
      throw const FormatException('Invalid equalizer preset');
    }
    return EqualizerPreset(
      name.trim(),
      EqualizerSettings.fromJson(Map<String, dynamic>.from(settings)),
    );
  }

  static final builtIn = <EqualizerPreset>[
    const EqualizerPreset('Flat', EqualizerSettings()),
    for (final entry in <String, List<double>>{
      'Bass boost': [6, 5, 3, 1, 0, 0, 0, 0, 0, 0],
      'Treble boost': [0, 0, 0, 0, 0, 1, 2, 3, 4, 5],
      'Vocal': [-2, -2, -1, 0, 2, 3, 3, 2, 0, -1],
      'Rock': [4, 3, 1, -1, -2, 0, 2, 3, 4, 4],
      'Pop': [-1, 1, 3, 4, 3, 1, -1, -1, 1, 2],
      'Jazz': [3, 2, 1, 1, -1, -1, 0, 1, 2, 3],
      'Classical': [3, 2, 1, 0, -1, -1, 0, 1, 2, 3],
      'Electronic': [5, 4, 1, -1, -2, 0, 1, 3, 4, 4],
      'Acoustic': [3, 2, 1, 2, 2, 2, 3, 2, 1, 2],
    }.entries)
      EqualizerPreset(
        entry.key,
        EqualizerSettings(gains: List.unmodifiable(entry.value)),
      ),
  ];
}
