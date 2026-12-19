import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/folder_playlists.dart';

final folderPlaylistsProvider = FutureProvider<List<FolderPlaylist>>((ref) {
  if (!ref.watch(
    settingsProvider.select((state) => state.localLibraryEnabled),
  )) {
    return const [];
  }
  final sources = ref.watch(
    localLibraryProvider.select((state) => state.sources),
  );
  return discoverFolderPlaylists(sources, cancelled: () => !ref.mounted);
});

final folderPlaylistContentsProvider = FutureProvider.autoDispose
    .family<FolderPlaylistContents, ({String sourceId, String relativePath})>((
      ref,
      key,
    ) async {
      ref.watch(localLibraryIndexRevisionProvider);
      final playlists = await ref.watch(folderPlaylistsProvider.future);
      final selected = playlists.firstWhere(
        (file) =>
            file.source.id == key.sourceId &&
            file.relativePath == key.relativePath,
      );
      return readFolderPlaylist(selected);
    });
