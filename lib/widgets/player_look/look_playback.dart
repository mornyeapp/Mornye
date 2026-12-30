import 'dart:async';

import 'package:audio_service/audio_service.dart'
    show AudioServiceRepeatMode, MediaItem;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/motion/place_glide.dart';
import 'package:mornye/widgets/player_playback_controls.dart';

/// A player that is only a picture: its disc and its wave stand still, but
/// another song or color still arrives.
class LookStill extends InheritedWidget {
  const LookStill({super.key, this.still = true, required super.child});

  final bool still;

  /// Whether the player around [context] goes along with the music.
  static bool moves(BuildContext context) {
    final here = context.dependOnInheritedWidgetOfExactType<LookStill>();
    return !(here?.still ?? false) && TickerMode.valuesOf(context).enabled;
  }

  @override
  bool updateShouldNotify(LookStill old) => still != old.still;
}

/// A card can rest while the shared clock continues in another card.
/// When selected again it starts at the angle where it last stopped.
class LookPhase implements ValueListenable<double> {
  const LookPhase(this._clock) : _offset = 0, _moving = true;
  const LookPhase._(this._clock, this._offset, this._moving);

  final ValueListenable<double> _clock;
  final double _offset;
  final bool _moving;

  LookPhase moving(bool enabled) => enabled == _moving
      ? this
      : LookPhase._(_clock, enabled ? value - _clock.value : value, enabled);

  @override
  double get value => _moving ? _clock.value + _offset : _offset;

  @override
  void addListener(VoidCallback listener) {
    if (_moving) _clock.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    if (_moving) _clock.removeListener(listener);
  }
}

/// What the controls of a player do where the app itself does not run: on
/// the page over the lock screen.
abstract interface class LookRemote {
  void toggle();
  void next();
  void previous();
  void jump(int ahead);
  Future<void> seek(Duration to);
  void shuffle(bool on);
  void repeat(AudioServiceRepeatMode mode);
  void love();
}

/// What the players below show and what their controls do. One of these
/// serves a page full of small players as well as the large one.
@immutable
class LookPlayback {
  const LookPlayback({
    required this.item,
    required this.title,
    required this.artist,
    required this.duration,
    required this.playing,
    required this.index,
    required this.next,
    required this.metadata,
    required this.seekPreview,
    required this.place,
    required this.at,
    required this.second,
    required this.ref,
    this.remote,
    this.lines,
    this.loved = false,
  });

  /// Null where nothing plays: the player then shows a sample.
  final MediaItem? item;
  final String title;
  final String artist;
  final Duration duration;
  final bool playing;

  /// The song's place in the queue, and the songs after it.
  final int index;
  final List<MediaItem> next;
  final PlayerMetadataController metadata;
  final PlaybackSeekPreview seekPreview;

  /// How far the song is, from 0 to 1, and as a time. A finger that seeks
  /// moves both.
  final ValueListenable<double> place;
  final ValueListenable<Duration> at;

  /// Whole-second labels do not need every movement of the finger or lyrics.
  final ValueListenable<Duration> second;
  final WidgetRef ref;

  /// Null in the app, which has the player itself.
  final LookRemote? remote;

  /// The sung lines with their final times, where [metadata] has none.
  final List<LyricLine>? lines;
  final bool loved;

  String? get artUri => item?.artUri?.toString();

  bool get hasLyrics => lines?.isNotEmpty ?? metadata.lyrics.synced;

  MusicPlayerController get _controller =>
      ref.read(musicPlayerControllerProvider);

  void toggle() => remote == null
      ? unawaited(
          _controller.togglePlayPause(ref.read(playbackPlayingProvider)),
        )
      : remote!.toggle();
  void skipNext() =>
      remote == null ? unawaited(_controller.next()) : remote!.next();
  void skipPrevious() =>
      remote == null ? unawaited(_controller.previous()) : remote!.previous();

  /// Plays the song [ahead] places after this one.
  void jump(int ahead) => remote == null
      ? unawaited(_controller.jumpTo(index + ahead))
      : remote!.jump(ahead);

  Future<void> seek(Duration to) =>
      remote == null ? _controller.seek(to) : remote!.seek(to);

  void shuffle(bool on) => remote == null
      ? unawaited(_controller.setShuffle(on))
      : remote!.shuffle(on);

  /// Goes on to the next of the three ways to repeat.
  void repeat() {
    final mode = nextRepeatMode(
      ref.read(playbackStateProvider).value?.repeatMode,
    );
    remote == null
        ? unawaited(_controller.setRepeatMode(mode))
        : remote!.repeat(mode);
  }

  LookSeek? beginSeek() =>
      item == null || duration <= Duration.zero ? null : LookSeek._(this);

  static LookPlayback of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LookPlaybackData>()!.playback;
}

/// A line, record or arm keeps the song and preview it took hold of.
class LookSeek {
  LookSeek._(this._player)
    : _token = _player.seekPreview.begin(_player.at.value);

  final LookPlayback _player;
  final Object _token;

  void move(double place) => _player.seekPreview.update(
    _token,
    _player.duration * place.clamp(0.0, 1.0),
  );

  Future<void> finish({bool keep = true}) async {
    final preview = _player.seekPreview;
    final target = preview.positionFor(_token);
    if (target == null) return;
    try {
      final ref = _player.ref;
      if (keep &&
          ref.context.mounted &&
          ref.read(currentMediaItemProvider).value?.id == _player.item?.id) {
        await _player.seek(target);
      }
    } finally {
      preview.end(_token);
    }
  }
}

class _LookPlaybackData extends InheritedWidget {
  const _LookPlaybackData({required this.playback, required super.child});

  final LookPlayback playback;

  @override
  bool updateShouldNotify(_LookPlaybackData old) {
    final before = old.playback;
    return before.item != playback.item ||
        before.title != playback.title ||
        before.artist != playback.artist ||
        before.duration != playback.duration ||
        before.playing != playback.playing ||
        before.index != playback.index ||
        !listEquals(before.next, playback.next) ||
        !identical(before.lines, playback.lines) ||
        before.loved != playback.loved ||
        !identical(before.metadata, playback.metadata) ||
        !identical(before.remote, playback.remote) ||
        !identical(before.seekPreview, playback.seekPreview);
  }
}

const _sampleLength = Duration(minutes: 3, seconds: 42);

/// What a player shows where nothing plays.
MediaItem lookSampleSong(BuildContext context) => MediaItem(
  id: 'sample',
  title: context.l10n.playerLookSampleTitle,
  artist: context.l10n.playerLookSampleArtist,
  duration: _sampleLength,
);

/// Follows the playing song for the players in [child].
class LookPlaybackScope extends ConsumerStatefulWidget {
  const LookPlaybackScope({
    super.key,
    this.metadata,
    this.seekPreview,
    this.remote,
    this.lines,
    this.loved = false,
    this.index = 0,
    this.next,
    required this.child,
  });

  /// The page's own, where it has them already.
  final PlayerMetadataController? metadata;
  final PlaybackSeekPreview? seekPreview;

  /// See [LookPlayback].
  final LookRemote? remote;
  final List<LyricLine>? lines;
  final bool loved;

  /// The song's place in the queue and the songs after it, where the queue
  /// itself is not here.
  final int index;
  final List<MediaItem>? next;
  final Widget child;

  /// How many of the songs that follow a player can show.
  static const ahead = 12;

  @override
  ConsumerState<LookPlaybackScope> createState() => _LookPlaybackScopeState();
}

class _LookPlaybackScopeState extends ConsumerState<LookPlaybackScope>
    with TickerProviderStateMixin {
  late final _glide = PlaceGlide(this)..addListener(_draw);
  final _place = ValueNotifier<double>(0);
  final _at = ValueNotifier<Duration>(Duration.zero);
  final _second = ValueNotifier<Duration>(Duration.zero);
  PlayerMetadataController? _ownMetadata;
  PlaybackSeekPreview? _ownPreview;

  PlayerMetadataController get _metadata =>
      widget.metadata ?? (_ownMetadata ??= PlayerMetadataController());
  PlaybackSeekPreview get _preview =>
      widget.seekPreview ?? (_ownPreview ??= PlaybackSeekPreview());

  @override
  void initState() {
    super.initState();
    _preview.addListener(_sync);
    ref.listenManual(currentMediaItemProvider, (previous, next) {
      if (previous?.value?.id == next.value?.id) return;
      // The lock screen supplies its metadata but uses our own preview.
      _ownPreview?.reset();
      if (widget.metadata != null) return;
      unawaited(
        _metadata.load(
          mediaKindOf(next.value).isSong ? next.value : null,
          inspectUnresolvedContentUri: true,
        ),
      );
    }, fireImmediately: true);
  }

  bool _placed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_placed) return;
    // The first frame already stands at the song's place.
    _placed = true;
    _sync();
  }

  @override
  void didUpdateWidget(LookPlaybackScope old) {
    super.didUpdateWidget(old);
    final before = old.seekPreview ?? _ownPreview;
    if (before != _preview) {
      before?.removeListener(_sync);
      _preview.addListener(_sync);
    }
  }

  @override
  void dispose() {
    _preview.removeListener(_sync);
    _glide.dispose();
    _place.dispose();
    _at.dispose();
    _second.dispose();
    _ownMetadata?.dispose();
    _ownPreview?.dispose();
    super.dispose();
  }

  MediaItem? get _item => ref.read(currentMediaItemProvider).value;

  void _time(Duration position) {
    _at.value = position;
    if (_second.value.inSeconds != position.inSeconds) {
      _second.value = Duration(seconds: position.inSeconds);
    }
  }

  void _sync() {
    if (!mounted) return;
    final item = _item;
    final duration = item?.duration ?? Duration.zero;
    final held = _preview.value;
    _glide.held = held != null;
    if (item == null) {
      _place.value = .34;
      _time(_sampleLength * .34);
      return;
    }
    if (held != null) {
      _time(held);
      _place.value = duration > Duration.zero
          ? (held.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0)
          : 0;
      return;
    }
    final position = ref.read(playbackPositionProvider);
    _glide.follow(
      context,
      media: item.id,
      position: position,
      duration: duration,
    );
    _time(position);
    _draw();
  }

  void _draw() {
    if (_preview.value == null && _item != null) _place.value = _glide.value;
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(currentMediaItemProvider).value;
    final visible = TickerMode.valuesOf(context).enabled;
    // Parts listen to the place themselves, so a report rebuilds none of
    // the page.
    if (visible) ref.listen(playbackPositionProvider, (_, _) => _sync());
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    final told = widget.next;
    final queue = told == null
        ? ref.watch(playQueueProvider).value ?? const <MediaItem>[]
        : const <MediaItem>[];
    final index = told == null
        ? ref.watch(currentQueueIndexProvider)
        : widget.index;
    return _LookPlaybackData(
      playback: LookPlayback(
        item: item,
        title: item?.title ?? context.l10n.playerLookSampleTitle,
        artist: item == null
            ? context.l10n.playerLookSampleArtist
            : item.artist ?? '',
        duration: item == null ? _sampleLength : item.duration ?? Duration.zero,
        playing:
            item != null &&
            ref.watch(playbackPlayingProvider) &&
            !ref.watch(playbackLoadingProvider),
        index: index,
        next:
            told ??
            (index < 0
                ? const []
                : queue.skip(index + 1).take(LookPlaybackScope.ahead).toList()),
        metadata: _metadata,
        seekPreview: _preview,
        place: _place,
        at: _at,
        second: _second,
        ref: ref,
        remote: widget.remote,
        lines: widget.lines,
        loved: widget.loved,
      ),
      child: widget.child,
    );
  }
}
