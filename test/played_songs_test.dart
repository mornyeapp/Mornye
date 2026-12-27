import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

/// Songs a to d, most heard first; c has left the Library.
final _summary = ListeningSummary.fromRows([
  for (final (index, name) in ['a', 'b', 'c', 'd'].indexed)
    {
      'day': '2026-10-0${index + 1}',
      'track_key': '/music/$name.flac',
      'title': 'Song $name',
      'artist': 'Artist $name',
      'album': 'Album',
      'milliseconds': (9 - index) * 600000,
      'plays': 9 - index,
      'artwork': null,
    },
]);

class _Playback extends PlaybackController {
  final played = <(List<String>, int)>[];

  @override
  Future<void> playMediaQueue(
    Iterable<PlayableMedia> queue, {
    required int startIndex,
    required String externalPath,
  }) async => played.add(([for (final song in queue) song.title], startIndex));
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

/// Taps on through the story until its buttons show.
Future<void> _toLastPage(WidgetTester tester) async {
  final size = tester.view.physicalSize;
  for (var i = 0; i < 20 && find.text('Share').evaluate().isEmpty; i++) {
    await tester.tapAt(Offset(size.width * .8, size.height / 2));
    await tester.pumpAndSettle();
  }
  expect(find.text('Share'), findsOneWidget);
}

Future<_Playback> _pump(
  WidgetTester tester,
  Widget page, {
  required bool mornye,
  required Size size,
  List<String> requested = const [],
  bool inLibrary = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final playback = _Playback();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        playbackProvider.overrideWith(() => playback),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        libraryPlaylistPickerSummariesProvider.overrideWith((
          ref,
          request,
        ) async {
          requested.addAll(request.trackKeys);
          return const [];
        }),
        libraryArtistSongsProvider.overrideWith((ref, artist) async => []),
        listeningSummaryProvider.overrideWith((ref, period) async => _summary),
        listeningChartProvider.overrideWith(
          (ref, window) async => ListeningChart(
            window: window,
            summary: _summary,
            firstDay: DateTime(2026, 10),
          ),
        ),
        listeningRewindPeriodsProvider.overrideWith((ref) async => const []),
        listeningSpansProvider.overrideWith(
          (ref, window) async => ListeningSpans(
            chart: await ref.watch(listeningChartProvider(window).future),
            cells: List.filled(window.bars, const []),
          ),
        ),
        listeningRewindProvider.overrideWith(
          (ref, period) async => ListeningRewind.compute(
            range: ListeningRewindRange.of(
              ListeningRewindPeriod.weeks,
              DateTime(2026, 10, 14, 21),
            ),
            summary: _summary,
            previousMilliseconds: 0,
          ),
        ),
        shownSongsInLibraryProvider.overrideWith(
          (ref, shown) async => [
            for (final total in shown.totals)
              if (inLibrary && total.track.title != 'Song c')
                (
                  track: total.track,
                  item: UnifiedLibraryItem.fromLocalLibrary(
                    LocalLibraryItem(
                      id: total.track.title,
                      trackName: total.track.title,
                      artistName: total.track.artist,
                      albumName: 'Album',
                      filePath: total.track.key,
                      scannedAt: DateTime.utc(2026),
                    ),
                  ),
                ),
          ],
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Reduced motion: no auto-advance, so the story waits.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return playback;
}

const _phone = Size(390, 2200);
const _computer = Size(1400, 1600);

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  for (final (mornye, desktop) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    final where = '${mornye ? 'Mornye' : 'Material'}, computer: $desktop';

    testWidgets('a top song plays with the listed songs after it ($where)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      final playback = await _pump(
        tester,
        const ListeningStatisticsScreen(),
        mornye: mornye,
        size: desktop ? _computer : _phone,
      );
      // A Material computer has columns for them.
      expect(
        find.text(desktop && !mornye ? '8 plays' : 'Artist b · 8 plays'),
        findsOneWidget,
      );
      await tester.tap(find.text('Song b'));
      expect(playback.played.single.$1, ['Song a', 'Song b', 'Song d']);
      expect(playback.played.single.$2, 1);

      // Its file is gone: the row stays, without a tap.
      await tester.tap(find.text('Song c'));
      expect(playback.played, hasLength(1));

      await tester.tap(find.text('Play'));
      expect(playback.played.last.$2, 0);
      expect(tester.takeException(), isNull);
      debugDesktopPlatformOverride = null;
    });

    testWidgets('the shown top songs save as a playlist ($where)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      final requested = <String>[];
      await _pump(
        tester,
        const ListeningStatisticsScreen(),
        mornye: mornye,
        size: desktop ? _computer : _phone,
        requested: requested,
      );
      await tester.tap(
        mornye
            ? find.text('Save as playlist')
            : findByTooltip('Save as playlist'),
      );
      await tester.pumpAndSettle();
      expect(requested, hasLength(3));
      expect(tester.takeException(), isNull);
      debugDesktopPlatformOverride = null;
    });

    testWidgets('the last Rewind slide plays and saves its songs ($where)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      final requested = <String>[];
      final playback = await _pump(
        tester,
        const ListeningRewindScreen(period: ListeningRewindPeriod.weeks),
        mornye: mornye,
        size: desktop ? _computer : const Size(390, 844),
        requested: requested,
      );
      Finder action(String label) =>
          mornye && desktop ? find.text(label) : findByTooltip(label);
      expect(action('Play'), findsNothing);
      await _toLastPage(tester);
      await tester.tap(action('Play'));
      expect(playback.played.single.$1, ['Song a', 'Song b', 'Song d']);
      await tester.tap(action('Save as playlist'));
      await tester.pumpAndSettle();
      expect(requested, hasLength(3));
      expect(tester.takeException(), isNull);
      debugDesktopPlatformOverride = null;
    });
  }

  testWidgets('without one Library song there is nothing to play or save', (
    tester,
  ) async {
    final playback = await _pump(
      tester,
      const ListeningStatisticsScreen(),
      mornye: false,
      size: _phone,
      inLibrary: false,
    );
    expect(find.text('Play'), findsNothing);
    expect(findByTooltip('Save as playlist'), findsNothing);
    await tester.tap(find.text('Song a'));
    expect(playback.played, isEmpty);

    // An artist the Library does not have says so.
    await tester.tap(find.text('Artist a'));
    await tester.pumpAndSettle();
    expect(find.text('Artist information not available'), findsOneWidget);
  });

  testWidgets('a remote reaches the buttons before it turns the slide', (
    tester,
  ) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    final playback = await _pump(
      tester,
      const ListeningRewindScreen(period: ListeningRewindPeriod.weeks),
      mornye: false,
      size: const Size(960, 540),
    );
    await _toLastPage(tester);
    Focus.of(tester.element(find.text('Share'))).requestFocus();
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('Share'), findsOneWidget);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(playback.played, hasLength(1));
    expect(find.text('Share'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    // Only the last page has the buttons.
    expect(find.text('Share'), findsNothing);
  });
}
