import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

const _gap = AlbumGap(
  name: 'Album',
  artist: 'Artist',
  expected: 5,
  slots: {(1, 1), (1, 2)},
);

Widget _app(Widget home, {required bool mornye, AlbumGap? gap = _gap}) {
  final searched = <AlbumGap>[];
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        () => FixedSettingsNotifier(
          const AppSettings(localLibraryEnabled: false),
        ),
      ),
      libraryAlbumGapProvider.overrideWith((ref, album) async {
        expect(album.key, 'album|artist');
        return gap;
      }),
      oneAlbumGapFinderProvider.overrideWith(
        (ref, album) => ({required onProgress, required cancelled}) async {
          searched.add(album);
          expect(album, same(_gap));
          return AlbumGapFill(
            tracks: [
              for (var i = 0; i < 3; i++)
                Track(
                  id: 't$i',
                  name: 'Missing $i',
                  artistName: 'Artist',
                  albumName: 'Album',
                  duration: 200,
                ),
            ],
            albums: 1,
          );
        },
      ),
      albumGapFinderProvider.overrideWithValue(
        ({required onProgress, required cancelled}) async =>
            const AlbumGapFill(unmatched: 7),
      ),
      libraryBrowsePageLoaderProvider.overrideWithValue(
        (page) async => LibraryBrowsePage([
          LibraryBrowseEntry(
            source: 'downloaded',
            key: 'album|artist',
            name: 'Album',
            artist: 'Artist',
            samplePath: '',
            trackCount: 2,
            completeness: page.browse.completeness == null
                ? null
                : const AlbumCompleteness(
                    status: 'incomplete',
                    present: 2,
                    expected: 5,
                  ),
          ),
        ]),
      ),
      downloadedAlbumTracksProvider.overrideWith(
        (ref, request) async => [
          for (final number in [1, 2])
            DownloadHistoryItem(
              id: '$number',
              trackName: 'Song $number',
              artistName: 'Artist',
              albumName: 'Album',
              filePath: '/missing/song-$number.flac',
              service: 'example',
              downloadedAt: DateTime.utc(2026),
              trackNumber: number,
            ),
        ],
      ),
    ],
    child: MaterialApp(
      theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

LocalAlbumScreen _localAlbum() => LocalAlbumScreen(
  albumName: 'Album',
  artistName: 'Artist',
  tracks: [
    for (final number in [1, 2])
      LocalLibraryItem(
        id: '$number',
        trackName: 'Song $number',
        artistName: 'Someone else',
        albumArtist: 'Artist',
        albumName: 'Album',
        filePath: '/missing/song-$number.flac',
        scannedAt: DateTime.utc(2026),
        trackNumber: number,
      ),
  ],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the count of missing songs needs a total in the tags', () {
    expect(_gap.missing, 3);
    expect(
      const AlbumGap(name: 'A', artist: 'B', slots: {(1, 1)}).missing,
      isNull,
    );
  });

  for (final mornye in [false, true]) {
    for (final local in [false, true]) {
      final page = local
          ? _localAlbum()
          : const DownloadedAlbumScreen(
              albumName: 'Album',
              artistName: 'Artist',
            );
      testWidgets('an incomplete album offers its missing songs '
          '(mornye: $mornye, scanned: $local)', (tester) async {
        tester.view.physicalSize = const Size(430, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(page, mornye: mornye));
        await tester.pumpAndSettle();
        expect(find.text('3 songs are missing'), findsOneWidget);

        // The page's More offers it as well.
        await tester.tap(findByTooltip('Show menu').first);
        await tester.pumpAndSettle();
        expect(find.text('Download missing songs'), findsNWidgets(2));
        await tester.ensureVisible(find.text('Download missing songs').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Download missing songs').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('3 missing songs in 1 album'), findsOne);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('a complete album says nothing about missing songs '
          '(mornye: $mornye, scanned: $local)', (tester) async {
        tester.view.physicalSize = const Size(430, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(page, mornye: mornye, gap: null));
        await tester.pumpAndSettle();
        expect(find.byType(AlbumGapFillButton), findsNothing);
        await tester.tap(findByTooltip('Show menu').first);
        await tester.pumpAndSettle();
        expect(find.text('Download missing songs'), findsNothing);
      });
    }
  }

  for (final desktop in [false, true]) {
    testWidgets('the Library offers it in an album\'s menu and with the '
        'Incomplete filter on (desktop: $desktop)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = desktop
          ? const Size(1200, 900)
          : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.albums,
              onOpenSection: (_) {},
            ),
          ),
          mornye: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Download missing songs'), findsNothing);
      if (desktop) {
        await tester.tap(
          find.text('Album'),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
      } else {
        await tester.longPress(find.text('Album'));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download missing songs'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 missing songs in 1 album'), findsOne);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(findByTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Incomplete albums'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AlbumGapFillButton));
      await tester.pumpAndSettle();
      expect(find.textContaining('7 albums were not found'), findsOneWidget);
      debugDesktopPlatformOverride = null;
    });
  }
}
