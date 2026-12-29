import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/podcasts/podcast_downloads_screen.dart';
import 'package:mornye/screens/podcasts/podcast_list_screens.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/desktop/desktop_download_row.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_details.dart';
import 'package:mornye/widgets/podcasts/show_episodes.dart' show ShowEpisodeRow;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

const _feedUrl = 'https://example.com/feeds/show.xml';

final _show = PodcastShow(
  id: podcastShowId(_feedUrl),
  feedUrl: _feedUrl,
  title: 'Show 1',
  author: 'Host 1',
  subscribedAt: DateTime(2026),
);

PodcastEpisode _episode(int n) => PodcastEpisode(
  id: podcastEpisodeId(_show.id, 'guid-$n'),
  showId: _show.id,
  guid: 'guid-$n',
  title: 'Episode $n',
  audioUrl: 'https://example.com/audio/$n.mp3',
  published: DateTime.utc(2026, 1, n),
  duration: const Duration(minutes: 30),
  sizeBytes: 2 * 1024 * 1024,
);

PodcastEpisodeView _view(int n, {bool isNew = false, Duration? position}) {
  final episode = _episode(n);
  return PodcastEpisodeView(
    episode: episode,
    show: _show,
    isNew: isNew,
    progress: position == null
        ? null
        : MediaProgress(
            mediaId: episode.id,
            kind: MediaKind.episode,
            collectionId: _show.id,
            position: position,
            duration: const Duration(minutes: 30),
            finished: false,
            updatedAt: DateTime(2026, 2),
          ),
  );
}

class _Podcasts extends PodcastsNotifier {
  @override
  PodcastsState build() => PodcastsState(
    isLoaded: true,
    shows: [PodcastShowSummary(show: _show, episodes: 3)],
  );

  @override
  Future<void> markShowSeen(String showId) async {}
}

class _Actions extends PodcastActions {
  _Actions(super.ref);

  final downloads = <String>[];

  @override
  Future<void> download(PodcastEpisode episode) async =>
      downloads.add(episode.id);
}

final _views = [
  _view(3, isNew: true),
  _view(2, position: const Duration(minutes: 10)),
  _view(1),
];

_Actions? _actions;

List<Override> _overrides({
  List<PodcastDownloadEntry> entries = const [],
  bool sizeKnown = true,
}) => [
  settingsProvider.overrideWith(
    () => FixedSettingsNotifier(const AppSettings(localLibraryEnabled: false)),
  ),
  playerUiEnabledProvider.overrideWithValue(true),
  currentMediaItemProvider.overrideWithBuild(
    (ref, notifier) => Stream<MediaItem?>.value(null),
  ),
  playbackStateProvider.overrideWith((_) => Stream.value(PlaybackState())),
  podcastsProvider.overrideWith(_Podcasts.new),
  podcastEpisodesProvider.overrideWith((ref, showId) async => _views),
  podcastDownloadStateProvider.overrideWith(
    (ref, id) => PodcastDownloadState.none,
  ),
  podcastActionsProvider.overrideWith((ref) => _actions = _Actions(ref)),
  podcastDownloadEntriesProvider.overrideWith((ref) async => entries),
  podcastDownloadsSizeProvider.overrideWith(
    (ref) => sizeKnown ? 0 : Completer<int>().future,
  ),
  podcastChartProvider.overrideWith(
    (ref, genre) async => const [
      PodcastSearchResult(
        title: 'Popular 1',
        author: 'Host',
        feedUrl: 'https://example.com/feeds/p1.xml',
      ),
    ],
  ),
  podcastEpisodeChaptersProvider.overrideWith(
    (ref, episode) async => const [
      MediaChapter(title: 'Opening', start: Duration.zero),
    ],
  ),
];

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  bool mornye = true,
  List<PodcastDownloadEntry> entries = const [],
  bool sizeKnown = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(entries: entries, sizeKnown: sizeKnown),
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _rowOf(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(DesktopMediaRow));

void main() {
  group('Mornye computer', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() => debugDesktopPlatformOverride = null);

    testWidgets('episodes are compact rows with no card', (tester) async {
      await _pump(tester, const PodcastShowScreen(feedUrl: _feedUrl));

      expect(find.byType(TrackCard), findsNothing);
      expect(find.byType(DesktopMediaRow), findsNWidgets(3));
      expect(
        tester.getSize(_rowOf('Episode 1')).height,
        DesktopMediaRowLayout.height,
      );
      expect(tester.widget<Text>(find.text('Episode 1')).style?.fontSize, 13);
      // A new episode shows a dot; a started one its time left.
      expect(
        find.descendant(
          of: _rowOf('Episode 3'),
          matching: find.byType(DesktopMediaDot),
        ),
        findsOne,
      );
      expect(find.text('20 min left'), findsOne);
      expect(find.byType(DesktopMediaProgress), findsOne);
    });

    testWidgets('Download shows on hover and More opens the menu', (
      tester,
    ) async {
      await _pump(tester, const PodcastShowScreen(feedUrl: _feedUrl));
      final download = find.descendant(
        of: _rowOf('Episode 1'),
        matching: find.byType(DesktopGlyphButton),
      );
      expect(download, findsNothing);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Episode 1')));
      await tester.pump();
      expect(download, findsOne);
      await tester.tap(download);
      await tester.pump();
      expect(_actions!.downloads, [_episode(1).id]);

      await tester.tap(
        find.descendant(
          of: _rowOf('Episode 1'),
          matching: findByTooltip('Show menu'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mark as played'), findsOne);
    });

    testWidgets('downloads use the Downloads page rows', (tester) async {
      await _pump(
        tester,
        const PodcastDownloadsScreen(),
        entries: [
          PodcastDownloadEntry(
            view: _view(1),
            downloading: false,
            bytes: 1024 * 1024,
          ),
        ],
      );
      expect(find.byType(DesktopDownloadRow), findsOne);
      expect(find.byType(TrackCard), findsNothing);
    });

    testWidgets('the total of the downloads comes with their rows', (
      tester,
    ) async {
      await _pump(
        tester,
        const PodcastDownloadsScreen(),
        entries: [
          PodcastDownloadEntry(
            view: _view(1),
            downloading: false,
            bytes: 1024 * 1024,
          ),
        ],
        sizeKnown: false,
      );
      expect(find.textContaining('1.0 MB'), findsNWidgets(2));
    });

    testWidgets('an empty downloads page is a gray line', (tester) async {
      await _pump(tester, const PodcastDownloadsScreen());
      expect(find.byType(EmptyState), findsNothing);
      expect(find.byType(NetworkDesktopNote), findsOne);
    });

    testWidgets('a chart is a ranked list', (tester) async {
      await _pump(tester, const PodcastChartScreen());
      expect(find.byType(DesktopRankRow), findsOne);
      expect(find.text('1'), findsOne);
    });

    testWidgets('details set facts and chapters without groups', (
      tester,
    ) async {
      await _pump(
        tester,
        Scaffold(body: PodcastEpisodeDetails(view: _view(1))),
      );
      expect(find.byType(SettingsGroup), findsNothing);
      expect(find.text('Opening'), findsOne);
      expect(find.byType(DesktopMediaRow), findsOne);
    });
  });

  testWidgets('a Material phone holds the chapter rows while they load, '
      'then dissolves them in', (tester) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reading = Completer<List<MediaChapter>>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          podcastEpisodeChaptersProvider.overrideWith(
            (ref, episode) => reading.future,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PodcastEpisodeDetails(view: _view(1))),
        ),
      ),
    );
    await tester.pump();
    // The loaded rows' heading and box, not loose bars.
    expect(find.text('Chapters'), findsOneWidget);
    final skeletons = find.byType(SkeletonBox);
    expect(skeletons, findsNWidgets(6));
    expect(
      find.ancestor(of: skeletons.first, matching: find.byType(SettingsGroup)),
      findsOneWidget,
    );
    reading.complete(const [
      MediaChapter(title: 'Opening', start: Duration.zero),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // Mid-dissolve both are there; then only the chapters stay.
    expect(find.text('Opening'), findsOneWidget);
    expect(find.byType(SkeletonBox), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.byType(SkeletonBox), findsNothing);
    expect(find.text('Chapters'), findsOneWidget);
  });

  testWidgets('a phone keeps its cards', (tester) async {
    await _pump(tester, const PodcastShowScreen(feedUrl: _feedUrl));
    expect(find.byType(TrackCard), findsNWidgets(3));
    expect(find.byType(DesktopMediaRow), findsNothing);
  });

  testWidgets('Material on a computer has rows of its own', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(
      tester,
      const PodcastShowScreen(feedUrl: _feedUrl),
      mornye: false,
    );
    expect(find.byType(ShowEpisodeRow), findsNWidgets(3));
    expect(find.byType(TrackCard), findsNothing);
    expect(find.byType(DesktopMediaRow), findsNothing);
  });
}
