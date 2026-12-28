import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics/desk/listening_desk_page.dart';
import 'package:mornye/screens/listening_statistics/mornye/mornye_listening_page.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'fixed_settings.dart';
import 'listening_year.dart';

/// Names as long as real ones, on the keys of [listeningYear]'s songs.
const listeningTitles = [
  'Harbour Lights',
  'Glass Garden',
  'Slow Tide',
  'Paper Planets',
  'Copper Sky',
  'Night Ferry',
  'Winter Atlas',
  'Lanterns Over the River',
  'Second Sun',
  'Quiet Machines',
  'Saltwater',
  'Marble Steps',
  'Low Orbit',
  'Fever Dream Radio',
  'Northbound',
  'Velvet Static',
  'Open Windows',
  'The Long Way Home',
];

/// [listeningYear] with titles that read like a real record.
List<Map<String, Object?>> listeningDeskYear({
  List<String> covers = const [],
}) => [
  for (final row in listeningYear(covers: covers))
    {
      ...row,
      'title':
          listeningTitles[int.parse(
            RegExp(r'\d+').stringMatch(row['track_key']! as String)!,
          )],
    },
];

/// What the app's reader makes of [rows], without a database.
ListeningSpans listeningSpansOf(
  List<Map<String, Object?>> rows,
  ListeningWindow window,
) {
  final chart = listeningChartOf(rows, window);
  final cells = List.generate(window.bars, (_) => <ListeningCell>[]);
  final previous = window.step(-1);
  final range = window.before(listeningToday);
  final before = List.filled(window.bars, 0);
  for (final row in rows) {
    final day = DateTime.parse(row['day']! as String);
    if (window.contains(day)) {
      cells[window.barOf(day)].add((
        key: row['track_key']! as String,
        artist: row['artist']! as String,
        milliseconds: row['milliseconds']! as int,
        plays: row['plays']! as int,
      ));
    } else if (!day.isBefore(range.start) && day.isBefore(range.end)) {
      before[previous.barOf(day)] += row['milliseconds']! as int;
    }
  }
  return ListeningSpans(
    chart: chart,
    cells: cells,
    before: chart.beforeMilliseconds == null ? null : before,
  );
}

/// Records what the page asks the player for.
class FakePlayback extends PlaybackController {
  final played = <({List<String> titles, int start})>[];

  @override
  Future<void> playMediaQueue(
    Iterable<PlayableMedia> queue, {
    required int startIndex,
    required String externalPath,
  }) async => played.add((
    titles: [for (final song in queue) song.title],
    start: startIndex,
  ));
}

UnifiedLibraryItem listeningItem(ListeningTrack track) =>
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: track.key,
        trackName: track.title,
        artistName: track.artist,
        albumName: track.album,
        coverPath: track.artwork,
        filePath: track.key,
        scannedAt: DateTime.utc(2026),
      ),
    );

/// Everything the page reads, from [rows] instead of the app's record.
List<Override> listeningDeskOverrides(
  List<Map<String, Object?>> rows, {
  bool recording = true,
  Set<String> missing = const {},
  List<ListeningRewindPeriod>? periods,
  List<String> rewindCovers = const [],
  Duration wait = Duration.zero,
  bool Function()? fails,
}) => [
  settingsProvider.overrideWith(
    () => FixedSettingsNotifier(
      AppSettings(listeningStatisticsEnabled: recording),
    ),
  ),
  listeningChartProvider.overrideWith(
    (ref, window) async => listeningChartOf(rows, window),
  ),
  listeningSpansProvider.overrideWith((ref, window) async {
    ref.watch(listeningChartProvider(window));
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    if (fails?.call() ?? false) throw StateError('closed');
    return listeningSpansOf(rows, window);
  }),
  listeningRewindPeriodsProvider.overrideWith(
    (ref) async =>
        periods ??
        (rows.isEmpty ? const [] : ListeningRewindPeriod.values.toList()),
  ),
  listeningRewindCoversProvider.overrideWith(
    (ref, period) async => rewindCovers,
  ),
  shownSongsInLibraryProvider.overrideWith(
    (ref, shown) async => [
      for (final total in shown.totals)
        if (!missing.contains(total.track.key))
          (track: total.track, item: listeningItem(total.track)),
    ],
  ),
];

/// Shows the statistics screen alone in a window of [size].
Future<void> pumpListeningDesk(
  WidgetTester tester, {
  required List<Map<String, Object?>> rows,
  Size size = const Size(1100, 800),
  ThemeData? theme,
  Locale locale = const Locale('en'),
  double text = 1,
  bool still = false,
  bool rtl = false,
  bool desktop = true,
  bool settle = true,
  bool recording = true,
  List<Override> overrides = const [],
  Duration wait = Duration.zero,
  bool Function()? fails,
  List<ListeningRewindPeriod>? periods,
  Widget home = const ListeningStatisticsScreen(),
}) async {
  debugDesktopPlatformOverride = desktop;
  ListeningDeskPage.debugNow = () => listeningToday;
  MornyeListeningPage.debugNow = () => listeningToday;
  addTearDown(() {
    debugDesktopPlatformOverride = null;
    ListeningDeskPage.debugNow = DateTime.now;
    MornyeListeningPage.debugNow = DateTime.now;
  });
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...listeningDeskOverrides(
          rows,
          recording: recording,
          wait: wait,
          fails: fails,
          periods: periods,
        ),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream<MediaItem?>.value(null),
        ),
        ...overrides,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme ?? AppTheme.light(),
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(text),
            disableAnimations: still,
          ),
          child: rtl
              ? Directionality(textDirection: TextDirection.rtl, child: child!)
              : child!,
        ),
        home: home,
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}
