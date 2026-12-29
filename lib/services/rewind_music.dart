import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/services/avplayer_formats.dart' show avPlayerFormat;
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/lyrics_sidecar.dart'
    show lrcExtension, sidecarPathFor;
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playback_clip.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart'
    show fileExists, isContentUri, isCueVirtualPath;
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';

final _log = AppLogger('RewindMusic');

/// Which of the listener's own songs plays on each page of a Rewind.
///
/// [_pages] holds the songs that suit a page, the best first. A page without
/// any lets the song before it go on. When a page's choices are unavailable,
/// it borrows another song from this Rewind without changing the rankings.
class RewindSongs {
  RewindSongs(
    this._pages,
    Map<String, PlayableMedia> owned, {
    Future<Map<String, PlayableMedia>> Function()? findMore,
  }) : _findMore = findMore,
       _owned = {...owned},
       _picked = List.filled(_pages.length, null) {
    // Whoever has the least to choose from picks first, so the pages play
    // different songs and none takes the one another page names.
    final order = [for (var i = 0; i < _pages.length; i++) i]
      ..sort((a, b) {
        final less = _choices(a).length - _choices(b).length;
        return less != 0 ? less : a - b;
      });
    order.forEach(_pick);
    _fillGaps();
  }

  final List<List<ListeningTrack>> _pages;
  final Map<String, PlayableMedia> _owned;
  final List<String?> _picked;
  final Future<Map<String, PlayableMedia>> Function()? _findMore;

  int get length => _pages.length;
  bool get isEmpty => _picked.every((key) => key == null);

  bool _hasLocalAlternative(PlayableMedia song) => _owned.values.any(
    (other) => other.source != song.source && !other.isNetwork,
  );

  List<String> _choices(int page) => [
    for (final track in _pages[page])
      if (_owned.containsKey(track.key)) track.key,
  ];

  /// The best song no other page has, or the one the fewest have.
  void _pick(int page, {Iterable<String>? alternatives}) {
    _picked[page] = null;
    final choices = alternatives ?? _choices(page);
    if (choices.isEmpty) return;
    final uses = <String, int>{};
    for (final key in _picked) {
      if (_owned[key]?.source case final source?) {
        uses[source] = (uses[source] ?? 0) + 1;
      }
    }
    int? fewest;
    for (final key in choices) {
      final pages = uses[_owned[key]!.source] ?? 0;
      if (fewest != null && pages >= fewest) continue;
      fewest = pages;
      _picked[page] = key;
      if (pages == 0) break;
    }
  }

  /// Keep the original choices first. A substitute should sound different
  /// from its neighbours, even when two history keys resolve to one file.
  void _fillGaps() {
    if (_owned.isEmpty) return;
    for (var i = 0; i < length; i++) {
      if (_picked[i] != null || _pages[i].isEmpty) continue;
      final previous = this[i - 1]?.source;
      final nextKey = _picked.skip(i + 1).whereType<String>().firstOrNull;
      final next = _owned[nextKey]?.source;
      final others = _owned.keys.where(
        (key) => _owned[key]!.source != previous,
      );
      if (others.isEmpty) {
        _picked[i] = _owned.keys.first;
        continue;
      }
      // Prefer a local substitute to asking another disconnected peer.
      final local = others.where((key) => !_owned[key]!.isNetwork);
      final choices = local.isNotEmpty ? local : others;
      final fresh = choices.where((key) => _owned[key]!.source != next);
      _pick(i, alternatives: fresh.isNotEmpty ? fresh : choices);
    }
  }

  /// Only look beyond the pages' own songs after all of them failed.
  Future<void> _refill() async {
    if (_findMore case final find?) {
      _owned.addAll(await find());
      _fillGaps();
    }
  }

  PlayableMedia? operator [](int page) {
    for (var i = math.min(page, length - 1); i >= 0; i--) {
      if (_picked[i] case final key?) return _owned[key];
    }
    return null;
  }

  /// [song] does not play: its pages pick another one.
  void remove(PlayableMedia song) {
    final gone = {
      for (final entry in _owned.entries)
        if (entry.value.source == song.source) entry.key,
    };
    gone.forEach(_owned.remove);
    for (var i = 0; i < _picked.length; i++) {
      if (gone.contains(_picked[i])) _pick(i);
    }
    _fillGaps();
  }
}

/// Where the lines sung most often start, which is the chorus of most songs.
/// Null for lyrics without times or without a repeated line.
Duration? chorusOf(ParsedLyrics lyrics) {
  if (!lyrics.synced) return null;
  // What a page has time for.
  const heard = Duration(seconds: 12);
  final lines = [
    for (final line in lyrics.lines)
      if (!line.isBackground && line.text.trim().isNotEmpty)
        (
          at: line.time,
          words: line.text
              .toLowerCase()
              .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
              .trim(),
        ),
  ];
  final times = <String, int>{};
  for (final line in lines) {
    times[line.words] = (times[line.words] ?? 0) + 1;
  }
  var most = 0;
  Duration? start;
  for (var i = 0; i < lines.length; i++) {
    if (times[lines[i].words]! < 2) continue;
    // A line counts once and never for much: "yeah" is not a chorus.
    final score = {
      for (final line in lines.skip(i))
        if (line.at - lines[i].at < heard) line.words,
    }.fold(0, (sum, words) => sum + math.min(3, times[words]! - 1));
    if (score > most) {
      most = score;
      start = lines[i].at;
    }
  }
  return start;
}

/// The listener's own songs behind a Rewind, each with the page it belongs
/// to. It has two players of its own beside the music player, so nothing it
/// plays counts as listening or changes the queue. Music that was playing is
/// paused for it and goes on afterwards.
class RewindMusic extends ChangeNotifier {
  RewindMusic(this._runtime) {
    _subscriptions.add(
      _runtime.playbackStateEvents().listen((state) {
        // Play, here or on the headphones, is for the listener's own queue.
        if (state.playing && _holding && _taking == null) _step(aside: true);
      }),
    );
    // Not onShow: a new Android activity comes back without it.
    _app = AppLifecycleListener(
      onStateChange: (state) {
        _away = switch (state) {
          AppLifecycleState.resumed || AppLifecycleState.inactive => false,
          _ => true,
        };
        _sync();
      },
    );
  }

  static const _settling = Duration(milliseconds: 180);
  static const _patience = Duration(milliseconds: 900);

  final MusicPlayerRuntime _runtime;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  late final AppLifecycleListener _app;
  late final _cue = CueClipResolver(_runtime.dependencies.parseCueSheet);
  late final _voices = [for (var i = 0; i < 2; i++) _Voice(this, i)];
  AudioSession? _session;

  RewindSongs? _songs;
  PlayableMedia? _song;
  PlayableMedia? _audible;
  _Voice? _voice;
  Timer? _settle;
  int _page = 0;
  int _turn = 0;
  bool _on = false;
  bool _aside = false;
  bool _away = false;
  bool _interrupted = false;
  bool _closing = false;
  bool _left = false;

  /// The music player is paused, and maybe the phone's audio focus held.
  bool _holding = false;
  Future<bool>? _taking;
  bool _givesBack = false;

  /// Whether there is anything to turn on or off here.
  bool get available => !(_songs?.isEmpty ?? true) && !_playsElsewhere;

  /// Whether the story is meant to sound.
  bool get on => _on && !_aside;

  /// The song that plays, or null while the page is quiet.
  PlayableMedia? get song => _audible;

  /// A speaker, a paired device or a DAC the player holds for itself cannot
  /// take a second sound, and the phone's own speaker would surprise.
  bool get _playsElsewhere =>
      _runtime.playsElsewhere ||
      playbackExclusiveOutput.value ||
      playbackTempoSupport.value == PlaybackTempoSupport.none;

  set songs(RewindSongs value) {
    _songs = value;
    if (_left) return;
    notifyListeners();
    _sync();
    if (value.isEmpty) unawaited(_exhausted(value));
  }

  set page(int value) {
    _page = value;
    _sync();
  }

  set on(bool value) {
    if (_on == value && !_aside) return;
    _on = value;
    _aside = false;
    if (_left) return;
    notifyListeners();
    _sync();
    if (!value) unawaited(_giveBack());
  }

  /// The story is on its way out, or came back from a cancelled gesture.
  set closing(bool value) {
    _closing = value;
    _sync();
  }

  /// The sound goes to somebody else, until the listener wants it back.
  void _step({required bool aside}) {
    _aside = aside;
    _holding = false;
    _givesBack = false;
    if (_left) return;
    notifyListeners();
    _sync();
  }

  void _sync() {
    final quiet = !on || _away || _interrupted || _closing || _left;
    final song = quiet || _playsElsewhere ? null : _songs?[_page];
    if (song?.source != _song?.source) _play(song);
  }

  void _play(PlayableMedia? song, {bool retry = false}) {
    _song = song;
    _audible = null;
    _settle?.cancel();
    _turn++;
    if (!_left) notifyListeners();
    if (song == null) {
      _voice?.fadeTo(0);
    } else if (retry || _voices.any((voice) => voice.holds(song))) {
      unawaited(_start(song));
    } else {
      // Pages tapped through quickly make one change.
      _settle = Timer(_settling, () => unawaited(_start(song)));
    }
  }

  Future<void> _start(PlayableMedia song) async {
    final turn = _turn;
    bool current() => turn == _turn && !_left;
    final last = _voice;
    final voice =
        _voices.where((voice) => voice.holds(song)).firstOrNull ??
        _voices.firstWhere((voice) => voice != last);
    // The last page's song does not wait long for a slow one.
    final patience = Timer(_patience, () {
      if (current() && last != voice) last?.fadeTo(0);
    });
    final loaded = await voice.load(song);
    patience.cancel();
    if (!current()) return;
    if (!loaded) return _failed(song);
    final taken = await _takeOver();
    if (!current()) return;
    if (!taken) return _step(aside: true);
    if (last != voice) last?.fadeTo(0);
    _voice = voice;
    voice.fadeTo(1);
    _prepare(voice);
  }

  // Selecting a page does not mean its file opened or its decoder started.
  void _sounding(_Voice voice, PlayableMedia song, {required bool playing}) {
    if (_left || voice != _voice || song.source != _song?.source) return;
    final heard = playing ? song : null;
    if (_audible == heard) return;
    _audible = heard;
    notifyListeners();
  }

  void _failed(PlayableMedia song) {
    final songs = _songs;
    if (_left || songs == null || _song?.source != song.source) return;
    songs.remove(song);
    _play(songs[_page], retry: true);
    if (songs.isEmpty) unawaited(_exhausted(songs));
  }

  Future<void> _exhausted(RewindSongs songs) async {
    try {
      await songs._refill();
    } catch (error) {
      _log.w('Could not look up more Rewind songs: $error');
    }
    if (_left || !identical(_songs, songs)) return;
    if (songs.isEmpty) return _giveBack();
    notifyListeners();
    _sync();
  }

  void _again(PlayableMedia song) {
    if (_song?.source == song.source) _play(song);
  }

  /// Loads the next song on the other player, for a change without a wait.
  void _prepare(_Voice sounding) {
    final songs = _songs!;
    for (var i = _page + 1; i < songs.length; i++) {
      final next = songs[i];
      if (next == null || next.source == _song?.source) continue;
      unawaited(_voices.firstWhere((voice) => voice != sounding).load(next));
      return;
    }
  }

  Future<bool> _takeOver() async {
    if (_holding) return true;
    return _taking ??= _claimSound().whenComplete(() => _taking = null);
  }

  Future<bool> _claimSound() async {
    try {
      final handler = _runtime.handler;
      if (handler != null && handler.playbackState.value.playing) {
        _givesBack = true;
        await handler.pause();
      }
      if (!isDesktopPlatform) {
        final session = await _openSession();
        if (handler == null || _runtime.dependencies.isIOS) {
          await session.configure(const AudioSessionConfiguration.music());
        }
        if (!await session.setActive(true)) return false;
      }
      return _holding = true;
    } catch (error) {
      _log.w('Could not take over the sound: $error');
      return false;
    }
  }

  Future<AudioSession> _openSession() async {
    if (_session case final session?) return session;
    final session = _session = await _runtime.dependencies.audioSession();
    _subscriptions
      ..add(session.becomingNoisyEventStream.listen((_) => _step(aside: true)))
      ..add(
        session.interruptionEventStream.listen((event) {
          if (event.type == AudioInterruptionType.duck) return;
          if (event.begin && event.type == AudioInterruptionType.unknown) {
            return _step(aside: true);
          }
          _interrupted = event.begin;
          // The sound has to be asked for again afterwards.
          if (event.begin) _holding = false;
          _sync();
        }),
      );
    return session;
  }

  Future<void> get _silence =>
      Future.wait([for (final voice in _voices) voice.silence]);

  /// Lets the paused music go on once the story is quiet.
  Future<void> _giveBack() async {
    if (_taking case final taking?) await taking;
    await _silence;
    if (!_holding || on && !_left && available) return;
    _holding = false;
    final handler = _runtime.handler;
    final givesBack = _givesBack;
    _givesBack = false;
    try {
      if (givesBack) {
        await handler?.play();
      } else if (handler?.mediaItem.value == null) {
        await _session?.setActive(false);
      }
    } catch (error) {
      _log.w('Could not give the sound back: $error');
    }
  }

  /// The last sound fades after the story is gone.
  @override
  void dispose() {
    if (_left) return;
    _left = true;
    _app.dispose();
    _sync();
    unawaited(_end());
    super.dispose();
  }

  Future<void> _end() async {
    await _giveBack();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    for (final voice in _voices) {
      await voice.dispose();
    }
  }
}

/// One of the two players the story fades between.
class _Voice {
  _Voice(this._music, this._number);

  static const _fade = Duration(milliseconds: 800);
  static const _tick = Duration(milliseconds: 40);

  // A peer's regular timeout can outlast several pages. Give it a shorter
  // window when there is a local song to hear instead.
  static const _peerWait = Duration(seconds: 2);

  /// A song without a chorus to find starts this far in, past its opening.
  static const _start = .3;
  static const _shortest = Duration(seconds: 40);

  /// The voice comes in as the fade ends.
  static const _breath = Duration(milliseconds: 1200);

  /// Tagged songs play at -15 LUFS, under what most players do. One without
  /// a tag is taken for as loud as recent music is.
  static const _boost = 3.0;
  static const _untagged = -7.0;

  final RewindMusic _music;
  final int _number;
  late final _deck = _createDeck();
  bool _created = false;
  bool _disposed = false;
  StreamSubscription<void>? _ends;
  StreamSubscription<PlaybackDeckState>? _states;

  PlayableMedia? _song;
  Future<bool> _loaded = Future.value(false);
  Completer<String?>? _resolving;
  double _gain = 1;
  double _level = 0;
  double _target = 0;
  Timer? _ramp;
  Completer<void>? _silence;

  PlaybackDependencies get _tools => _music._runtime.dependencies;

  ClipPlaybackDeck _createDeck() {
    _created = true;
    final deck =
        ClipPlaybackDeck(
          _tools.createPreviewDeck(
            'rewind-$_number-${DateTime.now().microsecondsSinceEpoch}',
          ),
        )..startPositionUpdates(
          const Duration(milliseconds: 500),
          // Only the end of a CUE track needs the position.
          wanted: () => false,
        );
    _ends = deck.onPlayerComplete.listen((_) => _ended());
    _states = deck.onPlayerStateChanged.listen(
      (_) => _reportPlaying(),
      onError: (Object error) => _failed(),
    );
    return deck;
  }

  void _reportPlaying() {
    final song = _song;
    if (_disposed || song == null || _target == 0) return;
    _music._sounding(
      this,
      song,
      playing: _deck.state == PlaybackDeckState.playing,
    );
  }

  void _failed() {
    final song = _song;
    if (_disposed || song == null || _target == 0) return;
    _reset();
    _music._failed(song);
  }

  /// The last page can outlast its song, which then starts again.
  void _ended() {
    final song = _song;
    if (song == null || _target == 0) return;
    _reset();
    _music._again(song);
  }

  void _reset() {
    _song = null;
    _level = _target = 0;
    _ramp?.cancel();
    _ramp = null;
    _silence?.complete();
    _silence = null;
  }

  bool holds(PlayableMedia song) => _song?.source == song.source;

  /// Completes once nothing of this player is heard.
  Future<void> get silence => _silence?.future ?? Future.value();

  /// Has [song] wait at its best part. False when it cannot play.
  Future<bool> load(PlayableMedia song) {
    if (holds(song)) return _loaded;
    _cancelLookup();
    if (_created && _song != null) unawaited(_deck.cancelPreparation());
    _song = song;
    return _loaded = _loaded.then((_) async {
      if (_disposed || !identical(_song, song)) return false;
      await silence;
      if (_disposed || !identical(_song, song)) return false;
      try {
        await _open(song);
        return !_disposed && identical(_song, song);
      } catch (error) {
        _log.w('A Rewind song does not play: $error');
        if (identical(_song, song)) _song = null;
        return false;
      }
    });
  }

  // Stop waiting for a slow peer when a different page needs this voice.
  // The shared transfer may continue, but it cannot touch the player.
  void _cancelLookup() {
    _resolving?.complete(null);
    _resolving = null;
  }

  Future<String> _source(String path, String? origin) async {
    if (path.startsWith('network://')) return _network(path);
    if (_music._runtime.arrivingFile(path) case final arriving?) {
      return arriving.url;
    }
    if (origin != null &&
        origin.startsWith('network://') &&
        !await fileExists(path)) {
      return _network(origin);
    }
    if (isContentUri(path)) return path;
    return await _tools.recoverMissingFile(path) ?? path;
  }

  Future<String> _network(String source) async {
    // A saved song and a fully prefetched one both work without the peer.
    try {
      if (await _tools.offlineCopy(source) case final copy?) return copy;
    } catch (_) {
      // An unavailable storage volume need not prevent streaming.
    }
    try {
      final cached = await _tools.networkCache()?.lookup(
        source,
        forPlayback: true,
      );
      if (cached != null) return cached;
    } catch (_) {
      // The cache can be cleared while the story is open.
    }
    // The normal resolver checks access and can return a file already
    // received from a phone even while that phone is unreachable.
    return _tools.resolveNetworkSource(source);
  }

  Future<void> _open(PlayableMedia song) async {
    if (_tools.sourceDeletionEvents.isDeleting(song.source)) {
      throw StateError('The song is being removed');
    }
    if ((_tools.isIOS || _tools.isMacOS) &&
        (avPlayerFormat(name: song.source, codec: song.format)?.never ??
            false)) {
      throw UnsupportedError('This format needs the music player');
    }
    var source = song.source;
    var clip = const PlaybackClip();
    if (isCueVirtualPath(source)) {
      final cue = await _music._cue.resolve(source);
      if (cue == null) throw StateError('The CUE sheet cannot be read');
      source = cue.audioSource;
      clip = cue.clip;
    }
    if (_disposed || !identical(_song, song)) return;
    final cancelled = _resolving = Completer<String?>();
    final remote =
        source.startsWith('network://') ||
        (song.originSource?.startsWith('network://') ?? false);
    final canSwitch =
        remote && (_music._songs?._hasLocalAlternative(song) ?? false);
    try {
      final lookup = Future.any<String?>([
        _source(source, song.originSource),
        cancelled.future,
      ]);
      final found = await (canSwitch ? lookup.timeout(_peerWait) : lookup);
      if (found == null || _disposed || !identical(_song, song)) return;
      source = found;
    } finally {
      _resolving = null;
    }
    final streams = const {
      'http',
      'https',
    }.contains(Uri.tryParse(source)?.scheme);
    final arriving = streams && _music._runtime.arrivingStream(source) != null;
    final tags = streams ? const <String, dynamic>{} : await _read(source);
    _gain = math.min(
      1,
      math
          .pow(
            10,
            ((_decibels(tags['replaygain_track_gain']) ?? _untagged) + _boost) /
                20,
          )
          .toDouble(),
    );
    if (_disposed || !identical(_song, song)) return;
    final deck = _deck;
    deck.clip = clip == const PlaybackClip() ? null : clip;
    await _music._runtime.restoreOutputVolume();
    await deck.configureOutput();
    await deck.setVolume(0);
    if (streams) {
      try {
        await deck
            .setNetworkSource(source, arriving: arriving)
            .timeout(canSwitch ? _peerWait : const Duration(seconds: 10));
      } on TimeoutException {
        if (!_disposed && identical(_song, song)) {
          await deck.cancelPreparation();
        }
        rethrow;
      }
    } else if (isContentUri(source)) {
      final lease = await _tools.openPlaybackLease(source);
      if (lease == null) throw StateError('The document cannot be opened');
      try {
        await deck.setFileSource(lease.path);
      } finally {
        unawaited(PlatformBridge.closeContentUriPlaybackLease(lease.token));
      }
    } else {
      await deck.setFileSource(source);
    }
    // A partial Link stream might not contain the chorus yet. It is safe
    // to start at the beginning (or the CUE start set by the clip deck).
    if (arriving || _disposed || !identical(_song, song)) return;
    final length = song.duration ?? await deck.getDuration() ?? Duration.zero;
    final from = await _bestPart(source, tags, length);
    if (from > Duration.zero) {
      try {
        await deck.seek(from);
      } catch (_) {
        // A phone can stream a song before it can serve a byte range.
        // The beginning is fine for a whole song, never for a CUE clip.
        if (!streams || deck.clip != null) rethrow;
      }
    }
  }

  Future<Map<String, dynamic>> _read(String source) async {
    try {
      return await _tools.readMetadata(source);
    } catch (_) {
      return const {};
    }
  }

  static double? _decibels(Object? tag) => double.tryParse(
    RegExp(r'-?\d+(\.\d+)?').firstMatch('${tag ?? ''}')?.group(0) ?? '',
  );

  Future<Duration> _bestPart(
    String source,
    Map<String, dynamic> tags,
    Duration length,
  ) async {
    if (length < _shortest) return Duration.zero;
    try {
      var lyrics = '${tags['lyrics'] ?? ''}';
      if (lyrics.isEmpty && File(source).isAbsolute) {
        final file = File(sidecarPathFor(source, lrcExtension));
        if (await file.exists()) lyrics = await file.readAsString();
      }
      if (lyrics.isNotEmpty) {
        final chorus = chorusOf(await LyricsParser.parseAsyncNative(lyrics));
        if (chorus != null && length - chorus > _shortest ~/ 2) {
          return chorus > _breath ? chorus - _breath : Duration.zero;
        }
      }
    } catch (error) {
      _log.d('No chorus found: $error');
    }
    return length * _start;
  }

  void fadeTo(double level) {
    if (_disposed) return;
    if (_target == level) return _reportPlaying();
    final sounds = _target > 0 || _level > 0;
    _target = level;
    if (level > 0 && !sounds) {
      _silence = Completer();
      unawaited(_resume());
    } else if (level > 0) {
      _reportPlaying();
    }
    _ramp ??= Timer.periodic(_tick, (_) => _step());
  }

  Future<void> _resume() async {
    final song = _song;
    try {
      await _deck.resume();
      if (_disposed || !identical(song, _song)) return;
      if (_target == 0 && _level == 0) {
        await _deck.pause();
        return;
      }
      _reportPlaying();
    } catch (error) {
      _log.w('A Rewind song did not start: $error');
      // One that was turned off again meanwhile is not broken.
      if (song == null || !identical(song, _song) || _target == 0) return;
      _failed();
    }
  }

  void _step() {
    final by = _tick.inMicroseconds / _fade.inMicroseconds;
    _level = _level < _target
        ? math.min(_target, _level + by)
        : math.max(_target, _level - by);
    // Two songs at once sound as loud as one.
    unawaited(
      _deck
          .setVolume(_gain * math.sin(_level * math.pi / 2))
          .catchError((Object error) => _log.w('Rewind volume: $error')),
    );
    if (_level != _target) return;
    _ramp?.cancel();
    _ramp = null;
    if (_level > 0) return;
    unawaited(
      _deck.pause().catchError((Object error) => _log.w('Rewind: $error')),
    );
    _silence?.complete();
    _silence = null;
  }

  Future<void> dispose() async {
    _disposed = true;
    _song = null;
    _cancelLookup();
    _ramp?.cancel();
    if (!_created) return;
    unawaited(_ends?.cancel());
    unawaited(_states?.cancel());
    try {
      await _deck.dispose();
    } catch (error) {
      _log.w('Failed to release a Rewind player: $error');
    }
  }
}
