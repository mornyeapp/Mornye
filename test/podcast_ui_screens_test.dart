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
import 'package:mornye/screens/podcasts/podcast_list_screens.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/audio_quality_badges.dart' show ExplicitCutMark;
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/desktop/desktop_row_grid.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_row.dart'
    show PodcastEpisodeGridCell, PodcastEpisodeRow;
import 'package:mornye/widgets/podcasts/podcast_shelves.dart';
import 'package:mornye/widgets/podcasts/podcasts_view.dart';
import 'package:mornye/widgets/podcasts/show_placeholder.dart';
import 'package:mornye/widgets/radio/media_wall.dart';
import 'package:mornye/widgets/spoken/spoken_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart' show backButton, openSurfaces;
import 'support/tooltip_finder.dart';

String _feed(int n) => 'https://example.com/feeds/show-$n.xml';

PodcastShow _show(int n, {bool followed = true}) => PodcastShow(
  id: podcastShowId(_feed(n)),
  feedUrl: _feed(n),
  title: 'Show $n',
  author: 'Host $n',
  description: '<p>About show $n.</p>',
  categories: const ['Science'],
  subscribedAt: followed ? DateTime(2026) : null,
);

PodcastEpisode _episode(PodcastShow show, int n, {bool explicit = false}) =>
    PodcastEpisode(
      id: podcastEpisodeId(show.id, 'guid-$n'),
      showId: show.id,
      guid: 'guid-$n',
      title: 'Episode $n',
      audioUrl: 'https://example.com/audio/$n.mp3',
      published: DateTime.utc(2026, 1, n),
      duration: const Duration(minutes: 30),
      explicit: explicit,
    );

PodcastEpisodeView _view(
  PodcastShow show,
  int n, {
  bool isNew = false,
  Duration? position,
  bool finished = false,
  DateTime? updatedAt,
  bool explicit = false,
}) {
  final episode = _episode(show, n, explicit: explicit);
  return PodcastEpisodeView(
    episode: episode,
    show: show,
    isNew: isNew,
    progress: position == null && !finished
        ? null
        : MediaProgress(
            mediaId: episode.id,
            kind: MediaKind.episode,
            collectionId: show.id,
            position: position ?? Duration.zero,
            duration: const Duration(minutes: 30),
            finished: finished,
            updatedAt: updatedAt ?? DateTime(2026, 2),
          ),
  );
}

class _Podcasts extends PodcastsNotifier {
  _Podcasts(this.initial);

  final PodcastsState initial;
  final followed = <String>[];
  final unfollowed = <String>[];
  final seen = <String>[];
  final failures = <String, PodcastFeedException>{};

  @override
  PodcastsState build() => initial;

  @override
  Future<PodcastShow> followFeed(PodcastFeed feed) async {
    followed.add(feed.show.feedUrl);
    final show = PodcastShow(
      id: feed.show.id,
      feedUrl: feed.show.feedUrl,
      title: feed.show.title,
      author: feed.show.author,
      subscribedAt: DateTime(2026),
    );
    state = state.copyWith(
      shows: [
        ...state.shows,
        PodcastShowSummary(show: show, episodes: feed.episodes.length),
      ],
    );
    return show;
  }

  @override
  Future<void> unfollow(String showId) async {
    unfollowed.add(showId);
    state = state.copyWith(
      shows: [
        for (final summary in state.shows)
          if (summary.id != showId) summary,
      ],
    );
  }

  @override
  Future<void> markShowSeen(String showId) async => seen.add(showId);

  @override
  Future<PodcastRefreshResult> refreshAll() async =>
      PodcastRefreshResult(failures: failures);

  @override
  Future<List<PodcastEpisode>> refresh(String showId) async => const [];
}

class _Player extends PodcastEpisodePlayer {
  _Player(super.ref);

  final plays = <(List<String>, int)>[];

  @override
  Future<void> play(List<PodcastEpisodeView> views, int index) async =>
      plays.add(([for (final view in views) view.id], index));
}

class _World {
  _World({
    this.state = const PodcastsState(isLoaded: true),
    this.episodes = const {},
    this.inProgress = const [],
    this.latest = const [],
    this.chart = const [],
    this.categoryCharts = const {},
    this.preview,
    this.previewError,
    this.wait = Duration.zero,
  });

  final PodcastsState state;
  final Map<String, List<PodcastEpisodeView>> episodes;
  final List<PodcastEpisodeView> inProgress;
  final List<PodcastEpisodeView> latest;
  final List<PodcastSearchResult> chart;

  /// How long the started episodes and a feed take to come.
  final Duration wait;

  /// The charts of single categories, by the directory's genre id.
  final Map<String, List<PodcastSearchResult>> categoryCharts;

  /// The genres whose chart the page asked for, in order.
  final askedCharts = <String?>[];
  final PodcastFeed? preview;
  final Object? previewError;

  late final podcasts = _Podcasts(state);
  _Player? player;
  int previewReads = 0;
  int episodeReads = 0;

  List<Override> get overrides => [
    settingsProvider.overrideWith(
      () =>
          FixedSettingsNotifier(const AppSettings(localLibraryEnabled: false)),
    ),
    playerUiEnabledProvider.overrideWithValue(true),
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => Stream<MediaItem?>.value(null),
    ),
    playbackStateProvider.overrideWith((_) => Stream.value(PlaybackState())),
    podcastsProvider.overrideWith(() => podcasts),
    podcastEpisodesProvider.overrideWith((ref, showId) async {
      episodeReads++;
      return episodes[showId] ?? const [];
    }),
    podcastInProgressProvider.overrideWith((ref) async {
      if (inProgress.isNotEmpty && wait > Duration.zero) {
        await Future<void>.delayed(wait);
      }
      return inProgress;
    }),
    podcastLatestProvider.overrideWith((ref) async => latest),
    podcastChartProvider.overrideWith((ref, genre) async {
      askedCharts.add(genre);
      return genre == null ? chart : categoryCharts[genre] ?? const [];
    }),
    podcastSearchProvider.overrideWith((ref, term) async => const []),
    podcastPreviewProvider.overrideWith((ref, url) async {
      previewReads++;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      if (previewError case final error?) throw error;
      return preview!;
    }),
    podcastPreviewEpisodesProvider.overrideWith(
      (ref, url) async => [
        for (final episode in preview?.episodes ?? const <PodcastEpisode>[])
          PodcastEpisodeView(episode: episode, show: preview!.show),
      ],
    ),
    podcastDownloadStateProvider.overrideWith(
      (ref, id) => PodcastDownloadState.none,
    ),
    podcastEpisodePlayerProvider.overrideWith((ref) => player = _Player(ref)),
  ];
}

/// A phone wide enough for Play and Follow side by side in the test font,
/// whose labels are wider than any real font's.
const _showPhone = Size(480, 844);

Future<void> _pump(
  WidgetTester tester,
  _World world, {
  required bool mornye,
  required Widget home,
  Size size = const Size(390, 844),
  bool settle = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: world.overrides,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

/// Long enough for a [_World.wait] and the fade after it.
Future<void> _arrive(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Widget _mainView() => const Scaffold(body: PodcastsView());

Widget _showPage(int n) => PodcastShowScreen(feedUrl: _feed(n));

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text).first).dy;

/// The show page's Play: a button with [label], which Material sets on the
/// corner of the cover as a glyph.
Finder _play(String label, {required bool mornye}) => mornye
    ? find.text(label)
    : find.byWidgetPredicate(
        (widget) => widget is HeroMainButton && widget.label == label,
      );

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(findByTooltip('Show menu').last);
  await tester.pumpAndSettle();
}

void main() {
  test('podcast episode and show URIs open as links in podcast search', () {
    const id = '1234567890abcdefghijkl';
    expect(looksLikeFeedLink('spotify:episode:$id'), isTrue);
    expect(looksLikeFeedLink('spotify:show:$id'), isTrue);
    expect(looksLikeFeedLink('spotify:track:$id'), isFalse);
  });

  for (final mornye in [false, true]) {
    group(mornye ? 'Mornye' : 'Material', () {
      testWidgets('an empty main view starts with the popular shows', (
        tester,
      ) async {
        await _pump(tester, _World(), mornye: mornye, home: _mainView());

        expect(find.text('Podcasts'), findsWidgets);
        // A Material phone's search waits behind its button.
        expect(
          find.text('Search shows or paste a feed link'),
          mornye ? findsOneWidget : findsNothing,
        );
        if (!mornye) {
          expect(
            findByTooltip('Search shows or paste a feed link'),
            findsOneWidget,
          );
        }
        // No heading over nothing, and no box that says so.
        expect(find.byType(EmptyState), findsNothing);
        expect(find.text('Your shows'), findsNothing);
        expect(find.text('No shows yet'), findsNothing);
        expect(find.text('Continue listening'), findsNothing);
        expect(find.text('New episodes'), findsNothing);
        expect(find.text('Browse categories'), findsOneWidget);
      });

      testWidgets('categories get shelves, and every one a tile', (
        tester,
      ) async {
        const comedy = PodcastSearchResult(
          title: 'Funny show',
          author: 'Funny host',
          feedUrl: 'https://example.com/feeds/funny.xml',
        );
        const history = PodcastSearchResult(
          title: 'Old show',
          author: 'Old host',
          feedUrl: 'https://example.com/feeds/old.xml',
        );
        final world = _World(
          categoryCharts: const {
            '1303': [comedy],
            '1487': [history],
          },
        );
        await _pump(tester, world, mornye: mornye, home: _mainView());

        // A category with a chart is a shelf, one without takes no room.
        expect(find.text('Funny show'), findsOneWidget);
        expect(find.text('Old show'), findsNothing);
        expect(world.askedCharts, isNot(contains('1487')));

        await tester.scrollUntilVisible(
          find.text('History'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        // Clear of the bottom edge, where the tile is only half on screen.
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -160));
        await tester.pumpAndSettle();
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        expect(world.askedCharts, contains('1487'));
        expect(find.text('Old show'), findsOneWidget);
        expect(find.text('Popular shows'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('followed shows sit on a shelf that opens the whole grid', (
        tester,
      ) async {
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [
              for (var n = 1; n <= 6; n++) PodcastShowSummary(show: _show(n)),
            ],
          ),
        );
        await _pump(tester, world, mornye: mornye, home: _mainView());
        expect(find.text('Show 1'), findsOneWidget);
        // The shelf scrolls sideways, so the last show is not built yet.
        expect(find.text('Show 6'), findsNothing);

        // A Material phone's heading opens it too, with a chevron for
        // Show all.
        expect(find.text('Show all'), findsNothing);
        await tester.tap(find.text('Your shows'));
        await tester.pumpAndSettle();
        expect(find.byType(PodcastShowsScreen), findsOneWidget);
        expect(find.text('Show 6'), findsOneWidget);
      });

      testWidgets('a followed show shows its new count', (tester) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [
              PodcastShowSummary(show: show, episodes: 3, newEpisodes: 2),
            ],
          ),
          episodes: {
            show.id: [_view(show, 2, isNew: true), _view(show, 1)],
          },
          latest: [_view(show, 2, isNew: true)],
          chart: const [
            PodcastSearchResult(
              title: 'Chart show',
              author: 'Chart host',
              feedUrl: 'https://example.com/feeds/chart.xml',
            ),
          ],
        );
        await _pump(tester, world, mornye: mornye, home: _mainView());

        expect(find.text('Show 1'), findsOneWidget);
        expect(find.text('2 new'), findsOneWidget);
        expect(find.bySemanticsLabel('Show 1, 2 new episodes'), findsOneWidget);
        expect(find.text('Chart show'), findsOneWidget);
        expect(find.text('New episodes'), findsOneWidget);
        expect(find.text('Episode 2'), findsOneWidget);

        await tester.tap(find.text('Show 1'));
        await tester.pumpAndSettle();
        expect(find.text('Episode 2'), findsOneWidget);
        // Opening the show clears its new marks, which the page keeps.
        expect(world.podcasts.seen, [show.id]);
        expect(find.textContaining(mornye ? 'New ·' : 'New  '), findsOneWidget);
      });

      testWidgets('the shelves wait for the episodes to go on with', (
        tester,
      ) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 1)],
          ),
          inProgress: [_view(show, 1, position: const Duration(minutes: 10))],
          wait: const Duration(milliseconds: 100),
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: _mainView(),
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Show 1'), findsNothing);
        await _arrive(tester);
        expect(find.text('Show 1'), findsWidgets);
        expect(
          _top(tester, 'Your shows'),
          greaterThan(_top(tester, 'Continue listening')),
        );
      });

      testWidgets('a press on a followed show reads its episodes', (
        tester,
      ) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 1)],
          ),
          episodes: {
            show.id: [_view(show, 1)],
          },
        );
        await _pump(tester, world, mornye: mornye, home: _mainView());
        expect(world.episodeReads, 0);
        final finger = await tester.startGesture(
          tester.getCenter(find.text('Show 1')),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(world.episodeReads, 1);
        await finger.up();
        await tester.pumpAndSettle();
        expect(find.byType(PodcastShowScreen), findsOneWidget);
        expect(world.episodeReads, 1);
      });

      testWidgets('Unfollow and Follow keep the episodes in place', (
        tester,
      ) async {
        final show = _show(1);
        final feed = PodcastFeed(show: show, episodes: [_episode(show, 1)]);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 1)],
          ),
          episodes: {
            show.id: [_view(show, 1)],
          },
          preview: feed,
          wait: const Duration(milliseconds: 100),
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: _showPage(1),
          size: _showPhone,
        );
        await world.podcasts.unfollow(show.id);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(find.text('Episode 1'), findsOneWidget);
        }
        await _arrive(tester);
        await world.podcasts.followFeed(feed);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(find.text('Episode 1'), findsOneWidget);
        }
        await _arrive(tester);
      });

      testWidgets('a show found in a chart opens with what its row said', (
        tester,
      ) async {
        final show = _show(5, followed: false);
        final world = _World(
          chart: [
            PodcastSearchResult(
              title: show.title,
              author: show.author,
              feedUrl: show.feedUrl,
            ),
          ],
          preview: PodcastFeed(show: show, episodes: [_episode(show, 1)]),
          wait: const Duration(seconds: 2),
        );
        await _pump(tester, world, mornye: mornye, home: _mainView());
        await tester.tap(find.text('Show 5').first);
        await _arrive(tester);
        final page = find.byType(PodcastShowScreen);
        for (final text in ['Show 5', 'Host 5']) {
          expect(
            find.descendant(of: page, matching: find.text(text)),
            findsWidgets,
          );
        }
        expect(find.text('Episode 1'), findsNothing);
        await tester.pump(const Duration(seconds: 2));
        await _arrive(tester);
        expect(find.text('Episode 1'), findsOneWidget);
      });

      testWidgets('continue listening resumes the tapped episode', (
        tester,
      ) async {
        final first = _show(1);
        final second = _show(2);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [
              PodcastShowSummary(show: first),
              PodcastShowSummary(show: second),
            ],
          ),
          inProgress: [
            _view(first, 4, position: const Duration(minutes: 10)),
            _view(second, 7, position: const Duration(minutes: 25)),
          ],
        );
        await _pump(tester, world, mornye: mornye, home: _mainView());

        expect(find.text('Continue listening'), findsOneWidget);
        expect(find.textContaining('20 min left'), findsOneWidget);
        expect(find.textContaining('5 min left'), findsOneWidget);

        await tester.tap(find.text('Episode 7'));
        await tester.pump();
        final (queue, index) = world.player!.plays.single;
        expect(queue, [_episode(first, 4).id, _episode(second, 7).id]);
        expect(index, 1);
      });

      testWidgets('a followed show page plays the newest not played', (
        tester,
      ) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 3)],
          ),
          episodes: {
            show.id: [
              _view(show, 3, finished: true),
              _view(show, 2),
              _view(show, 1),
            ],
          },
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: _showPage(1),
          size: _showPhone,
        );

        expect(find.text('Show 1'), findsWidgets);
        expect(find.text('Host 1'), findsOneWidget);
        if (mornye) {
          expect(find.text('3 episodes'), findsOneWidget);
        } else {
          expect(find.text('3'), findsOneWidget);
          expect(find.text('episodes'), findsOneWidget);
        }
        expect(find.text('Following'), findsOneWidget);
        expect(find.textContaining('Played'), findsOneWidget);

        await tester.tap(_play('Play', mornye: mornye));
        await tester.pump();
        expect(world.player!.plays.single.$2, 1);
        expect(world.player!.plays.single.$1[1], _episode(show, 2).id);
      });

      testWidgets('Play resumes the episode in progress', (tester) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 2)],
          ),
          episodes: {
            show.id: [
              _view(show, 2),
              _view(show, 1, position: const Duration(minutes: 3)),
            ],
          },
        );
        await _pump(tester, world, mornye: mornye, home: _showPage(1));

        await tester.tap(_play('Resume', mornye: mornye));
        await tester.pump();
        expect(world.player!.plays.single.$2, 1);
      });

      testWidgets('a previewed show offers Follow, which changes the button', (
        tester,
      ) async {
        final show = _show(5, followed: false);
        final world = _World(
          preview: PodcastFeed(
            show: show,
            episodes: [_episode(show, 2), _episode(show, 1)],
          ),
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: _showPage(5),
          size: _showPhone,
        );

        expect(find.text('Follow'), findsOneWidget);
        expect(find.text('Episode 2'), findsOneWidget);
        // Downloads wait for a follow, and the row says so.
        expect(findByTooltip('Follow the show to download'), findsNWidgets(2));

        await tester.tap(find.text('Follow'));
        await tester.pumpAndSettle();
        expect(world.podcasts.followed, [show.feedUrl]);
        expect(find.text('Following'), findsOneWidget);
        expect(findByTooltip('Follow the show to download'), findsNothing);
      });

      testWidgets('sort and filter rearrange the episodes', (tester) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 3)],
          ),
          episodes: {
            show.id: [
              _view(show, 3),
              _view(show, 2, finished: true),
              _view(show, 1),
            ],
          },
        );
        await _pump(tester, world, mornye: mornye, home: _showPage(1));
        expect(_top(tester, 'Episode 3'), lessThan(_top(tester, 'Episode 1')));

        await _openMenu(tester);
        await tester.tap(find.text('Sort'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Oldest first'));
        await tester.pumpAndSettle();
        expect(_top(tester, 'Episode 1'), lessThan(_top(tester, 'Episode 3')));

        await _openMenu(tester);
        await tester.tap(find.text('Filter'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Not played'));
        await tester.pumpAndSettle();
        expect(find.text('Episode 2'), findsNothing);
        expect(find.text('Episode 1'), findsOneWidget);

        await _openMenu(tester);
        await tester.tap(find.text('Filter'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Downloaded').last);
        await tester.pumpAndSettle();
        expect(
          find.text(
            mornye
                ? 'No downloaded episodes'
                : 'Episodes you download show up here.',
          ),
          findsOneWidget,
        );
      });

      testWidgets('Unfollow drops the filter, which the page no longer '
          'offers', (tester) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 1)],
          ),
          episodes: {
            show.id: [_view(show, 1)],
          },
          preview: PodcastFeed(show: show, episodes: [_episode(show, 1)]),
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: _showPage(1),
          size: _showPhone,
        );
        await _openMenu(tester);
        await tester.tap(find.text('Filter'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Downloaded').last);
        await tester.pumpAndSettle();
        expect(find.text('Episode 1'), findsNothing);
        await tester.tap(find.text('Following'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Unfollow').last);
        await tester.pumpAndSettle();
        expect(find.text('Episode 1'), findsOneWidget);
      });

      testWidgets('episodes a refresh finds are new, then seen too', (
        tester,
      ) async {
        final show = _show(1);
        final episodes = {
          show.id: [_view(show, 1, isNew: true)],
        };
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 1)],
          ),
          episodes: episodes,
        );
        await _pump(tester, world, mornye: mornye, home: _showPage(1));
        expect(world.podcasts.seen, [show.id]);

        episodes[show.id] = [_view(show, 2, isNew: true), _view(show, 1)];
        ProviderScope.containerOf(
          tester.element(find.byType(PodcastShowScreen)),
        ).invalidate(podcastEpisodesProvider);
        await tester.pumpAndSettle();
        expect(find.textContaining(mornye ? 'New' : 'New  '), findsNWidgets(2));
        expect(world.podcasts.seen, [show.id, show.id]);
      });

      testWidgets('a refresh of new episodes says which feeds failed', (
        tester,
      ) async {
        final world = _World(latest: [_view(_show(1), 1)]);
        world.podcasts.failures[_show(1).id] = const PodcastFeedException(
          PodcastFeedError.network,
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: const PodcastLatestScreen(),
        );
        await tester
            .widget<AppRefreshIndicator>(find.byType(AppRefreshIndicator))
            .onRefresh();
        await tester.pump();
        expect(find.text("Couldn't refresh 1 show"), findsOneWidget);
        await tester.pumpAndSettle(const Duration(seconds: 1));
      });

      testWidgets('Add by link opens the show of the link', (tester) async {
        final show = _show(1);
        final world = _World(
          preview: PodcastFeed(show: show, episodes: [_episode(show, 1)]),
        );
        await _pump(tester, world, mornye: mornye, home: _mainView());

        await _openMenu(tester);
        await tester.tap(find.text('Add by link'));
        await tester.pumpAndSettle();
        expect(openSurfaces(), 1);
        if (!mornye) {
          await tester.tap(backButton());
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add by link'));
          await tester.pumpAndSettle();
        }
        await tester.enterText(find.byType(EditableText).last, _feed(1));
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<PodcastShowScreen>(find.byType(PodcastShowScreen)),
          isA<PodcastShowScreen>().having((s) => s.feedUrl, 'link', _feed(1)),
        );
        expect(world.previewReads, 1);
      });

      testWidgets('Unfollow asks first and returns the page to Follow', (
        tester,
      ) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 1)],
          ),
          episodes: {
            show.id: [_view(show, 1)],
          },
          preview: PodcastFeed(show: show, episodes: [_episode(show, 1)]),
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: _showPage(1),
          size: _showPhone,
        );

        await tester.tap(find.text('Following'));
        await tester.pumpAndSettle();
        expect(find.text('Unfollow Show 1?'), findsOneWidget);
        await tester.tap(find.text('Unfollow').last);
        await tester.pumpAndSettle();
        expect(world.podcasts.unfollowed, [show.id]);
        expect(find.text('Follow'), findsOneWidget);
      });

      testWidgets('a show page without a public feed offers its website', (
        tester,
      ) async {
        final world = _World(
          previewError: PodcastShowWithoutFeed(
            'Example show',
            Uri.parse('https://example.org/show'),
          ),
        );
        await _pump(tester, world, mornye: mornye, home: _showPage(9));
        expect(find.text('Example show'), findsOneWidget);
        expect(find.text('Open website'), findsOneWidget);
        expect(find.text('Follow'), findsNothing);
      });

      testWidgets(
        'a linked podcast episode stays first and playable after Follow',
        (tester) async {
          final show = _show(1, followed: false);
          final linked = _episode(show, 1);
          final world = _World(
            preview: PodcastFeed(
              show: show,
              episodes: [_episode(show, 2), linked],
              linkedEpisode: linked,
            ),
            episodes: {
              show.id: [_view(show, 2), _view(show, 1)],
            },
          );
          await _pump(
            tester,
            world,
            mornye: mornye,
            home: const PodcastShowScreen(
              feedUrl: 'https://example.org/episode/1',
            ),
            size: _showPhone,
          );
          for (final followed in [false, true]) {
            if (followed) {
              await tester.tap(find.text('Follow'));
              await tester.pumpAndSettle();
              expect(find.text('Following'), findsOneWidget);
              expect(
                findByTooltip('Follow the show to download'),
                findsNothing,
              );
            }
            expect(
              tester.getTopLeft(find.text('Episode 1')).dy,
              lessThan(tester.getTopLeft(find.text('Episode 2')).dy),
            );
            await tester.tap(_play('Play', mornye: mornye));
            await tester.pump();
            final (queue, index) = world.player!.plays.last;
            expect(queue, [linked.id, _episode(show, 2).id]);
            expect(index, 0);
          }
        },
      );

      testWidgets('a show page resolves to the followed subscription', (
        tester,
      ) async {
        final show = _show(1);
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [PodcastShowSummary(show: show, episodes: 1)],
          ),
          preview: PodcastFeed(show: show, episodes: [_episode(show, 1)]),
          episodes: {
            show.id: [_view(show, 1)],
          },
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: const PodcastShowScreen(feedUrl: 'https://example.org/show'),
          size: _showPhone,
        );
        expect(find.text('Following'), findsOneWidget);
        expect(find.text('Episode 1'), findsOneWidget);
      });

      testWidgets('a feed that cannot be read says why and tries again', (
        tester,
      ) async {
        final world = _World(
          previewError: const PodcastFeedException(PodcastFeedError.notAFeed),
        );
        await _pump(tester, world, mornye: mornye, home: _showPage(9));

        expect(find.text("Couldn't open this show"), findsOneWidget);
        expect(
          find.text("This link doesn't lead to a podcast feed."),
          findsOneWidget,
        );
        final reads = world.previewReads;
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        // Riverpod retries a failed provider by itself; Try again reads now.
        expect(world.previewReads, greaterThan(reads));
      });
    });
  }

  testWidgets('a link in the search field offers to open it', (tester) async {
    await _pump(tester, _World(), mornye: false, home: _mainView());

    await tester.tap(findByTooltip('Search shows or paste a feed link'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'https://example.com/feeds/show-5.xml',
    );
    await tester.pumpAndSettle();
    expect(find.text('Open this feed'), findsOneWidget);

    // Back closes the field and brings the page back.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Open this feed'), findsNothing);
  });

  group('Mornye computer', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() => debugDesktopPlatformOverride = null);

    testWidgets('sets episodes in three rows with a More menu', (tester) async {
      final show = _show(1);
      final world = _World(
        state: PodcastsState(
          isLoaded: true,
          shows: [PodcastShowSummary(show: show, episodes: 4)],
        ),
        inProgress: [
          _view(show, 5, position: const Duration(minutes: 10), explicit: true),
        ],
        latest: [for (var n = 4; n >= 1; n--) _view(show, n, isNew: n == 4)],
      );
      await _pump(
        tester,
        world,
        mornye: true,
        home: _mainView(),
        size: const Size(1000, 1400),
      );
      // The search is a short toolbar field, not a bar across the page.
      final search = tester.getSize(find.byType(AppSearchField));
      expect(search.height, AppSearchField.compactHeight);
      expect(search.width, lessThanOrEqualTo(320));

      expect(find.byType(DesktopRowGrid), findsNWidgets(2));
      expect(find.byType(PodcastEpisodeGridCell), findsNWidgets(5));
      expect(find.textContaining('20 min left'), findsOneWidget);
      // Only the explicit episode ends its title with the mark.
      expect(
        find.descendant(
          of: find.byType(DesktopRowGrid).first,
          matching: find.byType(ExplicitCutMark),
        ),
        findsOneWidget,
      );
      expect(find.byType(ExplicitCutMark), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Episode 5, Explicit')), findsOne);
      // The show sits over each title, as the reference app's grid has it.
      expect(find.text('SHOW 1'), findsNWidgets(5));
      Finder latest(String title) => find.descendant(
        of: find.byType(DesktopRowGrid).last,
        matching: find.text(title),
      );
      // Three rows a column: the fourth episode starts the next one.
      final top = tester.getTopLeft(latest('Episode 4'));
      expect(tester.getTopLeft(latest('Episode 3')).dy, greaterThan(top.dy));
      expect(tester.getTopLeft(latest('Episode 1')).dx, greaterThan(top.dx));

      await tester.tap(
        find
            .descendant(
              of: find.byType(DesktopRowGrid).last,
              matching: findByTooltip('Show menu'),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Mark as played'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(latest('Episode 2'));
      await tester.pump();
      final (queue, index) = world.player!.plays.single;
      expect(queue.length, 4);
      expect(index, 2);
    });
  });

  group('Material wide', () {
    _World world() {
      final show = _show(1);
      return _World(
        state: PodcastsState(
          isLoaded: true,
          shows: [PodcastShowSummary(show: show, episodes: 8)],
        ),
        inProgress: [
          for (var n = 11; n <= 15; n++)
            _view(show, n, position: const Duration(minutes: 10)),
        ],
        latest: [for (var n = 8; n >= 1; n--) _view(show, n, isNew: n > 6)],
      );
    }

    Finder row(String title) => find
        .ancestor(
          of: find.text(title),
          matching: find.byType(PodcastEpisodeRow),
        )
        .first;

    testWidgets('a tablet sets the episode runs in two columns, each list '
        'filling them evenly', (tester) async {
      await _pump(
        tester,
        world(),
        mornye: false,
        home: _mainView(),
        size: const Size(1000, 1400),
      );
      // Four of the five started episodes, six of the eight new ones.
      expect(find.text('Episode 15'), findsNothing);
      expect(find.text('Episode 14'), findsOneWidget);
      expect(find.text('Episode 2'), findsNothing);
      expect(find.text('Episode 3'), findsOneWidget);
      // Down the first column, then the second.
      final first = tester.getRect(row('Episode 8'));
      final second = tester.getRect(row('Episode 7'));
      final fourth = tester.getRect(row('Episode 5'));
      expect(second.left, first.left);
      expect(second.top, greaterThan(first.top));
      expect(fourth.top, first.top);
      expect(fourth.left, greaterThan(first.center.dx));
      // The phone's covers, show tiles and search row.
      final cover = tester.getSize(
        find.descendant(
          of: row('Episode 8'),
          matching: find.byType(PodcastArtwork),
        ),
      );
      expect(cover, const Size.square(52));
      await tester.tap(findByTooltip('Search shows or paste a feed link'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(AppSearchField)).width,
        lessThanOrEqualTo(600),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a phone keeps one column and its counts', (tester) async {
      await _pump(tester, world(), mornye: false, home: _mainView());
      expect(find.text('Episode 13'), findsOneWidget);
      expect(find.text('Episode 14'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Episode 4'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Episode 3'), findsNothing);
      final first = tester.getRect(row('Episode 8'));
      final next = tester.getRect(row('Episode 7'));
      expect(next.left, first.left);
      expect(next.top, greaterThan(first.top));
    });

    testWidgets('a computer shows Play over an episode cover under the '
        'pointer', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final podcasts = world();
      await _pump(
        tester,
        podcasts,
        mornye: false,
        home: _mainView(),
        size: const Size(1200, 1400),
      );
      final cover = find.descendant(
        of: row('Episode 7'),
        matching: find.byType(PodcastArtwork),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(cover));
      await tester.pumpAndSettle();
      final play = find.descendant(
        of: row('Episode 7'),
        matching: findByTooltip('Play'),
      );
      expect(play, findsOneWidget);
      await tester.tap(play);
      await tester.pump();
      final (queue, index) = podcasts.player!.plays.single;
      expect(queue.length, 6);
      expect(index, 1);
    });
  });

  for (final mornye in [false, true]) {
    group('${mornye ? 'Mornye' : 'Material'} computer wall', () {
      setUp(() => debugDesktopPlatformOverride = true);
      tearDown(() => debugDesktopPlatformOverride = null);

      PodcastSearchResult result(int n) => PodcastSearchResult(
        title: 'Chart $n',
        author: 'Studio',
        feedUrl: _feed(n),
      );
      Finder inColumn(String label) => find.descendant(
        of: find.byKey(const ValueKey('media-wall-column')),
        matching: find.text(label),
      );
      int tiles(WidgetTester tester) =>
          tester.widgetList(find.byType(MediaWallTile)).length;

      testWidgets('opens on the popular shows until one is followed', (
        tester,
      ) async {
        final world = _World(
          chart: [for (var n = 0; n < 5; n++) result(n)],
          categoryCharts: {
            PodcastCategory.values.first.genreId: [result(7), result(8)],
          },
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: _mainView(),
          size: const Size(1200, 900),
        );
        expect(world.askedCharts, [null]);
        expect(tiles(tester), 5);
        final l10n = tester.element(find.byType(PodcastsView)).l10n;
        await tester.tap(inColumn(PodcastCategory.values.first.label(l10n)));
        await tester.pumpAndSettle();
        expect(tiles(tester), 2);
        // Nothing followed: the listener's own page says how to.
        await tester.tap(inColumn('Your shows'));
        await tester.pumpAndSettle();
        expect(tiles(tester), 0);
        expect(find.byType(EmptyState), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('opens on the followed shows and marks new episodes', (
        tester,
      ) async {
        final world = _World(
          state: PodcastsState(
            isLoaded: true,
            shows: [
              PodcastShowSummary(show: _show(1), newEpisodes: 3),
              PodcastShowSummary(show: _show(2)),
            ],
          ),
          chart: [for (var n = 0; n < 5; n++) result(n)],
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: _mainView(),
          size: const Size(1200, 900),
        );
        expect(tiles(tester), 2);
        expect(find.text('3 new'), findsOneWidget);
        await tester.tap(inColumn('Popular'));
        await tester.pumpAndSettle();
        expect(tiles(tester), 5);
        await tester.tap(find.byType(MediaWallTile).first);
        await tester.pumpAndSettle();
        expect(find.byType(PodcastShowScreen), findsOneWidget);
      });
    });
  }

  group('Material show page', () {
    _World world({List<PodcastEpisodeView>? episodes}) {
      final show = _show(1);
      return _World(
        state: PodcastsState(
          isLoaded: true,
          shows: [PodcastShowSummary(show: show, episodes: 3)],
        ),
        episodes: {
          show.id:
              episodes ??
              [
                _view(show, 3, isNew: true),
                _view(show, 2, position: const Duration(minutes: 10)),
                _view(show, 1, finished: true),
              ],
        },
      );
    }

    testWidgets('Follow fits beside the cover of a small phone', (
      tester,
    ) async {
      final show = _show(5, followed: false);
      final world = _World(
        preview: PodcastFeed(show: show, episodes: [_episode(show, 1)]),
      );
      // A small phone at a large Interface size.
      await _pump(
        tester,
        world,
        mornye: false,
        home: _showPage(5),
        size: const Size(300, 844),
      );
      // A show not followed has nothing new to choose.
      expect(
        find.byType(SpokenChips<(PodcastEpisodeFilter, bool)>),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('podcast-follow')));
      await tester.pumpAndSettle();
      expect(world.podcasts.followed, [show.feedUrl]);
      expect(find.text('Following'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens with what is new, and New shows only that', (
      tester,
    ) async {
      await _pump(
        tester,
        world(),
        mornye: false,
        home: _showPage(1),
        size: _showPhone,
      );
      expect(find.text('new episode'), findsOneWidget);
      // The month carries its year once that year is over.
      expect(find.textContaining('January'), findsOneWidget);
      expect(find.text('Episode 2'), findsOneWidget);

      await tester.tap(find.text('New'));
      await tester.pumpAndSettle();
      expect(find.text('Episode 3'), findsOneWidget);
      expect(find.text('Episode 2'), findsNothing);

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('Episode 2'), findsOneWidget);
    });

    testWidgets('New says when all of it was heard', (tester) async {
      final show = _show(1);
      await _pump(
        tester,
        world(episodes: [_view(show, 1, finished: true)]),
        mornye: false,
        home: _showPage(1),
        size: _showPhone,
      );
      await tester.tap(find.text('New'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing new. You have heard it all.'), findsOneWidget);
    });

    testWidgets('a tap on an episode opens its notes, its disc plays it', (
      tester,
    ) async {
      final played = world();
      await _pump(
        tester,
        played,
        mornye: false,
        home: _showPage(1),
        size: _showPhone,
      );
      expect(find.text('Show notes'), findsNothing);

      await tester.tap(find.text('Episode 3'));
      await tester.pumpAndSettle();
      expect(find.text('Show notes'), findsOneWidget);
      expect(played.player?.plays ?? const [], isEmpty);

      // One at a time.
      await tester.tap(find.text('Episode 1'));
      await tester.pumpAndSettle();
      expect(find.text('Show notes'), findsOneWidget);
      await tester.tap(find.text('Episode 1'));
      await tester.pumpAndSettle();
      expect(find.text('Show notes'), findsNothing);

      final discs = find.byType(MinutesDisc);
      expect(
        [for (final disc in tester.widgetList<MinutesDisc>(discs)) disc.state],
        [HeardState.fresh, HeardState.partly, HeardState.heard],
      );
      await tester.tap(discs.at(1));
      await tester.pump();
      expect(played.player!.plays.single.$2, 1);
    });

    testWidgets('it waits for its feed in the shape it opens in', (
      tester,
    ) async {
      tester.view.physicalSize = _showPhone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ShowPlaceholder(),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      List<Rect> places() => [
        tester.getRect(find.byType(BarBackButton)),
        tester.getRect(find.byKey(const ValueKey('show-cover'))),
      ];
      final waiting = places();
      await _pump(
        tester,
        world(),
        mornye: false,
        home: _showPage(1),
        size: _showPhone,
      );
      expect(places(), waiting);
    });

    testWidgets('its line goes on with the episode Play would', (tester) async {
      final played = world();
      await _pump(
        tester,
        played,
        mornye: false,
        home: _showPage(1),
        size: _showPhone,
      );
      await tester.tap(find.text('Go on with Episode 2', findRichText: true));
      await tester.pump();
      expect(played.player!.plays.single.$2, 1);
    });
  });
}
