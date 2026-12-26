import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_directory_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/folder_playlist_screen.dart';
import 'package:mornye/screens/library_directory_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/playlist_screen.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/services/folder_playlists.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_directory_index.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_find.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/track_list_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

/// Three songs hold "morning": two in the title, one in the album.
final _tracks = [
  for (final (id, title, artist, album) in [
    ('a', 'Blue Morning', 'Example Artist', 'Daybreak'),
    ('b', 'Night Drive', 'Other Artist', 'City Lights'),
    ('c', 'Red Morning', 'Example Artist', 'Daybreak'),
    ('d', 'Slow River', 'Another Band', 'Morning Sessions'),
    ('e', 'Last Call', 'Other Artist', 'City Lights'),
  ])
    Track(
      id: id,
      name: title,
      artistName: artist,
      albumName: album,
      duration: 180,
    ),
];

final _entries = [
  for (final track in _tracks)
    CollectionTrackEntry(key: track.id, addedAt: DateTime(2026), track: track),
];

class _Collections extends LibraryCollectionsNotifier {
  _Collections({List<CollectionTrackEntry>? entries})
    : entries = entries ?? _entries;

  final List<CollectionTrackEntry> entries;

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    loved: entries,
    wishlist: entries,
    playlists: [
      UserPlaylistCollection(
        id: 'mix',
        name: 'My mix',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: entries,
      ),
    ],
  );

  @override
  Future<void> ensurePlaylistLoaded(String id) async {}
}

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Host extends LinkDesktopHost {
  @override
  LinkDesktopHostState build() => const LinkDesktopHostState();
}

/// Records each list played and where it starts instead of playing it.
class _Playback extends PlaybackController {
  final started = <(List<String>, int)>[];

  @override
  Future<void> playTrackList(
    List<Track> tracks, {
    int startIndex = 0,
    String? startPath,
  }) async => started.add(([for (final track in tracks) track.id], startIndex));

  @override
  Future<void> playMediaQueue(
    Iterable<PlayableMedia> queue, {
    required int startIndex,
    required String externalPath,
  }) async => started.add(([for (final item in queue) item.id], startIndex));

  @override
  Future<List<String?>> resolveTrackFilePaths(
    List<Track> tracks, {
    bool Function()? isCancelled,
  }) async => [for (final _ in tracks) null];
}

final _more = findByTooltip('Show menu').hitTestable();
final _field = find.byKey(const ValueKey('collection-find-field'));
final _bar = find.byKey(const ValueKey('collection-find-bar'));

/// The text field inside the Find field, to read its text and focus.
EditableText _editable(WidgetTester tester) => tester.widget<EditableText>(
  find.descendant(of: _field, matching: find.byType(EditableText)),
);

Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> _openFindFromMore(WidgetTester tester) async {
  await tester.tap(_more.first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find in this list'));
  await tester.pumpAndSettle();
}

/// Where Find would be More's only row, the header has its button instead.
Future<void> _openFindFromHeader(WidgetTester tester) async {
  expect(_more, findsNothing);
  await tester.tap(findByTooltip('Find in this list').hitTestable());
  await tester.pumpAndSettle();
}

void _setSize(WidgetTester tester, {required bool desktop}) {
  debugDesktopPlatformOverride = desktop;
  tester.view.physicalSize = desktop
      ? const Size(1280, 900)
      : const Size(430, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<_Playback> _openSaved(
  WidgetTester tester, {
  bool desktop = false,
  bool mornye = false,
  LibraryTracksFolderMode mode = LibraryTracksFolderMode.loved,
  List<CollectionTrackEntry>? entries,
  List<int>? batches,
}) async {
  _setSize(tester, desktop: desktop);
  final playback = _Playback();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        librarySongTapPlaysProvider.overrideWithValue(true),
        playbackProvider.overrideWith(() => playback),
        libraryCollectionsProvider.overrideWith(
          () => _Collections(entries: entries),
        ),
        linkDesktopHostProvider.overrideWith(_Host.new),
        localLibraryProvider.overrideWith(_Library.new),
        downloadHistoryProvider.overrideWith(_History.new),
        downloadHistoryVisibleBatchExistsProvider.overrideWith((ref, request) {
          batches?.add(request.tracks.length);
          return {
            for (final track in request.tracks)
              if (entries == null || track.trackName == entries.last.track.name)
                track.lookupKey,
          };
        }),
        localLibraryCoverProvider.overrideWith((ref, request) async => null),
        localLibraryFirstCoverProvider.overrideWith(
          (ref, request) async => null,
        ),
        collectionSuggestionsProvider.overrideWith(
          (ref, request) async => CollectionSuggestions.empty,
        ),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SelectionOverlayHost(
          child: LibraryTracksFolderScreen(
            mode: mode,
            playlistId: mode == LibraryTracksFolderMode.playlist ? 'mix' : null,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return playback;
}

bool _selected(WidgetTester tester, String title) => tester
    .widget<TrackCard>(
      find.ancestor(of: find.text(title), matching: find.byType(TrackCard)),
    )
    .isSelected;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => debugDesktopPlatformOverride = null);

  test('matched rows keep their keys until the source or query changes', () {
    final find = CollectionTrackFind();
    addTearDown(find.dispose);
    final ids = [for (final entry in _entries) entry.key];
    find.controller.text = 'morning';
    expect(find.update(_tracks, ids, enabled: true), isTrue);
    final keys = find.keys;
    expect(keys, {'a', 'c', 'd'});
    expect(() => keys.clear(), throwsUnsupportedError);
    expect(find.update(_tracks, ids, enabled: true), isFalse);
    expect(find.keys, same(keys));
    expect(find.showQuality, isFalse);
    final tracks = [
      _tracks.first,
      _tracks.last.copyWith(audioQuality: 'Lossless'),
    ];
    find.update(tracks, ['a', 'e'], enabled: true);
    expect(find.keys, {'a'});
    expect(find.showQuality, isTrue);
    find.controller.text = 'Last';
    find.update(tracks, ['a', 'e'], enabled: true);
    expect(find.keys, {'e'});
    find.update(tracks, ['a', 'e'], enabled: false);
    expect(find.keys, {'a', 'e'});
    expect(find.tracks, same(tracks));
    expect(find.showQuality, isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('a phone finds songs from More and plays on through the '
        'whole list (Mornye: $mornye)', (tester) async {
      final playback = await _openSaved(tester, mornye: mornye);
      expect(_bar, findsNothing);

      await _openFindFromMore(tester);
      // The bar stands in for the header, its field ready for typing.
      expect(_bar, findsOneWidget);
      expect(_more, findsNothing);
      expect(_editable(tester).focusNode.hasFocus, isTrue);
      expect(find.text('Find in Loved'), findsOneWidget);

      await tester.enterText(_field, 'morning');
      await tester.pump();
      for (final title in ['Blue Morning', 'Red Morning', 'Slow River']) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('Night Drive'), findsNothing);
      expect(find.text('Last Call'), findsNothing);

      // Every word must occur in the title, artists or album.
      await tester.enterText(_field, 'morning example red');
      await tester.pump();
      expect(find.text('Red Morning'), findsOneWidget);
      expect(find.text('Blue Morning'), findsNothing);

      await tester.tap(find.text('Red Morning'));
      await tester.pumpAndSettle();
      final (ids, start) = playback.started.single;
      expect(ids, ['a', 'b', 'c', 'd', 'e']);
      expect(ids[start], 'c');

      // A field with nothing in it shows every song and stays open.
      await tester.enterText(_field, '');
      await tester.pump();
      expect(_bar, findsOneWidget);
      for (final track in _tracks) {
        expect(find.text(track.name), findsOneWidget);
      }

      await tester.enterText(_field, 'zzz');
      await tester.pump();
      expect(find.text('Nothing matches'), findsOneWidget);

      // Back closes Find before it leaves the page, and so does the bar's
      // own button, which never doubles the field's cross in Material.
      await _systemBack(tester);
      expect(_bar, findsNothing);
      await _openFindFromMore(tester);
      await tester.tap(
        find.descendant(
          of: _bar,
          matching: findByTooltip(mornye ? 'Close' : 'Back'),
        ),
      );
      await tester.pumpAndSettle();
      expect(_bar, findsNothing);
      expect(_more, findsWidgets);
      expect(find.byType(LibraryTracksFolderScreen), findsOneWidget);
      for (final track in _tracks) {
        expect(find.text(track.name), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Back ends a selection before Find; rows that stop matching '
      'leave the selection', (tester) async {
    await _openSaved(tester);
    await _openFindFromMore(tester);
    await tester.enterText(_field, 'morning');
    await tester.pump();

    await tester.longPress(find.text('Blue Morning'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Red Morning'));
    await tester.pumpAndSettle();
    expect(_selected(tester, 'Blue Morning'), isTrue);
    expect(_selected(tester, 'Red Morning'), isTrue);

    await tester.enterText(_field, 'red');
    await tester.pump();
    await tester.enterText(_field, 'morning');
    await tester.pump();
    expect(_selected(tester, 'Blue Morning'), isFalse);
    expect(_selected(tester, 'Red Morning'), isTrue);

    await _systemBack(tester);
    expect(_bar, findsOneWidget);
    expect(_selected(tester, 'Red Morning'), isFalse);
    expect(find.text('Night Drive'), findsNothing);

    await _systemBack(tester);
    expect(_bar, findsNothing);
    expect(find.text('Night Drive'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone offers Find or Edit order, never both at once', (
    tester,
  ) async {
    await _openSaved(tester, mode: LibraryTracksFolderMode.playlist);
    await tester.tap(_more.first);
    await tester.pumpAndSettle();
    expect(find.text('Edit order'), findsOneWidget);
    await tester.tap(find.text('Find in this list'));
    await tester.pumpAndSettle();
    // The header with its More is gone while Find is open.
    expect(_more, findsNothing);
    expect(find.text('Edit order'), findsNothing);

    await _systemBack(tester);
    await tester.tap(_more.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit order'));
    await tester.pumpAndSettle();
    // Reordering shows no More, so Find waits.
    expect(_more, findsNothing);
    expect(find.text('Find in this list'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sorted matches keep original positions for keyboard playback', (
    tester,
  ) async {
    final playback = await _openSaved(
      tester,
      desktop: true,
      mode: LibraryTracksFolderMode.playlist,
    );
    await tester.enterText(_field, 'morning');
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Title'));
      await tester.pumpAndSettle();
    }
    // Sorted matches are d, c, a. The original queue remains a, b, c, d, e.
    expect(
      tester.getTopLeft(find.text('Slow River')).dy,
      lessThan(tester.getTopLeft(find.text('Red Morning')).dy),
    );
    FocusScope.of(tester.element(find.text('Slow River'))).requestScopeFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final table = tester.widget<SliverTrackTable>(
      find.byType(SliverTrackTable),
    );
    expect(table.selectedIds, {'d', 'c'});
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final (ids, start) = playback.started.single;
    expect(ids, ['a', 'b', 'c', 'd', 'e']);
    expect(ids[start], 'd');
  });

  testWidgets('desktop saved tracks keep history for Find and Enter', (
    tester,
  ) async {
    final batches = <int>[];
    final playback = await _openSaved(
      tester,
      desktop: true,
      batches: batches,
      entries: [
        for (var i = 0; i < 4000; i++)
          CollectionTrackEntry(
            key: 'entry-$i',
            track: _tracks.first.copyWith(
              id: 'track-$i',
              name: 'Song $i',
              albumName: i >= 3998 ? 'Final pair' : 'Early songs',
            ),
            addedAt: DateTime(2026),
          ),
      ],
    );
    expect(batches, [64]);
    await tester.enterText(_field, 'Final pair');
    await tester.pumpAndSettle();
    // The block before it starts early.
    expect(batches, [64, 32, 64]);
    final badges = tester.widgetList<TrackListTileBadges>(
      find.byType(TrackListTileBadges),
    );
    expect(
      [
        for (final badge in badges)
          if (badge.isInHistory) badge.track.name,
      ],
      ['Song 3999'],
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Song 3999'), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    _editable(tester).controller.clear();
    await tester.pumpAndSettle();
    expect(find.text('Song 3999'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(batches.where((size) => size == 32), hasLength(1));
    final (ids, start) = playback.started.single;
    expect(ids.length, 4000);
    expect(start, 3999);
    expect(ids[start], 'track-3999');
  });

  for (final mornye in [false, true]) {
    testWidgets('a computer finds songs in the toolbar field; Escape clears '
        'it (Mornye: $mornye)', (tester) async {
      final playback = await _openSaved(
        tester,
        desktop: true,
        mornye: mornye,
        mode: LibraryTracksFolderMode.playlist,
      );
      expect(_field, findsOneWidget);
      expect(_bar, findsNothing);

      await tester.enterText(_field, 'morning');
      await tester.pump();
      // The header stays; the table shows the matches by their places.
      expect(find.text('My mix'), findsWidgets);
      final table = tester.widget<SliverTrackTable>(
        find.byType(SliverTrackTable),
      );
      expect(table.rows.map((row) => row.id), ['a', 'c', 'd']);
      expect(table.rows.map((row) => row.number), [1, 3, 4]);
      TrackListTable matches() =>
          tester.widget<TrackListTable>(find.byType(TrackListTable));
      final before = matches();

      // Select all takes the rows shown.
      await tester.tap(find.text('Red Morning'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SliverTrackTable>(find.byType(SliverTrackTable))
            .selectedIds,
        {'a', 'c', 'd'},
      );
      expect(matches().ids, same(before.ids));
      expect(matches().tracks, same(before.tracks));

      // A double click plays on through the whole list from its song.
      playback.started.clear();
      await tester.tap(find.text('Slow River'), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.text('Slow River'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final (ids, start) = playback.started.first;
      expect(ids, ['a', 'b', 'c', 'd', 'e']);
      expect(ids[start], 'd');

      // Manual reorder waits while Find narrows the list.
      await tester.tap(_more.first);
      await tester.pumpAndSettle();
      expect(find.text('Edit order'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.showKeyboard(_field);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_editable(tester).controller.text, isEmpty);
      for (final track in _tracks) {
        expect(find.text(track.name), findsOneWidget);
      }

      // The rows kept their selection; Escape on the list ends it.
      expect(
        tester
            .widget<SliverTrackTable>(find.byType(SliverTrackTable))
            .selectedIds,
        {'a', 'c', 'd'},
      );
      await tester.tap(find.text('Night Drive'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // While reordering the toolbar has no field.
      await tester.tap(_more.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit order'));
      await tester.pumpAndSettle();
      expect(_field, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final desktop in [false, true]) {
    testWidgets('a provider playlist finds songs that keep their place in '
        'the queue (desktop: $desktop)', (tester) async {
      _setSize(tester, desktop: desktop);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            playbackProvider.overrideWith(_Playback.new),
            localLibraryProvider.overrideWith(_Library.new),
            downloadHistoryProvider.overrideWith(_History.new),
            downloadHistoryVisibleBatchExistsProvider.overrideWith(
              (ref, request) => const {},
            ),
            collectionSuggestionsProvider.overrideWith(
              (ref, request) async => CollectionSuggestions.empty,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: PlaylistScreen(
              playlistName: 'Example Playlist',
              metadataProviderId: 'example-provider',
              tracks: _tracks,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (desktop) {
        expect(_field, findsOneWidget);
      } else {
        await _openFindFromMore(tester);
        expect(_bar, findsOneWidget);
      }

      await tester.enterText(_field, 'morning');
      await tester.pump();
      if (desktop) {
        final table = tester.widget<SliverTrackTable>(
          find.byType(SliverTrackTable),
        );
        expect(table.rows.map((row) => row.number), [1, 3, 4]);
        TrackListTable matches() =>
            tester.widget<TrackListTable>(find.byType(TrackListTable));
        final before = matches();
        before.onSelect(before.ids[1], DesktopClick.replace, before.ids);
        await tester.pumpAndSettle();
        final selected = matches();
        expect(selected.selectedIds, {before.ids[1]});
        expect(selected.ids, same(before.ids));
        expect(selected.tracks, same(before.tracks));
      } else {
        final tile = tester.widget<TrackListTile>(
          find.ancestor(
            of: find.text('Red Morning'),
            matching: find.byType(TrackListTile),
          ),
        );
        expect(tile.queue, _tracks);
        expect(tile.queueIndex, 2);
      }
      expect(find.text('Night Drive'), findsNothing);

      await tester.enterText(_field, 'zzz');
      await tester.pump();
      expect(find.text('Nothing matches'), findsOneWidget);

      if (!desktop) {
        await _systemBack(tester);
        expect(_bar, findsNothing);
        expect(find.byType(PlaylistScreen), findsOneWidget);
        expect(find.text('Night Drive'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final desktop in [false, true]) {
    testWidgets('a folder playlist finds songs and plays on from its place '
        '(desktop: $desktop)', (tester) async {
      _setSize(tester, desktop: desktop);
      const file = FolderPlaylist(
        LocalLibrarySource(id: 'disk', path: '/music', displayName: 'Disk'),
        'set.m3u',
        '/music/set.m3u',
        {},
      );
      final songs = [
        for (final track in _tracks)
          UnifiedLibraryItem.fromLocalLibrary(
            LocalLibraryItem(
              id: track.id,
              filePath: '/music/${track.id}.flac',
              trackName: track.name,
              artistName: track.artistName,
              albumName: track.albumName,
              scannedAt: DateTime(2026),
            ),
          ),
      ];
      final playback = _Playback();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            folderPlaylistContentsProvider((
              sourceId: 'disk',
              relativePath: 'set.m3u',
            )).overrideWith(
              (ref) async => (tracks: songs, missing: 0, ambiguous: 0),
            ),
            playbackProvider.overrideWith(() => playback),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const FolderPlaylistScreen(playlist: file),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (!desktop) await _openFindFromMore(tester);

      await tester.enterText(_field, 'morning');
      await tester.pump();
      expect(find.text('Night Drive'), findsNothing);
      // A found song keeps its number in the whole list.
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Slow River'),
            matching: find.byType(TrackCard),
          ),
          matching: find.text('4'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Slow River'));
      await tester.pumpAndSettle();
      final (ids, start) = playback.started.single;
      expect(ids, ['a', 'b', 'c', 'd', 'e']);
      expect(start, 3);

      if (desktop) {
        await tester.showKeyboard(_field);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Night Drive'), findsOneWidget);
      } else {
        await _systemBack(tester);
        expect(_bar, findsNothing);
        expect(find.text('5 songs'), findsOneWidget);
        expect(find.text('Night Drive'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  group('Folders view', () {
    const root = '/storage/emulated/0/Music';
    final paths = {
      'a1': '$root/Artist A/Album A/01 First.flac',
      'a2': '$root/Artist A/Album A/02 Second.flac',
      'a3': '$root/Artist A/Album A/03 Third.flac',
      'b1': '$root/Artist B/Album B/01 Other.flac',
      'loose': '$root/Loose.flac',
    };

    UnifiedLibraryItem song(String id) =>
        UnifiedLibraryItem.fromDownloadHistory(
          DownloadHistoryItem(
            id: id,
            trackName: 'Song $id',
            artistName: 'Example Artist',
            albumName: 'Example Record',
            filePath: paths[id]!,
            service: 'example-provider',
            downloadedAt: DateTime(2026, 10, 24),
          ),
        );

    Future<_Playback> openFolders(
      WidgetTester tester, {
      bool desktop = false,
    }) async {
      _setSize(tester, desktop: desktop);
      final playback = _Playback();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                const AppSettings(
                  librarySongTap: AppSettings.librarySongTapPlay,
                ),
              ),
            ),
            libraryDirectoryIndexProvider.overrideWith(
              (ref) async => LibraryDirectoryIndex.build([
                for (final MapEntry(key: id, value: path) in paths.entries)
                  LibraryDirectoryEntry(
                    source: 'downloaded',
                    id: id,
                    path: path,
                  ),
              ]),
            ),
            libraryDirectoryItemsLoaderProvider.overrideWithValue(
              (tracks) async => [for (final track in tracks) song(track.id)],
            ),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(null),
            ),
            playbackProvider.overrideWith(() => playback),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LibraryDirectoryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return playback;
    }

    testWidgets('a phone finds folders by name and songs by their words', (
      tester,
    ) async {
      final playback = await openFolders(tester);
      await _openFindFromHeader(tester);
      expect(_bar, findsOneWidget);

      await tester.enterText(_field, 'artist b');
      await tester.pump();
      expect(find.widgetWithText(TrackCard, 'Artist B'), findsOneWidget);
      expect(find.widgetWithText(TrackCard, 'Artist A'), findsNothing);
      expect(find.widgetWithText(TrackCard, 'Song loose'), findsNothing);

      await tester.enterText(_field, 'loose record');
      await tester.pump();
      expect(find.widgetWithText(TrackCard, 'Song loose'), findsOneWidget);
      expect(find.widgetWithText(TrackCard, 'Artist B'), findsNothing);

      await tester.enterText(_field, 'zzz');
      await tester.pump();
      expect(find.text('Nothing matches'), findsOneWidget);

      await _systemBack(tester);
      expect(_bar, findsNothing);
      expect(find.widgetWithText(TrackCard, 'Artist A'), findsOneWidget);

      // Inside a folder a found song plays on through the folder's songs.
      await tester.tap(find.widgetWithText(TrackCard, 'Artist A'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TrackCard, 'Album A'));
      await tester.pumpAndSettle();
      await _openFindFromHeader(tester);
      await tester.enterText(_field, 'a2');
      await tester.pump();
      expect(find.widgetWithText(TrackCard, 'Song a1'), findsNothing);
      await tester.tap(find.widgetWithText(TrackCard, 'Song a2'));
      await tester.pumpAndSettle();
      final (ids, start) = playback.started.single;
      expect(ids, ['a1', 'a2', 'a3']);
      expect(start, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a computer finds folders in the toolbar field', (
      tester,
    ) async {
      await openFolders(tester, desktop: true);
      expect(_field, findsOneWidget);
      await tester.enterText(_field, 'artist b');
      await tester.pump();
      expect(find.text('Artist B'), findsWidgets);
      expect(find.text('Artist A'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Artist A'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
