import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/motion/place_glide.dart';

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
    required this.ref,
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
  final WidgetRef ref;

  String? get artUri => item?.artUri?.toString();

  bool get hasLyrics => metadata.lyrics.synced;

  MusicPlayerController get _controller =>
      ref.read(musicPlayerControllerProvider);

  void toggle() =>
      unawaited(_controller.togglePlayPause(ref.read(playbackPlayingProvider)));
  void skipNext() => unawaited(_controller.next());
  void skipPrevious() => unawaited(_controller.previous());

  /// Plays the song [ahead] places after this one.
  void jump(int ahead) => unawaited(_controller.jumpTo(index + ahead));

  Object? beginSeek() => item == null ? null : seekPreview.begin(at.value);

  void seekTo(Object? session, double place) {
    if (session == null) return;
    seekPreview.update(session, duration * place.clamp(0.0, 1.0));
  }

  Future<void> endSeek(Object? session, {bool keep = true}) async {
    final target = seekPreview.value;
    if (session == null) return;
    // The song may have ended under the finger.
    if (keep &&
        target != null &&
        ref.context.mounted &&
        ref.read(currentMediaItemProvider).value?.id == item?.id) {
      await _controller.seek(target);
    }
    seekPreview.end(session);
  }

  static LookPlayback of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LookPlaybackData>()!.playback;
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
        !identical(before.metadata, playback.metadata) ||
        !identical(before.seekPreview, playback.seekPreview);
  }
}

/// Follows the playing song for the players in [child].
class LookPlaybackScope extends ConsumerStatefulWidget {
  const LookPlaybackScope({
    super.key,
    this.metadata,
    this.seekPreview,
    required this.child,
  });

  /// The page's own, where it has them already.
  final PlayerMetadataController? metadata;
  final PlaybackSeekPreview? seekPreview;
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
  PlayerMetadataController? _ownMetadata;
  PlaybackSeekPreview? _ownPreview;

  static const _sampleLength = Duration(minutes: 3, seconds: 42);

  PlayerMetadataController get _metadata =>
      widget.metadata ?? (_ownMetadata ??= PlayerMetadataController());
  PlaybackSeekPreview get _preview =>
      widget.seekPreview ?? (_ownPreview ??= PlaybackSeekPreview());

  @override
  void initState() {
    super.initState();
    _preview.addListener(_sync);
    if (widget.metadata != null) return;
    ref.listenManual(currentMediaItemProvider, (previous, next) {
      if (previous?.value?.id == next.value?.id) return;
      _ownPreview?.reset();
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
    _ownMetadata?.dispose();
    _ownPreview?.dispose();
    super.dispose();
  }

  MediaItem? get _item => ref.read(currentMediaItemProvider).value;

  void _sync() {
    if (!mounted) return;
    final item = _item;
    final duration = item?.duration ?? Duration.zero;
    final held = _preview.value;
    _glide.held = held != null;
    if (item == null) {
      _place.value = .34;
      _at.value = _sampleLength * .34;
      return;
    }
    if (held != null) {
      _at.value = held;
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
    _at.value = position;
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
    final queue = ref.watch(playQueueProvider).value ?? const <MediaItem>[];
    final index = ref.watch(currentQueueIndexProvider);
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
        next: index < 0
            ? const []
            : queue.skip(index + 1).take(LookPlaybackScope.ahead).toList(),
        metadata: _metadata,
        seekPreview: _preview,
        place: _place,
        at: _at,
        ref: ref,
      ),
      child: widget.child,
    );
  }
}
