import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/widgets/cover_restack.dart';
import 'package:mornye/widgets/desktop/row_action_reveal.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_motion.dart';

/// The covers of a playlist's newest songs, as [LibraryPocket] shows them.
List<Track> watchPocketSongs(WidgetRef ref, String playlistId) =>
    ref.watch(
      playlistPocketSongsProvider.select(
        (songs) => songs.value?[playlistId]?.newest,
      ),
    ) ??
    const [];

/// The [playlists] with the one [used] last first. Those without a time keep
/// their place among each other.
List<T> lastUsedFirst<T>(List<T> playlists, DateTime? Function(T) used) {
  final rows = [
    for (final (index, playlist) in playlists.indexed)
      (index: index, time: used(playlist), playlist: playlist),
  ];
  rows.sort((a, b) {
    final (first, second) = (a.time, b.time);
    if (first == null || second == null) return a.index.compareTo(b.index);
    final by = second.compareTo(first);
    return by != 0 ? by : a.index.compareTo(b.index);
  });
  return [for (final row in rows) row.playlist];
}

/// The room the covers of a closed pocket need over it, as a share of its
/// side.
const double pocketHeadroom = PocketMotion.peek / pocketUnits;

/// A pocket in a grid of the Library, with the room over it. It opens a
/// little under the pointer of its [RowActionHost].
class PocketCell extends StatelessWidget {
  const PocketCell({
    super.key,
    required this.songs,
    this.over = false,
    this.name,
    this.radius = 0,
    required this.front,
  });

  final List<Track> songs;
  final bool over;

  /// What it stands for in a [CoverRestack], with the corners it has there.
  final String? name;
  final double radius;
  final Widget front;

  @override
  Widget build(BuildContext context) {
    final hovered = RowActionScope.maybeOf(context)?.hovered;
    Widget pocket(bool near) => LibraryPocket(
      songs: songs,
      over: over,
      near: near,
      name: name,
      radius: radius,
      front: front,
    );
    return AspectRatio(
      aspectRatio: 1 / (1 + pocketHeadroom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: AspectRatio(
          aspectRatio: 1,
          child: hovered == null
              ? pocket(false)
              : ValueListenableBuilder(
                  valueListenable: hovered,
                  builder: (_, near, _) => pocket(near),
                ),
        ),
      ),
    );
  }
}

/// A pocket that lies on a page of the Library: it keeps up with [songs], and
/// opens for songs held [over] it.
class LibraryPocket extends StatefulWidget {
  const LibraryPocket({
    super.key,
    required this.songs,
    this.over = false,
    this.near = false,
    this.name,
    this.radius = 0,
    required this.front,
  });

  /// The newest ones, the last one added first.
  final List<Track> songs;
  final bool over;

  /// Under a pointer it opens a little.
  final bool near;

  /// What it stands for in a [CoverRestack], with the corners it has there.
  final String? name;
  final double radius;
  final Widget front;

  @override
  State<LibraryPocket> createState() => _LibraryPocketState();
}

class _LibraryPocketState extends State<LibraryPocket> {
  late final _motion = PocketMotion(widget.songs);
  late bool _seen;

  @override
  void initState() {
    super.initState();
    _seen = widget.songs.isNotEmpty;
  }

  @override
  void didUpdateWidget(LibraryPocket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.songs, widget.songs)) {
      final had = oldWidget.songs.map((song) => song.id).toSet();
      _motion.follow(widget.songs);
      if (!_seen) {
        // The first songs were there all along: they stand up out of the
        // pocket, which does not jump as it does for a new one.
        _motion
          ..settle()
          ..rise();
      } else if (widget.songs.any((song) => !had.contains(song.id))) {
        _motion.jump();
      }
      _seen = true;
    }
    if (oldWidget.over != widget.over || oldWidget.near != widget.near) {
      _motion.open.target = widget.over
          ? 1
          : widget.near
          ? .34
          : 0;
      _motion.wake();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pocket = PlaylistPocket(motion: _motion, front: widget.front);
    final name = widget.name;
    return name == null
        ? pocket
        : RestackCover(
            names: () => [name],
            radius: widget.radius,
            // It travels as its front alone.
            onArrived: _motion.rise,
            child: pocket,
          );
  }
}
