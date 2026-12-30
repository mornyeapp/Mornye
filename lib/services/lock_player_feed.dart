import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/cover_files.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/lock_screen_lyrics.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playback_notification.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/lyrics_timeline.dart';
import 'package:mornye/utils/playback_artwork.dart';

final _log = AppLogger('LockPlayer');

/// The sung lines of [lyrics] with their words, moved by [offset]. Backing
/// vocals are left out, as is a second line that starts with another, such
/// as its translation. Lyrics without timing give none.
List<LockPlayerLine> lockPlayerLines(
  ParsedLyrics lyrics, {
  Duration offset = Duration.zero,
  LockScreenLyricsPreference preference = LockScreenLyricsPreference.original,
}) {
  if (!lyrics.synced) return const [];
  final lines = <LockPlayerLine>[];
  Duration? before;
  for (final line in lyricsShiftedBy(lyrics.lines, offset)) {
    if (line.isBackground || line.time == before) continue;
    final (version, words) = switch (preference) {
      LockScreenLyricsPreference.original => (null, const <LyricWord>[]),
      LockScreenLyricsPreference.romanization => (
        line.romanization,
        line.romanizationWords,
      ),
      LockScreenLyricsPreference.translation => (
        line.translation,
        line.translationWords,
      ),
    };
    final other = version != null && version.trim().isNotEmpty;
    final text = (other ? version : line.text).trim();
    if (text.isEmpty) continue;
    before = line.time;
    lines.add(
      LockPlayerLine(
        line.time.inMilliseconds / 1000,
        text,
        _wordsIn(text, other ? words : line.words),
      ),
    );
  }
  return lines;
}

/// Where each of [words] starts in [text], or none when they do not spell it.
List<(double, int)> _wordsIn(String text, List<LyricWord> words) {
  final starts = <(double, int)>[];
  var from = 0;
  for (final word in words) {
    final part = word.text.trim();
    if (part.isEmpty) continue;
    final at = text.indexOf(part, from);
    if (at < 0) return const [];
    starts.add((word.time.inMilliseconds / 1000, at));
    from = at + part.length;
  }
  return starts;
}

/// The lines of [lyrics], those of [item], as the page sings them: in the
/// version [preference] asks for and at the time set for this song.
Future<List<LockPlayerLine>> readLockPlayerLines(
  MediaItem item,
  ParsedLyrics lyrics,
  LockScreenLyricsPreference preference, {
  Future<Duration> Function(MediaItem item)? offsetOf,
  LyricVersionFiller fillVersions = fillLyricVersions,
}) async {
  if (!lyrics.synced) return const [];
  try {
    final offset =
        await (offsetOf?.call(item) ??
            storedLyricsOffset(item.title, item.artist));
    final filled = preference == LockScreenLyricsPreference.original
        ? lyrics
        : await fillVersions(lyrics, preference);
    return lockPlayerLines(filled, offset: offset, preference: preference);
  } catch (error) {
    _log.w('No lyrics for the lock screen player: $error');
    return const [];
  }
}

/// The file with the cover of [item], which can be inside the song itself.
Future<File?> readLockPlayerCover(
  MediaItem item, {
  Future<String?> Function(String source)? extract,
}) async {
  try {
    final file = await coverFileOf(item.artUri);
    if (file != null) return file;
    final own = await resolveEmbeddedArtworkUri(
      item.extras?['source']?.toString() ?? '',
      item.artUri?.toString(),
      extract: extract ?? DownloadedEmbeddedCoverResolver.resolveOrExtract,
    );
    return own == null ? null : await coverFileOf(Uri.parse(own));
  } catch (error) {
    _log.w('No cover for the lock screen player: $error');
    return null;
  }
}

/// What plays, the songs beside it and its lyrics, for the lock screen player
/// and for the same page on a computer left alone. It follows the player only
/// while [active].
class LockPlayerFeed {
  LockPlayerFeed({
    PlayerMetadataController Function()? metadata,
    Future<String?> Function(String source)? extractCover,
    Future<Duration> Function(MediaItem item)? lyricsOffset,
    this.fillVersions = fillLyricVersions,
  }) : _createMetadata = metadata ?? PlayerMetadataController.new,
       _extractCover = extractCover,
       _lyricsOffset = lyricsOffset;

  final PlayerMetadataController Function() _createMetadata;
  final Future<String?> Function(String source)? _extractCover;
  final Future<Duration> Function(MediaItem item)? _lyricsOffset;
  final LyricVersionFiller fillVersions;

  final state = ValueNotifier(const LockPlayerState());
  final lyrics = ValueNotifier(LockPlayerLyrics.none);

  final _subscriptions = <StreamSubscription<dynamic>>[];
  AudioHandler? _handler;
  bool Function(MediaItem item)? _isLoved;
  PlayerMetadataController? _metadata;
  String? _lyricsOf;
  int _lyricReads = 0;

  /// What the lines were made from, so that the same ones are not told again.
  Object? _lyricsTold;

  /// Another timing or another version of the lyrics gives other lines.
  final _lyricChanges = Listenable.merge([
    LyricsOutputWatcher.instance.current,
    lyricsTimingSaves,
    lyricVersionChanges,
  ]);

  /// The covers' files of the songs on the page, by [_coverKey]. Empty while
  /// one is looked for, and for a song that has none.
  final _covers = <String, String>{};
  ({int position, int at, double speed})? _timeline;
  Object? _told;
  List<LockPlayerSong> _toldLater = const [];

  bool _active = false;
  bool get active => _active;
  set active(bool value) {
    if (_active == value) return;
    _active = value;
    value ? _follow() : _rest();
  }

  LockScreenLyricsPreference _preference = LockScreenLyricsPreference.original;
  set preference(LockScreenLyricsPreference value) {
    if (_preference == value) return;
    _preference = value;
    unawaited(_readLyrics());
  }

  /// How many of the songs that follow the page shows.
  int _ahead = 1;
  bool _quickSkip = false;

  /// Reads the covers [look] can show. A page without a list can also take
  /// a second skip before the first one reaches the player.
  void listFor(PlayerLook? look, {bool quickSkip = false}) {
    var ahead = 1;
    for (final page in look?.pages.values ?? const <LookPage>[]) {
      final list = page.items[LookSlot.next];
      if (list == null || !page.parts.contains(LookPart.nextSong)) continue;
      final rows = lookRowsIn(list.h, 1);
      if (rows > ahead) ahead = rows > 12 ? 12 : rows;
    }
    if (ahead == _ahead && quickSkip == _quickSkip) return;
    _ahead = ahead;
    _quickSkip = quickSkip;
    _tell();
  }

  /// Follows [handler]. [isLoved] says whether a song is in Loved; the
  /// playback state changes whenever that answer does.
  void bind(AudioHandler handler, {bool Function(MediaItem item)? isLoved}) {
    _isLoved = isLoved ?? _isLoved;
    if (identical(_handler, handler)) return;
    _rest();
    _handler = handler;
    if (_active) _follow();
  }

  void _follow() {
    final handler = _handler;
    if (handler == null || _subscriptions.isNotEmpty) return;
    _lyricChanges.addListener(_lyricsChanged);
    _subscriptions
      ..add(
        handler.mediaItem.listen((item) {
          _loadLyrics(item);
          _tell();
        }),
      )
      ..add(
        handler.playbackState.listen((state) => _tell(moved: _moved(state))),
      )
      ..add(handler.queue.listen((_) => _tell()));
  }

  void _rest() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _lyricChanges.removeListener(_lyricsChanged);
    _lyricsTold = null;
    _metadata
      ?..removeListener(_lyricsRead)
      ..dispose();
    _metadata = null;
    _lyricsOf = null;
    _lyricReads++;
    _covers.clear();
    _timeline = null;
    _told = null;
    _toldLater = const [];
    state.value = const LockPlayerState();
    lyrics.value = LockPlayerLyrics.none;
  }

  /// Takes [state]'s position when it leaves the line the page follows: a
  /// seek, a pause, another tempo or a stall. True when it did.
  bool _moved(PlaybackState state) {
    final speed =
        state.playing && state.processingState == AudioProcessingState.ready
        ? state.speed
        : 0.0;
    final position = state.updatePosition.inMilliseconds;
    final at = state.updateTime.millisecondsSinceEpoch;
    final old = _timeline;
    if (old != null && old.speed == speed) {
      final expected = old.position + ((at - old.at) * speed).round();
      if ((expected - position).abs() < 250) return false;
    }
    _timeline = (position: position, at: at, speed: speed);
    return true;
  }

  /// Gives the page the player as it is, when something it shows changed.
  void _tell({bool moved = false}) {
    final handler = _handler;
    if (handler == null || !_active) return;
    final item = handler.mediaItem.value;
    final playback = handler.playbackState.value;
    if (item == null) {
      if (_told == null) return;
      _told = null;
      _toldLater = const [];
      state.value = const LockPlayerState();
      return;
    }
    // An audiobook or an episode moves by chapters, and a station does not
    // end: the player knows what comes, so no other cover is promised.
    final song = mediaKindOf(item).isSong;
    final queue = handler.queue.value;
    // The song and its place change one after the other.
    final near = playback.queueIndex;
    final index = !song || near == null
        ? null
        : [near, near + 1, near - 1]
              .where((at) => at >= 0 && at < queue.length)
              .where((at) => queue[at].id == item.id)
              .firstOrNull;
    MediaItem? beside(int step) {
      final at = index == null ? -1 : index + step;
      if (at < 0 || at >= queue.length) return null;
      return mediaKindOf(queue[at]).isSong ? queue[at] : null;
    }

    final before = beside(-1);
    final after = beside(1);
    final rest = [for (var step = 2; step <= _ahead; step++) ?beside(step)];
    _readCovers([item, ?after, ?before, ...rest]);
    final shown = (
      _songOf(item),
      before == null ? null : _songOf(before),
      after == null ? null : _songOf(after),
      playback.playing,
      song && (_isLoved?.call(item) ?? false),
      song,
      index ?? 0,
      playback.shuffleMode == AudioServiceShuffleMode.all,
      playback.repeatMode,
    );
    final later = [
      for (final item in rest) _songOf(item),
      // A second tap can precede the first response. Send its title without
      // reading or extracting another cover until it comes into view.
      if (_quickSkip && _ahead == 1 && after != null)
        if (beside(2) case final second?) _songOf(second),
    ];
    if (!moved && shown == _told && listEquals(later, _toldLater)) return;
    _told = shown;
    _toldLater = later;
    final timeline = _timeline;
    state.value = LockPlayerState(
      song: shown.$1,
      previous: shown.$2,
      next: shown.$3,
      later: later,
      index: shown.$7,
      playing: shown.$4,
      position: Duration(milliseconds: timeline?.position ?? 0),
      at: timeline?.at ?? 0,
      speed: timeline?.speed ?? 0,
      loved: shown.$5,
      canLove: shown.$6,
      shuffled: shown.$8,
      repeat: shown.$9,
    );
  }

  LockPlayerSong _songOf(MediaItem item) => LockPlayerSong(
    id: item.id,
    title: item.title,
    artist: item.artist ?? '',
    cover: _covers[_coverKey(item)] ?? '',
    length: item.duration ?? Duration.zero,
  );

  static String _coverKey(MediaItem item) =>
      '${item.id}\n${item.extras?['source']}\n${item.artUri}';

  void _readCovers(List<MediaItem> items) {
    final wanted = {for (final item in items) _coverKey(item): item};
    final gone = [
      for (final key in _covers.keys)
        if (!wanted.containsKey(key)) key,
    ];
    for (final MapEntry(:key, value: item) in wanted.entries) {
      if (_covers.containsKey(key)) continue;
      // The same song with another address keeps its cover until that one
      // is there.
      final prefix = '${item.id}\n';
      _covers[key] = gone
          .where((old) => old.startsWith(prefix))
          .map((old) => _covers[old]!)
          .firstWhere((path) => path.isNotEmpty, orElse: () => '');
      unawaited(_readCover(key, item));
    }
    gone.forEach(_covers.remove);
  }

  Future<void> _readCover(String key, MediaItem item) async {
    final file = await readLockPlayerCover(item, extract: _extractCover);
    if (file == null || !_covers.containsKey(key)) return;
    _covers[key] = file.path;
    _tell();
  }

  void _loadLyrics(MediaItem? item) {
    if (item == null || !mediaKindOf(item).isSong) {
      _lyricsOf = null;
      _lyricReads++;
      _lyricsTold = null;
      lyrics.value = LockPlayerLyrics(item?.id ?? '', const []);
      return;
    }
    // On its way into the file it first tells of no lyrics, which would
    // close the page's lyrics for a moment.
    _lyricsOf = null;
    final metadata = _metadata ??= _createMetadata()..addListener(_lyricsRead);
    unawaited(metadata.load(item, inspectUnresolvedContentUri: true));
    _lyricsOf = item.id;
    _lyricsRead();
  }

  void _lyricsRead() {
    final metadata = _metadata;
    // The same song read again keeps its lines meanwhile.
    if (metadata == null || (metadata.loading && metadata.lyrics.isEmpty)) {
      return;
    }
    unawaited(_readLyrics());
  }

  void _lyricsChanged() {
    _lyricsTold = null;
    unawaited(_readLyrics());
  }

  Future<void> _readLyrics() async {
    final read = ++_lyricReads;
    final id = _lyricsOf;
    final found = _metadata?.lyrics;
    final item = _handler?.mediaItem.value;
    if (id == null || found == null || item == null || item.id != id) return;
    final from = (id, found, _preference);
    if (from == _lyricsTold) return;
    final lines = await readLockPlayerLines(
      item,
      found,
      _preference,
      offsetOf: _lyricsOffset,
      fillVersions: fillVersions,
    );
    if (read != _lyricReads) return;
    _lyricsTold = from;
    lyrics.value = LockPlayerLyrics(id, lines);
  }

  /// Does what the page asks: [value] is the position in milliseconds for
  /// `seek`, how far `skip` goes, 1 or 0 for `shuffle`, and the place
  /// of the mode for `repeat`. A known [target] takes precedence over the
  /// distance, since the player can still be behind the page.
  Future<void> command(
    String name, [
    int value = 0,
    ({int index, String id})? target,
  ]) async {
    final handler = _handler;
    if (handler == null) return;
    switch (name) {
      case 'toggle':
        await (handler.playbackState.value.playing
            ? handler.pause()
            : handler.play());
      case 'next':
        await handler.skipToNext();
      case 'previous':
        await handler.skipToPrevious();
      case 'skip':
        if (target != null) {
          final queue = handler.queue.value;
          if (target.index >= 0 &&
              target.index < queue.length &&
              queue[target.index].id == target.id) {
            await handler.skipToQueueItem(target.index);
          }
          return;
        }
        final index = handler.playbackState.value.queueIndex;
        final to = index == null ? -1 : index + value;
        if (to >= 0 && to < handler.queue.value.length) {
          await handler.skipToQueueItem(to);
        } else {
          await (value < 0 ? handler.skipToPrevious() : handler.skipToNext());
        }
      case 'seek':
        await handler.seek(Duration(milliseconds: value));
      case 'favorite':
        await handler.customAction(PlaybackNotification.favoriteAction);
      case 'shuffle':
        await handler.setShuffleMode(
          value == 1
              ? AudioServiceShuffleMode.all
              : AudioServiceShuffleMode.none,
        );
      case 'repeat':
        if (AudioServiceRepeatMode.values.elementAtOrNull(value)
            case final mode?) {
          await handler.setRepeatMode(mode);
        }
    }
  }
}
