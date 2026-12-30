import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/word_timing/song_word_timer.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/services/word_timing/word_timing_pack.dart';
import 'package:mornye/services/word_timing/word_timing_pack_store.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';

final _log = AppLogger('WordTiming');

final wordTimingPackStoreProvider = Provider((ref) => WordTimingPackStore());
final wordTimesStoreProvider = Provider((ref) => WordTimesStore());
final songWordTimerProvider = Provider((ref) {
  final timer = SongWordTimer();
  ref.onDispose(timer.dispose);
  return timer;
});
final wordTimingHttpClientProvider = Provider<http.Client Function()>(
  (ref) => http.Client.new,
);

/// The language packs on this device and those on their way.
class WordTimingPacksState {
  const WordTimingPacksState({this.installed, this.loading = const {}});

  /// The room each pack takes, by its id; null until the folder is read.
  final Map<String, int>? installed;

  /// Bytes received so far, by the pack's id.
  final Map<String, int> loading;

  bool has(WordTimingPack pack) => installed?.containsKey(pack.id) ?? false;

  /// How much of [pack] has come, out of a hundred.
  int percentOf(WordTimingPack? pack) =>
      pack == null ? 0 : (loading[pack.id] ?? 0) * 100 ~/ pack.size;
}

final wordTimingPacksProvider =
    NotifierProvider<WordTimingPacks, WordTimingPacksState>(
      WordTimingPacks.new,
    );

class WordTimingPacks extends Notifier<WordTimingPacksState> {
  final _running = <String, ({http.Client client, Future<bool> done})>{};
  final _cancelled = <String>{};
  late Future<void> _ready;

  WordTimingPackStore get _store => ref.read(wordTimingPackStoreProvider);

  @override
  WordTimingPacksState build() {
    ref.onDispose(() {
      for (final download in _running.values) {
        download.client.close();
      }
    });
    _ready = _look();
    return const WordTimingPacksState();
  }

  /// Completes once it is known which packs are here.
  Future<void> ready() => _ready;

  Future<void> _look() async {
    // After build, so the state exists.
    await Future<void>.value();
    if (!ref.mounted) return;
    Map<String, int> installed;
    try {
      installed = await _store.installed();
    } catch (error) {
      _log.w('Could not read the language packs: ${error.runtimeType}');
      installed = const {};
    }
    if (!ref.mounted) return;
    state = WordTimingPacksState(installed: installed, loading: state.loading);
  }

  void _received(String id, int? bytes) {
    if (!ref.mounted) return;
    final loading = {...state.loading};
    if (bytes == null) {
      loading.remove(id);
    } else {
      loading[id] = bytes;
    }
    state = WordTimingPacksState(installed: state.installed, loading: loading);
  }

  /// Downloads [pack], or joins the download under way. False when it was
  /// cancelled; throws when it failed.
  Future<bool> download(WordTimingPack pack) {
    final running = _running[pack.id];
    if (running != null) return running.done;
    _cancelled.remove(pack.id);
    final client = ref.read(wordTimingHttpClientProvider)();
    final done = _download(pack, client);
    _running[pack.id] = (client: client, done: done);
    return done;
  }

  Future<bool> _download(WordTimingPack pack, http.Client client) async {
    // The caller keeps this download before its first news.
    await Future<void>.value();
    try {
      _received(pack.id, 0);
      var told = 0;
      await _store.download(pack, client, (received) {
        // About two hundred steps are smooth enough for a bar.
        if (received - told < pack.size ~/ 200) return;
        told = received;
        _received(pack.id, received);
      });
      await _look();
      return true;
    } catch (_) {
      if (_cancelled.contains(pack.id)) return false;
      rethrow;
    } finally {
      _running.remove(pack.id);
      client.close();
      _received(pack.id, null);
    }
  }

  void cancel(WordTimingPack pack) {
    final running = _running[pack.id];
    if (running == null) return;
    _cancelled.add(pack.id);
    running.client.close();
  }

  Future<void> remove(WordTimingPack pack) async {
    await _store.remove(pack);
    await _look();
  }
}

enum WordTimingStep { download, listen }

/// The song being timed: its [wordTimesKey], what is done for it now, and
/// whether the person asked for it or the settings did.
typedef WordTimingJob = ({
  String song,
  WordTimingPack pack,
  WordTimingStep step,
  bool asked,
});

enum WordTimingProblem {
  /// The language could not be downloaded.
  download,

  /// The song could not be read.
  song,

  /// The voice does not follow the lyrics.
  voice,
}

class WordTimingState {
  const WordTimingState({
    this.songs = const {},
    this.job,
    this.problem,
    this.fresh,
  });

  /// The times found so far, by [wordTimesKey].
  final Map<String, WordTimes> songs;
  final WordTimingJob? job;

  /// What the last song asked for ran into.
  final ({String song, WordTimingProblem kind})? problem;

  /// The song whose words have just come, not read from the store.
  final String? fresh;
}

final wordTimingProvider = NotifierProvider<WordTiming, WordTimingState>(
  WordTiming.new,
);

/// Finds when each word is sung for songs whose lyrics only time their
/// lines, one song at a time, and puts it on the lyrics the player shows.
/// The lyrics themselves are never changed.
class WordTiming extends Notifier<WordTimingState> {
  final _lookedUp = <String>{};
  final _tried = <String>{};
  final _languages = Expando<({WordTimingLanguage? value})>();
  final _applied = Expando<(WordTimes, ParsedLyrics)>();
  int _run = 0;

  /// The song to time by itself once the running one is done.
  void Function()? _next;

  @override
  WordTimingState build() => const WordTimingState();

  /// Whether [metadata] shows lyrics that listening could time. TV boxes have
  /// too little memory for it.
  static bool canTime(PlayerMetadataController metadata) {
    final source = metadata.source;
    return !isAndroidTv &&
        source != null &&
        source.isNotEmpty &&
        !source.startsWith('http') &&
        mediaKindOf(metadata.item).isSong &&
        !metadata.loading &&
        lyricsWantWordTimes(metadata.lyrics);
  }

  /// The language [lyrics] are written in, if they say.
  WordTimingLanguage? languageOf(ParsedLyrics lyrics) =>
      (_languages[lyrics] ??= (
        value: guessWordTimingLanguage([
          for (final line in lyrics.lines) line.text,
        ]),
      )).value;

  WordTimes? timesOf(ParsedLyrics lyrics) => state.songs[wordTimesKey(lyrics)];

  /// [shown], a version of [original], with the word times kept for it. Reads
  /// the store once per song and reports back through the state.
  ParsedLyrics apply(ParsedLyrics shown, ParsedLyrics original) {
    if (!lyricsWantWordTimes(original)) return shown;
    final key = wordTimesKey(original);
    final times = state.songs[key];
    if (times == null) {
      if (_lookedUp.add(key)) scheduleMicrotask(() => _lookUp(key));
      return shown;
    }
    final memo = _applied[shown];
    if (memo != null && identical(memo.$1, times)) return memo.$2;
    final timed = lyricsWithWordTimes(shown, times);
    _applied[shown] = (times, timed);
    return timed;
  }

  Future<WordTimes?> _lookUp(String key) async {
    _lookedUp.add(key);
    if (!ref.mounted) return null;
    final known = state.songs[key];
    if (known != null) return known;
    final times = await ref.read(wordTimesStoreProvider).read(key);
    if (times == null || !ref.mounted) return times;
    return state.songs[key] ?? _keep(key, times);
  }

  WordTimes _keep(String key, WordTimes times, {bool fresh = false}) {
    state = WordTimingState(
      songs: {...state.songs, key: times},
      job: state.job,
      problem: state.problem,
      fresh: fresh ? key : (state.fresh == key ? null : state.fresh),
    );
    return times;
  }

  /// Shows or hides the times already found for [lyrics].
  Future<void> show(ParsedLyrics lyrics, bool shown) async {
    final key = wordTimesKey(lyrics);
    final times = state.songs[key];
    if (times == null || times.shown == shown) return;
    await ref
        .read(wordTimesStoreProvider)
        .write(key, _keep(key, times.withShown(shown), fresh: shown));
  }

  WordTimingRequest _requestOf(PlayerMetadataController metadata) {
    final offsets = ref.read(songLyricsOffsetsProvider);
    final offset = offsets[songLyricsOffsetKeyOf(metadata.item)]?.offsetMs ?? 0;
    return WordTimingRequest(
      source: metadata.source!,
      lyrics: metadata.lyrics,
      duration: metadata.item?.duration,
      shift: Duration(milliseconds: offset),
    );
  }

  /// Times the lyrics of [metadata] because the person asked, downloading
  /// [language]'s pack first where it is missing.
  Future<void> start(
    PlayerMetadataController metadata,
    WordTimingLanguage language,
  ) async {
    if (!canTime(metadata)) return;
    if (state.job case final job?) {
      if (job.asked) return;
      cancel();
    }
    await _time(_requestOf(metadata), language, asked: true);
  }

  /// Hears of every song whose lyrics are on screen, and times it where the
  /// settings ask for that and its language is here.
  void seen(PlayerMetadataController metadata) {
    if (!ref.read(settingsProvider).lyricsTimeWords || !canTime(metadata)) {
      return;
    }
    final key = wordTimesKey(metadata.lyrics);
    if (state.songs.containsKey(key) || _tried.contains(key)) return;
    final request = _requestOf(metadata);
    if (state.job != null) {
      if (state.job?.song != key) _next = () => unawaited(_timeSeen(request));
      return;
    }
    _next = null;
    scheduleMicrotask(() => unawaited(_timeSeen(request)));
  }

  Future<void> _timeSeen(WordTimingRequest request) async {
    if (!ref.mounted || state.job != null) return;
    final key = wordTimesKey(request.lyrics);
    if (!_tried.add(key)) return;
    if (_tried.length > 200) _tried.remove(_tried.first);
    final packs = ref.read(wordTimingPacksProvider.notifier);
    await packs.ready();
    if (!ref.mounted) return;
    final language = languageOf(request.lyrics);
    if (language == null ||
        !ref.read(wordTimingPacksProvider).has(language.pack)) {
      // Its language may come later in the session.
      _tried.remove(key);
      return;
    }
    if (await _lookUp(key) != null || !ref.mounted || state.job != null) return;
    await _time(request, language, asked: false);
  }

  Future<void> _time(
    WordTimingRequest request,
    WordTimingLanguage language, {
    required bool asked,
  }) async {
    final run = ++_run;
    final key = wordTimesKey(request.lyrics);
    final pack = language.pack;
    bool current() => ref.mounted && run == _run;
    void step(WordTimingStep step) => state = WordTimingState(
      songs: state.songs,
      job: (song: key, pack: pack, step: step, asked: asked),
      fresh: state.fresh,
    );
    WordTimes? found;
    WordTimingProblem? problem;
    try {
      final packs = ref.read(wordTimingPacksProvider.notifier);
      // The row answers at once, before the folder is read.
      step(
        ref.read(wordTimingPacksProvider).has(pack)
            ? WordTimingStep.listen
            : WordTimingStep.download,
      );
      await packs.ready();
      if (!current()) return;
      if (!ref.read(wordTimingPacksProvider).has(pack)) {
        problem = WordTimingProblem.download;
        if (!await packs.download(pack) || !current()) {
          problem = null;
          return;
        }
      }
      problem = WordTimingProblem.song;
      step(WordTimingStep.listen);
      final model = await ref.read(wordTimingPackStoreProvider).file(pack);
      if (!current()) return;
      found = await ref
          .read(songWordTimerProvider)
          .time(request, model: model.path, language: language.language);
      problem = found.missed ? WordTimingProblem.voice : null;
    } on AudioAnalysisCancelled {
      problem = null;
    } catch (error) {
      _log.w('Could not time the words: ${error.runtimeType}');
    } finally {
      if (current()) {
        final times = found;
        state = WordTimingState(
          songs: times == null ? state.songs : {...state.songs, key: times},
          problem: problem == null || !asked
              ? null
              : (song: key, kind: problem),
          fresh: times == null || times.missed ? state.fresh : key,
        );
        if (times != null) {
          unawaited(ref.read(wordTimesStoreProvider).write(key, times));
        }
        final next = _next;
        _next = null;
        next?.call();
      }
    }
  }

  /// Stops the running song. What was already found stays.
  void cancel() {
    final job = state.job;
    if (job == null) return;
    _run++;
    state = WordTimingState(songs: state.songs, fresh: state.fresh);
    if (job.step == WordTimingStep.download) {
      ref.read(wordTimingPacksProvider.notifier).cancel(job.pack);
    }
    ref.read(songWordTimerProvider).cancel();
  }
}
