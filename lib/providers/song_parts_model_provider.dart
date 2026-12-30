import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/song_parts_model.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('SongPartsModel');

final songPartsModelStoreProvider = Provider((ref) => SongPartsModelStore());
final songPartsBenchProvider = Provider((ref) => SongPartsBench());
final songPartsHttpClientProvider = Provider<http.Client Function()>(
  (ref) => http.Client.new,
);

final _builtIn = FutureProvider<bool>(
  (ref) => AudioplayersPlaybackDeck.songPartsBuiltIn(),
);

/// Whether the system can tell the vocals from the music by itself.
final songPartsBuiltInProvider = Provider<bool>(
  (ref) => ref.watch(_builtIn).value ?? false,
);

/// The model that tells the vocals, the drums, the bass and the rest apart.
class SongPartsModelState {
  const SongPartsModelState({
    this.fits = false,
    this.path,
    this.received,
    this.checking = false,
  });

  /// Whether this device is fast enough for it.
  final bool fits;

  /// Where it is, once it is here.
  final String? path;

  /// Bytes received so far; null without a download.
  final int? received;

  /// The download is there, and is being tried.
  final bool checking;

  bool get isHere => path != null;
  bool get isOnItsWay => received != null || checking;

  double? get progress => switch (received) {
    final received? => received / songPartsModelFile.size,
    _ => null,
  };
}

/// The device turned out to be slower than guessed; the model is gone again.
class SongPartsTooSlow implements Exception {
  const SongPartsTooSlow();
}

final songPartsModelProvider =
    NotifierProvider<SongPartsModel, SongPartsModelState>(SongPartsModel.new);

class SongPartsModel extends Notifier<SongPartsModelState> {
  ({http.Client client, Future<bool> done})? _running;
  bool _cancelled = false;
  late Future<void> _ready;

  SongPartsModelStore get _store => ref.read(songPartsModelStoreProvider);

  @override
  SongPartsModelState build() {
    ref
      ..onDispose(() => _running?.client.close())
      ..listen(settingsProvider.select((s) => s.songMixerModel), (_, _) {
        _use(state.path);
      })
      ..listen(songPartsBuiltInProvider, (_, _) => _use(state.path));
    _ready = _look();
    return const SongPartsModelState();
  }

  /// Completes once it is known whether the model is here or can be.
  Future<void> ready() => _ready;

  Future<void> _look() async {
    // After build, so the state exists.
    await Future<void>.value();
    String? path;
    try {
      path = await _store.installed();
    } catch (error) {
      _log.w('Could not look for the model: ${error.runtimeType}');
    }
    if (!ref.mounted) return;
    final fits = path != null || await ref.read(songPartsBenchProvider).fits();
    if (!ref.mounted) return;
    _tell(fits: fits, path: path);
  }

  void _tell({bool? fits, String? path, int? received, bool checking = false}) {
    if (!ref.mounted) return;
    state = SongPartsModelState(
      fits: fits ?? state.fits,
      path: path,
      received: received,
      checking: checking,
    );
    _use(path);
  }

  /// Hands the players the model, or what is left without it: levels that
  /// they can still tell apart.
  void _use(String? path) {
    final builtIn = ref.read(songPartsBuiltInProvider);
    final model = builtIn && !ref.read(settingsProvider).songMixerModel
        ? null
        : path;
    if (model == playbackSongPartsModel.value) return;
    if (model == null) {
      playbackSongLevels.value = builtIn
          ? playbackSongLevels.value.joined()
          : SongLevels.whole;
    }
    playbackSongPartsModel.value = model;
  }

  /// Downloads the model and tries it, or joins the download under way.
  /// False when it was cancelled; throws when it failed.
  Future<bool> download() {
    if (_running case final running?) return running.done;
    _cancelled = false;
    final client = ref.read(songPartsHttpClientProvider)();
    final done = _download(client);
    _running = (client: client, done: done);
    return done;
  }

  Future<bool> _download(http.Client client) async {
    // The caller keeps this download before its first news.
    await Future<void>.value();
    String? path;
    try {
      _tell(received: 0);
      var told = 0;
      await _store.download(client, (received) {
        // About two hundred steps are smooth enough for a bar.
        if (received - told < songPartsModelFile.size ~/ 200) return;
        told = received;
        _tell(received: received);
      });
      _tell(checking: true);
      final downloaded = await _store.installed();
      if (!await ref.read(songPartsBenchProvider).passes(downloaded!)) {
        _tell(fits: false);
        throw const SongPartsTooSlow();
      }
      if (_cancelled) throw const _Cancelled();
      path = downloaded;
      if (ref.mounted) {
        ref.read(settingsProvider.notifier).setSongMixerModel(true);
      }
      return true;
    } catch (_) {
      // A model that was not tried, or did not pass, is of no use.
      await _store.remove();
      if (_cancelled) return false;
      rethrow;
    } finally {
      _running = null;
      client.close();
      _tell(path: path);
    }
  }

  void cancel() {
    final running = _running;
    if (running == null) return;
    _cancelled = true;
    running.client.close();
  }

  Future<void> remove() async {
    // The players let go of it first.
    _tell();
    await _store.remove();
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
