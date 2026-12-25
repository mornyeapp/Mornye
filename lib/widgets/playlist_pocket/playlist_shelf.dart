import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/playlist_cover.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/songs_in_hand.dart';

/// The playlists as pockets at the foot of a tablet's Library. It rises once
/// a finger carries songs away, and sinks when they are let go. Meanwhile
/// the playlists outside the page take the songs too, by [SongsInHand], and
/// it steps aside while the songs are over one.
class PlaylistShelf<T extends Object> extends ConsumerStatefulWidget {
  const PlaylistShelf({
    super.key,
    required this.carried,
    required this.onDrop,
    required this.onNew,
  });

  /// Where the finger is on the screen, null while it carries nothing.
  final ValueListenable<Offset?> carried;

  /// Puts the songs into the playlist and returns what is left to say. Null
  /// leaves the shelf up for a moment, as the pocket shows them.
  final Future<String?> Function(T songs, UserPlaylistCollection playlist)
  onDrop;
  final ValueChanged<T> onNew;

  @override
  ConsumerState<PlaylistShelf<T>> createState() => _PlaylistShelfState<T>();
}

class _PlaylistShelfState<T extends Object>
    extends ConsumerState<PlaylistShelf<T>>
    with TickerProviderStateMixin {
  static const _pocket = 124.0;
  static const _pitch = _pocket + 14;
  static const _side = 24.0;
  static const _over = 58.0;

  /// A finger this close to an end scrolls towards it, at this many units a
  /// second.
  static const _edge = 90.0;
  static const _speed = 420.0;

  late final _height = AnimationController(vsync: this);
  late final Ticker _scrolls = createTicker(_scroll);
  final _pockets = ScrollController();
  Duration _last = Duration.zero;
  Timer? _rest;
  Offset? _from;
  bool _up = false;

  /// The playlist takes the songs or shows them.
  bool _busy = false;

  /// The ids as they stood when the shelf rose, so none moves under the
  /// finger.
  List<String>? _order;

  @override
  void initState() {
    super.initState();
    widget.carried.addListener(_carried);
  }

  @override
  void didUpdateWidget(PlaylistShelf<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.carried == widget.carried) return;
    oldWidget.carried.removeListener(_carried);
    widget.carried.addListener(_carried);
  }

  @override
  void dispose() {
    widget.carried.removeListener(_carried);
    // Whoever listens may not rebuild while this page is taken down.
    if (SongsInHand.drop.value == _take) scheduleMicrotask(_letGo);
    _rest?.cancel();
    _scrolls.dispose();
    _height.dispose();
    _pockets.dispose();
    super.dispose();
  }

  void _carried() {
    final at = widget.carried.value;
    if (at == null) {
      _from = null;
      _scrolls.stop();
      _letGo();
      if (!_busy) _sink();
      return;
    }
    final from = _from ??= at;
    // A place outside the page speaks for the songs now.
    if (SongsInHand.named.value) {
      _scrolls.stop();
      if (!_busy) _sink();
      return;
    }
    // A finger that only holds a song selects it.
    if ((!_up || _busy) && (at - from).distance > 24) _rise();
    if (_up && _pull() != 0 && !_scrolls.isActive) {
      _last = Duration.zero;
      _scrolls.start();
    }
  }

  Future<String?> _take(Object songs, UserPlaylistCollection playlist) =>
      widget.onDrop(songs as T, playlist);

  void _letGo() {
    if (SongsInHand.drop.value != _take) return;
    SongsInHand.drop.value = null;
    SongsInHand.named.value = false;
  }

  void _rise() {
    SongsInHand.drop.value = _take;
    _rest?.cancel();
    if (_pockets.hasClients) _pockets.jumpTo(0);
    setState(() {
      _up = true;
      _busy = false;
      _order = null;
    });
    unawaited(_move(1));
  }

  Future<void> _sink() async {
    if (!_up) return;
    _up = false;
    await _move(0);
    if (mounted && !_up) setState(() {});
  }

  Future<void> _move(double to) async {
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero) {
      _height.value = to;
      return;
    }
    // Only the way back ends as dismissed, which takes the shelf away.
    final way = to == 0
        ? _height.animateBack(0, duration: motion.duration, curve: motion.curve)
        : _height.animateTo(to, duration: motion.duration, curve: motion.curve);
    await way.orCancel.catchError((_) {});
  }

  /// Which way the finger scrolls the pockets.
  int _pull() {
    final at = widget.carried.value;
    final box = context.findRenderObject();
    if (at == null || box is! RenderBox || !box.hasSize) return 0;
    final local = box.globalToLocal(at);
    if (local.dy < 0) return 0;
    final ahead = local.dx > box.size.width - _edge
        ? 1
        : local.dx < _edge
        ? -1
        : 0;
    return Directionality.of(context) == TextDirection.rtl ? -ahead : ahead;
  }

  void _scroll(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final pull = _pull();
    if (pull == 0 || !_pockets.hasClients) {
      _scrolls.stop();
      return;
    }
    final position = _pockets.position;
    final to = math.min(
      math.max(position.pixels + pull * _speed * math.min(seconds, .05), 0.0),
      position.maxScrollExtent,
    );
    if (to != position.pixels) _pockets.jumpTo(to);
  }

  Future<void> _drop(T songs, UserPlaylistCollection playlist) async {
    _busy = true;
    final say = await widget.onDrop(songs, playlist);
    // Another song may be on its way by now.
    if (!mounted || !_busy) return;
    void down() {
      _busy = false;
      unawaited(_sink());
    }

    if (say == null) {
      _rest = Timer(const Duration(milliseconds: 1150), down);
      return;
    }
    down();
    showAppSnackBar(context, content: Text(say));
  }

  @override
  Widget build(BuildContext context) {
    if (!_up && _height.isDismissed) return const SizedBox.shrink();
    final songs = ref.watch(playlistPocketSongsProvider);
    final playlists = ref.watch(
      libraryCollectionsProvider.select((state) => state.playlists),
    );
    if (_order == null && !songs.isLoading) {
      _order = [
        for (final playlist in lastUsedFirst(
          playlists,
          (playlist) =>
              songs.value?[playlist.id]?.lastAdded ?? playlist.createdAt,
        ))
          playlist.id,
      ];
    }
    final byId = {for (final playlist in playlists) playlist.id: playlist};
    final shown = [for (final id in _order ?? const <String>[]) ?byId[id]];
    final theme = Theme.of(context);
    final color = theme.colorScheme.surfaceContainerHigh;
    final scaler = MediaQuery.textScalerOf(context);
    final height =
        _over + _pocket + 10 + scaler.scale(20) + scaler.scale(16) + 16;
    return SlideTransition(
      position: _height.drive(
        Tween(begin: const Offset(0, 1.1), end: Offset.zero),
      ),
      child: FadeTransition(
        opacity: _height.drive(CurveTween(curve: const Interval(0, .4))),
        child: Material(
          key: const ValueKey('library-playlist-shelf'),
          color: color,
          elevation: 3,
          borderRadius: BorderRadius.circular(30),
          clipBehavior: Clip.antiAlias,
          child: ControlSurface(
            color: color,
            child: SizedBox(
              height: height,
              child: ListView.builder(
                controller: _pockets,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: _side - (_pitch - _pocket) / 2,
                ),
                itemExtent: _pitch,
                itemCount: shown.length + 1,
                itemBuilder: (context, index) =>
                    index == 0 ? _place(null) : _place(shown[index - 1]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _place(UserPlaylistCollection? playlist) => DragTarget<T>(
    key: ValueKey('shelf-${playlist?.id ?? 'new'}'),
    onAcceptWithDetails: (details) {
      if (playlist != null) {
        unawaited(_drop(details.data, playlist));
      } else {
        widget.onNew(details.data);
      }
    },
    builder: (context, over, _) {
      final theme = Theme.of(context);
      final l10n = context.l10n;
      final quiet = theme.colorScheme.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          (_pitch - _pocket) / 2,
          _over,
          (_pitch - _pocket) / 2,
          0,
        ),
        child: Column(
          children: [
            SizedBox.square(
              dimension: _pocket,
              child: playlist == null
                  ? LibraryPocket(
                      songs: const [],
                      over: over.isNotEmpty,
                      front: const NewPocketFront(side: _pocket),
                    )
                  : Consumer(
                      builder: (context, ref, front) => LibraryPocket(
                        songs: watchPocketSongs(ref, playlist.id),
                        over: over.isNotEmpty,
                        front: front!,
                      ),
                      child: PlaylistCover(playlist: playlist, size: _pocket),
                    ),
            ),
            const SizedBox(height: 10),
            Text(
              playlist?.name ?? l10n.playlistPocketNew,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelLarge,
            ),
            if (playlist != null)
              Text(
                l10n.collectionPlaylistTracks(playlist.trackCount),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: quiet),
              ),
          ],
        ),
      );
    },
  );
}
