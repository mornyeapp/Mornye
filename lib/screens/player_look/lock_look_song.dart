import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/places/pictures/picture_words.dart';
import 'package:mornye/services/lock_player_feed.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/lock_player/lock_look_page.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';

/// The playing song for pictures of lock screens, as the page over the lock
/// screen has it: with its heart, and its lyrics in the version set for it.
class LockLookSong extends ConsumerStatefulWidget {
  const LockLookSong({super.key, required this.child});

  final Widget child;

  static LockSongData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LockSongData>()!;

  /// The lines of a song, or some for one that has none.
  static LockPlayerLyrics _sungIn(LockPlayerLyrics lyrics, Duration length) {
    if (lyrics.lines.isNotEmpty) return lyrics;
    const apart = 9;
    const lines = PictureWords.lyrics;
    return LockPlayerLyrics(lyrics.id, [
      for (var i = 0; i * apart <= length.inSeconds; i++)
        LockPlayerLine(i * apart.toDouble(), lines[i % lines.length]),
    ]);
  }

  @override
  ConsumerState<LockLookSong> createState() => _LockLookSongState();
}

class _LockLookSongState extends ConsumerState<LockLookSong> {
  final _metadata = PlayerMetadataController();
  MediaItem? _item;
  int _reads = 0;
  LockPlayerLyrics _lyrics = LockPlayerLyrics.none;
  late LockPlayerLyrics _sung = _lyrics;
  List<LyricLine>? _lines;
  String _cover = '';

  Object? _toldFrom;
  LockPlayerState _told = const LockPlayerState();

  @override
  void initState() {
    super.initState();
    _metadata.addListener(_readLyrics);
    ref.listenManual(currentMediaItemProvider.select((item) => item.value), (
      before,
      item,
    ) {
      if (before != null &&
          before.id == item?.id &&
          before.artUri == item?.artUri) {
        return;
      }
      final same = before != null && before.id == item?.id;
      // On its way into the file it first tells of no lyrics.
      _item = null;
      if (!same) {
        unawaited(
          _metadata.load(
            mediaKindOf(item).isSong ? item : null,
            inspectUnresolvedContentUri: true,
          ),
        );
      }
      _item = item;
      unawaited(_readLyrics());
      unawaited(_readCover());
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _metadata.dispose();
    super.dispose();
  }

  Future<void> _readLyrics() async {
    final item = _item;
    if (item == null || _metadata.loading && _metadata.lyrics.isEmpty) return;
    final read = ++_reads;
    final lines = await readLockPlayerLines(
      item,
      mediaKindOf(item).isSong ? _metadata.lyrics : ParsedLyrics.empty,
      ref.read(settingsProvider).lockScreenLyricsPreference,
    );
    if (!mounted || read != _reads) return;
    setState(() {
      _lyrics = LockPlayerLyrics(item.id, lines);
      _sung = LockLookSong._sungIn(_lyrics, item.duration ?? Duration.zero);
      _lines = lockLookLines(_lyrics);
    });
  }

  Future<void> _readCover() async {
    final item = _item;
    final file = item == null ? null : await readLockPlayerCover(item);
    if (!mounted || !identical(item, _item)) return;
    setState(() => _cover = file?.path ?? '');
  }

  /// The song as it plays, which is when a lock screen shows: paused it only
  /// stands still. The same state while nothing about it changed: another one
  /// starts the page's clock anew.
  LockPlayerState _state(BuildContext context, {required bool loved}) {
    final item = _item ?? lookSampleSong(context);
    final playback = _item == null
        ? null
        : ref.watch(playbackStateProvider).value;
    final runs =
        playback != null &&
        playback.playing &&
        playback.processingState == AudioProcessingState.ready;
    final length = item.duration ?? Duration.zero;
    final from = (
      item,
      _cover,
      runs ? playback.speed : 0.0,
      playback?.updatePosition ?? length * .34,
      playback?.updateTime.millisecondsSinceEpoch ?? 0,
      loved,
    );
    if (from == _toldFrom) return _told;
    _toldFrom = from;
    return _told = LockPlayerState(
      song: LockPlayerSong(
        id: item.id,
        title: item.title,
        artist: item.artist ?? '',
        cover: _cover,
        length: length,
      ),
      playing: true,
      speed: from.$3,
      position: from.$4,
      at: from.$5,
      loved: loved,
      canLove: mediaKindOf(item).isSong,
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final track = item == null || !mediaKindOf(item).isSong
        ? null
        : ref.watch(playerCollectionTrackProvider(item)).value;
    final loved =
        track != null &&
        ref.watch(
          libraryCollectionsProvider.select((state) => state.isLoved(track)),
        );
    final state = _state(context, loved: loved);
    final song = state.song!;
    if (item == null && _lyrics.id != song.id) {
      _lyrics = LockPlayerLyrics(song.id, const []);
      _sung = LockLookSong._sungIn(_lyrics, song.length);
    }
    return LookPlaybackScope(
      metadata: _metadata,
      lines: item != null && _lyrics.id == item.id ? _lines : null,
      loved: loved,
      child: LockSongData._(
        state: state,
        lyrics: _lyrics,
        sung: _sung,
        child: widget.child,
      ),
    );
  }
}

class LockSongData extends InheritedWidget {
  const LockSongData._({
    required this.state,
    required this.lyrics,
    required this.sung,
    required super.child,
  });

  final LockPlayerState state;

  /// Without lines for a song that has no timed ones.
  final LockPlayerLyrics lyrics;

  /// For the page that is all lyrics: always has lines once they are read.
  final LockPlayerLyrics sung;

  @override
  bool updateShouldNotify(LockSongData old) =>
      state != old.state || lyrics != old.lyrics || sung != old.sung;
}
