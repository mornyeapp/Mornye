import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/cover_restack.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket_sheet.dart';

import 'support/library_widget.dart';
import 'support/pocket_playlists.dart';
import 'support/pump_frames.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.page);

  final String page;

  @override
  AppSettings build() => AppSettings(
    defaultLibraryView: page,
    historyFilterMode: page,
    historyViewMode: 'grid',
    listeningStatisticsEnabled: false,
  );
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState(
    items: [
      for (var i = 20; i < 32; i++)
        DownloadHistoryItem(
          id: 'song-$i',
          trackName: 'Song $i',
          artistName: 'Artist',
          albumName: 'Album $i',
          filePath: '/music/song-$i.flac',
          service: 'example-provider',
          downloadedAt: DateTime(2026, 5, 32 - i),
        ),
    ],
    totalCount: 12,
  );
}

void main() {
  setUpLibraryWidget();
  late PocketPlaylists playlists;

  setUp(
    () => playlists = PocketPlaylists([
      for (final (index, name) in ['Late', 'Slow', 'Rain'].indexed)
        pocketPlaylist(name, [
          for (var i = 0; i < 5 - index; i++) pocketSong(i),
        ], age: index),
    ]),
  );

  Future<void> open(
    WidgetTester tester, {
    required String page,
    required Size size,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Its collections are [playlists] here.
          for (final (index, source) in librarySources().indexed)
            if (index != 1) source,
          ...pocketOverrides(playlists),
          settingsProvider.overrideWith(() => _Settings(page)),
          downloadHistoryProvider.overrideWith(_History.new),
          downloadQueueLookupProvider.overrideWith(
            (ref) =>
                DownloadQueueLookup.fromItems([completedLibraryDownload()]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: QueueTab()),
        ),
      ),
    );
    await pumpFrames(tester, 30);
  }

  testWidgets('the Playlists page shows each playlist with its songs over it', (
    tester,
  ) async {
    await open(tester, page: 'playlists', size: const Size(412, 892));
    final late = find.ancestor(
      of: find.text('Late'),
      matching: find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == 'ShelfTileInk',
      ),
    );
    LibraryPocket pocket() => tester.widget<LibraryPocket>(
      find.descendant(of: late, matching: find.byType(LibraryPocket)),
    );
    expect(pocket().songs.map((song) => song.name), [
      'Song 4',
      'Song 3',
      'Song 2',
    ]);
    // Only two covers show. The third waits behind them at zero opacity.
    Iterable<String> visibleCovers() => tester
        .widgetList<PocketSongCover>(
          find.descendant(of: late, matching: find.byType(PocketSongCover)),
        )
        .map((cover) => cover.song.name);
    expect(visibleCovers(), ['Song 3', 'Song 4']);

    // A song added somewhere else is the first to look out.
    await playlists.addTracksToPlaylist('Late', [pocketSong(9)]);
    await pumpFrames(tester);
    expect(pocket().songs.first.name, 'Song 9');
    expect(visibleCovers(), ['Song 4', 'Song 9']);

    // The cover waiting behind the others joins the visible pair again.
    await playlists.takeTracksOutOfPlaylist('Late', [
      trackCollectionKey(pocketSong(9)),
    ]);
    await pumpFrames(tester);
    expect(visibleCovers(), ['Song 3', 'Song 4']);

    await tester.longPress(find.text('Late'));
    await pumpFrames(tester);
    expect(find.text('1 selected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<TestGesture> lift(WidgetTester tester, String song) async {
    final finger = await tester.startGesture(
      tester.getCenter(find.text(song).first) - const Offset(0, 40),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await finger.moveBy(const Offset(10, 10));
    await finger.moveBy(const Offset(40, 40));
    await pumpFrames(tester);
    return finger;
  }

  final shelf = find.byKey(const ValueKey('library-playlist-shelf'));

  testWidgets('a tablet brings the playlists to a song in hand', (
    tester,
  ) async {
    await open(tester, page: 'all', size: const Size(820, 1180));
    var finger = await lift(tester, 'Song 21');
    expect(shelf, findsOneWidget);
    await finger.moveTo(
      tester.getCenter(find.byKey(const ValueKey('shelf-Slow'))),
    );
    await tester.pump();
    await finger.up();
    await pumpFrames(tester, 40);
    expect(playlists.songsOf('Slow').last, 'Song 21');
    expect(shelf, findsNothing);
    // The song is no longer picked.
    expect(find.text('1 selected'), findsNothing);

    finger = await lift(tester, 'Song 22');
    await finger.moveTo(
      tester.getCenter(find.byKey(const ValueKey('shelf-new'))),
    );
    await tester.pump();
    await finger.up();
    await pumpFrames(tester, 40);
    final sheet = tester.widget<PlaylistPocketSheet>(
      find.byType(PlaylistPocketSheet),
    );
    expect(sheet.naming, isTrue);
    expect(sheet.tracks.single.name, 'Song 22');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone has no shelf', (tester) async {
    await open(tester, page: 'all', size: const Size(412, 892));
    final finger = await lift(tester, 'Song 21');
    expect(shelf, findsNothing);
    await finger.up();
    await pumpFrames(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the first songs stand up out of a pocket that was empty', (
    tester,
  ) async {
    final songs = ValueNotifier(<Track>[]);
    addTearDown(songs.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: pocketOverrides(playlists),
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Center(
            child: SizedBox.square(
              dimension: 120,
              child: ValueListenableBuilder(
                valueListenable: songs,
                builder: (_, songs, _) => LibraryPocket(
                  name: 'playlist',
                  songs: songs,
                  front: const ColoredBox(color: Color(0xFF3060C0)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final front = tester.getRect(find.byType(LibraryPocket)).top;
    double over() =>
        front - tester.getRect(find.byType(PocketSongCover).first).top;
    songs.value = [pocketSong(1), pocketSong(2)];
    await tester.pump();
    expect(over(), lessThanOrEqualTo(1));
    await tester.pumpAndSettle();
    expect(over(), greaterThan(15));
  });

  testWidgets('a pocket that has come to its place lets its covers up', (
    tester,
  ) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = const Color(0xFF3060C0));
    final picture = await recorder.endRecording().toImage(8, 8);
    addTearDown(picture.dispose);
    final pile = GlobalKey<CoverRestackState>();
    var pockets = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: pocketOverrides(playlists),
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: StatefulBuilder(
            builder: (context, setState) => CoverRestack(
              key: pile,
              child: Center(
                child: GestureDetector(
                  onTap: () => pile.currentState!.run(
                    () => setState(() => pockets = true),
                  ),
                  child: SizedBox.square(
                    dimension: 120,
                    child: pockets
                        ? LibraryPocket(
                            name: 'playlist',
                            songs: [pocketSong(1), pocketSong(2)],
                            front: RawImage(image: picture),
                          )
                        : RestackCover(
                            names: () => ['album'],
                            child: RawImage(image: picture),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(RestackCover));

    // How far the back cover stands over the front.
    double over() =>
        tester.getRect(find.byType(LibraryPocket)).top -
        tester.getRect(find.byType(PocketSongCover).first).top;
    bool away() =>
        tester.renderObject<RenderRestackCover>(find.byType(RestackCover)).away;

    await pumpFrames(tester, 12);
    expect(away(), isTrue);
    for (var i = 0; i < 120 && away(); i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(away(), isFalse);
    expect(over(), lessThanOrEqualTo(0));
    await tester.pumpAndSettle();
    expect(over(), greaterThan(15));
  });
}
