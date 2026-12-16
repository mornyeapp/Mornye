import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';

final _log = AppLogger('ArtistPictures');

/// Picks an image file's path for an artist's picture; null when nothing
/// was picked. A pick without a path is written to [scratch] first.
typedef ArtistPicturePicker = Future<String?> Function(Directory scratch);

/// Tests replace the system's file picker.
@visibleForTesting
ArtistPicturePicker? debugArtistPicturePicker;

Future<String?> _pickImage(Directory scratch) async {
  final picked = await FilePicker.pickFile(type: FileType.image);
  if (picked == null) return null;
  final path = picked.path;
  if (path != null && path.isNotEmpty) return path;
  final extension = p.extension(picked.name);
  final file = File(
    p.join(scratch.path, 'picture${extension.isEmpty ? '.img' : extension}'),
  );
  await file.writeAsBytes(await picked.readAsBytes(), flush: true);
  return file.path;
}

/// A Library artist's portrait filling its parent: the picture chosen or
/// found for them, over [fallback] (a cover of theirs) while it loads, when
/// it cannot load and without one.
class LibraryArtistPicture extends ConsumerWidget {
  const LibraryArtistPicture({
    super.key,
    required this.artist,
    required this.cacheWidth,
    required this.fallback,
  });

  final String artist;
  final int cacheWidth;
  final WidgetBuilder fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picture = ref.watch(libraryArtistPictureProvider(artist)).value;
    if (picture == null) return fallback(context);
    return LocalOrNetworkCoverImage(
      key: ValueKey(picture.uri),
      url: picture.uri,
      localCacheWidth: cacheWidth,
      networkCacheWidth: cacheWidth,
      placeholder: fallback,
    );
  }
}

/// "Choose Picture" and, once one is chosen, "Remove Picture", for the menu
/// of a Library artist.
List<ContextMenuAction> artistPictureMenuActions(
  BuildContext context,
  WidgetRef ref,
  String artist,
) {
  final l10n = context.l10n;
  // The menu outlives the row that opened it.
  final container = ProviderScope.containerOf(context, listen: false);
  final chosen =
      ref.read(libraryArtistPictureProvider(artist)).value?.custom ?? false;
  return [
    ContextMenuAction(
      icon: Icons.image_outlined,
      label: l10n.libraryArtistChoosePicture,
      onSelected: () async {
        final failed = l10n.libraryArtistPictureFailed;
        final scratch = await Directory.systemTemp.createTemp(
          'mornye_artist_picture_',
        );
        try {
          final path = await (debugArtistPicturePicker ?? _pickImage)(scratch);
          if (path == null) return;
          await container
              .read(artistPictureStoreProvider)
              .setCustom(artist, path);
          container.invalidate(libraryArtistPictureProvider(artist));
        } catch (error) {
          _log.w('Could not keep an artist picture: ${error.runtimeType}');
          if (context.mounted) {
            showAppSnackBar(context, content: Text(failed));
          }
        } finally {
          try {
            await scratch.delete(recursive: true);
          } catch (_) {
            // The picture is already copied into app storage.
          }
        }
      },
    ),
    if (chosen)
      ContextMenuAction(
        icon: Icons.hide_image_outlined,
        label: l10n.libraryArtistRemovePicture,
        onSelected: () async {
          await container.read(artistPictureStoreProvider).removeCustom(artist);
          container.invalidate(libraryArtistPictureProvider(artist));
        },
      ),
  ];
}
