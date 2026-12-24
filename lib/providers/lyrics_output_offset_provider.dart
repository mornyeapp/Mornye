import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LyricsOutputOffsets');

/// Where each audio output's own lyrics timing is kept: one JSON object of
/// `{"<output key>": [offsetMs, "<type>", "<name>"]}`, oldest edit first.
const String kLyricsOutputOffsetsKey = 'lyrics_output_offsets_v1';

/// Most outputs that keep their own timing; past it the one set longest ago
/// gives its timing up.
const int kMaxLyricsOutputOffsets = 50;

/// An output's own lyrics timing, with the output it was set on.
@immutable
class LyricsOutputOffset {
  const LyricsOutputOffset(this.output, this.offsetMs);

  final LyricsOutput output;
  final int offsetMs;

  @override
  bool operator ==(Object other) =>
      other is LyricsOutputOffset &&
      other.output == output &&
      other.offsetMs == offsetMs;

  @override
  int get hashCode => Object.hash(output, offsetMs);
}

/// Parses the stored timings, skipping anything damaged.
Map<String, LyricsOutputOffset> decodeLyricsOutputOffsets(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  try {
    final json = jsonDecode(raw);
    if (json is! Map) return const {};
    final offsets = <String, LyricsOutputOffset>{};
    for (final MapEntry(:key, :value) in json.entries) {
      if (key is! String || value is! List || value.length < 3) continue;
      final [ms, type, name, ...] = value;
      if (ms is! num || type is! String || name is! String) continue;
      final output = LyricsOutput(type, name);
      if (output.key != key) continue;
      offsets[key] = LyricsOutputOffset(output, normalizeLyricsOffsetMs(ms));
    }
    return offsets;
  } on FormatException {
    return const {};
  }
}

String _encode(Map<String, LyricsOutputOffset> offsets) => jsonEncode({
  for (final MapEntry(:key, :value) in offsets.entries)
    key: [value.offsetMs, value.output.type, value.output.name],
});

/// The lyrics timing of every song on [output]: its own in [offsets], else
/// [appOffsetMs], the app-wide timing, which also serves an unknown output.
int lyricsOutputOffsetMs(
  Map<String, LyricsOutputOffset> offsets,
  LyricsOutput? output,
  int appOffsetMs,
) =>
    output == null ? appOffsetMs : offsets[output.key]?.offsetMs ?? appOffsetMs;

/// [lyricsOutputOffsetMs] read from [prefs] without the providers (the lock
/// screen reads it on its own).
int storedLyricsOutputOffsetMs(SharedPreferences prefs, LyricsOutput? output) =>
    lyricsOutputOffsetMs(
      decodeLyricsOutputOffsets(prefs.getString(kLyricsOutputOffsetsKey)),
      output,
      normalizeLyricsOffsetMs(prefs.getInt(kLyricsOffsetKey)),
    );

/// Each audio output's own lyrics timing, for a car or speaker whose sound
/// arrives later than the phone's. It belongs to this device and never
/// syncs. An output without one follows the app-wide timing.
class LyricsOutputOffsetsNotifier
    extends Notifier<Map<String, LyricsOutputOffset>> {
  LyricsOutputOffsetsNotifier({Future<SharedPreferences>? preferences})
    : _prefs = preferences ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefs;
  late Future<void> _loadFuture;
  Future<void> _saveChain = Future<void>.value();
  final _loadingEdits =
      <
        Map<String, LyricsOutputOffset> Function(
          Map<String, LyricsOutputOffset>,
        )
      >[];
  bool _loaded = false;

  @override
  Map<String, LyricsOutputOffset> build() {
    _loadFuture = _load();
    return const {};
  }

  /// Completes once the stored timings are read.
  Future<void> ensureLoaded() => _loadFuture;

  Future<void> _load() async {
    try {
      final prefs = await _prefs;
      var loaded = decodeLyricsOutputOffsets(
        prefs.getString(kLyricsOutputOffsetsKey),
      );
      for (final edit in _loadingEdits) {
        loaded = edit(loaded);
      }
      if (ref.mounted) state = Map.unmodifiable(loaded);
    } catch (error) {
      _log.w('Could not read output lyric offsets: $error');
    } finally {
      _loaded = true;
      _loadingEdits.clear();
    }
  }

  void _edit(
    Map<String, LyricsOutputOffset> Function(Map<String, LyricsOutputOffset>)
    edit,
  ) {
    if (!_loaded) _loadingEdits.add(edit);
    state = Map.unmodifiable(edit(state));
  }

  Future<void> _save() => _saveChain = _saveChain.then((_) async {
    try {
      await _loadFuture;
      final prefs = await _prefs;
      if (!ref.mounted) return;
      final snapshot = state;
      if (snapshot.isEmpty) {
        await prefs.remove(kLyricsOutputOffsetsKey);
      } else {
        await prefs.setString(kLyricsOutputOffsetsKey, _encode(snapshot));
      }
      lyricsTimingSaves.value++;
    } catch (error) {
      _log.w('Could not save output lyric offsets: $error');
    }
  });

  /// Sets [output]'s own timing. The app-wide timing's value stores nothing,
  /// since the output follows it anyway. [persist] false previews it while
  /// a slider moves.
  Future<void> setOffsetMs(
    LyricsOutput output,
    int value, {
    bool persist = true,
  }) async {
    final offsetMs = normalizeLyricsOffsetMs(value);
    final appOffsetMs = ref.read(themeProvider).lyricsOffsetMs;
    _edit((current) {
      // Set last, so the output set longest ago is first to give way.
      final next = Map<String, LyricsOutputOffset>.of(current)
        ..remove(output.key);
      if (offsetMs != appOffsetMs) {
        next[output.key] = LyricsOutputOffset(output, offsetMs);
      }
      while (next.length > kMaxLyricsOutputOffsets) {
        next.remove(next.keys.first);
      }
      return next;
    });
    if (persist) await _save();
  }

  /// Forgets the timing kept under [key]; its output follows the app-wide
  /// timing again.
  Future<void> forget(String key) async {
    if (!state.containsKey(key)) return;
    _edit((current) => Map.of(current)..remove(key));
    await _save();
  }

  /// Adds the timings of a backup, over this device's for the same output.
  Future<void> restoreFromBackup(String saved) async {
    final restored = decodeLyricsOutputOffsets(saved);
    if (restored.isEmpty) return;
    _edit((current) {
      final own = {
        for (final entry in current.entries)
          if (!restored.containsKey(entry.key)) entry.key: entry.value,
      };
      final kept = {...own, ...restored};
      while (kept.length > kMaxLyricsOutputOffsets) {
        kept.remove(kept.keys.first);
      }
      return kept;
    });
    await _save();
  }
}

final lyricsOutputOffsetsProvider =
    NotifierProvider<
      LyricsOutputOffsetsNotifier,
      Map<String, LyricsOutputOffset>
    >(LyricsOutputOffsetsNotifier.new);

/// What [lyricsOutputProvider] follows: the app's output watcher, or a
/// test's own.
final lyricsOutputSourceProvider = Provider<ValueListenable<LyricsOutput?>>(
  (ref) => LyricsOutputWatcher.instance.current,
);

/// The audio output music plays on now; null where it is not known, such
/// as on a computer.
final lyricsOutputProvider =
    NotifierProvider<LyricsOutputNotifier, LyricsOutput?>(
      LyricsOutputNotifier.new,
    );

class LyricsOutputNotifier extends Notifier<LyricsOutput?> {
  @override
  LyricsOutput? build() {
    final source = ref.watch(lyricsOutputSourceProvider);
    void changed() => state = source.value;
    source.addListener(changed);
    ref.onDispose(() => source.removeListener(changed));
    return source.value;
  }
}

/// The lyrics timing of every song on the output playing now: the output's
/// own, else the app-wide timing.
final lyricsOutputOffsetMsProvider = Provider<int>((ref) {
  final appOffsetMs = ref.watch(
    themeProvider.select((theme) => theme.lyricsOffsetMs),
  );
  final output = ref.watch(lyricsOutputProvider);
  if (output == null) return appOffsetMs;
  return ref.watch(
        lyricsOutputOffsetsProvider.select(
          (offsets) => offsets[output.key]?.offsetMs,
        ),
      ) ??
      appOffsetMs;
});
