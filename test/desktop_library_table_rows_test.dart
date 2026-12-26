import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';

import 'support/library_playback_recorder.dart';
import 'support/library_widget.dart';
import 'support/tooltip_finder.dart';

/// Loaded Library rows: ten pages of the Library's 300.
const _songCount = 3000;

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(
    defaultLibraryView: 'all',
    historyFilterMode: 'all',
    historyViewMode: 'list',
    listeningStatisticsEnabled: false,
  );
}

/// No song in memory, so every Library row comes from the database pages.
class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState(totalCount: _songCount);

  /// What a finished download does: the Library index moves on.
  void reloadIndex() => state = DownloadHistoryState(
    totalCount: _songCount,
    loadedIndexVersion: state.loadedIndexVersion + 1,
  );
}

/// Titles the database reports instead of `Song <n>`.
final _renamed = <int, String>{};

const _songColumns = [
  'queue_source',
  'id',
  'track_name',
  'artist_name',
  'album_name',
  'file_path',
  'service',
  'downloaded_at',
  'quality',
  'bit_depth',
  'sample_rate',
  'format',
  'duration',
];

List<Object?> _songRow(int index) => [
  'downloaded',
  'song-$index',
  _renamed[index] ?? 'Song $index',
  'Artist ${index % 40}',
  'Album ${index % 250}',
  '/music/song-$index.flac',
  'example-provider',
  DateTime.utc(2026, 1, 1).toIso8601String(),
  'FLAC 24-bit/96kHz',
  24,
  96000,
  'flac',
  200,
];

/// The rows of [after] that are not carried over from [before].
int _rebuiltRows(List<TrackTableRow> before, List<TrackTableRow> after) {
  final kept = Set<TrackTableRow>.identity()..addAll(before);
  return after.where((row) => !kept.contains(row)).length;
}

List<TrackTableRow> _tableRows(WidgetTester tester) =>
    tester.widget<SliverTrackTable>(find.byType(SliverTrackTable)).rows;

/// Pumps frames, letting real IO run for the one-time database open.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _shiftClick(WidgetTester tester, Finder finder) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.tap(finder);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await _settle(tester);
}

void main() {
  setUp(_renamed.clear);
  setUpLibraryWidget(
    query: (sql, values) {
      if (sql.contains('AS all_count')) {
        return {
          'columns': ['all_count', 'album_count', 'single_count'],
          'rows': [
            [_songCount, 0, 0],
          ],
        };
      }
      if (sql.contains('queue_source') && sql.contains('LIMIT ?')) {
        final limit = values[values.length - 2] as int;
        final offset = values.last as int;
        return {
          'columns': _songColumns,
          'rows': [
            for (var i = offset; i < offset + limit && i < _songCount; i++)
              _songRow(i),
          ],
        };
      }
      return null;
    },
  );

  group('desktop Library Songs table', () {
    late _History history;
    late LibraryPlaybackRecorder playback;
    late ValueNotifier<ThemeMode> themeMode;
    late StreamController<MediaItem?> nowPlaying;

    Future<void> pumpLibrary(WidgetTester tester) async {
      debugDesktopPlatformOverride = true;
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      themeMode = ValueNotifier(ThemeMode.light);
      addTearDown(themeMode.dispose);
      nowPlaying = StreamController<MediaItem?>();
      addTearDown(nowPlaying.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            playbackProvider.overrideWith(
              () => playback = LibraryPlaybackRecorder(),
            ),
            downloadHistoryProvider.overrideWith(() => history = _History()),
            ...librarySources(),
            downloadQueueLookupProvider.overrideWithValue(
              DownloadQueueLookup.fromItems(const []),
            ),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => nowPlaying.stream,
            ),
          ],
          child: ValueListenableBuilder(
            valueListenable: themeMode,
            builder: (context, mode, _) => MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: mode,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: QueueTab()),
            ),
          ),
        ),
      );
      await _settle(tester);
    }

    ScrollPosition songsPosition(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .ancestor(
                of: find.byType(SliverTrackTable),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    /// Scrolls the table near its end, one page per scroll, until [count]
    /// rows are loaded.
    Future<void> loadRows(WidgetTester tester, int count) async {
      for (var page = 0; page < 20; page++) {
        if (_tableRows(tester).length >= count) return;
        final position = songsPosition(tester);
        position.jumpTo(position.maxScrollExtent * 0.8);
        await _settle(tester);
      }
      fail('loaded ${_tableRows(tester).length} of $count rows');
    }

    /// Shows the last loaded row once every page is in.
    Future<void> scrollToEnd(WidgetTester tester) async {
      final position = songsPosition(tester);
      // The list estimates its extent, so the end moves as rows lay out.
      for (var i = 0; i < 8; i++) {
        if (position.pixels >= position.maxScrollExtent) break;
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
      }
      await _settle(tester);
    }

    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(QueueTab)));

    testWidgets('a click, a resize and playback keep every loaded row', (
      tester,
    ) async {
      await pumpLibrary(tester);
      int built(List<TrackTableRow> rows) =>
          rows is TrackTableRows ? rows.materializedCount : rows.length;
      final firstPage = _tableRows(tester);
      expect(built(firstPage), inInclusiveRange(1, 64));
      await loadRows(tester, _songCount);
      await scrollToEnd(tester);
      final rows = _tableRows(tester);
      expect(rows, hasLength(_songCount));
      expect(built(rows), inInclusiveRange(1, 100));
      expect(rows.last.quality, '24-bit');

      final last = find.text('Song ${_songCount - 1}');
      await _shiftClick(tester, last);
      final table = tester.widget<SliverTrackTable>(
        find.byType(SliverTrackTable),
      );
      expect(table.selectedIds, {'dl_song-${_songCount - 1}'});
      expect(_rebuiltRows(rows, table.rows), 0);
      expect(table.rows, same(rows));

      tester.view.physicalSize = const Size(1440, 900);
      await _settle(tester);
      expect(_rebuiltRows(rows, _tableRows(tester)), 0);
      expect(last, findsOneWidget);

      // The playing song marks its own row.
      expect(find.byType(NowPlayingIndicator), findsNothing);
      nowPlaying.add(
        MediaItem(
          id: 'song-${_songCount - 2}',
          title: 'Song ${_songCount - 2}',
          extras: {'source': '/music/song-${_songCount - 2}.flac'},
        ),
      );
      await _settle(tester);
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Song ${_songCount - 2}'),
            matching: find.byType(InkWell),
          ),
          matching: find.byType(NowPlayingIndicator),
        ),
        findsOneWidget,
      );
      expect(find.byType(NowPlayingIndicator), findsOneWidget);
      expect(_tableRows(tester), same(rows));
    });

    testWidgets('a new page builds only its own rows; a reload shows the '
        'changed songs', (tester) async {
      await pumpLibrary(tester);
      final first = _tableRows(tester).first;
      await loadRows(tester, _songCount - 300);
      final beforePage = _tableRows(tester);
      expect(beforePage, hasLength(_songCount - 300));
      await loadRows(tester, _songCount);
      expect(_rebuiltRows(beforePage, _tableRows(tester)), 300);

      // A button retained from the first page plays the full list.
      final beforeReload = _tableRows(tester);
      expect(beforeReload.first, same(first));
      songsPosition(tester).jumpTo(0);
      await _settle(tester);
      final l10n = AppLocalizations.of(tester.element(find.byType(QueueTab)));
      await tester.tap(
        findByTooltip(l10n.a11yPlayTrackByArtist('Song 1', 'Artist 1')),
      );
      await _settle(tester);
      expect(playback.paths, ['/music/song-1.flac']);
      expect(playback.queues.single, hasLength(_songCount));
      expect(playback.queues.single.last, '/music/song-2999.flac');
      expect(playback.starts.single, 1);

      // A finished download reloads the first page with the changed song.
      _renamed[0] = 'Renamed';
      history.reloadIndex();
      await _settle(tester);
      songsPosition(tester).jumpTo(0);
      await _settle(tester);
      final reloaded = _tableRows(tester);
      expect(_rebuiltRows(beforeReload, reloaded), reloaded.length);
      expect(reloaded.first.title, 'Renamed');
      expect(find.text('Renamed'), findsOneWidget);
      expect(find.text('Song 0'), findsNothing);
      expect(find.text('Song 1'), findsOneWidget);
    });

    testWidgets('the quality label setting and the theme rebuild every row', (
      tester,
    ) async {
      await pumpLibrary(tester);
      await loadRows(tester, _songCount);
      final rows = _tableRows(tester);
      expect(find.text('24-bit'), findsWidgets);

      container(tester)
          .read(settingsProvider.notifier)
          .setLibraryQualityLabelMode(AppSettings.libraryQualityLabelBitDepth);
      await _settle(tester);
      final relabeled = _tableRows(tester);
      expect(_rebuiltRows(rows, relabeled), _songCount);
      expect(relabeled.map((row) => row.quality).toSet(), {'24-bit/96 kHz'});
      expect(find.text('24-bit/96 kHz'), findsWidgets);
      expect(find.text('24-bit'), findsNothing);

      themeMode.value = ThemeMode.dark;
      await _settle(tester);
      expect(_rebuiltRows(relabeled, _tableRows(tester)), _songCount);
    });

    testWidgets('a scroll rebuilds the tab once for each new page', (
      tester,
    ) async {
      await pumpLibrary(tester);
      await loadRows(tester, 600);
      final tab = tester.element(find.byType(QueueTab));
      var rebuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (identical(element, tab)) rebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await loadRows(tester, 900);
      debugOnRebuildDirtyWidget = null;
      expect(_tableRows(tester), hasLength(900));
      expect(rebuilds, 1);
    });

    testWidgets('a batch of downloads leaves a long list alone for a while', (
      tester,
    ) async {
      await pumpLibrary(tester);
      await loadRows(tester, 900);
      void batch({required bool runs}) =>
          container(tester)
              .read(downloadQueueProvider.notifier)
              // ignore: invalid_use_of_protected_member
              .state = DownloadQueueState(
            isProcessing: runs,
          );
      batch(runs: true);
      await _settle(tester);
      _renamed[0] = 'First';
      history.reloadIndex();
      await _settle(tester);
      expect(_tableRows(tester).first.title, 'First');
      _renamed[0] = 'Second';
      history.reloadIndex();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_tableRows(tester).first.title, 'First');
      batch(runs: false);
      await _settle(tester);
      expect(_tableRows(tester).first.title, 'Second');
    });
  });
}
