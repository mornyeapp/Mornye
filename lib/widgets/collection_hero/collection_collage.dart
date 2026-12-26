import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/sqlite_helpers.dart' show normalizeLookupText;
import 'package:mornye/services/track_file_resolver.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/cover_collage.dart';
import 'package:mornye/widgets/library_mix_cover.dart';

/// What tells a song's album apart in a collage.
String collageTrackKey(Track track) => _albumKey(
  track.albumArtist ?? track.artistName,
  track.albumName,
  track.coverUrl ?? track.id,
);

String collageItemKey(UnifiedLibraryItem item) =>
    _albumKey(item.artistName, item.albumName, item.id);

String _albumKey(String artist, String album, String without) {
  final name = normalizeLookupText(album);
  return name.isEmpty ? without : '${normalizeLookupText(artist)}|$name';
}

/// The first song of each album in [songs], as many as a collage shows.
/// Songs known to have a cover come first.
List<T> collagePicks<T>(
  List<T> songs, {
  required String Function(T song) album,
  required bool Function(T song) hasCover,
}) {
  final covered = <String, T>{};
  final bare = <String, T>{};
  // The start of a long list says enough about it.
  for (final song in songs.take(400)) {
    final key = album(song);
    if (covered.containsKey(key)) continue;
    if (hasCover(song)) {
      covered[key] = song;
      if (covered.length == CoverCollage.most) break;
    } else {
      bare.putIfAbsent(key, () => song);
    }
  }
  return [
    ...covered.values,
    for (final MapEntry(:key, :value) in bare.entries)
      if (!covered.containsKey(key)) value,
  ].take(CoverCollage.most).toList();
}

const _fade = AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut);

/// A collage whose songs came after its page: it fades in over the single
/// cover the page opened with, which [before] builds.
class CollageArrival extends StatelessWidget {
  const CollageArrival({super.key, this.before, required this.child});

  final WidgetBuilder? before;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final before = this.before;
    final motion = AppMotion.effects(context, _fade);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: before == null ? 1 : 0, end: 1),
      duration: motion.duration,
      curve: motion.curve,
      child: child,
      builder: (context, shown, child) => Stack(
        fit: StackFit.expand,
        children: [
          if (before != null && shown < 1)
            Opacity(
              key: const ValueKey('before'),
              opacity: 1 - shown * shown,
              child: before(context),
            ),
          Opacity(
            key: const ValueKey('after'),
            opacity: shown.clamp(0, 1),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// A playlist's collage from [picks], led by the cover of [lead].
class TrackCollage extends StatelessWidget {
  const TrackCollage({
    super.key,
    required this.picks,
    required this.size,
    required this.placeholder,
    this.lead,
    this.onPlay,
  });

  final List<Track> picks;
  final double size;
  final WidgetBuilder placeholder;
  final Track? lead;

  /// Plays from the song a clicked cover belongs to, on a computer.
  final ValueChanged<Track>? onPlay;

  @override
  Widget build(BuildContext context) {
    final lead = this.lead;
    final onPlay = this.onPlay;
    final leadKey = lead == null ? null : collageTrackKey(lead);
    final keys = {for (final track in picks) collageTrackKey(track)};
    return CoverCollage(
      size: size,
      lead: leadKey,
      covers: [
        for (final track in [
          ...picks,
          if (lead != null && !keys.contains(leadKey)) lead,
        ])
          CollageCover(
            collageTrackKey(track),
            (context, size) => CollageTrackCover(
              track: track,
              size: size,
              placeholder: placeholder,
            ),
            onTap: onPlay == null ? null : () => onPlay(track),
          ),
      ],
    );
  }
}

/// The cover a playlist's song shows on this device: a web address as it
/// stands, a stored file only when the Library knows it.
String? watchTrackCover(WidgetRef ref, Track track) {
  final request = LocalLibraryCoverRequest.of(track);
  return collectionCoverIsPortable(request.cover)
      ? request.cover
      : ref.watch(localLibraryCoverProvider(request)).value;
}

/// The cover of one song of a playlist, filling a square of [size].
class CollageTrackCover extends ConsumerStatefulWidget {
  const CollageTrackCover({
    super.key,
    required this.track,
    required this.size,
    required this.placeholder,
  });

  final Track track;
  final double size;
  final WidgetBuilder placeholder;

  @override
  ConsumerState<CollageTrackCover> createState() => _CollageTrackCoverState();
}

class _CollageTrackCoverState extends ConsumerState<CollageTrackCover> {
  String? _cover;

  @override
  Widget build(BuildContext context) {
    final CollageTrackCover(:track, :size, :placeholder) = widget;
    final width = (size * MediaQuery.devicePixelRatioOf(context)).round();
    // Another song can stand for the same album after a sort: its cover
    // stays until the lookup of that song answers.
    final cover = _cover = watchTrackCover(ref, track) ?? _cover;
    return LocalOrNetworkCoverImage(
      url: cover ?? '',
      width: size,
      height: size,
      localCacheWidth: width,
      networkCacheWidth: width,
      fadeInDuration: AppMotion.effectsFast(context, _fade).duration,
      placeholder: placeholder,
      findSongFile: () => firstTrackSongFile(
        [track],
        library: LibraryDatabase.instance,
        history: HistoryDatabase.instance,
      ),
    );
  }
}

/// A mix's collage from [picks], led by the cover of [lead].
class LibraryItemCollage extends StatelessWidget {
  const LibraryItemCollage({
    super.key,
    required this.picks,
    required this.size,
    this.lead,
    this.onPlay,
  });

  final List<UnifiedLibraryItem> picks;
  final double size;
  final UnifiedLibraryItem? lead;

  /// Plays from the song a clicked cover belongs to, on a computer.
  final ValueChanged<UnifiedLibraryItem>? onPlay;

  @override
  Widget build(BuildContext context) {
    final lead = this.lead;
    final onPlay = this.onPlay;
    final leadKey = lead == null ? null : collageItemKey(lead);
    final keys = {for (final item in picks) collageItemKey(item)};
    return CoverCollage(
      size: size,
      lead: leadKey,
      covers: [
        for (final item in [
          ...picks,
          if (lead != null && !keys.contains(leadKey)) lead,
        ])
          CollageCover(
            collageItemKey(item),
            (context, size) =>
                LibraryItemArtwork(item: item, size: size, iconSize: size / 4),
            onTap: onPlay == null ? null : () => onPlay(item),
          ),
      ],
    );
  }
}
