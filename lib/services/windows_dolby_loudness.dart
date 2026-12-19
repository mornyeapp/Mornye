import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/windows_media_playback_deck.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('WindowsDolbyLoudness');

/// How loud Windows' Dolby decoders play each Dolby song, for volume
/// normalization.
///
/// The decoders scale every song to their own level (Dolby loudness), so a
/// Dolby song's ReplayGain tags, measured on the stream itself, do not tell
/// how loud it comes out. The first time normalization asks about a song,
/// Windows decodes it once at that level and measures it
/// ([measureWindowsDolbyLoudness]); until the answer comes, the song counts
/// as playing at the decoders' level. Answers are kept per file and Dolby
/// loudness, across runs.
class WindowsDolbyLoudness {
  WindowsDolbyLoudness({
    this.onMeasured,
    Future<double?> Function(String path, DolbyCodec codec)? measure,
    Future<DolbyCodec?> Function(String path)? codec,
    Future<WindowsDolbySupport?> Function()? support,
    Future<SharedPreferences> Function()? preferences,
  }) : _measure = measure ?? measureWindowsDolbyLoudness,
       _codec = codec ?? dolbyCodecOf,
       _support = support ?? windowsDolbySupport,
       _preferences = preferences ?? SharedPreferences.getInstance;

  static const preferencesKey = 'windows_dolby_loudness';

  /// The most songs kept; the longest unmeasured go first.
  static const kept = 500;

  /// Called with a song's path once Windows measured it.
  final void Function(String path)? onMeasured;

  final Future<double?> Function(String path, DolbyCodec codec) _measure;
  final Future<DolbyCodec?> Function(String path) _codec;
  final Future<WindowsDolbySupport?> Function() _support;
  final Future<SharedPreferences> Function() _preferences;

  /// This PC's Dolby decoders, asked once.
  Future<WindowsDolbySupport?>? _supportAsked;

  /// Measured loudness by [_keyOf], oldest first.
  Future<Map<String, double>>? _known;

  final _queue = <({String path, String key, DolbyCodec codec})>[];
  final _queued = <String>{};

  /// Songs Windows could not measure in this run, not tried again.
  final _failed = <String>{};
  var _measuring = false;

  /// The level Windows' Dolby decoders bring songs to at [loudness] (Dolby
  /// loudness, `match` or `homeTheater`), in LUFS.
  static double levelOf(String loudness) =>
      loudness == 'homeTheater' ? -31 : -14;

  static String get _loudness =>
      playbackWindowsDolbyLoudness.value == 'homeTheater'
      ? 'homeTheater'
      : 'match';

  /// The loudness, in LUFS, at which Windows will play [path]: as measured,
  /// or the decoders' level until Windows has measured it. Null for a song
  /// that does not play through Windows' Dolby decoders at the Dolby
  /// loudness level: not a Dolby song, the Windows engine off, or no decoder
  /// for its format whose level Mornye sets. Null at once for a file that
  /// cannot be Dolby.
  FutureOr<double?> playedLoudness(String path) {
    if (!playbackWindowsDolbyEngine.value ||
        !WindowsMediaPlaybackDeck.isAvailable ||
        !mayHoldDolbyAudio(path)) {
      return null;
    }
    return _playedLoudness(path);
  }

  Future<double?> _playedLoudness(String path) async {
    final codec = await _codec(path);
    if (codec == null) return null;
    // Without Mornye's level for its format the decoder plays at a level
    // nothing here knows, so the song's tags decide, as before.
    final support = await (_supportAsked ??= _askSupport());
    if (support == null || !support.levelled(codec)) return null;
    final loudness = _loudness;
    final key = await _keyOf(path, loudness);
    if (key != null) {
      final known = (await (_known ??= _load()))[key];
      if (known != null) return known;
      _enqueue(path, key, codec);
    }
    return levelOf(loudness);
  }

  Future<WindowsDolbySupport?> _askSupport() async {
    try {
      return await _support();
    } catch (error) {
      _log.w('Dolby decoders unknown: $error');
      return null;
    }
  }

  /// A song's measurement holds for this file, as long as it is unchanged,
  /// at this Dolby loudness.
  static Future<String?> _keyOf(String path, String loudness) async {
    try {
      final stat = await File(path).stat();
      if (stat.type == FileSystemEntityType.notFound) return null;
      return '$loudness|$path|${stat.size}|'
          '${stat.modified.millisecondsSinceEpoch}';
    } catch (_) {
      return null;
    }
  }

  void _enqueue(String path, String key, DolbyCodec codec) {
    if (_failed.contains(key) || !_queued.add(key)) return;
    _queue.add((path: path, key: key, codec: codec));
    unawaited(_drain());
  }

  /// Measures the queued songs one at a time.
  Future<void> _drain() async {
    if (_measuring) return;
    _measuring = true;
    try {
      while (_queue.isNotEmpty) {
        final next = _queue.removeAt(0);
        try {
          await _measureOne(next.path, next.key, next.codec);
        } finally {
          _queued.remove(next.key);
        }
      }
    } finally {
      _measuring = false;
    }
  }

  Future<void> _measureOne(String path, String key, DolbyCodec codec) async {
    // Dolby loudness changed since: the song plays at another level now.
    if (!key.startsWith('$_loudness|')) return;
    final watch = Stopwatch()..start();
    final loudness = await _measure(path, codec);
    if (loudness == null || !loudness.isFinite) {
      _failed.add(key);
      _log.w('Windows could not measure how loud a Dolby song plays');
      return;
    }
    if (!key.startsWith('$_loudness|')) return;
    final known = await (_known ??= _load());
    known.remove(key);
    known[key] = loudness;
    while (known.length > kept) {
      known.remove(known.keys.first);
    }
    await _save(known);
    _log.i(
      'A ${codec.name} song plays at ${loudness.toStringAsFixed(1)} LUFS '
      '(measured in ${watch.elapsedMilliseconds} ms)',
    );
    onMeasured?.call(path);
  }

  Future<Map<String, double>> _load() async {
    final known = <String, double>{};
    try {
      final raw = (await _preferences()).getString(preferencesKey);
      final decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is Map) {
        for (final MapEntry(:key, :value) in decoded.entries) {
          if (key is String && value is num) known[key] = value.toDouble();
        }
      }
    } catch (error) {
      _log.w('Reading the measured Dolby loudness failed: $error');
    }
    return known;
  }

  Future<void> _save(Map<String, double> known) async {
    try {
      await (await _preferences()).setString(preferencesKey, jsonEncode(known));
    } catch (error) {
      _log.w('Saving the measured Dolby loudness failed: $error');
    }
  }
}

var _watching = false;

/// Windows: tells normalization how loud Dolby songs play
/// ([playbackPlayedLoudness]), and has it apply again when Windows measured
/// the song playing or Dolby loudness changed. Once per process.
void watchWindowsDolbyLoudness() {
  if (_watching || defaultTargetPlatform != TargetPlatform.windows) return;
  _watching = true;
  final loudness = WindowsDolbyLoudness(
    onMeasured: playbackPlayedLoudnessChanges.changed,
  );
  playbackPlayedLoudness = loudness.playedLoudness;
  playbackWindowsDolbyLoudness.addListener(
    playbackPlayedLoudnessChanges.changedAll,
  );
}
