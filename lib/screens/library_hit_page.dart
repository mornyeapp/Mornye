import 'package:flutter/widgets.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/outside_page.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/shell_navigation_service.dart';

/// The page of an album, artist or playlist found in the Library.
Widget libraryHitPage(LibrarySearchHit hit) => switch (hit.kind) {
  LibrarySearchKind.albums when hit.source == 'local' => LocalAlbumScreen(
    albumName: hit.title,
    artistName: hit.artist,
    coverPath: hit.cover,
    loadTracks: () async => [
      for (final row
          in await LibraryDatabase.instance.getQueueLocalAlbumTracksByKey(
            hit.id,
          ))
        LocalLibraryItem.fromJson(row),
    ],
  ),
  LibrarySearchKind.albums => DownloadedAlbumScreen(
    albumName: hit.title,
    artistName: hit.artist,
    coverUrl: hit.cover,
    sampleFile: hit.samplePath,
  ),
  LibrarySearchKind.artists => LibraryArtistScreen(artist: hit.title),
  LibrarySearchKind.playlists => LibraryTracksFolderScreen(
    mode: LibraryTracksFolderMode.playlist,
    playlistId: hit.id,
  ),
  LibrarySearchKind.songs => throw ArgumentError.value(hit.kind),
};

/// Shows [hit]'s page over the Library tab, for a request from outside the
/// app. Waits up to [patience] for the shell while the app starts.
Future<bool> openLibraryHit(
  LibrarySearchHit hit, {
  Duration patience = const Duration(seconds: 40),
}) => openPageOverTab(
  ShellTab.library,
  (_) => libraryHitPage(hit),
  patience: patience,
);
