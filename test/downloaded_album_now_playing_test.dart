import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_icon_finder.dart';
import 'support/re_enrich_settings.dart';
import 'support/tooltip_finder.dart';
import 'support/pump_frames.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final mornye in [false, true]) {
    testWidgets(
      'desktop album format and duration follow Library preferences ($mornye)',
      (tester) => _rowsFollowPlayback(
        tester,
        mornye: mornye,
        tapPlays: false,
        desktop: true,
      ),
    );
    for (final tapPlays in [false, true]) {
      testWidgets(
        'downloaded album rows follow playback '
        '(mornye: $mornye, tapPlays: $tapPlays)',
        (tester) =>
            _rowsFollowPlayback(tester, mornye: mornye, tapPlays: tapPlays),
      );
    }
  }
}

Future<void> _rowsFollowPlayback(
  WidgetTester tester, {
  required bool mornye,
  required bool tapPlays,
  bool desktop = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  // Upright Material phones and tablets turn the current row into the player:
  // row_player_test.dart. A phone on its side does not.
  tester.view.physicalSize = desktop
      ? const Size(1200, 1200)
      : mornye
      ? const Size(430, 1200)
      : const Size(900, 430);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final cache = Directory.systemTemp.createTempSync('album_now_playing_');
  DownloadedEmbeddedCoverResolver.setPersistentCacheDirectoryForTesting(cache);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await DownloadedEmbeddedCoverResolver.resetMemoryStateForTesting();
      DownloadedEmbeddedCoverResolver.setPersistentCacheDirectoryForTesting(
        null,
      );
      await cache.delete(recursive: true);
    });
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(ReEnrichTestSettings.new),
        librarySongTapPlaysProvider.overrideWithValue(tapPlays),
        downloadHistoryProvider.overrideWith(_History.new),
        libraryAlbumGapProvider.overrideWith((_, _) async => null),
        libraryCollectionsProvider.overrideWithBuild(
          (_, _) => LibraryCollectionsState(isLoaded: true),
        ),
        downloadedAlbumTracksProvider(
          const DownloadedAlbumTracksRequest(
            albumName: 'Album',
            artistName: 'Artist',
          ),
        ).overrideWith(
          (ref) async => [
            for (final (index, id) in ['first', 'second'].indexed)
              DownloadHistoryItem(
                id: id,
                trackName: id == 'first' ? 'First' : 'Second',
                artistName: 'Artist',
                albumName: 'Album',
                filePath: '/music/$id.flac',
                service: 'example-provider',
                downloadedAt: DateTime(2026),
                trackNumber: index + 1,
                duration: 180,
              ),
          ],
        ),
        currentMediaItemProvider.overrideWithBuild(
          // A computer's current row is the player too, without these columns.
          (ref, notifier) => Stream.value(
            desktop ? null : const MediaItem(id: 'second', title: 'Second'),
          ),
        ),
        playbackPlayingProvider.overrideWith((ref) => true),
        playbackLoadingProvider.overrideWith((ref) => false),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const DownloadedAlbumScreen(
          albumName: 'Album',
          artistName: 'Artist',
        ),
      ),
    ),
  );
  // The current row's glyph loops, so pump in bounded steps. Real file
  // IO from the cover lookups needs real time between the frames, or the
  // teardown waits for it forever.
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  if (desktop) {
    final table = find.byType(SliverTrackTable);
    final notifier = ProviderScope.containerOf(
      tester.element(table),
    ).read(settingsProvider.notifier);
    Finder text(String label) =>
        find.descendant(of: table, matching: find.text(label));
    expect(text('3:00'), findsNWidgets(2));
    final toolbar = find.byType(HeaderToolbarActions);
    final originalToolbar = tester.widget<HeaderToolbarActions>(toolbar);
    final original = tester.widget<SliverTrackTable>(table);
    const ids = ['first', 'second'];
    original.onSelect('first', DesktopClick.replace, ids);
    await tester.pump();
    final selected = tester.widget<SliverTrackTable>(table);
    expect(selected.selectedIds, {'first'});
    expect(selected.rows, same(original.rows));
    expect(tester.widget<HeaderToolbarActions>(toolbar), same(originalToolbar));
    selected.onSelect('first', DesktopClick.toggle, ids);
    await tester.pump();
    expect(tester.widget<SliverTrackTable>(table).rows, same(original.rows));
    notifier.setAlbumTrackTime(AlbumTrackTime.padded);
    notifier.setShowAlbumTrackFormat(true);
    await tester.pump();
    expect(
      tester.widget<SliverTrackTable>(table).rows,
      isNot(same(original.rows)),
    );
    expect(text('03:00'), findsNWidgets(2));
    expect(text('Artist • FLAC'), findsNWidgets(2));
    notifier.setAlbumTrackTime(AlbumTrackTime.hidden);
    await tester.pump();
    expect(text('03:00'), findsNothing);
    expect(
      tester.widget<SliverTrackTable>(table).columns,
      isNot(contains(TrackTableColumn.duration)),
    );
    return;
  }
  Finder row(String title) => find.byWidgetPredicate(
    (widget) => widget is AlbumTrackTile && widget.trackName == title,
  );
  expect(row('Second'), findsOneWidget);
  Finder rowText(String value) =>
      find.descendant(of: row('Second'), matching: find.text(value));
  // A phone row leaves out the album's own artist.
  const credit = 'FLAC';
  expect(rowText('Artist'), findsNothing);
  expect(rowText('3:00'), findsOneWidget);
  final settings = ProviderScope.containerOf(
    tester.element(row('Second')),
  ).read(settingsProvider.notifier);
  settings.setShowAlbumTrackFormat(true);
  settings.setAlbumTrackTime(AlbumTrackTime.padded);
  await tester.pump();
  expect(rowText(credit), findsOneWidget);
  expect(rowText('03:00'), findsOneWidget);
  settings.setAlbumTrackTime(AlbumTrackTime.hidden);
  await tester.pump();
  expect(rowText('03:00'), findsNothing);
  expect(rowText(credit), findsOneWidget);
  expect(tester.widget<AlbumTrackTile>(row('Second')).isCurrent, isTrue);
  expect(tester.widget<AlbumTrackTile>(row('First')).isCurrent, isFalse);
  // A Mornye phone row shows a More glyph in place of the play button.
  final rowGlyph = tapPlays || mornye ? findsNothing : findsOneWidget;
  expect(
    find.descendant(of: row('Second'), matching: findByTooltip('Pause')),
    rowGlyph,
  );
  expect(
    find.descendant(of: row('First'), matching: findByTooltip('Play')),
    rowGlyph,
  );
  // A tap plays, so each row's button opens the details instead.
  expect(
    findByTooltip('Show details'),
    tapPlays && !mornye ? findsNWidgets(2) : findsNothing,
  );
  expect(
    find.descendant(
      of: row('Second'),
      matching: find.byType(NowPlayingIndicator),
    ),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: row('Second'),
      matching: findAppIcon(mornye ? CupertinoIcons.pause_fill : Icons.pause),
    ),
    rowGlyph,
  );
  if (!mornye) return;
  // Its menu offers Pause for the playing row.
  await tester.tap(
    find.descendant(of: row('Second'), matching: findByTooltip('Show menu')),
  );
  await pumpFrames(tester);
  final menu = find.byType(MornyeContextMenu);
  expect(find.descendant(of: menu, matching: find.text('Pause')), findsOne);
  expect(find.descendant(of: menu, matching: find.text('Play')), findsNothing);
}
