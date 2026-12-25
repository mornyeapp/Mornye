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
/// found for them, or [fallback] (a cover of theirs) without one and when it
/// cannot load. A picture shown smaller elsewhere stands in while it loads,
/// so an artist's page opens with the portrait of the list.
class LibraryArtistPicture extends ConsumerStatefulWidget {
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
  ConsumerState<LibraryArtistPicture> createState() =>
      _LibraryArtistPictureState();
}

class _LibraryArtistPictureState extends ConsumerState<LibraryArtistPicture> {
  static const _keptPictures = 200;

  /// The widths each picture was decoded at, last used last.
  static final _widths = <String, Set<int>>{};

  /// The picture whose [_smaller] width was looked up.
  String? _uri;
  int? _smaller;

  /// Whether this artist showed [LibraryArtistPicture.fallback] before a
  /// picture was found: it stays until the picture is there.
  bool _fellBack = false;

  @override
  void didUpdateWidget(LibraryArtistPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artist != widget.artist) _fellBack = false;
  }

  void _use(String uri) {
    if (uri == _uri) return;
    _uri = uri;
    final widths = _widths.remove(uri) ?? <int>{};
    _smaller = null;
    for (final width in widths) {
      if (width < widget.cacheWidth && width > (_smaller ?? 0)) {
        _smaller = width;
      }
    }
    _widths[uri] = widths..add(widget.cacheWidth);
    if (_widths.length > _keptPictures) _widths.remove(_widths.keys.first);
  }

  Widget _ground(BuildContext context) =>
      ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest);

  /// The same picture at the width it was already shown at.
  Widget _waiting(BuildContext context, {required WidgetBuilder otherwise}) {
    final image = _smaller == null
        ? null
        : coverImageProvider(_uri, cacheWidth: _smaller);
    if (image == null) return otherwise(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        _ground(context),
        Image(
          image: image,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, _, _) => otherwise(context),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(libraryArtistPictureProvider(widget.artist));
    final picture = state.value;
    if (picture == null) {
      // Reading takes a moment: a cover here would flash before the picture.
      if (state.isLoading && !state.hasValue) return _ground(context);
      _fellBack = true;
      return widget.fallback(context);
    }
    _use(picture.uri);
    return LocalOrNetworkCoverImage(
      key: ValueKey(picture.uri),
      url: picture.uri,
      localCacheWidth: widget.cacheWidth,
      networkCacheWidth: widget.cacheWidth,
      // A file has no fade of its own; a link dissolves its placeholder.
      fadeInDuration: isHttpCoverUrl(picture.uri)
          ? null
          : const Duration(milliseconds: 150),
      placeholder: (context) => _fellBack
          ? widget.fallback(context)
          : _waiting(context, otherwise: _ground),
      unavailable: (context) => _waiting(context, otherwise: widget.fallback),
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
