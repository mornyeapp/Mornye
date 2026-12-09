import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/screens/folder_playlist_screen.dart';
import 'package:mornye/services/folder_playlists.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/playable_media.dart';

class _Player extends PlaybackController {
  int? _start;
  List<String>? _paths;

  @override
  Future<void> playMediaQueue(
    Iterable<PlayableMedia> queue, {
    required int startIndex,
    required String externalPath,
  }) async {
    _start = startIndex;
    _paths = queue.map((item) => item.source).toList();
  }
}

void main() {
  testWidgets('tapping the last repeated song starts at that occurrence', (
    tester,
  ) async {
    const file = FolderPlaylist(
      LocalLibrarySource(id: 'disk', path: '/music', displayName: 'Disk'),
      'set.m3u',
      '/music/set.m3u',
      {},
    );
    const a = PlayableMedia(
      id: 'a',
      source: '/music/a.m4a',
      title: 'First',
      artist: 'Band',
    );
    const b = PlayableMedia(
      id: 'b',
      source: '/music/b.flac',
      title: 'Second',
      artist: 'Band',
    );
    final player = _Player();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          folderPlaylistContentsProvider((
            sourceId: 'disk',
            relativePath: 'set.m3u',
          )).overrideWith(
            (ref) async => (tracks: [a, b, a], missing: 1, ambiguous: 2),
          ),
          playbackProvider.overrideWith(() => player),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const FolderPlaylistScreen(playlist: file),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 unavailable'), findsOneWidget);
    expect(find.textContaining('2 with multiple matches'), findsOneWidget);
    await tester.tap(find.text('First').last);
    expect(player._start, 2);
    expect(player._paths, [a.source, b.source, a.source]);
  });
}
