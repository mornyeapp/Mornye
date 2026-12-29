import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/library_lyrics_search_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/library_lyrics_search.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/library_search_results.dart';
import 'package:mornye/widgets/library_view_toggle.dart' show LibraryPill;
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show loadingMarkDelay;
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/empty_library_lyrics.dart';
import 'support/app_icon_finder.dart';
import 'support/fixed_settings.dart';
import 'support/hero_search.dart';
import 'support/library_playback_recorder.dart';
import 'support/tooltip_finder.dart';

LibrarySearchHit _hit(
  LibrarySearchKind kind,
  int index, {
  String query = 'Found',
}) => LibrarySearchHit(
  kind: kind,
  id: '$index',
  title: '$query ${kind.name} $index',
);

void main() {
  testWidgets('a local album opens while its tracks are still loading', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final databaseDirectory = Completer<String>();
    messenger.setMockMethodCallHandler(paths, (_) => databaseDirectory.future);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith(
            (_, request) async => request.kind == LibrarySearchKind.albums
                ? const [
                    LibrarySearchHit(
                      kind: LibrarySearchKind.albums,
                      id: 'local-album',
                      title: 'Example album',
                      artist: 'Example artist',
                      source: 'local',
                    ),
                  ]
                : [],
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                LibrarySearchResults(query: 'Example', onOpenArtist: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Example album'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(LocalAlbumScreen), findsOneWidget);
    expect(find.byType(AlbumTrackListSkeleton), findsOneWidget);
    // The album shows its own retry action if the pending read fails.
    databaseDirectory.completeError(PlatformException(code: 'unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('typo fallback waits for all visible literal results', (
    tester,
  ) async {
    final lastSection = Completer<List<LibrarySearchHit>>();
    final fuzzyKinds = <LibrarySearchKind>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith(
            (ref, request) async => request.kind == LibrarySearchKind.playlists
                ? lastSection.future
                : [],
          ),
          libraryTypoSearchProvider.overrideWith((ref, request) async {
            fuzzyKinds.add(request.kind);
            return [_hit(request.kind, 0, query: 'Dracula')];
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                LibrarySearchResults(query: 'fracula', onOpenArtist: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(fuzzyKinds, isEmpty);
    lastSection.complete([
      _hit(LibrarySearchKind.playlists, 0, query: 'Fracula'),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Fracula playlists 0'), findsOneWidget);
    expect(fuzzyKinds, isEmpty);
    // The playlist is outside the Songs filter, where the typo now qualifies.
    await tester.tap(find.widgetWithText(AppChoiceChip, 'Songs'));
    await tester.pumpAndSettle();
    expect(fuzzyKinds, [LibrarySearchKind.songs]);
    expect(find.text('Dracula songs 0'), findsOneWidget);
  });

  testWidgets('results arriving kind by kind and a new query keep the filter '
      'chips', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final query = ValueNotifier('Fo');
    addTearDown(query.dispose);
    final playback = mediaItemPlaybackUiProvider((id: '0', path: ''));
    var playing = true;
    final pending = <LibrarySearchKind, Completer<List<LibrarySearchHit>>>{};
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          playback.overrideWith(
            (ref) => (isCurrent: true, isPlaying: playing, isLoading: false),
          ),
          librarySearchProvider.overrideWith((ref, request) {
            final results = Completer<List<LibrarySearchHit>>();
            pending[request.kind] = results;
            return results.future;
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder<String>(
              valueListenable: query,
              builder: (context, value, _) => CustomScrollView(
                slivers: [
                  LibrarySearchResults(query: value, onOpenArtist: (_) {}),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // A phone filters with the Library's own pills.
    LibraryPill chip(String label) =>
        tester.widget(find.widgetWithText(LibraryPill, label));
    final all = chip('All');
    for (final kind in LibrarySearchKind.values) {
      pending[kind]!.complete([_hit(kind, 0)]);
      await tester.pump();
    }
    expect(find.text('Found songs 0'), findsOneWidget);
    expect(chip('All'), same(all));

    // Pausing updates the button and leaves the cover alone.
    final row = find.widgetWithText(TrackCard, 'Found songs 0');
    final song = tester.widget<TrackCard>(row);
    expect(song.isPlaying, isTrue);
    playing = false;
    ProviderScope.containerOf(tester.element(row)).invalidate(playback);
    await tester.pump();
    final paused = tester.widget<TrackCard>(row);
    expect(paused.isPlaying, isFalse);
    expect(paused.leading, same(song.leading));

    query.value = 'Found';
    await tester.pump();
    expect(chip('All'), same(all));

    // Choosing a filter makes them again.
    await tester.tap(find.widgetWithText(LibraryPill, 'Songs'));
    await tester.pump();
    expect(chip('Songs').selected, isTrue);
    expect(chip('All').selected, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Songs paginates overlapping title and lyric matches within the selected source',
    (tester) async {
      LibrarySearchHit song(String id, String title, String source) =>
          LibrarySearchHit(
            kind: LibrarySearchKind.songs,
            id: id,
            title: title,
            source: source,
          );
      final titleHit = song('shared', 'Title match', 'local');
      final lyricHits = [
        titleHit,
        song('shared', 'Downloaded lyric match', 'downloaded'),
        for (var i = 1; i <= 42; i++) song('lyric-$i', 'Lyric $i', 'local'),
      ];
      final lyricsRequests = <LibrarySearchRequest>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            librarySearchProvider.overrideWith(
              (ref, request) async =>
                  request.kind == LibrarySearchKind.songs ? [titleHit] : [],
            ),
            libraryLyricsIndexProvider.overrideWith(
              (ref) => Stream.value(
                const LibraryLyricsIndexProgress(complete: true),
              ),
            ),
            libraryLyricsSearchProvider.overrideWithBuild((
              ref,
              notifier,
            ) async {
              final request = notifier.request;
              lyricsRequests.add(request);
              return lyricHits
                  .skip(request.offset)
                  .take(request.limit)
                  .toList();
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  LibrarySearchResults(
                    query: 'chorus',
                    source: 'on-device',
                    onOpenArtist: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Title match'), findsOneWidget);
      expect(find.text('Downloaded lyric match'), findsOneWidget);
      await tester.tap(find.widgetWithText(AppChoiceChip, 'Songs'));
      await tester.pumpAndSettle();
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        findByTooltip('Show more'),
        500,
        scrollable: scrollable,
      );
      expect(find.text('Lyric 38'), findsOneWidget);
      expect(find.text('Lyric 39'), findsNothing);
      await tester.tap(findByTooltip('Show more'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Lyric 42'),
        200,
        scrollable: scrollable,
      );
      for (var i = 39; i <= 42; i++) {
        expect(find.text('Lyric $i'), findsOneWidget);
      }
      expect(findByTooltip('Show more'), findsNothing);
      expect(lyricsRequests.every((r) => r.source == 'on-device'), isTrue);
      expect(lyricsRequests.any((r) => r.offset == 41), isTrue);
      // At the top, later pages should not keep their first song alive
      // just to measure the scroll extent.
      tester.state<ScrollableState>(scrollable).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('Title match'), findsOneWidget);
      expect(find.text('Lyric 39', skipOffstage: false), findsNothing);
    },
  );

  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      testWidgets(
        'All includes saved lyrics, reuses indexing while typing, and cancels on exit ($desktop/$mornye)',
        (tester) async {
          debugDesktopPlatformOverride = desktop;
          addTearDown(() => debugDesktopPlatformOverride = null);
          tester.view.physicalSize = Size(desktop ? 1280 : 390, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          SharedPreferences.setMockInitialValues({});
          final query = ValueNotifier('moonlight');
          addTearDown(query.dispose);
          var started = 0;
          var stopped = 0;
          final progress = StreamController<LibraryLyricsIndexProgress>();
          addTearDown(progress.close);
          final firstLyrics = Completer<void>();
          final queries = <String>[];
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                librarySearchProvider.overrideWith(
                  (ref, request) async =>
                      request.kind == LibrarySearchKind.songs &&
                          request.query == 'moonlight'
                      ? [_hit(request.kind, 0, query: 'Title')]
                      : [],
                ),
                libraryTypoSearchProvider.overrideWith(
                  (ref, request) async => [],
                ),
                libraryLyricsIndexProvider.overrideWith((ref) {
                  started++;
                  ref.onDispose(() => stopped++);
                  return progress.stream;
                }),
                libraryLyricsSearchProvider.overrideWithBuild((
                  ref,
                  notifier,
                ) async {
                  queries.add(notifier.request.query);
                  if (notifier.request.query == 'moonlight') {
                    await firstLyrics.future;
                  }
                  return [
                    if (notifier.request.query == 'moonlight')
                      _hit(LibrarySearchKind.songs, 0, query: 'Duplicate'),
                    _hit(LibrarySearchKind.songs, 1, query: 'Matching'),
                  ];
                }),
              ],
              child: MaterialApp(
                theme: mornye
                    ? MornyeTheme.build(Brightness.light)
                    : ThemeData(),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  body: ValueListenableBuilder<String>(
                    valueListenable: query,
                    builder: (context, value, _) => CustomScrollView(
                      slivers: [
                        LibrarySearchResults(
                          query: value,
                          shelves: mornye,
                          onOpenArtist: (_) {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump();
          expect(find.text('Title songs 0'), findsOneWidget);
          expect(find.text('Matching songs 1'), findsNothing);
          firstLyrics.complete();
          progress.add(const LibraryLyricsIndexProgress(checked: 8));
          await tester.pump();
          await tester.pump();
          expect(started, 1);
          expect(find.textContaining('8 songs checked'), findsOneWidget);
          expect(find.widgetWithText(AppChoiceChip, 'Lyrics'), findsNothing);
          expect(find.text('Title songs 0'), findsOneWidget);
          expect(find.text('Duplicate songs 0'), findsNothing);
          expect(find.text('Matching songs 1'), findsOneWidget);
          // A Mornye computer draws its own list row.
          final rowType = desktop && mornye ? DesktopMediaRow : TrackCard;
          expect(find.byType(rowType), findsWidgets);
          // The count waits out a pass that is over at once.
          await tester.pump(loadingMarkDelay);
          await tester.pumpAndSettle();
          var rowBuilds = 0;
          debugOnRebuildDirtyWidget = (element, _) {
            if (element.widget.runtimeType == rowType) rowBuilds++;
          };
          addTearDown(() => debugOnRebuildDirtyWidget = null);
          for (final checked in [16, 24, 32]) {
            progress.add(LibraryLyricsIndexProgress(checked: checked));
            await tester.pump();
            await tester.pump();
          }
          debugOnRebuildDirtyWidget = null;
          expect(find.textContaining('32 songs checked'), findsOneWidget);
          expect(rowBuilds, 0);
          query.value = 'dancing';
          await tester.pump();
          await tester.pump();
          expect(queries, ['moonlight', 'dancing']);
          expect(find.text('Title songs 0'), findsNothing);
          expect(find.text('Matching songs 1'), findsOneWidget);
          expect(started, 1);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          expect(stopped, 1);
          expect(find.textContaining('songs checked'), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final mornye in [false, true]) {
    for (final (local, tapPlays) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      testWidgets(
        'search opens metadata on a tap or its info button and plays on the '
        'other ($mornye/$local/tapPlays: $tapPlays)',
        (tester) async {
          // A tablet, whose Material results are boxed as a phone's.
          tester.view.physicalSize = const Size(800, 600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          SharedPreferences.setMockInitialValues({});
          FlutterSecureStorage.setMockInitialValues({});
          const channel = MethodChannel('com.zarz.mornye/backend');
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            (call) async => switch (call.method) {
              'safStat' => jsonEncode({'exists': true, 'size': 100}),
              'readAudioMetadata' || 'readFileMetadata' => '{}',
              'getLyricsLRCWithSource' => jsonEncode({
                'lyrics': '',
                'source': '',
              }),
              'getSafFileModTimes' => '{}',
              _ => null,
            },
          );
          addTearDown(
            () => tester.binding.defaultBinaryMessenger
                .setMockMethodCallHandler(channel, null),
          );
          const path = 'content://library/document/song.flac';
          final item = local
              ? UnifiedLibraryItem.fromLocalLibrary(
                  LocalLibraryItem(
                    id: 'chosen',
                    trackName: 'Song',
                    artistName: 'Artist',
                    albumName: 'Album',
                    filePath: path,
                    scannedAt: DateTime(2026),
                  ),
                )
              : UnifiedLibraryItem.fromDownloadHistory(
                  DownloadHistoryItem(
                    id: 'chosen',
                    trackName: 'Song',
                    artistName: 'Artist',
                    albumName: 'Album',
                    filePath: path,
                    service: 'provider-a',
                    downloadedAt: DateTime(2026),
                  ),
                );
          final player = LibraryPlaybackRecorder();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                playbackProvider.overrideWith(() => player),
                settingsProvider.overrideWith(
                  () => FixedSettingsNotifier(
                    AppSettings(
                      librarySongTap: tapPlays
                          ? AppSettings.librarySongTapPlay
                          : AppSettings.librarySongTapDetails,
                    ),
                  ),
                ),
                ...emptyLibraryLyrics,
                librarySearchProvider.overrideWith(
                  (ref, request) async =>
                      request.kind == LibrarySearchKind.songs
                      ? [
                          LibrarySearchHit(
                            kind: LibrarySearchKind.songs,
                            id: 'chosen',
                            title: 'Song',
                            source: local ? 'local' : 'history',
                          ),
                        ]
                      : [],
                ),
                librarySearchTrackProvider.overrideWith((ref, key) async {
                  expect(key, (
                    source: local ? 'local' : 'history',
                    id: 'chosen',
                  ));
                  return item;
                }),
              ],
              child: MaterialApp(
                theme: mornye
                    ? MornyeTheme.build(Brightness.dark)
                    : ThemeData(),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  body: CustomScrollView(
                    slivers: [
                      LibrarySearchResults(query: 'Song', onOpenArtist: (_) {}),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.widget<TrackCard>(find.byType(TrackCard)).style,
            mornye ? TrackCardStyle.flat : TrackCardStyle.filled,
          );
          final song = find.text('Song');
          final info = findByTooltip('Show details');
          final play = findByTooltip('Play');
          expect(info, tapPlays ? findsOneWidget : findsNothing);
          expect(play, tapPlays ? findsNothing : findsOneWidget);
          await tester.tap(tapPlays ? info : song);
          // Details wait a moment for the picture inside the file.
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          // Lyrics a file lacks are asked for once more after a moment.
          await tester.pump(const Duration(seconds: 6));
          await tester.pumpAndSettle();
          final details = tester.widget<TrackMetadataScreen>(
            find.byType(TrackMetadataScreen),
          );
          expect(details.item, item.historyItem);
          expect(details.localItem, item.localItem);
          expect(player.paths, isEmpty);
          tester.state<NavigatorState>(find.byType(Navigator).first).pop();
          await tester.pumpAndSettle();
          await tester.tap(tapPlays ? song : play);
          await tester.pumpAndSettle();
          expect(player.paths, [path]);
          // Without a Library list to continue into, the song plays alone.
          expect(player.queues, [
            [path],
          ]);
          expect(find.byType(TrackMetadataScreen), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'a played song continues into its Library list from the song ($mornye)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({});
        UnifiedLibraryItem local(String id) =>
            UnifiedLibraryItem.fromLocalLibrary(
              LocalLibraryItem(
                id: id,
                trackName: 'Song $id',
                artistName: 'Artist',
                albumName: 'Album',
                filePath: '/music/$id.mp3',
                scannedAt: DateTime(2026),
              ),
            );
        const LibrarySongListRequest filtered = (
          filterMode: 'all',
          sortMode: 'oldest',
          source: null,
          quality: 'hires',
          format: null,
          metadata: null,
          includeLocal: true,
        );
        const LibrarySongListRequest whole = (
          filterMode: 'all',
          sortMode: 'oldest',
          source: null,
          quality: null,
          format: null,
          metadata: null,
          includeLocal: true,
        );
        final lists = <LibrarySongListRequest>[];
        final player = LibraryPlaybackRecorder();
        final slow = Completer<UnifiedLibraryItem>();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              librarySongTapPlaysProvider.overrideWithValue(true),
              playbackProvider.overrideWith(() => player),
              ...emptyLibraryLyrics,
              librarySearchProvider.overrideWith(
                (ref, request) async => request.kind == LibrarySearchKind.songs
                    ? [
                        // The second song is one the Hi-Res filter hides.
                        for (final id in ['b', 'x', 'slow'])
                          LibrarySearchHit(
                            kind: LibrarySearchKind.songs,
                            id: id,
                            title: 'Song $id',
                            source: 'local',
                          ),
                      ]
                    : [],
              ),
              librarySearchTrackProvider.overrideWith(
                (ref, key) async =>
                    key.id == 'slow' ? slow.future : local(key.id),
              ),
              librarySongListProvider.overrideWith((ref, request) async {
                lists.add(request);
                return [
                  for (final id
                      in request == filtered
                          ? ['a', 'b', 'c']
                          : ['w', 'x', 'a', 'b', 'c'])
                    libraryPlaybackSong(local(id)),
                ];
              }),
            ],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    LibrarySearchResults(
                      query: 'Song',
                      songList: filtered,
                      onOpenArtist: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Typing searched only; no list was read for playback yet.
        expect(lists, isEmpty);

        // A slow lookup from an earlier tap must not replace the new song.
        await tester.tap(find.text('Song slow'));
        await tester.pump();
        await tester.tap(find.text('Song b'));
        await tester.pumpAndSettle();
        slow.complete(local('slow'));
        await tester.pumpAndSettle();
        expect(lists, [filtered]);
        expect(player.paths, ['/music/b.mp3']);
        expect(player.queues.last, [
          '/music/a.mp3',
          '/music/b.mp3',
          '/music/c.mp3',
        ]);
        expect(player.starts.last, 1);
        expect(player.paths.last, '/music/b.mp3');

        await tester.tap(find.text('Song x'));
        await tester.pumpAndSettle();
        // Hidden by the filters, the song plays within every song instead.
        expect(lists.skip(1), [filtered, whole]);
        expect(player.queues.last, [
          '/music/w.mp3',
          '/music/x.mp3',
          '/music/a.mp3',
          '/music/b.mp3',
          '/music/c.mp3',
        ]);
        expect(player.starts.last, 1);
        expect(player.paths.last, '/music/x.mp3');
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mornye in [false, true]) {
    testWidgets('Library shows every result type and paginates ($mornye)', (
      tester,
    ) async {
      final requests = <LibrarySearchRequest>[];
      final artists = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...emptyLibraryLyrics,
            librarySearchProvider.overrideWith((ref, request) async {
              requests.add(request);
              return List.generate(
                request.limit,
                (i) => _hit(request.kind, request.offset + i),
              );
            }),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  LibrarySearchResults(
                    query: 'Found',
                    onOpenArtist: artists.add,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        requests.map((r) => r.kind).toSet(),
        LibrarySearchKind.values.toSet(),
      );
      // The overview asks for its largest page in every layout.
      expect(requests.every((r) => r.limit == 21 && r.offset == 0), isTrue);
      await tester.tap(find.text('Artists').first);
      await tester.pumpAndSettle();
      expect(requests.last.limit, 41);
      await tester.tap(find.text('Found artists 0'));
      expect(artists, ['Found artists 0']);
      await tester.scrollUntilVisible(
        findAppIcon(Icons.expand_more),
        600,
        scrollable: find.byType(Scrollable).first,
      );
      // The button names what it does, not the kind above it.
      expect(findByTooltip('Show more'), findsOneWidget);
      await tester.tap(findAppIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(requests.last.offset, 40);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Material joins the results of each kind into a run', (
    tester,
  ) async {
    // A tablet, whose results are boxed runs as a phone's.
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith(
            (ref, request) async => List.generate(
              request.limit,
              (i) => _hit(request.kind, request.offset + i),
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                LibrarySearchResults(query: 'Found', onOpenArtist: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Found songs 0'),
      200,
      scrollable: scrollable,
    );
    TrackCardSegment segment(String title) => tester.widget(
      find.ancestor(
        of: find.text(title),
        matching: find.byType(TrackCardSegment),
      ),
    );
    expect(segment('Found songs 0').first, isTrue);
    expect(segment('Found songs 0').last, isFalse);
    expectHeroSearchSkipsList(tester, find.byType(LibrarySearchResults));
    // The overview's last song row closes the run although more exist.
    final last = find.byWidgetPredicate(
      (widget) => widget is TrackCardSegment && widget.last,
    );
    await tester.scrollUntilVisible(last, 200, scrollable: scrollable);
    expect(tester.widget<TrackCardSegment>(last.first).first, isFalse);
    // Albums, artists and playlists are runs of the same boxed rows.
    for (final kind in ['albums', 'artists', 'playlists']) {
      final first = find.text('Found $kind 0');
      await tester.scrollUntilVisible(first, 200, scrollable: scrollable);
      expect(segment('Found $kind 0').first, isTrue);
      expect(segment('Found $kind 0').last, isFalse);
      expect(
        tester
            .widget<TrackCard>(
              find.ancestor(of: first, matching: find.byType(TrackCard)),
            )
            .style,
        TrackCardStyle.filled,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing keeps the results until the next search is slow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final query = ValueNotifier('one');
    addTearDown(query.dispose);
    final slow = Completer<List<LibrarySearchHit>>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith((ref, request) async {
            if (request.kind != LibrarySearchKind.albums) return [];
            if (request.query == 'three') return slow.future;
            await Future<void>.delayed(const Duration(milliseconds: 60));
            return [_hit(request.kind, 0, query: request.query)];
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder<String>(
              valueListenable: query,
              builder: (context, value, _) => CustomScrollView(
                slivers: [
                  LibrarySearchResults(query: value, onOpenArtist: (_) {}),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    double shown(Finder finder) => tester
        .widgetList<SliverFadeTransition>(
          find.ancestor(
            of: finder,
            matching: find.byType(SliverFadeTransition),
          ),
        )
        .fold(1, (opacity, fade) => opacity * fade.opacity.value);
    // The first search is over before a loading mark would show.
    await tester.pump(const Duration(milliseconds: 40));
    expect(shown(find.byType(AppLoadingIndicator)), 0);
    await tester.pumpAndSettle();
    expect(shown(find.text('one albums 0')), 1);

    query.value = 'two';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(shown(find.text('one albums 0')), 1);
    expect(find.byType(AppLoadingIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump();
    expect(find.text('one albums 0'), findsNothing);
    expect(shown(find.text('two albums 0')), 1);

    query.value = 'three';
    await tester.pump();
    await tester.pump(loadingMarkDelay);
    await tester.pump();
    expect(find.text('two albums 0'), findsNothing);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(shown(find.byType(AppLoadingIndicator)), 1);
    slow.complete([_hit(LibrarySearchKind.albums, 0, query: 'three')]);
    await tester.pumpAndSettle();
    expect(shown(find.text('three albums 0')), 1);
  });

  testWidgets('an older query cannot replace newer results', (tester) async {
    final old = Completer<List<LibrarySearchHit>>();
    final pendingSong = Completer<UnifiedLibraryItem>();
    var songRequests = 0;
    late StateSetter update;
    var query = 'old';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          librarySongTapPlaysProvider.overrideWithValue(false),
          librarySearchTrackProvider.overrideWith((ref, key) {
            songRequests++;
            return pendingSong.future;
          }),
          librarySearchProvider.overrideWith((ref, request) {
            if (request.kind != LibrarySearchKind.songs) {
              return Future.value([]);
            }
            return request.query == 'old'
                ? old.future
                : Future.value([_hit(request.kind, 0, query: request.query)]);
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Scaffold(
                body: CustomScrollView(
                  slivers: [
                    LibrarySearchResults(query: query, onOpenArtist: (_) {}),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    update(() => query = 'new');
    await tester.pumpAndSettle();
    old.complete([_hit(LibrarySearchKind.songs, 0, query: 'old')]);
    await tester.pumpAndSettle();
    expect(find.text('new songs 0'), findsOneWidget);
    expect(find.text('old songs 0'), findsNothing);

    // A lookup for a tapped row can also outlive the query that showed it.
    await tester.tap(find.text('new songs 0'));
    await tester.pump();
    expect(songRequests, 1);
    // A long press can still be resolving that same song when Find changes.
    await tester.longPress(find.text('new songs 0'));
    update(() => query = 'next');
    await tester.pumpAndSettle();
    pendingSong.complete(
      UnifiedLibraryItem.fromLocalLibrary(
        LocalLibraryItem(
          id: '0',
          trackName: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: 'content://library/document/previous.flac',
          scannedAt: DateTime(2026),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.byType(TrackMetadataScreen), findsNothing);
    expect(find.text('next songs 0'), findsOneWidget);
    expect(find.text('1 selected'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      'long-press selects songs for Library batch actions ($mornye)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({});
        // Tall enough that the selection bar never covers a result row.
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        UnifiedLibraryItem local(String id) =>
            UnifiedLibraryItem.fromLocalLibrary(
              LocalLibraryItem(
                id: id,
                trackName: 'Song $id',
                artistName: 'Artist',
                albumName: 'Album',
                filePath: '/music/$id.mp3',
                scannedAt: DateTime(2026),
              ),
            );
        final query = ValueNotifier('Song');
        addTearDown(query.dispose);
        final player = LibraryPlaybackRecorder();
        Completer<UnifiedLibraryItem>? pending;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              librarySongTapPlaysProvider.overrideWithValue(true),
              playbackProvider.overrideWith(() => player),
              ...emptyLibraryLyrics,
              librarySearchProvider.overrideWith(
                (ref, request) async => switch (request.kind) {
                  LibrarySearchKind.songs => [
                    for (final id in ['a', 'b'])
                      LibrarySearchHit(
                        kind: LibrarySearchKind.songs,
                        id: id,
                        title: 'Song $id',
                        source: 'local',
                      ),
                  ],
                  LibrarySearchKind.albums => [
                    _hit(LibrarySearchKind.albums, 0, query: 'Song'),
                  ],
                  _ => [],
                },
              ),
              librarySearchTrackProvider.overrideWith((ref, key) async {
                if (key.id == 'b' && pending != null) return pending.future;
                return local(key.id);
              }),
            ],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: ValueListenableBuilder(
                  valueListenable: query,
                  builder: (context, value, _) => CustomScrollView(
                    slivers: [
                      LibrarySearchResults(query: value, onOpenArtist: (_) {}),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(findByTooltip('Show details'), findsNWidgets(2));

        await tester.longPress(find.text('Song a'));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);
        if (mornye) {
          expect(find.text('Re-enrich (1)'), findsOneWidget);
          expect(find.text('Convert 1 song'), findsOneWidget);
          expect(find.text('Delete 1 song'), findsOneWidget);
        } else {
          // The refreshed bar lists the file actions under More.
          await tester.tap(findByTooltip('More'));
          await tester.pumpAndSettle();
          for (final label in ['Re-enrich', 'Convert Format', 'Delete']) {
            expect(find.text(label), findsOneWidget);
          }
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        // Selecting hides row actions and keeps taps on the selection.
        expect(findByTooltip('Show details'), findsNothing);
        await tester.tap(find.text('Song b'));
        await tester.pumpAndSettle();
        expect(find.text('2 selected'), findsOneWidget);
        // The refreshed bar is two rows, with no line under its title.
        if (mornye) expect(find.text('All songs selected'), findsOneWidget);
        await tester.tap(find.text('Song albums 0'));
        await tester.pumpAndSettle();
        expect(find.byType(LibrarySearchResults), findsOneWidget);
        expect(find.text('2 selected'), findsOneWidget);
        expect(player.paths, isEmpty);

        await tester.tap(find.text('Song b'));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);
        // Back ends selection even when another row is still resolving.
        pending = Completer<UnifiedLibraryItem>();
        await tester.tap(find.text('Song b'));
        await tester.pump();
        expect(find.text('1 selected'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        pending.complete(local('b'));
        await tester.pumpAndSettle();
        expect(find.textContaining('selected'), findsNothing);
        expect(findByTooltip('Show details'), findsNWidgets(2));

        await tester.longPress(find.text('Song a'));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);
        query.value = 'Song ';
        await tester.pumpAndSettle();
        expect(find.textContaining('selected'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mornye in [false, true]) {
    testWidgets('wide Library search offers covers, songs included ($mornye)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <LibrarySearchRequest>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...emptyLibraryLyrics,
            librarySearchProvider.overrideWith((ref, request) async {
              requests.add(request);
              return List.generate(request.limit, (i) {
                final hit = _hit(request.kind, request.offset + i);
                return request.kind == LibrarySearchKind.songs
                    ? LibrarySearchHit(
                        kind: hit.kind,
                        id: hit.id,
                        title: hit.title,
                        source: 'local',
                      )
                    : hit;
              });
            }),
            librarySearchTrackProvider.overrideWith(
              (ref, key) async => UnifiedLibraryItem.fromLocalLibrary(
                LocalLibraryItem(
                  id: key.id,
                  trackName: 'Song ${key.id}',
                  artistName: 'Artist',
                  albumName: 'Album',
                  filePath: '/music/${key.id}.mp3',
                  scannedAt: DateTime(2026),
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  LibrarySearchResults(query: 'Found', onOpenArtist: (_) {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Rows until the shared view setting picks covers.
      expect(find.byType(TrackCard), findsWidgets);
      expect(findByTooltip('Grid'), findsOneWidget);

      await tester.tap(findByTooltip('Grid'));
      await tester.pumpAndSettle();
      expect(find.byType(TrackCard), findsNothing);
      expect(findByTooltip('List'), findsOneWidget);
      // The overview: one shelf per kind, songs as covers the albums' size.
      expect(find.byType(SliverGrid), findsNothing);
      final song = find.byKey(const ValueKey('songs:local:0'));
      expect(song, findsOneWidget);
      expect(
        tester.getSize(song).width,
        tester.getSize(find.byKey(const ValueKey('albums::0'))).width,
      );

      // One kind fills a grid of covers and still pages.
      await tester.tap(find.text('Songs').first);
      await tester.pumpAndSettle();
      expect(requests.last.kind, LibrarySearchKind.songs);
      expect(requests.last.limit, 41);
      expect(find.byType(SliverGrid), findsOneWidget);
      expect(find.byType(TrackCard), findsNothing);

      // A long press selects, as on the rows.
      await tester.longPress(find.text('Found songs 0'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('songs:local:0')),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('selected'), findsNothing);

      // A narrow pane keeps the rows and offers no switch.
      tester.view.physicalSize = const Size(700, 1600);
      await tester.pumpAndSettle();
      expect(find.byType(SliverGrid), findsNothing);
      expect(find.byType(TrackCard), findsWidgets);
      expect(findByTooltip('List'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a right press on a Mornye computer opens a cover menu at once', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith(
            (ref, request) async => List.generate(
              request.limit,
              (i) => _hit(request.kind, request.offset + i),
            ),
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                LibrarySearchResults(query: 'Found', onOpenArtist: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Grid'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsNothing);
    // Shelf covers take the online search's sizes on a computer.
    expect(tester.getSize(find.byKey(const ValueKey('albums::0'))).width, 204);
    expect(tester.getSize(find.byKey(const ValueKey('artists::0'))).width, 160);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('albums::0'))),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    // As in the reference app, the menu is up before the release.
    expect(find.text('Open'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('crossing the cover breakpoint keeps the overview hits', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requests = <LibrarySearchRequest>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith((ref, request) async {
            requests.add(request);
            return List.generate(
              request.limit,
              (i) => _hit(request.kind, request.offset + i),
            );
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                LibrarySearchResults(query: 'Found', onOpenArtist: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Grid'));
    await tester.pumpAndSettle();
    expect(findByTooltip('List'), findsOneWidget);
    final searched = requests.length;

    // A pane narrowing past the breakpoint, as when the lyrics panel opens
    // beside it, switches to rows from the hits already found.
    for (final width in [700.0, 1280.0, 700.0]) {
      tester.view.physicalSize = Size(width, 1600);
      await tester.pump();
      expect(find.byType(AppLoadingIndicator), findsNothing);
      expect(find.text('Found songs 0'), findsOneWidget);
      await tester.pumpAndSettle();
    }
    expect(requests, hasLength(searched));
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('a search with no matches says so ($mornye)', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fallback = <LibrarySearchKind>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...emptyLibraryLyrics,
            librarySearchProvider.overrideWith((ref, request) async => []),
            libraryTypoSearchProvider.overrideWith((ref, request) async {
              fallback.add(request.kind);
              return [];
            }),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  LibrarySearchResults(query: 'Nothing', onOpenArtist: (_) {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No results'), findsOneWidget);
      expect(
        fallback,
        unorderedEquals([LibrarySearchKind.songs, LibrarySearchKind.artists]),
      );
      expect(find.text('Try another keyword'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('a computer lists results as small rows only in Mornye '
        '($mornye)', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <LibrarySearchRequest>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...emptyLibraryLyrics,
            librarySearchProvider.overrideWith((ref, request) async {
              requests.add(request);
              return [for (var i = 0; i < 3; i++) _hit(request.kind, i)];
            }),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  LibrarySearchResults(query: 'Found', onOpenArtist: (_) {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (!mornye) {
        expect(find.byType(DesktopMediaRow), findsNothing);
        expect(find.byType(TrackCard), findsWidgets);
        return;
      }
      expect(find.byType(TrackCard), findsNothing);
      final rows = find.byType(DesktopMediaRow);
      expect(rows, findsWidgets);
      // A 34 pt cover in a 48 pt row, under a 15 pt semibold heading.
      expect(tester.getSize(rows.first).height, 48);
      final heading = tester.widget<Text>(find.text('Songs').last);
      expect(heading.style?.fontSize, 15);
      expect(heading.style?.fontWeight, FontWeight.w600);
      // The last row of a kind draws no rule.
      final songs = tester
          .widgetList<DesktopMediaRow>(rows)
          .where((row) => row.title.startsWith('Found songs'))
          .toList();
      expect(songs.map((row) => row.rule), [true, true, false]);
      // The heading opens its kind alone, as the phone's does.
      await tester.tap(find.text('Albums').last);
      await tester.pumpAndSettle();
      expect(requests.last.kind, LibrarySearchKind.albums);
      expect(find.text('Found songs 0'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed kind offers retry as a push button only on a '
        'Mornye computer ($mornye)', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var calls = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...emptyLibraryLyrics,
            librarySearchProvider.overrideWith((ref, request) async {
              if (request.kind == LibrarySearchKind.songs) {
                calls++;
                throw StateError('search failed');
              }
              return [_hit(request.kind, 0)];
            }),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  LibrarySearchResults(query: 'Found', onOpenArtist: (_) {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final retry = find.text('Songs · Retry');
      expect(retry, findsOneWidget);
      expect(
        find.ancestor(of: retry, matching: find.byType(DesktopPushButton)),
        mornye ? findsOneWidget : findsNothing,
      );
      final before = calls;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(calls, greaterThan(before));
    });
  }
}
