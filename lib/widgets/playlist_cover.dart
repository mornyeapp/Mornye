import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// A playlist's cover as the playlist picker draws it: its own picture,
/// else its first song's cover where this device can load it. It fills its
/// parent; [size] is the side it decodes for.
class PlaylistCover extends ConsumerWidget {
  const PlaylistCover({super.key, required this.playlist, required this.size});

  final UserPlaylistCollection playlist;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final cacheWidth = ((pixels + 63) ~/ 64) * 64;
    Widget fallback(BuildContext context) => ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: AppIcon.adaptive(
          Icons.queue_music,
          size: math.min(40, size / 2),
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    final custom = playlist.coverImagePath;
    if (custom != null && custom.isNotEmpty) {
      return Image.file(
        File(custom),
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        filterQuality: FilterQuality.low,
        errorBuilder: (context, _, _) => fallback(context),
      );
    }
    final first = playlist.previewCover;
    final cover = collectionCoverIsPortable(first) || playlist.trackCount == 0
        ? first
        : ref
              .watch(
                playlistCoverProvider((
                  id: playlist.id,
                  cover: first,
                  updatedAt: null,
                )),
              )
              .maybeWhen(data: (cover) => cover, orElse: () => first);
    if (cover == null || cover.isEmpty) return fallback(context);
    return LocalOrNetworkCoverImage(
      url: cover,
      localCacheWidth: cacheWidth,
      networkCacheWidth: cacheWidth,
      placeholder: fallback,
    );
  }
}
