import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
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

import 'support/library_playback_recorder.dart';
import 'support/tooltip_finder.dart';

UnifiedLibraryItem _song(String id, String title) =>
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: id,
        filePath: '/music/$id.flac',
        trackName: title,
        artistName: 'Band',
        albumName: '',
        scannedAt: DateTime(2026),
      ),
    );

class _Queue implements MusicPlayerController {
  final queued = <(List<String>, bool)>[];

  @override
  Future<void> enqueueMedia(
    List<PlayableMedia> media, {
    bool playNext = false,
  }) async => queued.add(([for (final item in media) item.id], playNext));

  @override
  Future<void> enqueueLibraryItems(
    List<UnifiedLibraryItem> items, {
    bool playNext = false,
  }) => enqueueMedia([
    for (final item in items) playableFromLibrary(item),
  ], playNext: playNext);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

class _Collections extends LibraryCollectionsNotifier {
  final created = <String>[];
  final added = <String>[];

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  @override
  Future<String> createPlaylist(String name) async {
    created.add(name);
    return 'new';
  }

  @override
  Future<PlaylistAddBatchResult> addTracksToPlaylist(
    String playlistId,
    Iterable<Track> tracks, {
    bool preserveOccurrences = false,
  }) async {
    added.addAll([for (final track in tracks) track.name]);
    return PlaylistAddBatchResult(
      addedCount: preserveOccurrences ? added.length : added.toSet().length,
      alreadyInPlaylistCount: 0,
    );
  }
}

void main() {
  for (final extra in [0, 1000]) {
    testWidgets(
      'tapping the last repeated song starts at that occurrence ($extra more)',
      (tester) async {
        const file = FolderPlaylist(
          LocalLibrarySource(id: 'disk', path: '/music', displayName: 'Disk'),
          'set.m3u',
          '/music/set.m3u',
          {},
        );
        final a = _song('a', 'First');
        final b = _song('b', 'Second');
        final tracks = [a, b, a, ...List.filled(extra, b)];
        final player = LibraryPlaybackRecorder();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              folderPlaylistContentsProvider((
                sourceId: 'disk',
                relativePath: 'set.m3u',
              )).overrideWith(
                (ref) async => (tracks: tracks, missing: 1, ambiguous: 2),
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
        await tester.pumpAndSettle();
        expect(player.starts.single, 2);
        expect(player.queues.single, tracks.map((item) => item.filePath));
        expect(player.deferredStarts, extra == 0 ? isEmpty : [a.filePath]);
      },
    );
  }

  testWidgets('the header and its buttons stand while the file is read', (
    tester,
  ) async {
    const file = FolderPlaylist(
      LocalLibrarySource(id: 'disk', path: '/music', displayName: 'Disk'),
      'set.m3u',
      '/music/set.m3u',
      {},
    );
    final read = Completer<FolderPlaylistContents>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          folderPlaylistContentsProvider((
            sourceId: 'disk',
            relativePath: 'set.m3u',
          )).overrideWith((ref) => read.future),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const FolderPlaylistScreen(playlist: file),
        ),
      ),
    );
    final play = find.byTooltip('Play');
    final more = find.byTooltip('Show menu');
    final places = [tester.getRect(play), tester.getRect(more)];
    final songs = tester.getTopLeft(find.byType(AlbumTrackListSkeleton)).dy;
    // Neither answers yet.
    await tester.tap(play);
    await tester.tap(more);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Find in this list'), findsNothing);
    expect(tester.takeException(), isNull);

    read.complete((
      tracks: [_song('a', 'First'), _song('b', 'Second')],
      missing: 0,
      ambiguous: 0,
    ));
    await tester.pumpAndSettle();
    expect([tester.getRect(play), tester.getRect(more)], places);
    expect(tester.getTopLeft(find.byType(TrackCard).first).dy, songs);
  });

  testWidgets('the songs stay while a changed Library is read again', (
    tester,
  ) async {
    const file = FolderPlaylist(
      LocalLibrarySource(id: 'disk', path: '/music', displayName: 'Disk'),
      'set.m3u',
      '/music/set.m3u',
      {},
    );
    final contents = folderPlaylistContentsProvider((
      sourceId: 'disk',
      relativePath: 'set.m3u',
    ));
    final library = NotifierProvider<_Revision, int>(_Revision.new);
    var read = Future<FolderPlaylistContents>.value((
      tracks: [_song('a', 'First'), _song('b', 'Second')],
      missing: 0,
      ambiguous: 0,
    ));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contents.overrideWith((ref) {
            ref.watch(library);
            return read;
          }),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FolderPlaylistScreen(playlist: file),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.text('First'));

    read = Completer<FolderPlaylistContents>().future;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FolderPlaylistScreen)),
    );
    container.read(library.notifier).bump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(contents).isLoading, isTrue);
    expect(find.byType(AlbumTrackListSkeleton), findsNothing);
    expect(tester.getTopLeft(find.text('First')), first);
  });

  Future<(_Queue, _Collections)> openMore(
    WidgetTester tester, {
    required List<UnifiedLibraryItem> songs,
    int missing = 0,
  }) async {
    final queue = _Queue();
    final collections = _Collections();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          folderPlaylistContentsProvider((
            sourceId: 'disk',
            relativePath: 'set.m3u',
          )).overrideWith(
            (ref) async => (tracks: songs, missing: missing, ambiguous: 0),
          ),
          playbackProvider.overrideWith(LibraryPlaybackRecorder.new),
          musicPlayerControllerProvider.overrideWithValue(queue),
          playerUiEnabledProvider.overrideWithValue(true),
          libraryCollectionsProvider.overrideWith(() => collections),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FolderPlaylistScreen(
            playlist: FolderPlaylist(
              LocalLibrarySource(id: 'disk', path: '/music', displayName: 'D'),
              'set.m3u',
              '/music/set.m3u',
              {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Show menu').hitTestable().first);
    await tester.pumpAndSettle();
    return (queue, collections);
  }

  testWidgets('the whole file queues and says what it left out', (
    tester,
  ) async {
    final (queue, _) = await openMore(
      tester,
      songs: [_song('a', 'First'), _song('b', 'Second')],
      missing: 2,
    );
    await tester.tap(find.text('Play next'));
    await tester.pumpAndSettle();
    expect(queue.queued.single.$1, ['a', 'b']);
    expect(queue.queued.single.$2, isTrue);
    expect(
      find.text('Playing next. 2 songs without a file were skipped'),
      findsOneWidget,
    );
  });

  testWidgets('saving copies every song, repeats included', (tester) async {
    final (_, collections) = await openMore(
      tester,
      songs: [_song('a', 'First'), _song('b', 'Second'), _song('a', 'First')],
    );
    await tester.tap(find.text('Save as playlist'));
    await tester.pumpAndSettle();
    // The file's name stands ready.
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'set',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(collections.created, ['set']);
    expect(collections.added, ['First', 'Second', 'First']);
    expect(
      find.text(
        'Saved 3 songs as set. Later changes to the file are not copied.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a held song opens the usual song menu', (tester) async {
    final (queue, _) = await openMore(
      tester,
      songs: [_song('a', 'First'), _song('b', 'Second')],
    );
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Second'));
    await tester.pumpAndSettle();
    expect(find.text('Playlist'), findsOneWidget);
    await tester.tap(find.text('Queue'));
    await tester.pumpAndSettle();
    expect(queue.queued.single.$1, ['b']);
    expect(queue.queued.single.$2, isFalse);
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
      final songs = [for (var i = 0; i < 10; i++) _song('song$i', 'Song $i')];
      final reading = Completer<FolderPlaylistContents>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            folderPlaylistContentsProvider((
              sourceId: 'disk',
              relativePath: 'set.m3u',
            )).overrideWith((ref) => reading.future),
            playbackProvider.overrideWith(LibraryPlaybackRecorder.new),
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
      final count = tester.widget<Text>(find.text('10 songs'));
      final context = tester.element(find.text('10 songs'));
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
