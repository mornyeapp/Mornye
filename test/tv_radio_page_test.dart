import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/podcasts/podcasts_screen.dart';
import 'package:mornye/screens/radio/radio_screen.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/screens/tv/tv_radio_page.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

RadioStation _station(String name, {String country = 'Example country'}) =>
    RadioStation(
      id: 'radio:$name',
      name: name,
      streamUrl: 'https://example.com/${name.hashCode}',
      country: country,
    );

final _saved = _station('Harbor FM');
final _recent = _station('Night Signal');
final _popular = [_station('Harbor FM'), _station('Low Tide')];

const _show = PodcastShow(
  id: 'show-1',
  feedUrl: 'https://example.com/feed.xml',
  title: 'Night Bus Stories',
  author: 'Example author',
);

PodcastEpisodeView _episode(
  String id,
  String title, {
  Duration heard = Duration.zero,
  bool isNew = false,
}) => PodcastEpisodeView(
  episode: PodcastEpisode(
    id: id,
    showId: _show.id,
    guid: id,
    title: title,
    audioUrl: 'https://example.com/$id.mp3',
    duration: const Duration(minutes: 31),
  ),
  show: _show,
  isNew: isNew,
  progress: heard == Duration.zero
      ? null
      : MediaProgress(
          mediaId: id,
          kind: MediaKind.episode,
          collectionId: _show.id,
          position: heard,
          duration: const Duration(minutes: 31),
          finished: false,
          updatedAt: DateTime(2026, 11, 20),
        ),
);

final _started = _episode(
  'started',
  'The 2:15 to the harbor',
  heard: const Duration(minutes: 7),
);
final _new = _episode('new', 'Two stops past the bridge', isNew: true);

Audiobook _book(String id, String title) => Audiobook(
  id: id,
  folderId: 'folder',
  rootSource: '/books/$id',
  title: title,
  author: 'Example writer',
  parts: [
    AudiobookPart(
      index: 0,
      source: '/books/$id.m4b',
      title: 'One',
      duration: const Duration(hours: 5),
    ),
  ],
  addedAt: DateTime(2026, 11),
);

final _almanac = _book('almanac', 'The Lighthouse Almanac');
final _salt = _book('salt', 'Salt and Copper');

AudiobookProgress _heard(Audiobook book) => AudiobookProgress(
  bookId: book.id,
  currentPart: 0,
  position: const Duration(hours: 2),
  listened: const Duration(hours: 2),
  total: const Duration(hours: 5),
  started: true,
  finished: false,
);

/// What the page asked the app to do.
class _Asked {
  final stations = <(String, List<String>)>[];
  final episodes = <String>[];
  final books = <String>[];
  final toggles = <bool>[];
}

class _Player implements MusicPlayerController {
  _Player(this.asked);

  final _Asked asked;

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      asked.toggles.add(isPlaying);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Radio extends RadioNotifier {
  _Radio(this.asked, {this.favorites = const [], this.recents = const []});

  final _Asked asked;
  final List<RadioStation> favorites;
  final List<RadioStation> recents;

  @override
  RadioState build() =>
      RadioState(favorites: favorites, recents: recents, isLoaded: true);

  @override
  Future<void> play(RadioStation station, {List<RadioStation>? among}) async {
    asked.stations.add((
      station.name,
      [for (final entry in among ?? const <RadioStation>[]) entry.name],
    ));
    state = state.copyWith(
      recents: [
        station,
        for (final other in state.recents)
          if (other.id != station.id) other,
      ],
    );
  }
}

class _Podcasts extends PodcastsNotifier {
  _Podcasts({this.followed = true});

  final bool followed;

  @override
  PodcastsState build() => PodcastsState(
    isLoaded: true,
    shows: [
      if (followed)
        const PodcastShowSummary(show: _show, episodes: 12, newEpisodes: 1),
    ],
  );
}

class _PodcastActions extends PodcastActions {
  _PodcastActions(super.ref, this.asked);

  final _Asked asked;

  @override
  Future<void> playEpisode(
    PodcastEpisode episode,
    PodcastShow show, {
    List<PodcastEpisode>? queue,
    Duration? position,
  }) async => asked.episodes.add(episode.id);
}

class _Books extends AudiobooksNotifier {
  _Books({this.empty = false});

  final bool empty;

  @override
  AudiobooksState build() => AudiobooksState(
    isLoaded: true,
    books: empty ? const [] : [_almanac, _salt],
  );
}

class _BookActions extends AudiobookActions {
  _BookActions(this.asked)
    : super(
        progress: MediaProgressStore.instance,
        player: (items, {required index, position}) async {},
        moveLoaded: (ids, {required finished}) async {},
      );

  final _Asked asked;

  @override
  Future<void> play(
    Audiobook book, {
    int? partIndex,
    Duration? position,
  }) async => asked.books.add(book.id);
}

void main() {
  late _Asked asked;
  late GlobalKey<NavigatorState> tab;

  String? focus() => FocusManager.instance.primaryFocus?.debugLabel;

  setUp(() {
    debugAndroidTvOverride = true;
    asked = _Asked();
    tab = GlobalKey();
    radioTabPage.value = RadioTabPage.stations;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() {
    debugAndroidTvOverride = null;
    radioTabPage.value = RadioTabPage.stations;
  });

  Future<void> pumpRadio(
    WidgetTester tester, {
    _Radio? radio,
    MediaItem? playing,
    bool directoryFails = false,
    bool nothingSpoken = false,
  }) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          musicPlayerControllerProvider.overrideWithValue(_Player(asked)),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(playing),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState()),
          ),
          playbackPlayingProvider.overrideWith((ref) => playing != null),
          playbackLoadingProvider.overrideWith((ref) => false),
          // The page alone: its own player route has its own tests.
          playerUiEnabledProvider.overrideWithValue(false),
          radioProvider.overrideWith(
            () =>
                radio ?? _Radio(asked, favorites: [_saved], recents: [_recent]),
          ),
          radioListenerCountryProvider.overrideWithValue('DE'),
          radioSearchProvider.overrideWith(
            (ref, query) async => directoryFails
                ? throw const RadioDirectoryException(
                    RadioDirectoryFailure.badAnswer,
                  )
                : _popular,
          ),
          podcastsProvider.overrideWith(
            () => _Podcasts(followed: !nothingSpoken),
          ),
          podcastInProgressProvider.overrideWith(
            (ref) async => [if (!nothingSpoken) _started],
          ),
          podcastLatestProvider.overrideWith((ref) async => [_started, _new]),
          podcastActionsProvider.overrideWith(
            (ref) => _PodcastActions(ref, asked),
          ),
          audiobooksProvider.overrideWith(() => _Books(empty: nothingSpoken)),
          audiobooksInProgressProvider.overrideWith(
            (ref) async => [
              if (!nothingSpoken) (book: _salt, progress: _heard(_salt)),
            ],
          ),
          audiobookProgressProvider.overrideWith(
            (ref, id) async =>
                id == _salt.id ? _heard(_salt) : AudiobookProgress.none(id),
          ),
          audiobookActionsProvider.overrideWith((ref) => _BookActions(asked)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(navigationMode: NavigationMode.directional),
            child: TvNavigation(child: child!),
          ),
          home: Scaffold(
            body: TvRoomShell(
              destinations: const [
                TvDestination(
                  index: 0,
                  icon: Icon(Icons.radio_outlined),
                  selectedIcon: Icon(Icons.radio),
                  label: 'Radio',
                ),
              ],
              selected: 0,
              onSelected: (_) {},
              onOpenPlayer: (_, _) {},
              child: Navigator(
                key: tab,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    backgroundColor: Colors.transparent,
                    body: TvRadioPage(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The shell puts the remote on what the page shows, not on its tabs.
    if (!directoryFails) expect(focus(), 'TV radio');
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the dial has saved, recent and popular stations once each', (
    tester,
  ) async {
    await pumpRadio(tester);
    // The last played one leads.
    expect(find.text('Night Signal'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Low Tide'), findsOneWidget);
    // The dial ends here and keeps the remote.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Low Tide'), findsOneWidget);
    expect(focus(), 'TV radio');

    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Harbor FM'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('left on the first station is for the rail', (tester) async {
    await pumpRadio(tester);
    // One step back to the first station, where a held arrow stops.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    expect(focus(), 'TV radio');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focus(), 'TV rail');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focus(), 'TV radio');
    expect(find.text('Harbor FM'), findsOneWidget);
  });

  testWidgets('OK plays the station and the dial keeps its order', (
    tester,
  ) async {
    await pumpRadio(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    final (played, among) = asked.stations.single;
    expect(played, 'Low Tide');
    expect(among, ['Harbor FM', 'Night Signal', 'Low Tide']);
    // It is a recent one now, and still the last mark.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Night Signal'), findsOneWidget);
  });

  testWidgets('the station in the player shows what is on air, OK pauses', (
    tester,
  ) async {
    await pumpRadio(
      tester,
      playing: MediaItem(
        id: _recent.id,
        title: _recent.name,
        extras: {'kind': 'radio', 'collectionId': _recent.id},
      ),
    );
    expect(find.text('Live radio'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.select);
    expect(asked.toggles, [true]);
    expect(asked.stations, isEmpty);
  });

  testWidgets('down leads to the station search and up back', (tester) async {
    await pumpRadio(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focus(), 'TV radio search');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focus(), 'TV radio');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.byType(RadioScreen), findsOneWidget);
  });

  testWidgets('without a directory it says so and offers another try', (
    tester,
  ) async {
    await pumpRadio(tester, radio: _Radio(asked), directoryFails: true);
    // The directory is asked again a few times before it counts as failed.
    await tester.pump(const Duration(minutes: 2));
    await tester.pump(const Duration(minutes: 2));
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Search stations'), findsOneWidget);
  });

  testWidgets('the tabs follow and set the page the app asked for', (
    tester,
  ) async {
    await pumpRadio(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(radioTabPage.value, RadioTabPage.podcasts);
    expect(find.text('The 2:15 to the harbor'), findsOneWidget);

    radioTabPage.value = RadioTabPage.audiobooks;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Salt and Copper'), findsOneWidget);
    expect(find.text('The 2:15 to the harbor'), findsNothing);
  });

  testWidgets('podcasts: unfinished, new, shows, and a way to more', (
    tester,
  ) async {
    radioTabPage.value = RadioTabPage.podcasts;
    await pumpRadio(tester);
    double top(String text) => tester.getTopLeft(find.text(text).first).dy;
    // The started one is among the latest as well, and has one row.
    expect(find.text('The 2:15 to the harbor'), findsOneWidget);
    expect(find.text('24 min left'), findsOneWidget);
    expect(find.text('31 min'), findsOneWidget);
    expect(find.text('1 new'), findsOneWidget);
    expect(
      top('The 2:15 to the harbor'),
      lessThan(top('Two stops past the bridge')),
    );
    expect(top('Two stops past the bridge'), lessThan(top('Example author')));
    expect(top('Example author'), lessThan(top('Search shows')));

    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(asked.episodes, ['started', 'new']);

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.byType(PodcastsScreen), findsOneWidget);
  });

  testWidgets('no shows yet: one button to find some', (tester) async {
    radioTabPage.value = RadioTabPage.podcasts;
    await pumpRadio(tester, nothingSpoken: true);
    expect(find.text('No shows yet'), findsOneWidget);
    expect(find.text('Search shows'), findsOneWidget);
    expect(focus(), 'TV radio');
  });

  testWidgets('audiobooks: the started one first, OK goes on with it', (
    tester,
  ) async {
    radioTabPage.value = RadioTabPage.audiobooks;
    await pumpRadio(tester);
    expect(find.text('3 h left'), findsOneWidget);
    expect(find.text('5 h'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Salt and Copper')).dy,
      lessThan(tester.getTopLeft(find.text('The Lighthouse Almanac')).dy),
    );
    await press(tester, LogicalKeyboardKey.select);
    expect(asked.books, ['salt']);
  });

  testWidgets('no audiobooks: the way to add a folder', (tester) async {
    radioTabPage.value = RadioTabPage.audiobooks;
    await pumpRadio(tester, nothingSpoken: true);
    expect(find.text('Add your audiobooks'), findsOneWidget);
    expect(find.text('Add a folder'), findsOneWidget);
  });

  testWidgets('Back leads to the tabs, and from them out of the page', (
    tester,
  ) async {
    await pumpRadio(tester);
    final navigator = tab.currentState!;
    expect(await navigator.maybePop(), isTrue);
    await tester.pump();
    await tester.pump();
    expect(focus(), 'TV radio tabs');
    expect(await navigator.maybePop(), isFalse);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focus(), 'TV radio');
  });
}
