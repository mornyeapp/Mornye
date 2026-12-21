import 'dart:async';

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
import 'package:mornye/utils/adaptive_layout.dart'
    show desktopMaterialContentMaxWidth;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart'
    show AlbumTrackListSkeleton;
import 'package:mornye/widgets/track_card.dart';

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

  for (final (form, size) in [
    ('phone', const Size(393, 851)),
    ('computer', const Size(1440, 900)),
  ]) {
    testWidgets('a $form sets the songs as an album: numbered in one column', (
      tester,
    ) async {
      debugDesktopPlatformOverride = form == 'computer';
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const file = FolderPlaylist(
        LocalLibrarySource(id: 'disk', path: '/music', displayName: 'Disk'),
        'set.m3u',
        '/music/set.m3u',
        {},
      );
      final songs = [
        for (var i = 0; i < 10; i++)
          PlayableMedia(
            id: 'song$i',
            source: '/music/$i.flac',
            title: 'Song $i',
            artist: 'Band',
          ),
      ];
      final reading = Completer<FolderPlaylistContents>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            folderPlaylistContentsProvider((
              sourceId: 'disk',
              relativePath: 'set.m3u',
            )).overrideWith((ref) => reading.future),
            playbackProvider.overrideWith(_Player.new),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const FolderPlaylistScreen(playlist: file),
          ),
        ),
      );
      await tester.pump();
      // Loading shows the album's numbered rows, not a lone spinner.
      expect(find.byType(AlbumTrackListSkeleton), findsOneWidget);

      reading.complete((tracks: songs, missing: 0, ambiguous: 0));
      await tester.pumpAndSettle();
      expect(find.byType(AlbumTrackListSkeleton), findsNothing);
      // One title column whatever the number's width.
      final first = tester.getTopLeft(find.text('Song 0')).dx;
      expect(tester.getTopLeft(find.text('Song 9')).dx, first);
      final count = tester.widget<Text>(find.text('10 tracks'));
      final context = tester.element(find.text('10 tracks'));
      expect(
        count.style?.color,
        Theme.of(context).colorScheme.onSurfaceVariant,
      );
      // A computer keeps the rows, margin included, on the list's centred
      // column.
      final row = tester.getRect(find.byType(TrackCard).first);
      final inset =
          (size.width - desktopMaterialContentMaxWidth).clamp(
            0,
            double.infinity,
          ) /
          2;
      expect(row.left, inset);
      expect(row.right, size.width - inset);
    });
  }
}
