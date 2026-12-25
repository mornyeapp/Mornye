import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/material_card_route.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/library_album_rows.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/app_icon_finder.dart';
import 'support/tooltip_finder.dart';

class _CountedSong extends LocalLibraryItem {
  _CountedSong(int number)
    : super(
        id: '$number',
        trackNumber: number,
        trackName: 'Song $number',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: 'content://library/$number.flac',
        scannedAt: DateTime(2026),
      );

  static int reads = 0;

  @override
  String get id {
    reads++;
    return super.id;
  }
}

class _Playing extends Notifier<bool> {
  @override
  bool build() => false;

  void emit(bool playing) => state = playing;
}

final _playingProvider = NotifierProvider<_Playing, bool>(_Playing.new);

class _Player extends MusicPlayerController {
  _Player(this._emit);

  final void Function(bool) _emit;
  final _toggles = <bool>[];
  final _shuffle = <bool>[];

  @override
  Future<void> setShuffle(bool enabled) async => _shuffle.add(enabled);

  @override
  Future<void> togglePlayPause(bool isPlaying) async {
    _toggles.add(isPlaying);
    _emit(!isPlaying);
  }
}

class _Playback extends PlaybackController {
  _Playback(this._start);

  final void Function(LocalLibraryItem) _start;
  final _started = <String>[];

  @override
  Future<void> playLocalLibraryQueue(
    List<LocalLibraryItem> items, {
    required LocalLibraryItem startItem,
  }) async {
    _started.add(startItem.id);
    _start(startItem);
  }
}

/// The current row's equalizer glyph loops while playing, so this settles
/// with bounded pumps instead of waiting for an idle frame.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('desktop album selections and Enter reuse the original rows', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final playback = _Playback((_) {});
    final player = _Player((_) {});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackProvider.overrideWith(() => playback),
          musicPlayerControllerProvider.overrideWithValue(player),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(null),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LocalAlbumScreen(
            albumName: 'Album',
            artistName: 'Artist',
            tracks: [
              for (var number = 1; number <= 1000; number++)
                _CountedSong(number),
            ],
          ),
        ),
      ),
    );
    await _settle(tester);
    final page = tester
        .state<LibraryAlbumRows<LocalAlbumScreen, LocalLibraryItem>>(
          find.byType(LocalAlbumScreen),
        );
    final table = tester.widget<SliverTrackTable>(
      find.byType(SliverTrackTable),
    );
    final scope = tester.widget<DesktopListScope>(
      find.byType(DesktopListScope),
    );
    final header = tester.widget<AlbumPlayActions>(
      find.byType(AlbumPlayActions),
    );
    header.onShuffle();
    await tester.pump();
    expect(player._shuffle, [true]);
    expect(page.slideSelectIds, contains(playback._started.single));
    playback._started.clear();
    table.onSelect('1000', DesktopClick.replace, page.slideSelectIds);
    _CountedSong.reads = 0;
    scope.onActivate!();
    expect(playback._started, ['1000']);
    expect(_CountedSong.reads, 1);

    table.onSelect('1', DesktopClick.toggle, page.slideSelectIds);
    await _settle(tester);
    final selection = tester.widget<LibraryTrackSelectionBar>(
      find.byType(LibraryTrackSelectionBar),
    );
    final songs =
        (selection.playbackActions! as LibrarySelectionPlaybackActions).items;
    expect(songs.first, same(page.albumActions.items.last));
    expect(songs.last, same(page.albumActions.items.first));
    expect(selection.flacEligibleCount, 0);
  });

  group('Material album card', () {
    final song = LocalLibraryItem(
      id: 'song',
      trackName: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      filePath: 'network://library/song.flac',
      scannedAt: DateTime(2026),
    );
    late Completer<List<LocalLibraryItem>> result;
    late int relatedReads;
    late int suggestionReads;

    Future<MaterialCardPageRoute<void>> open(
      WidgetTester tester, {
      bool downloaded = false,
    }) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      result = Completer<List<LocalLibraryItem>>();
      relatedReads = suggestionReads = 0;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            libraryBrowsePageLoaderProvider.overrideWithValue((_) async {
              relatedReads++;
              return const LibraryBrowsePage([]);
            }),
            collectionSuggestionsProvider.overrideWith((_, _) async {
              suggestionReads++;
              return CollectionSuggestions.empty;
            }),
            downloadedAlbumTracksProvider.overrideWith(
              (_, _) async => [
                DownloadHistoryItem(
                  id: song.id,
                  trackName: song.trackName,
                  artistName: song.artistName,
                  albumName: song.albumName,
                  filePath: '/missing/song.flac',
                  service: 'example',
                  downloadedAt: DateTime(2026),
                ),
              ],
            ),
          ],
          child: MaterialApp(
            navigatorKey: navigator,
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(),
          ),
        ),
      );
      final route = MaterialCardPageRoute<void>(
        cardBounds: () => const Rect.fromLTWH(20, 200, 160, 160),
        builder: (_) => downloaded
            ? const DownloadedAlbumScreen(
                albumName: 'Album',
                artistName: 'Artist',
              )
            : LocalAlbumScreen(
                albumName: 'Album',
                artistName: 'Artist',
                loadTracks: () => result.future,
              ),
      );
      unawaited(navigator.currentState!.push(route));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      return route;
    }

    for (final downloaded in [false, true]) {
      testWidgets('defers only related queries (downloaded=$downloaded)', (
        tester,
      ) async {
        final route = await open(tester, downloaded: downloaded);
        if (!downloaded) result.complete([song]);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(route.animation!.status, AnimationStatus.forward);
        final row = tester.element(find.byType(AlbumTrackTile));
        expect((relatedReads, suggestionReads), (0, 0));
        await _settle(tester);
        expect(route.animation!.status, AnimationStatus.completed);
        expect(tester.element(find.byType(AlbumTrackTile)), same(row));
        expect((relatedReads, suggestionReads), (1, 1));
      });
    }

    for (final failure in [false, true]) {
      testWidgets('ignores results during a committed pop (failure=$failure)', (
        tester,
      ) async {
        final route = await open(tester);
        route.navigator!.pop();
        if (failure) {
          result.completeError(StateError('Unavailable'));
        } else {
          result.complete([song]);
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(route.animation!.status, AnimationStatus.reverse);
        expect(find.byType(AlbumTrackListSkeleton), findsOneWidget);
        expect(find.byType(AlbumTrackTile), findsNothing);
        expect(find.text('Retry'), findsNothing);
        await tester.pumpAndSettle();
        expect(find.byType(LocalAlbumScreen), findsNothing);
      });
    }

    testWidgets('keeps songs that arrive during a cancelled swipe', (
      tester,
    ) async {
      final route = await open(tester);
      await _settle(tester);
      route.handleStartBackGesture(progress: 0.3);
      result.complete([song]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      route.handleCancelBackGesture();
      await _settle(tester);
      expect(route.isCurrent, isTrue);
      expect(find.byType(AlbumTrackTile), findsOneWidget);
    });

    testWidgets('keeps songs that arrive under a dialog', (tester) async {
      final route = await open(tester);
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(LocalAlbumScreen)),
          builder: (_) => const AlertDialog(),
        ),
      );
      await tester.pump();
      expect(route.isCurrent, isFalse);
      result.complete([song]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      route.navigator!.pop();
      await _settle(tester);
      expect(route.isCurrent, isTrue);
      expect(find.byType(AlbumTrackTile), findsOneWidget);
    });
  });

  testWidgets('local album defers related queries until the zoom settles', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    var relatedReads = 0;
    var suggestionReads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryBrowsePageLoaderProvider.overrideWithValue((_) async {
            relatedReads++;
            return const LibraryBrowsePage([]);
          }),
          collectionSuggestionsProvider.overrideWith((_, _) async {
            suggestionReads++;
            return CollectionSuggestions.empty;
          }),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(),
        ),
      ),
    );
    final route = MornyeZoomPageRoute<void>(
      cardBounds: () => const Rect.fromLTWH(20, 200, 160, 160),
      builder: (_) => LocalAlbumScreen(
        albumName: 'Album',
        artistName: 'Artist',
        tracks: [
          LocalLibraryItem(
            id: 'song',
            trackName: 'Song',
            artistName: 'Artist',
            albumName: 'Album',
            filePath: 'network://library/song.flac',
            scannedAt: DateTime(2026),
          ),
        ],
      ),
    );
    unawaited(navigator.currentState!.push(route));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(route.animation!.status, AnimationStatus.forward);
    expect(find.byType(AlbumTrackTile), findsOneWidget);
    expect((relatedReads, suggestionReads), (0, 0));

    await _settle(tester);
    expect(route.animation!.status, AnimationStatus.completed);
    expect((relatedReads, suggestionReads), (1, 1));
  });

  for (final mornye in [false, true]) {
    for (final tapPlays in [false, true]) {
      testWidgets(
        'local album controls pause and resume without restarting '
        '($mornye, tapPlays: $tapPlays)',
        (tester) => _pauseAndResume(
          tester,
          mornye: mornye,
          tapPlays: tapPlays,
          // A Material phone's playing row is the player: row_player_test.dart.
          size: Size(mornye ? 430 : 800, 1200),
        ),
      );
    }
  }

  // A Material tablet boxes the rows and keeps the tonal circle, as a phone.
  testWidgets(
    'local album controls on a Material tablet',
    (tester) => _pauseAndResume(
      tester,
      mornye: false,
      tapPlays: false,
      size: const Size(1280, 800),
    ),
  );
}

/// With [tapPlays] the row tap does what the row's Play button does
/// otherwise, and the row shows a details button instead of a play glyph.
/// A Mornye phone row shows a More glyph instead, whose menu starts with
/// Play or Pause.
Future<void> _pauseAndResume(
  WidgetTester tester, {
  required bool mornye,
  required bool tapPlays,
  required Size size,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final media = StreamController<MediaItem?>();
  addTearDown(media.close);
  late final ProviderContainer container;
  void emitPlaying(bool playing) =>
      container.read(_playingProvider.notifier).emit(playing);
  final player = _Player(emitPlaying);
  final playback = _Playback((track) {
    media.add(
      MediaItem(
        id: track.id,
        title: track.trackName,
        extras: {'source': track.filePath},
      ),
    );
    emitPlaying(true);
  });
  final tracks = [
    for (final number in [1, 2])
      LocalLibraryItem(
        id: '$number',
        trackName: 'Song $number',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: 'content://library/song-$number.flac',
        trackNumber: number,
        duration: number == 1 ? 226 : null,
        format: 'flac',
        scannedAt: DateTime(2026),
      ),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => media.stream,
        ),
        playbackPlayingProvider.overrideWith(
          (ref) => ref.watch(_playingProvider),
        ),
        musicPlayerControllerProvider.overrideWithValue(player),
        playbackProvider.overrideWith(() => playback),
        librarySongTapPlaysProvider.overrideWithValue(tapPlays),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LocalAlbumScreen(
          albumName: 'Album',
          artistName: 'Artist',
          tracks: tracks,
        ),
      ),
    ),
  );
  container = ProviderScope.containerOf(
    tester.element(find.byType(LocalAlbumScreen)),
  );
  await _settle(tester);
  final header = find.byType(AlbumPlayActions);
  Finder row(int number) => find.byWidgetPredicate(
    (widget) => widget is AlbumTrackTile && widget.trackName == 'Song $number',
  );
  Finder rowText(int number, String value) =>
      find.descendant(of: row(number), matching: find.text(value));
  // A phone row leaves out the album's own artist.
  expect(rowText(1, 'Artist'), findsNothing);
  expect(rowText(1, '3:46'), findsOneWidget);
  final settings = container.read(settingsProvider.notifier);
  settings.setAlbumTrackTime(AlbumTrackTime.padded);
  settings.setShowAlbumTrackFormat(true);
  await tester.pump();
  expect(rowText(1, 'FLAC'), findsOneWidget);
  expect(rowText(1, '03:46'), findsOneWidget);
  expect(rowText(2, '00:00'), findsNothing);
  Future<void> tapRow(int number, String menuLabel) async {
    if (tapPlays || !mornye) {
      final target = tapPlays
          ? find.text('Song $number')
          : find.descendant(of: row(number), matching: find.byType(IconButton));
      await tester.ensureVisible(target);
      await tester.tap(target);
      return;
    }
    final more = find.descendant(
      of: row(number),
      matching: findByTooltip('Show menu'),
    );
    await tester.ensureVisible(more);
    await tester.tap(more);
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(MornyeContextMenu),
        matching: find.text(menuLabel),
      ),
    );
  }

  final rowGlyph = tapPlays || mornye ? findsNothing : findsOneWidget;
  expect(
    find.descendant(
      of: find.byType(AlbumTrackTile),
      matching: findByTooltip('Show menu'),
    ),
    mornye ? findsNWidgets(2) : findsNothing,
  );
  // A Material phone joins the album's rows in boxes as the Library does;
  // Mornye rows stay flat.
  TrackCard card(int number) => tester.widget(
    find.descendant(of: row(number), matching: find.byType(TrackCard)),
  );
  TrackCardSegment segment(int number) => tester.widget(
    find.ancestor(of: row(number), matching: find.byType(TrackCardSegment)),
  );
  for (final number in [1, 2]) {
    expect(
      card(number).style,
      mornye ? TrackCardStyle.flat : TrackCardStyle.filled,
    );
  }
  expect((segment(1).first, segment(1).last), (true, false));
  expect((segment(2).first, segment(2).last), (false, true));
  if (!mornye) {
    Finder box(int number) =>
        find.descendant(of: row(number), matching: find.byType(AppContentCard));
    final fill = settingsGroupColor(tester.element(row(1)));
    expect(fill, isNot(Theme.of(tester.element(row(1))).colorScheme.surface));
    for (final number in [1, 2]) {
      expect(tester.widget<AppContentCard>(box(number)).color, fill);
    }
    Rect painted(int number) =>
        (tester.widget<AppContentCard>(box(number)).margin! as EdgeInsets)
            .deflateRect(tester.getRect(box(number)));
    expect(painted(2).top - painted(1).bottom, 2);
    expect(painted(1).left, 16);
  }
  if (!mornye && !tapPlays) {
    // The row's play control is the tonal circle.
    final play = find.descendant(
      of: row(1),
      matching: find.byType(AppIconButton),
    );
    expect(
      tester.widget<AppIconButton>(play).style?.backgroundColor?.resolve({}),
      Theme.of(tester.element(play)).colorScheme.secondaryContainer,
    );
  }
  expect(
    findByTooltip('Show details'),
    tapPlays && !mornye ? findsNWidgets(2) : findsNothing,
  );
  final pauseIcon = mornye ? CupertinoIcons.pause_fill : Icons.pause;
  final playIcon = mornye ? CupertinoIcons.play_fill : Icons.play_arrow;

  await tester.tap(find.descendant(of: header, matching: find.text('Play')));
  await _settle(tester);
  expect(playback._started, ['1']);
  expect(
    find.descendant(of: header, matching: find.text('Pause')),
    findsOneWidget,
  );
  expect(
    find.descendant(of: header, matching: findAppIcon(pauseIcon)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: row(1), matching: findAppIcon(pauseIcon)),
    rowGlyph,
  );
  expect(
    find.descendant(of: row(2), matching: findAppIcon(playIcon)),
    rowGlyph,
  );

  await tester.tap(find.descendant(of: header, matching: find.text('Pause')));
  await _settle(tester);
  expect(player._toggles, [true]);
  expect(
    find.descendant(of: header, matching: find.text('Play')),
    findsOneWidget,
  );
  expect(
    find.descendant(of: row(1), matching: findByTooltip('Play')),
    rowGlyph,
  );

  await tapRow(1, 'Play');
  await _settle(tester);
  expect(player._toggles, [true, false]);
  expect(playback._started, ['1']);
  expect(
    find.descendant(of: row(1), matching: findByTooltip('Pause')),
    rowGlyph,
  );

  await tapRow(2, 'Play');
  await _settle(tester);
  expect(playback._started, ['1', '2']);
  expect(
    find.descendant(of: row(1), matching: findAppIcon(playIcon)),
    rowGlyph,
  );
  expect(
    find.descendant(of: row(2), matching: findAppIcon(pauseIcon)),
    rowGlyph,
  );
  await tapRow(2, 'Pause');
  await _settle(tester);
  expect(player._toggles, [true, false, true]);
  expect(playback._started, ['1', '2']);

  // A queue started from a playlist uses its file path as the media ID.
  media.add(MediaItem(id: tracks.first.filePath, title: 'Song 1'));
  emitPlaying(true);
  await _settle(tester);
  expect(
    find.descendant(of: row(1), matching: findAppIcon(pauseIcon)),
    rowGlyph,
  );
  await tapRow(1, 'Pause');
  await _settle(tester);
  expect(player._toggles.last, isTrue);
  expect(playback._started, ['1', '2']);

  // A matching row ID must not pause a different file in another album.
  media.add(
    const MediaItem(id: '1', title: 'Other', extras: {'source': '/other.flac'}),
  );
  emitPlaying(true);
  await _settle(tester);
  expect(
    find.descendant(of: header, matching: find.text('Play')),
    findsOneWidget,
  );
  expect(findAppIcon(pauseIcon), findsNothing);
  await tester.ensureVisible(header);
  await tester.tap(find.descendant(of: header, matching: find.text('Play')));
  await _settle(tester);
  expect(playback._started, ['1', '2', '1']);
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}
