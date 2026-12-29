import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/models/track.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/playlist_sources.dart';

final playlistSourcesProvider = Provider((_) => const PlaylistSources());

/// What a new playlist can be made from: the Library's folders, and a
/// playlist file on this device.
class PlaylistSources {
  const PlaylistSources();

  Future<List<LibraryFolder>> folders() =>
      loadLibraryFolders(LibraryDatabase.instance);

  Future<List<Track>> tracksOf(LibraryFolder folder) =>
      libraryFolderTreeTracks(folder, LibraryDatabase.instance);

  /// Asks for a playlist file. Null when none was picked.
  Future<({String name, List<PlaylistImportEntry> entries})?> pickFile() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['m3u', 'm3u8', 'csv'],
    );
    if (picked == null) return null;
    return (
      name: p.basenameWithoutExtension(picked.name),
      entries: await parsePlaylistImportFile(
        await picked.readAsBytes(),
        picked.name,
      ),
    );
  }

  Future<({List<Track> tracks, int matched})> match(
    List<PlaylistImportEntry> entries,
  ) => matchPlaylistImport(entries, LibraryDatabase.instance);
}
