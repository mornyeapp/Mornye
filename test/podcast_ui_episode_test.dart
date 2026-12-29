import 'package:audio_service/audio_service.dart';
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
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart' show backButton, openSurfaces;
import 'support/tooltip_finder.dart';

const _feedUrl = 'https://example.com/feeds/show.xml';

final _show = PodcastShow(
  id: podcastShowId(_feedUrl),
  feedUrl: _feedUrl,
  title: 'Show 1',
  author: 'Host 1',
  subscribedAt: DateTime(2026),
);

PodcastEpisode _episode(int n, {List<PodcastInlineChapter>? chapters}) =>
    PodcastEpisode(
      id: podcastEpisodeId(_show.id, 'guid-$n'),
      showId: _show.id,
      guid: 'guid-$n',
      title: 'Episode $n',
      audioUrl: 'https://example.com/audio/$n.mp3',
      published: DateTime.utc(2026, 1, n),
      duration: const Duration(minutes: 30),
      sizeBytes: 2 * 1024 * 1024,
      description:
          '<p>Notes of episode $n with '
          '<a href="https://example.com/notes">a link</a>.</p>',
      inlineChapters: chapters ?? const [],
    );

PodcastEpisodeView _view(
  int n, {
  bool isNew = false,
  Duration? position,
  bool finished = false,
  List<PodcastInlineChapter>? chapters,
}) {
  final episode = _episode(n, chapters: chapters);
  return PodcastEpisodeView(
    episode: episode,
    show: _show,
    isNew: isNew,
    progress: position == null && !finished
        ? null
        : MediaProgress(
            mediaId: episode.id,
            kind: MediaKind.episode,
            collectionId: _show.id,
            position: position ?? Duration.zero,
            duration: const Duration(minutes: 30),
            finished: finished,
            updatedAt: DateTime(2026, 2),
          ),
  );
}

/// The last saved episode stays off screen until the queue needs it.
class _ObservedEntry extends PodcastDownloadEntry {
  const _ObservedEntry({required super.view, required this.onRead})
    : super(downloading: false);

  final VoidCallback onRead;

  @override
  PodcastEpisodeView get view {
    onRead();
    return super.view;
  }
}

class _Actions extends PodcastActions {
  _Actions(super.ref);

  final played = <(String, bool)>[];
  final downloads = <String>[];
  final cancels = <String>[];
  final removed = <String>[];

  @override
  Future<void> markPlayed(
    PodcastEpisode episode,
    bool played, {
    bool movePlayer = true,
  }) async => this.played.add((episode.id, played));

  @override
  Future<void> download(PodcastEpisode episode) async =>
      downloads.add(episode.id);

  @override
  Future<void> cancel(String episodeId) async => cancels.add(episodeId);

  @override
  Future<void> removeDownload(PodcastEpisode episode) async =>
      removed.add(episode.id);
}

class _Player extends PodcastEpisodePlayer {
  _Player(super.ref);

  final plays = <(List<String>, int)>[];
  final froms = <(String, Duration)>[];

  @override
  Future<void> play(List<PodcastEpisodeView> views, int index) async =>
      plays.add(([for (final view in views) view.id], index));

  @override
  Future<void> playFrom(PodcastEpisodeView view, Duration position) async =>
      froms.add((view.id, position));
}

class _Controller extends MusicPlayerController {
  final playingNext = <String>[];
  final queued = <String>[];
  final toggles = <bool>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async => toggles.add(isPlaying);

  @override
  Future<void> playNext(PlayableMedia item) async => playingNext.add(item.id);

  @override
  Future<void> addToQueue(PlayableMedia item) async => queued.add(item.id);
}

class _World {
  _World({
    this.latest = const [],
    this.states = const {},
    this.current,
    this.entries = const [],
  });

  final List<PodcastEpisodeView> latest;
  final Map<String, PodcastDownloadState> states;
  final String? current;
  final List<PodcastDownloadEntry> entries;

  _Actions? actions;
  _Player? player;
  final controller = _Controller();

  List<Override> get overrides => [
    settingsProvider.overrideWith(
      () =>
          FixedSettingsNotifier(const AppSettings(localLibraryEnabled: false)),
    ),
    playerUiEnabledProvider.overrideWithValue(true),
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => Stream<MediaItem?>.value(
        current == null ? null : MediaItem(id: current!, title: 'Current'),
      ),
    ),
    playbackStateProvider.overrideWith(
      (_) => Stream.value(PlaybackState(playing: true)),
    ),
    musicPlayerControllerProvider.overrideWithValue(controller),
    podcastLatestProvider.overrideWith((ref) async => latest),
    podcastDownloadStateProvider.overrideWith(
      (ref, id) => states[id] ?? PodcastDownloadState.none,
    ),
    podcastActionsProvider.overrideWith((ref) => actions = _Actions(ref)),
    podcastEpisodePlayerProvider.overrideWith((ref) => player = _Player(ref)),
    podcastFetchProvider.overrideWithValue(
      (url, {headers = const {}}) async => throw StateError('no network'),
    ),
    podcastDownloadEntriesProvider.overrideWith((ref) async => entries),
    podcastDownloadsSizeProvider.overrideWith((ref) async => 3 * 1024 * 1024),
  ];
}

/// Pumps without settling: a waiting download draws an endless ring.
Future<void> _pump(
  WidgetTester tester,
  _World world, {
  required bool mornye,
  Widget home = const PodcastLatestScreen(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 1400);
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
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _menuOf(WidgetTester tester, String title) async {
  await tester.longPress(find.text(title));
  await _settle(tester);
}

void main() {
  for (final mornye in [false, true]) {
    group(mornye ? 'Mornye' : 'Material', () {
      testWidgets('rows show new, started, played and each download state', (
        tester,
      ) async {
        final world = _World(
          latest: [
            _view(1, isNew: true),
            _view(2, position: const Duration(minutes: 10)),
            _view(3, finished: true),
            _view(4),
            _view(5),
            _view(6),
            _view(7),
            _view(8),
          ],
          states: {
            _episode(5).id: const PodcastDownloadState(
              phase: PodcastDownloadPhase.queued,
            ),
            _episode(6).id: const PodcastDownloadState(
              phase: PodcastDownloadPhase.running,
              received: 50,
              total: 100,
            ),
            _episode(7).id: const PodcastDownloadState(
              phase: PodcastDownloadPhase.done,
              path: '/downloads/7.mp3',
            ),
            _episode(8).id: const PodcastDownloadState(
              phase: PodcastDownloadPhase.failed,
              failure: PodcastDownloadFailure.notAudio,
            ),
          },
        );
        await _pump(tester, world, mornye: mornye);

        expect(find.textContaining('New ·'), findsOneWidget);
        expect(find.textContaining('20 min left'), findsOneWidget);
        expect(find.textContaining('Played'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('33%')), findsNothing);
        expect(findByTooltip('Download'), findsNWidgets(4));
        expect(findByTooltip('Waiting to download'), findsOneWidget);
        expect(findByTooltip('Downloading, 50%'), findsOneWidget);
        expect(findByTooltip('Downloaded'), findsOneWidget);
        expect(
          findByTooltip(RegExp('Download failed.*web page, not audio')),
          findsOneWidget,
        );

        await tester.tap(findByTooltip('Download').first);
        await tester.tap(findByTooltip('Downloading, 50%'));
        await tester.tap(
          findByTooltip(RegExp('Download failed.*web page, not audio')),
        );
        await _settle(tester);
        expect(world.actions!.downloads, [_episode(1).id, _episode(8).id]);
        expect(world.actions!.cancels, [_episode(6).id]);

        await tester.tap(find.text('Episode 3'));
        await _settle(tester);
        expect(world.player!.plays.single.$2, 2);
        expect(world.player!.plays.single.$1.length, 8);
      });

      testWidgets('the row menu queues, marks and downloads', (tester) async {
        final world = _World(latest: [_view(1), _view(2, finished: true)]);
        await _pump(tester, world, mornye: mornye);
        // A Material phone's menu gives its buttons short names.
        final queue = mornye ? 'Add to queue' : 'Queue';

        await _menuOf(tester, 'Episode 1');
        for (final label in [
          'Play next',
          queue,
          'Mark as played',
          'Download',
          'Share episode link',
          'Episode details',
        ]) {
          expect(find.text(label), findsWidgets, reason: label);
        }
        await tester.tap(find.text('Mark as played'));
        await _settle(tester);
        expect(world.actions!.played, [(_episode(1).id, true)]);

        await _menuOf(tester, 'Episode 2');
        await tester.tap(find.text('Mark as not played'));
        await _settle(tester);
        expect(world.actions!.played.last, (_episode(2).id, false));

        await _menuOf(tester, 'Episode 1');
        await tester.tap(find.text('Play next'));
        await _settle(tester);
        expect(world.controller.playingNext, [_episode(1).id]);
        expect(find.text('Playing next'), findsOneWidget);

        await _menuOf(tester, 'Episode 1');
        await tester.tap(find.text(queue));
        await _settle(tester);
        expect(world.controller.queued, [_episode(1).id]);

        await _menuOf(tester, 'Episode 1');
        await tester.tap(find.text('Download').last);
        await _settle(tester);
        expect(world.actions!.downloads, [_episode(1).id]);
      });

      testWidgets('a downloaded row offers Remove download', (tester) async {
        final world = _World(
          latest: [_view(1)],
          states: {
            _episode(1).id: const PodcastDownloadState(
              phase: PodcastDownloadPhase.done,
              path: '/downloads/1.mp3',
            ),
          },
        );
        await _pump(tester, world, mornye: mornye);

        await _menuOf(tester, 'Episode 1');
        expect(find.text('Show in File Manager'), findsNothing);
        if (!mornye) {
          // The details are a page of the menu's sheet, the question its card.
          await tester.tap(find.text('Episode details'));
          await _settle(tester);
          expect(openSurfaces(), 1);
          await tester.tap(backButton());
          await _settle(tester);
          await tester.tap(find.text('Remove download'));
          await _settle(tester);
          expect(openSurfaces(), 1);
          await tester.tap(find.text('Cancel'));
          await _settle(tester);
        }
        await tester.tap(find.text('Remove download'));
        await _settle(tester);
        expect(world.actions?.removed ?? const [], isEmpty);
        await tester.tap(find.text('Remove').last);
        await _settle(tester);
        expect(openSurfaces(), 0);
        expect(world.actions!.removed, [_episode(1).id]);

        await tester.tap(findByTooltip('Downloaded'));
        await _settle(tester);
        expect(
          find.text('Remove the downloaded file of "Episode 1"?'),
          findsOne,
        );
        await tester.tap(find.text('Remove').last);
        await _settle(tester);
        expect(world.actions!.removed, [_episode(1).id, _episode(1).id]);
      });

      testWidgets('a computer shows a downloaded file in its folder', (
        tester,
      ) async {
        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
        final world = _World(
          latest: [_view(1), _view(2)],
          states: {
            _episode(1).id: const PodcastDownloadState(
              phase: PodcastDownloadPhase.done,
              path: '/podcasts/Show/Episode 1.mp3',
            ),
            _episode(2).id: const PodcastDownloadState(
              phase: PodcastDownloadPhase.done,
              path: 'content://storage/document/2',
            ),
          },
        );
        await _pump(tester, world, mornye: mornye);

        await _menuOf(tester, 'Episode 1');
        expect(find.text('Show in File Manager'), findsOneWidget);
        await tester.tapAt(Offset.zero);
        await _settle(tester);
        await _menuOf(tester, 'Episode 2');
        expect(find.text('Show in File Manager'), findsNothing);
      });

      testWidgets('details show notes and chapters that play from there', (
        tester,
      ) async {
        final world = _World(
          latest: [
            _view(
              1,
              chapters: const [
                PodcastInlineChapter(start: Duration.zero, title: 'Opening'),
                PodcastInlineChapter(
                  start: Duration(minutes: 5),
                  title: 'Main part',
                ),
              ],
            ),
          ],
        );
        await _pump(tester, world, mornye: mornye);

        await _menuOf(tester, 'Episode 1');
        await tester.tap(find.text('Episode details'));
        await _settle(tester);

        expect(find.text('Chapters'), findsOneWidget);
        expect(find.text('Opening'), findsOneWidget);
        expect(find.text('5:00'), findsOneWidget);
        expect(find.text('Show notes'), findsOneWidget);
        expect(
          find.textContaining('Notes of episode 1', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('2.0 MB'), findsOneWidget);
        expect(find.text('30 min'), findsOneWidget);

        await tester.tap(find.text('Main part'));
        await _settle(tester);
        expect(world.player!.froms, [
          (_episode(1).id, const Duration(minutes: 5)),
        ]);
      });

      testWidgets('the current episode marks its row', (tester) async {
        final world = _World(
          latest: [_view(1), _view(2)],
          current: _episode(2).id,
        );
        await _pump(tester, world, mornye: mornye);

        final cards = tester.widgetList<TrackCard>(find.byType(TrackCard));
        expect([for (final card in cards) card.isCurrent], [false, true]);
        expect(cards.last.isPlaying, isTrue);

        // Its row pauses instead of loading it again.
        await tester.tap(find.byType(TrackCard).last);
        await _settle(tester);
        expect(world.controller.toggles, [true]);
        expect(world.player?.plays ?? const [], isEmpty);
      });

      testWidgets('the downloads page lists sizes, cancel and remove', (
        tester,
      ) async {
        final saved = _view(1);
        final saving = _view(2);
        final world = _World(
          entries: [
            PodcastDownloadEntry(view: saving, downloading: true),
            PodcastDownloadEntry(
              view: PodcastEpisodeView(
                episode: saved.episode,
                show: _show,
                downloadedPath: '/downloads/1.mp3',
              ),
              downloading: false,
              bytes: 1024 * 1024,
            ),
          ],
          states: {
            saving.id: const PodcastDownloadState(
              phase: PodcastDownloadPhase.running,
              received: 1024 * 1024,
              total: 4 * 1024 * 1024,
            ),
          },
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: const PodcastDownloadsScreen(),
        );

        expect(find.text('3.0 MB in all'), findsOneWidget);
        expect(find.text('Downloading'), findsOneWidget);
        expect(find.text('Downloaded'), findsOneWidget);
        expect(find.text('Show 1 · 1.0 MB'), findsOneWidget);
        expect(find.text('Show 1 · 1.0 MB / 4.0 MB'), findsOneWidget);

        await tester.tap(findByTooltip('Downloading, 25%'));
        await _settle(tester);
        expect(world.actions!.cancels, [saving.id]);

        await tester.tap(findByTooltip('Remove download'));
        await _settle(tester);
        await tester.tap(find.text('Remove').last);
        await _settle(tester);
        expect(world.actions!.removed, [saved.id]);
      });

      testWidgets('the downloads page marks and pauses the current episode', (
        tester,
      ) async {
        final world = _World(
          current: _episode(2).id,
          entries: [
            PodcastDownloadEntry(view: _view(1), downloading: false),
            PodcastDownloadEntry(view: _view(2), downloading: false),
          ],
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: const PodcastDownloadsScreen(),
        );
        final cards = tester.widgetList<TrackCard>(find.byType(TrackCard));
        expect([for (final card in cards) card.isCurrent], [false, true]);
        await tester.tap(find.text('Episode 2'));
        await _settle(tester);
        expect(world.controller.toggles, [true]);
        expect(world.player?.plays ?? const [], isEmpty);
        await tester.tap(find.text('Episode 1'));
        expect(world.player!.plays.single.$2, 0);
      });

      testWidgets('download rows share one queue built at first play', (
        tester,
      ) async {
        var reads = 0;
        final saved = [for (var i = 1; i <= 100; i++) _view(i)];
        final world = _World(
          entries: [
            PodcastDownloadEntry(view: _view(101), downloading: true),
            for (final view in saved.take(99))
              PodcastDownloadEntry(view: view, downloading: false),
            _ObservedEntry(view: saved.last, onRead: () => reads++),
          ],
        );
        await _pump(
          tester,
          world,
          mornye: mornye,
          home: const PodcastDownloadsScreen(),
        );
        expect(find.text('Episode 100'), findsNothing);
        expect(reads, 0);
        await tester.tap(find.text('Episode 2'));
        await tester.tap(find.text('Episode 1'));
        final ids = [for (final view in saved) view.id];
        expect(world.player!.plays.map((play) => play.$1), [ids, ids]);
        expect(world.player!.plays.map((play) => play.$2), [1, 0]);
        expect(reads, 1);
      });

      testWidgets('an empty downloads page says how to fill it', (
        tester,
      ) async {
        await _pump(
          tester,
          _World(),
          mornye: mornye,
          home: const PodcastDownloadsScreen(),
        );
        expect(find.text('No downloaded episodes'), findsOneWidget);
        expect(
          find.text('Download an episode to listen without a connection.'),
          findsOneWidget,
        );
      });
    });
  }
}
