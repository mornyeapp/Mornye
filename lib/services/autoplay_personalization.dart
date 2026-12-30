import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/services/preference_blob_store.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('AutoplayLearning');
const _modelKey = 'autoplay_learning_model_v1';
const _modelStore = PreferenceBlobStore('autoplay_model_v1', {
  _modelKey: String,
});

/// Metadata only: signed URLs, credentials, artwork and audio never enter the
/// model. Source is used by the live session, not persisted as a feature.
class AutoplayLearningTrack {
  const AutoplayLearningTrack({
    required this.source,
    required this.title,
    required this.artist,
    this.album = '',
    this.genre = '',
    this.duration,
  });

  final String source, title, artist, album, genre;
  final Duration? duration;
}

/// The kind of output music plays on. Only the kind enters the model, never
/// a device's name or address; [unknown] adds no features.
enum AutoplayOutput {
  unknown(null),
  speaker('speaker'),
  wired('wired'),
  bluetooth('bluetooth'),

  /// A USB DAC, or a computer's output held in exclusive mode.
  dac('dac'),
  car('car'),

  /// Another device plays: a Cast receiver, AirPlay or a Link device.
  remote('remote');

  const AutoplayOutput(this.token);

  /// Hashed into the model, so it never changes once released.
  final String? token;
}

enum AutoplayFeedbackKind {
  /// Played on, through at least half of the song.
  listened,

  /// Skipped early, or after a short part of the song.
  skipped,

  /// Played again on purpose and kept playing.
  replayed,

  loved,

  playlisted,
}

/// One observation the model learns from. [weight] scales how far it moves
/// the model: an explicit choice, such as loving a song, counts more than
/// letting it play.
class AutoplayFeedback {
  const AutoplayFeedback({
    required this.kind,
    required this.track,
    required this.previous,
    required this.at,
    required this.reward,
    this.weight = 1,
    this.output = AutoplayOutput.unknown,
  });

  final AutoplayFeedbackKind kind;
  final AutoplayLearningTrack track;
  final AutoplayLearningTrack? previous;
  final DateTime at;
  final double reward, weight;

  /// Where the song played, as it played.
  final AutoplayOutput output;
}

String _text(String value) {
  final normalized = value.trim().toLowerCase();
  return normalized.length > 160 ? normalized.substring(0, 160) : normalized;
}

/// Stable FNV-1a, rather than String.hashCode (not stable across runtimes).
int _hash(String token) {
  var hash = 2166136261;
  for (final unit in token.codeUnits) {
    hash = ((hash ^ unit) * 16777619) & 0xffffffff;
  }
  return hash;
}

Set<String> _genres(String value) => value
    .split(RegExp(r'[,;/]'))
    .map(_text)
    .where((value) => value.isNotEmpty)
    .take(3)
    .toSet();

/// Online logistic regression with AdaGrad and hashed context interactions.
/// Two fixed arrays occupy 64 KiB regardless of Library/listening-history size.
/// The prior ranker supplies cold-start relevance; this model learns engagement.
///
/// Beside it, Thompson-sampling arms keep each artist's and genre's outcomes
/// as a Beta distribution, keyed by a hash so no names are stored. They react
/// within a few songs, and sampling them gives artists the listener has not
/// heard much a fair chance while skipped ones rarely return.
class AutoplayPreferenceModel {
  static const int dimensions = 4096;

  /// The most artists and genres the arms remember; the least known go first.
  static const int maxArms = 2048;
  final Float64List _weights = Float64List(dimensions);
  final Float64List _gradientSquares = Float64List(dimensions);
  // Hash of an artist or genre to its weighted (hits, misses).
  final Map<int, (double, double)> _arms = {};
  int _observations = 0;
  DateTime? _updatedAt;

  int get observations => _observations;

  int get arms => _arms.length;

  AutoplayPreferenceModel snapshot() {
    final copy = AutoplayPreferenceModel();
    copy._weights.setAll(0, _weights);
    copy._arms.addAll(_arms);
    copy._observations = _observations;
    return copy;
  }

  static int _artistArm(String artist) => _hash('arm:artist:$artist');
  static int _genreArm(String genre) => _hash('arm:genre:$genre');

  /// One Thompson sample of the arms, drawn for one refill.
  AutoplayExploration explore(Random random) =>
      AutoplayExploration._(this, random);

  /// How much the arms have seen of [artist], in weighted plays: 0 for an
  /// artist never heard or long forgotten.
  double artistEvidence(String artist) {
    final arm = _arms[_artistArm(_text(artist))];
    return arm == null ? 0 : arm.$1 + arm.$2;
  }

  void _reward(int arm, double reward, double weight) {
    final (hits, misses) = _arms.remove(arm) ?? (0.0, 0.0);
    // Re-inserted last, so the map keeps the latest arms at its end.
    _arms[arm] = (hits + weight * reward, misses + weight * (1 - reward));
    if (_arms.length <= maxArms) return;
    var least = _arms.keys.first;
    var evidence = double.infinity;
    for (final MapEntry(:key, value: (hits, misses)) in _arms.entries) {
      if (hits + misses < evidence) {
        least = key;
        evidence = hits + misses;
      }
    }
    _arms.remove(least);
  }

  Map<int, double> _features(
    AutoplayLearningTrack track,
    AutoplayLearningTrack? previous,
    DateTime at,
    AutoplayOutput output,
  ) {
    final artist = _text(track.artist), album = _text(track.album);
    final genres = _genres(track.genre);
    final previousArtist = _text(previous?.artist ?? '');
    final previousGenre = _text(previous?.genre ?? '');
    final period = at.hour ~/ 6;
    // Whether a song continues the previous one's artist or genre, so the
    // model learns how much variety the listener keeps playing through.
    final sameArtist = artist.isNotEmpty && artist == previousArtist;
    final sameGenre = genres.isNotEmpty && genres.contains(previousGenre);
    final tokens = <String>[
      if (artist.isNotEmpty) 'artist:$artist',
      if (artist.isNotEmpty && album.isNotEmpty) 'album:$artist|$album',
      if (track.title.trim().isNotEmpty) 'song:$artist|${_text(track.title)}',
      for (final genre in genres) 'genre:$genre',
      if (artist.isNotEmpty) 'time:$period|artist:$artist',
      for (final genre in genres) 'time:$period|genre:$genre',
      if (previousArtist.isNotEmpty && artist.isNotEmpty)
        'transition:$previousArtist|$artist',
      for (final genre in genres)
        if (previousGenre.isNotEmpty) 'transition:$previousGenre|$genre',
      if (previousArtist.isNotEmpty && artist.isNotEmpty)
        sameArtist ? 'flow:same-artist' : 'flow:new-artist',
      if (previousGenre.isNotEmpty && genres.isNotEmpty)
        sameGenre ? 'flow:same-genre' : 'flow:new-genre',
      if (track.duration != null && track.duration! > Duration.zero)
        'duration:${min(5, track.duration!.inSeconds ~/ 90)}',
    ];
    // Where and on which kind of day it plays. An unknown output adds
    // nothing, so the features stay as they were before this context.
    final route = output.token;
    final day = at.weekday >= DateTime.saturday ? 'weekend' : 'weekday';
    final context = <String>[
      if (route != null) ...[
        if (artist.isNotEmpty) 'output:$route|artist:$artist',
        for (final genre in genres) 'output:$route|genre:$genre',
        for (final genre in genres) 'day:$day|genre:$genre',
      ],
    ];
    final features = <int, double>{};
    void add(String token) {
      final hash = _hash(token);
      final index = hash & (dimensions - 1);
      final sign = (hash & 0x80000000) == 0 ? 1.0 : -1.0;
      features[index] = (features[index] ?? 0) + sign;
    }

    tokens.forEach(add);
    // The context takes the same scale as the other tokens without
    // joining the norm, so learned weights keep their effect.
    final norm = sqrt(features.values.fold(0.0, (sum, v) => sum + v * v));
    context.forEach(add);
    if (norm > 0) features.updateAll((_, value) => value / norm);
    return features;
  }

  double _probability(Map<int, double> features) {
    var logit = 0.0;
    for (final entry in features.entries) {
      logit += _weights[entry.key] * entry.value;
    }
    return 1 / (1 + exp(-logit.clamp(-20.0, 20.0)));
  }

  double preference(
    AutoplayLearningTrack track, {
    AutoplayLearningTrack? previous,
    required DateTime at,
    AutoplayOutput output = AutoplayOutput.unknown,
  }) => _probability(_features(track, previous, at, output));

  double rankAdjustment(
    AutoplayLearningTrack track, {
    required AutoplayLearningTrack previous,
    required DateTime at,
    AutoplayOutput output = AutoplayOutput.unknown,
  }) =>
      20 *
      min(1.0, _observations / 20) *
      (preference(track, previous: previous, at: at, output: output) - 0.5);

  void learn(
    AutoplayLearningTrack track, {
    AutoplayLearningTrack? previous,
    required DateTime at,
    required double reward,
    double weight = 1,
    AutoplayOutput output = AutoplayOutput.unknown,
  }) {
    if (!reward.isFinite || !weight.isFinite || weight <= 0) return;
    final features = _features(track, previous, at, output);
    if (features.isEmpty) return;
    final last = _updatedAt;
    var faded = last;
    if (last != null) {
      final days = at.difference(last).inDays;
      if (days > 0) {
        final decay = pow(0.98, min(90, days)).toDouble();
        for (var i = 0; i < dimensions; i++) {
          _weights[i] *= decay;
          _gradientSquares[i] *= decay;
        }
        _arms.updateAll((_, arm) => (arm.$1 * decay, arm.$2 * decay));
        _arms.removeWhere((_, arm) => arm.$1 + arm.$2 < 0.05);
        faded = last.add(Duration(days: days));
      }
    }
    final target = reward.clamp(0.0, 1.0);
    final strength = min(weight, 4.0);
    final artist = _text(track.artist);
    if (artist.isNotEmpty) _reward(_artistArm(artist), target, strength);
    for (final genre in _genres(track.genre)) {
      _reward(_genreArm(genre), target, strength);
    }
    final error = (_probability(features) - target) * strength;
    for (final entry in features.entries) {
      final i = entry.key;
      final gradient = error * entry.value + 0.001 * _weights[i];
      _gradientSquares[i] += gradient * gradient;
      _weights[i] =
          (_weights[i] - 0.18 * gradient / sqrt(_gradientSquares[i] + 0.01))
              .clamp(-8.0, 8.0);
    }
    _observations = min(1000000, _observations + 1);
    // Part of a day is kept, or listening every day would never fade.
    _updatedAt = faded ?? at;
  }

  String encode() {
    final data = ByteData(dimensions * 16);
    for (var i = 0; i < dimensions; i++) {
      data.setFloat64(i * 16, _weights[i], Endian.little);
      data.setFloat64(i * 16 + 8, _gradientSquares[i], Endian.little);
    }
    // Each arm: its hash, then weighted hits and misses, oldest first.
    final arms = ByteData(_arms.length * 12);
    var offset = 0;
    for (final MapEntry(:key, value: (hits, misses)) in _arms.entries) {
      arms.setUint32(offset, key, Endian.little);
      arms.setFloat32(offset + 4, hits, Endian.little);
      arms.setFloat32(offset + 8, misses, Endian.little);
      offset += 12;
    }
    return jsonEncode({
      'version': 2,
      'observations': _observations,
      'updatedAt': _updatedAt?.millisecondsSinceEpoch,
      'parameters': base64Encode(data.buffer.asUint8List()),
      'arms': base64Encode(arms.buffer.asUint8List()),
    });
  }

  static AutoplayPreferenceModel decode(String? raw) {
    final empty = AutoplayPreferenceModel();
    if (raw == null || raw.length > 140000) return empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return empty;
      // Version 1 predates the arms; its learning carries over.
      final version = decoded['version'];
      if (version != 1 && version != 2) return empty;
      final count = decoded['observations'];
      final parameters = decoded['parameters'];
      final updated = decoded['updatedAt'];
      final arms = version == 2 ? decoded['arms'] : '';
      if (count is! int ||
          count < 0 ||
          count > 1000000 ||
          parameters is! String ||
          arms is! String ||
          (updated != null && updated is! int)) {
        return empty;
      }
      final armBytes = base64Decode(arms);
      if (armBytes.length % 12 != 0 || armBytes.length > maxArms * 12) {
        return empty;
      }
      final bytes = base64Decode(parameters);
      if (bytes.length != dimensions * 16) return empty;
      final data = ByteData.sublistView(bytes);
      final model = AutoplayPreferenceModel();
      for (var i = 0; i < dimensions; i++) {
        final weight = data.getFloat64(i * 16, Endian.little);
        final square = data.getFloat64(i * 16 + 8, Endian.little);
        if (!weight.isFinite ||
            weight.abs() > 8 ||
            !square.isFinite ||
            square < 0 ||
            square > 1e9) {
          return empty;
        }
        model._weights[i] = weight;
        model._gradientSquares[i] = square;
      }
      final armData = ByteData.sublistView(armBytes);
      for (var offset = 0; offset < armBytes.length; offset += 12) {
        final hits = armData.getFloat32(offset + 4, Endian.little);
        final misses = armData.getFloat32(offset + 8, Endian.little);
        if (!hits.isFinite ||
            !misses.isFinite ||
            hits < 0 ||
            misses < 0 ||
            hits + misses > 1e6) {
          return empty;
        }
        model._arms[armData.getUint32(offset, Endian.little)] = (hits, misses);
      }
      model._observations = count;
      if (updated is int) {
        model._updatedAt = DateTime.fromMillisecondsSinceEpoch(updated);
      }
      return model;
    } catch (_) {
      // Invalid/older snapshots are a cold start, never a playback failure.
      return empty;
    }
  }
}

/// A Thompson sample of the model's arms for one refill: each artist and
/// genre draws one plausible rate of being enjoyed from its Beta
/// distribution, the same for all of its songs. Little-heard artists draw
/// widely, so they sometimes rank high; often skipped ones rarely do.
class AutoplayExploration {
  AutoplayExploration._(this._model, this._random);

  final AutoplayPreferenceModel _model;
  final Random _random;
  final _draws = <int, double>{};

  /// Up to ±2.5 for the artist and ±1 for the genres, growing with the
  /// model's observations as its learned preference does.
  double adjustment(AutoplayLearningTrack track) {
    final confidence = min(1.0, _model._observations / 20);
    if (confidence == 0) return 0;
    var total = 0.0;
    final artist = _text(track.artist);
    if (artist.isNotEmpty) {
      total += 5 * (_draw(AutoplayPreferenceModel._artistArm(artist)) - 0.5);
    }
    final genres = _genres(track.genre);
    if (genres.isNotEmpty) {
      var sum = 0.0;
      for (final genre in genres) {
        sum += _draw(AutoplayPreferenceModel._genreArm(genre));
      }
      total += 2 * (sum / genres.length - 0.5);
    }
    return confidence * total;
  }

  double _draw(int arm) => _draws[arm] ??= () {
    final (hits, misses) = _model._arms[arm] ?? (0.0, 0.0);
    final a = _gamma(1 + hits), b = _gamma(1 + misses);
    return a / (a + b);
  }();

  // Marsaglia and Tsang's method, for the shapes of at least 1 used here.
  double _gamma(double shape) {
    final d = shape - 1 / 3, c = 1 / sqrt(9 * d);
    while (true) {
      double x, v;
      do {
        x = _normal();
        v = 1 + c * x;
      } while (v <= 0);
      v = v * v * v;
      final u = _random.nextDouble();
      if (u < 1 - 0.0331 * x * x * x * x ||
          log(u) < 0.5 * x * x + d * (1 - v + log(v))) {
        return d * v;
      }
    }
  }

  // Box-Muller.
  double _normal() =>
      sqrt(-2 * log(1 - _random.nextDouble())) *
      cos(2 * pi * _random.nextDouble());
}

class _LearningSession {
  _LearningSession(this.track, this.previous, this.at, this.output);
  AutoplayLearningTrack track;
  final AutoplayLearningTrack? previous;
  final DateTime at;
  AutoplayOutput output;
  Duration listened = Duration.zero;
  Duration? lastElapsed;
  bool playing = false;
  bool replayed = false;
}

/// Independent of listening-statistics opt-in. This explicitly enabled feature
/// records actual audible elapsed time, not seek position or paused wall time.
class AutoplayPersonalization {
  AutoplayPersonalization({
    Future<String?> Function()? load,
    Future<void> Function(String)? save,
    Duration Function()? elapsed,
    DateTime Function()? now,
  }) : _load = load ?? _loadPreferences,
       _save = save ?? _savePreferences,
       _elapsed = elapsed ?? (Stopwatch()..start()).elapsedGetter,
       _now = now ?? DateTime.now;

  final Future<String?> Function() _load;
  final Future<void> Function(String) _save;
  final Duration Function() _elapsed;
  final DateTime Function() _now;
  AutoplayPreferenceModel _model = AutoplayPreferenceModel();
  Future<void>? _loading;
  Future<void> _writing = Future<void>.value();
  bool _loaded = false, _enabled = false, _disposed = false, _dirty = false;
  Timer? _saveTimer;
  _LearningSession? _session;
  AutoplayLearningTrack? _previous;
  AutoplayOutput _output = AutoplayOutput.unknown;
  final _pending = <AutoplayFeedback>[];
  final _feedback = StreamController<AutoplayFeedback>.broadcast();

  int get observations => _model.observations;

  /// The kind of output music plays on now, which a refill ranks with.
  AutoplayOutput get output => _output;

  /// A song keeps the output it began on; one that began before the output
  /// was known takes the first known one.
  set output(AutoplayOutput value) {
    _output = value;
    final session = _session;
    if (session != null && session.output == AutoplayOutput.unknown) {
      session.output = value;
    }
  }

  /// Whether learning is on, by its setting and the player mode.
  bool get enabled => _enabled && !_disposed;

  /// Each observation as the model learns it, only while learning is on.
  Stream<AutoplayFeedback> get feedback => _feedback.stream;

  AutoplayPreferenceModel? get rankingSnapshot =>
      _enabled && _loaded && !_disposed && _model.observations > 0
      ? _model.snapshot()
      : null;

  static Future<String?> _loadPreferences() async =>
      (await _modelStore.read(
            await SharedPreferences.getInstance(),
          )).values[_modelKey]
          as String?;

  static Future<void> _savePreferences(String value) async {
    await _modelStore.write(await SharedPreferences.getInstance(), {
      _modelKey: value,
    });
  }

  Future<void> ensureLoaded() => _loading ??= () async {
    try {
      _model = AutoplayPreferenceModel.decode(await _load());
    } catch (error) {
      _log.w('Learning unavailable; using ordinary autoplay: $error');
    }
    _loaded = true;
    // Feedback completed before disposal still belongs in the saved model.
    // Opt-out clears this buffer and prevents its application.
    if (_enabled) {
      for (final feedback in _pending) {
        _learn(feedback);
      }
    }
    _pending.clear();
  }();

  void setEnabled(bool enabled) {
    if (_disposed || _enabled == enabled) return;
    _enabled = enabled;
    _session = null;
    _previous = null;
    _pending.clear();
    if (enabled) {
      unawaited(ensureLoaded());
    } else {
      unawaited(flush());
    }
  }

  void begin(AutoplayLearningTrack track) {
    if (!_enabled || _disposed) return;
    finish();
    _session = _LearningSession(track, _previous, _now(), _output);
    _session!.lastElapsed = _elapsed();
    _previous = track;
  }

  void updatePlayback({
    required String? source,
    required bool playing,
    Duration? duration,
  }) {
    checkpoint();
    final session = _session;
    if (session == null) return;
    if (session.track.source != source) {
      session.playing = false;
      return;
    }
    if (duration != null && duration > Duration.zero) {
      final track = session.track;
      session.track = AutoplayLearningTrack(
        source: track.source,
        title: track.title,
        artist: track.artist,
        album: track.album,
        genre: track.genre,
        duration: duration,
      );
    }
    session.playing = playing;
  }

  void checkpoint() {
    final session = _session;
    if (session == null) return;
    final elapsed = _elapsed(), last = session.lastElapsed;
    session.lastElapsed = elapsed;
    if (session.playing && last != null && elapsed > last) {
      session.listened += elapsed - last;
    }
  }

  void finish({bool skipped = false}) {
    checkpoint();
    final session = _session;
    _session = null;
    if (session == null || !_enabled || _disposed) return;
    final seconds = session.listened.inMilliseconds / 1000;
    // Rapid queue taps and loading failures carry no preference signal.
    if (seconds < 3) return;
    final duration = session.track.duration?.inMilliseconds;
    final fraction = duration != null && duration > 0
        ? session.listened.inMilliseconds / duration
        : null;
    final AutoplayFeedbackKind kind;
    final double reward;
    var weight = 1.0;
    if (session.replayed && seconds >= 30) {
      kind = AutoplayFeedbackKind.replayed;
      reward = 1;
      weight = 1.5;
    } else if (skipped &&
        seconds < 30 &&
        (fraction == null || fraction < 0.25)) {
      // Skipping a song in its first seconds says the most.
      kind = AutoplayFeedbackKind.skipped;
      reward = 0;
      weight = seconds < 10 ? 1.5 : 1;
    } else if (skipped && fraction != null && fraction < 0.5) {
      kind = AutoplayFeedbackKind.skipped;
      reward = 0.25;
      weight = 0.5;
    } else if (fraction != null && fraction >= 0.5) {
      kind = AutoplayFeedbackKind.listened;
      reward = !skipped && fraction >= 0.9
          ? 1
          : (0.5 + fraction.clamp(0.0, 1.0) / 2).clamp(0.0, 1.0);
    } else if (fraction == null && seconds >= 120) {
      kind = AutoplayFeedbackKind.listened;
      reward = 0.75;
    } else {
      return;
    }
    _record(
      AutoplayFeedback(
        kind: kind,
        track: session.track,
        previous: session.previous,
        at: session.at,
        reward: reward,
        weight: weight,
        output: session.output,
      ),
    );
  }

  /// The listener went back to hear the current song again. It counts once
  /// they keep listening to it.
  void replayed() {
    if (!_enabled || _disposed) return;
    _session?.replayed = true;
  }

  /// The listener chose [track] outright, such as by loving it: a stronger
  /// signal than letting it play. The current song keeps its context; any
  /// other song did not play, so it has no output.
  void endorse(AutoplayLearningTrack track, AutoplayFeedbackKind kind) {
    if (!_enabled || _disposed) return;
    final session = _session;
    final current =
        session != null &&
        _text(session.track.artist) == _text(track.artist) &&
        _text(session.track.title) == _text(track.title);
    _record(
      AutoplayFeedback(
        kind: kind,
        track: current ? session.track : track,
        previous: current ? session.previous : null,
        at: _now(),
        reward: 1,
        weight: kind == AutoplayFeedbackKind.loved ? 2 : 1.5,
        output: current ? session.output : AutoplayOutput.unknown,
      ),
    );
  }

  void _record(AutoplayFeedback feedback) {
    if (_loaded) {
      _learn(feedback);
    } else {
      if (_pending.length == 32) _pending.removeAt(0);
      _pending.add(feedback);
    }
  }

  void _learn(AutoplayFeedback feedback) {
    _model.learn(
      feedback.track,
      previous: feedback.previous,
      at: feedback.at,
      reward: feedback.reward,
      weight: feedback.weight,
      output: feedback.output,
    );
    if (!_feedback.isClosed) _feedback.add(feedback);
    _dirty = true;
    if (!_disposed) {
      _saveTimer ??= Timer(
        const Duration(seconds: 30),
        () => unawaited(flush()),
      );
    }
  }

  @visibleForTesting
  double adjustment(
    AutoplayLearningTrack track,
    AutoplayLearningTrack seed,
    DateTime at,
  ) => !_enabled || !_loaded || _disposed
      ? 0
      : _model.rankAdjustment(track, previous: seed, at: at, output: _output);

  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (!_dirty || !_loaded) return _writing;
    final snapshot = _model.encode();
    _dirty = false;
    return _writing = _writing.then((_) async {
      try {
        await _save(snapshot);
      } catch (error) {
        _dirty = true;
        _log.w('Could not persist autoplay learning: $error');
      }
    });
  }

  Future<void> reset() async {
    _session = null;
    _previous = null;
    _pending.clear();
    await ensureLoaded();
    _model = AutoplayPreferenceModel();
    _dirty = true;
    await flush();
  }

  /// The saved model, for a backup; null when nothing was learned.
  Future<String?> backupModel() async {
    await ensureLoaded();
    await flush();
    return _model.observations > 0 ? _model.encode() : null;
  }

  /// Replaces the model with [encoded] from a backup, or with an empty one.
  Future<void> restoreModel(String? encoded) async {
    final model = encoded == null
        ? AutoplayPreferenceModel()
        : AutoplayPreferenceModel.decode(encoded);
    _session = null;
    _previous = null;
    _pending.clear();
    await ensureLoaded();
    _model = model;
    _dirty = true;
    await flush();
  }

  Future<void> dispose() async {
    finish();
    _disposed = true;
    await _loading;
    await flush();
    await _feedback.close();
  }
}

extension on Stopwatch {
  Duration elapsedGetter() => elapsed;
}
