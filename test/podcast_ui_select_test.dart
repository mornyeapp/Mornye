import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/spoken/spoken_parts.dart' show MinutesDisc;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/counting_list.dart';
import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

String _feed(int n) => 'https://example.com/feeds/show-$n.xml';

PodcastShow _show(int n, {bool followed = true}) => PodcastShow(
  id: podcastShowId(_feed(n)),
  feedUrl: _feed(n),
  title: 'Show $n',
  author: 'Host $n',
  subscribedAt: followed ? DateTime(2026) : null,
);

PodcastEpisode _episode(PodcastShow show, int n) => PodcastEpisode(
  id: podcastEpisodeId(show.id, 'guid-$n'),
  showId: show.id,
  guid: 'guid-$n',
  title: 'Episode $n',
  audioUrl: 'https://example.com/audio/$n.mp3',
  published: DateTime.utc(2026, 1, n),
  duration: const Duration(minutes: 30),
);

class _Podcasts extends PodcastsNotifier {
  _Podcasts(this.initial);

  final PodcastsState initial;

  @override
  PodcastsState build() => initial;

  @override
  Future<void> markShowSeen(String showId) async {}
}

class _Player extends PodcastEpisodePlayer {
  _Player(super.ref);

  final plays = <(List<String>, int)>[];

  @override
  Future<void> play(List<PodcastEpisodeView> views, int index) async =>
      plays.add(([for (final view in views) view.id], index));
}

/// Records what the page asks of downloads instead of running them.
class _Actions extends PodcastActions {
  _Actions(super.ref);

  final downloads = <String>[];
  final removed = <String>[];

  @override
  Future<void> download(PodcastEpisode episode) async =>
      downloads.add(episode.id);

  @override
  Future<void> removeDownload(PodcastEpisode episode) async =>
      removed.add(episode.id);
}

class _World {
  _World({
    this.state = const PodcastsState(isLoaded: true),
    this.episodes = const {},
    this.downloadStates = const {},
    this.preview,
  });

  final PodcastsState state;
  final Map<String, List<PodcastEpisodeView>> episodes;
  final Map<String, PodcastDownloadState> downloadStates;
  final PodcastFeed? preview;

  _Player? player;
  _Actions? actions;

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
    podcastsProvider.overrideWith(() => _Podcasts(state)),
    podcastEpisodesProvider.overrideWith(
      (ref, showId) async => episodes[showId] ?? const [],
    ),
    podcastPreviewProvider.overrideWith((ref, url) async => preview!),
    podcastPreviewEpisodesProvider.overrideWith(
      (ref, url) async => [
        for (final episode in preview?.episodes ?? const <PodcastEpisode>[])
          PodcastEpisodeView(episode: episode, show: preview!.show),
      ],
    ),
    podcastDownloadStateProvider.overrideWith(
      (ref, id) => downloadStates[id] ?? PodcastDownloadState.none,
    ),
    podcastActionsProvider.overrideWith((ref) => actions = _Actions(ref)),
    podcastEpisodePlayerProvider.overrideWith((ref) => player = _Player(ref)),
  ];
}

/// A followed show with four episodes, newest first: 4 downloaded, 3
/// downloading, 2 never downloaded and 1 failed.
_World _followedWorld() {
  final show = _show(1);
  return _World(
    state: PodcastsState(
      isLoaded: true,
      shows: [PodcastShowSummary(show: show, episodes: 4)],
    ),
    episodes: {
      show.id: [
        PodcastEpisodeView(
          episode: _episode(show, 4),
          show: show,
          downloadedPath: '/podcasts/4.mp3',
        ),
        for (var n = 3; n >= 1; n--)
          PodcastEpisodeView(episode: _episode(show, n), show: show),
      ],
    },
    downloadStates: {
      // A known length, so the ring stands still and the test settles.
      _episode(show, 3).id: const PodcastDownloadState(
        phase: PodcastDownloadPhase.running,
        received: 50,
        total: 100,
      ),
      _episode(show, 1).id: const PodcastDownloadState(
        phase: PodcastDownloadPhase.failed,
      ),
    },
  );
}

Future<void> _pump(
  WidgetTester tester,
  _World world, {
  required bool mornye,
  required int show,
  // Tall, so the selection toolbar leaves every row free to tap.
  Size size = const Size(390, 1600),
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
        // Questions open over the bar, as in the app's shell.
        home: SelectionOverlayHost(
          child: PodcastShowScreen(feedUrl: _feed(show)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The episode row titled [title], not a copy in the selection toolbar.
Finder _row(String title) => find
    .descendant(of: find.byType(CustomScrollView), matching: find.text(title))
    .first;

Finder _barText(String text) => find.descendant(
  of: find.byType(SelectionBottomBar),
  matching: find.text(text),
);

Future<void> _selectFromMenu(WidgetTester tester, String title) async {
  await tester.longPress(_row(title));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Select'));
  await tester.pumpAndSettle();
}

String _id(int show, int n) =>
    podcastEpisodeId(podcastShowId(_feed(show)), 'guid-$n');

void main() {
  testWidgets('selection reuses episode order and the Material backdrop', (
    tester,
  ) async {
    final world = _followedWorld();
    final show = _show(1);
    final episodes = CountingList([
      for (var i = 1000; i > 0; i--)
        PodcastEpisodeView(episode: _episode(show, i), show: show),
    ]);
    world.episodes[show.id] = episodes;
    await _pump(tester, world, mornye: false, show: 1);
    final header = find.byType(AlbumDetailHeader);
    final background = tester.widget<AlbumDetailHeader>(header).background;
    await _selectFromMenu(tester, 'Episode 1000');
    episodes.reads = 0;
    await tester.tap(_row('Episode 999'));
    await tester.pumpAndSettle();
    expect(_barText('2 selected'), findsOneWidget);
    expect(
      episodes.reads,
      lessThan(100),
      reason: 'Only visible and selected rows should be read',
    );
    expect(
      tester.widget<AlbumDetailHeader>(header).background,
      same(background),
    );

    world.episodes[show.id] = [
      for (final i in [999, 1])
        PodcastEpisodeView(episode: _episode(show, i), show: show),
    ];
    final container = ProviderScope.containerOf(
      tester.element(header),
      listen: false,
    );
    container.invalidate(podcastEpisodesProvider(show.id));
    await tester.pumpAndSettle();
    expect(_barText('1 selected'), findsOneWidget);
    await tester.tap(_barText('Download'));
    await tester.pumpAndSettle();
    expect(world.actions!.downloads, [_id(1, 999)]);
  });

  for (final mornye in [false, true]) {
    // The phone bars drop a count that repeats their title's.
    String plain(String label) => label.substring(0, label.indexOf(' ('));
    // Mornye's bin stands beside its bar and has no word.
    Finder remove(int count, {bool all = false}) => mornye
        ? findByTooltip('Remove download ($count)')
        : _barText(
            all
                ? plain('Remove download ($count)')
                : 'Remove download ($count)',
          );
    group(mornye ? 'Mornye' : 'Material', () {
      testWidgets('Download queues the selected episodes not downloaded yet', (
        tester,
      ) async {
        final world = _followedWorld();
        await _pump(tester, world, mornye: mornye, show: 1);
        expect(find.byType(SelectionBottomBar), findsNothing);

        await _selectFromMenu(tester, 'Episode 2');
        expect(_barText('1 selected'), findsOneWidget);
        expect(_barText(plain('Download (1)')), findsOneWidget);

        // A tap while selecting selects instead of playing.
        await tester.tap(_row('Episode 1'));
        await tester.pumpAndSettle();
        expect(_barText('2 selected'), findsOneWidget);
        expect(world.player?.plays ?? const [], isEmpty);

        await tester.tap(_barText('Select All'));
        await tester.pumpAndSettle();
        expect(_barText('4 selected'), findsOneWidget);
        // The downloading episode is left alone, the failed one tried again.
        expect(_barText('Download (2)'), findsOneWidget);
        expect(remove(1), findsOneWidget);

        await tester.tap(_barText('Download (2)'));
        await tester.pumpAndSettle();
        expect(world.actions!.downloads, [_id(1, 2), _id(1, 1)]);
        expect(world.actions!.removed, isEmpty);
        expect(find.byType(SelectionBottomBar), findsNothing);
        expect(find.text('Downloading 2 episodes'), findsOneWidget);
      });

      testWidgets('download bytes leave selection alone until completion', (
        tester,
      ) async {
        final world = _followedWorld();
        await _pump(tester, world, mornye: mornye, show: 1);
        await _selectFromMenu(tester, 'Episode 3');
        await tester.tap(_barText('Select All'));
        await tester.pumpAndSettle();
        final bar = find.byType(SelectionBottomBar);
        final first = tester.widget(bar);
        final container = ProviderScope.containerOf(
          tester.element(bar),
          listen: false,
        );
        final id = _id(1, 3);
        Future<void> update(PodcastDownloadState state) async {
          world.downloadStates[id] = state;
          container.invalidate(podcastDownloadStateProvider(id));
          await tester.pumpAndSettle();
        }

        var replacements = 0;
        for (var received = 60; received <= 90; received += 10) {
          await update(
            PodcastDownloadState(
              phase: PodcastDownloadPhase.running,
              received: received,
              total: 100,
            ),
          );
          expect(
            container.read(podcastDownloadStateProvider(id)).received,
            received,
          );
          if (!identical(tester.widget(bar), first)) replacements++;
        }
        expect(replacements, 0);
        expect(remove(1), findsOneWidget);
        await update(
          const PodcastDownloadState(phase: PodcastDownloadPhase.done),
        );
        expect(remove(2), findsOneWidget);
      });

      testWidgets('the show menu starts selecting, and removal asks first', (
        tester,
      ) async {
        final world = _followedWorld();
        await _pump(tester, world, mornye: mornye, show: 1);

        await tester.tap(findByTooltip('Show menu').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Select episodes'));
        await tester.pumpAndSettle();
        expect(
          _barText(mornye ? 'Tap episodes to select' : '0 selected'),
          findsOneWidget,
        );
        expect(_barText(plain('Download (0)')), findsOneWidget);
        expect(remove(0), findsNothing);

        await tester.tap(_row('Episode 4'));
        await tester.pumpAndSettle();
        expect(_barText('1 selected'), findsOneWidget);
        expect(_barText('Download (0)'), findsOneWidget);

        await tester.tap(remove(1, all: true));
        await tester.pumpAndSettle();
        expect(find.text('Remove the downloaded file of 1 episode?'), findsOne);
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect(world.actions!.removed, [_id(1, 4)]);
        expect(world.actions!.downloads, isEmpty);
        expect(find.byType(SelectionBottomBar), findsNothing);
      });

      testWidgets('a show not followed offers no downloads', (tester) async {
        final show = _show(5, followed: false);
        final world = _World(
          preview: PodcastFeed(
            show: show,
            episodes: [_episode(show, 2), _episode(show, 1)],
          ),
        );
        await _pump(tester, world, mornye: mornye, show: 5);

        await _selectFromMenu(tester, 'Episode 2');
        await tester.tap(_row('Episode 1'));
        await tester.pumpAndSettle();
        expect(_barText('2 selected'), findsOneWidget);
        expect(_barText('Follow the show to download'), findsOneWidget);
        expect(find.textContaining('Download ('), findsNothing);

        await tester.tap(_barText('Follow the show to download'));
        await tester.pumpAndSettle();
        expect(world.actions?.downloads ?? const [], isEmpty);
        expect(_barText('2 selected'), findsOneWidget);
      });
    });
  }

  group('computer', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() => debugDesktopPlatformOverride = null);

    for (final mornye in [false, true]) {
      testWidgets(
        '${mornye ? 'Mornye: a click plays' : 'Material: a click opens notes'}, '
        'modifier clicks select',
        (tester) async {
          final world = _followedWorld();
          await _pump(
            tester,
            world,
            mornye: mornye,
            show: 1,
            size: const Size(1200, 900),
          );

          await tester.tap(_row('Episode 2'));
          await tester.pumpAndSettle();
          if (!mornye) {
            expect(find.text('Show notes'), findsOneWidget);
            expect(world.player?.plays ?? const [], isEmpty);
            await tester.tap(find.byType(MinutesDisc).at(2));
            await tester.pumpAndSettle();
          }
          expect(world.player!.plays.single.$2, 2);
          expect(find.byType(SelectionBottomBar), findsNothing);

          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.tap(_row('Episode 4'));
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pumpAndSettle();
          expect(_barText('1 selected'), findsOneWidget);

          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.tap(_row('Episode 2'));
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pumpAndSettle();
          expect(_barText('3 selected'), findsOneWidget);

          // While selecting, a plain click toggles and plays nothing.
          await tester.tap(_row('Episode 3'));
          await tester.pumpAndSettle();
          expect(_barText('2 selected'), findsOneWidget);
          expect(world.player!.plays, hasLength(1));

          await tester.tap(_barText('Download (1)'));
          await tester.pumpAndSettle();
          expect(world.actions!.downloads, [_id(1, 2)]);
          expect(find.byType(SelectionBottomBar), findsNothing);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );
    }
  });
}
