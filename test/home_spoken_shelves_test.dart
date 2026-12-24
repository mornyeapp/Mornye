import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/home_unfinished_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/podcasts/podcasts_screen.dart';
import 'package:mornye/screens/radio/radio_screen.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';

import 'support/fixed_settings.dart';

const _nothingYet = 'Nothing here yet';

const _show = PodcastShow(
  id: 'show-1',
  feedUrl: 'https://example.com/feed.xml',
  title: 'Example show',
);

PodcastEpisode _episode(String id, String title) => PodcastEpisode(
  id: id,
  showId: _show.id,
  guid: id,
  title: title,
  audioUrl: 'https://example.com/$id.mp3',
);

final _started = PodcastEpisodeView(
  episode: _episode('episode-1', 'Started episode'),
  show: _show,
  progress: MediaProgress(
    mediaId: 'episode-1',
    kind: MediaKind.episode,
    collectionId: _show.id,
    position: const Duration(minutes: 10),
    duration: const Duration(minutes: 22),
    finished: false,
    updatedAt: DateTime(2026, 11, 20),
  ),
);

final _latest = PodcastEpisodeView(
  episode: _episode('episode-2', 'Latest episode'),
  show: _show,
  isNew: true,
);

final _book = Audiobook(
  id: 'book-1',
  folderId: 'folder-1',
  rootSource: '/books',
  title: 'Example book',
  parts: [AudiobookPart(index: 0, source: '/books/one.m4b', title: 'One')],
  addedAt: DateTime(2026, 11),
);

final _bookProgress = AudiobookProgress(
  bookId: _book.id,
  currentPart: 0,
  position: const Duration(minutes: 30),
  listened: const Duration(minutes: 30),
  total: const Duration(hours: 2),
  started: true,
  finished: false,
  // Heard after the episode, so the book leads.
  updatedAt: DateTime(2026, 11, 22),
);

const _stations = [
  RadioStation(
    id: 'radio:custom:1',
    name: 'Example station',
    streamUrl: 'https://example.com/stream',
    country: 'Example country',
  ),
  RadioStation(
    id: 'radio:custom:2',
    name: 'Second station',
    streamUrl: 'https://example.com/second',
  ),
];

class _Played {
  final episodes = <String>[];
  final books = <String>[];
  final stations = <String>[];
}

class _Actions extends PodcastActions {
  _Actions(super.ref, this.played);

  final _Played played;

  @override
  Future<void> playEpisode(
    PodcastEpisode episode,
    PodcastShow show, {
    List<PodcastEpisode>? queue,
    Duration? position,
  }) async => played.episodes.add(episode.id);
}

class _Books extends AudiobookActions {
  _Books(this.played)
    : super(
        progress: MediaProgressStore.instance,
        player: (items, {required index, position}) async {},
        moveLoaded: (ids, {required finished}) async {},
      );

  final _Played played;

  @override
  Future<void> play(
    Audiobook book, {
    int? partIndex,
    Duration? position,
  }) async => played.books.add(book.id);
}

class _Radio extends RadioNotifier {
  _Radio(this.favorites, this.played);

  final List<RadioStation> favorites;
  final _Played played;

  @override
  RadioState build() => RadioState(favorites: favorites, isLoaded: true);

  @override
  Future<void> play(RadioStation station, {List<RadioStation>? among}) async =>
      played.stations.add(
        '${station.id} among '
        '${[for (final entry in among ?? const <RadioStation>[]) entry.id]}',
      );
}

Widget _home({
  required bool mornye,
  required _Played played,
  bool withData = true,
  bool player = true,
  bool radio = true,
  HomeLayout layout = const HomeLayout(),
}) => ProviderScope(
  overrides: [
    settingsProvider.overrideWith(
      () => FixedSettingsNotifier(
        AppSettings(
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          homeLayout: layout,
          showRadioTab: radio,
        ),
      ),
    ),
    homeRecommendationsProvider.overrideWith((ref) async => const <Track>[]),
    homeNewReleasesProvider.overrideWith(
      (ref) => Stream.value(const <WeeklyRelease>[]),
    ),
    extensionProvider.overrideWith(_Extensions.new),
    exploreProvider.overrideWith(_Explore.new),
    downloadHistoryProvider.overrideWith(_History.new),
    recentAccessProvider.overrideWith(_Recent.new),
    libraryMixesProvider.overrideWith((ref) async => const []),
    homeTopPicksProvider.overrideWith((ref) async => const <ExploreItem>[]),
    homeRecentlyAddedProvider.overrideWith(
      (ref) async => (items: const <UnifiedLibraryItem>[], trackCount: 0),
    ),
    homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
    homeOnRepeatProvider.overrideWith((ref) async => const []),
    homeLibraryAlbumsProvider.overrideWith(
      (ref) async => const <LibraryBrowseEntry>[],
    ),
    homeIncompleteAlbumCountProvider.overrideWith((ref) async => 0),
    homeRecognizedMissingProvider.overrideWith((ref) async => 0),
    homeQuickSongsProvider.overrideWith((ref) async => const []),
    playerUiEnabledProvider.overrideWithValue(player),
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => Stream<MediaItem?>.value(null),
    ),
    playbackResumeProvider.overrideWith((ref) async => null),
    podcastInProgressProvider.overrideWith(
      (ref) async => withData ? [_started] : const [],
    ),
    podcastLatestProvider.overrideWith(
      (ref) async => withData ? [_latest] : const [],
    ),
    audiobooksInProgressProvider.overrideWith(
      (ref) async =>
          withData ? [(book: _book, progress: _bookProgress)] : const [],
    ),
    radioProvider.overrideWith(
      () => _Radio(withData ? _stations : const [], played),
    ),
    podcastActionsProvider.overrideWith((ref) => _Actions(ref, played)),
    audiobookActionsProvider.overrideWith((ref) => _Books(played)),
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const HomeTab(mode: HomeTabMode.browse),
  ),
);

Future<void> _open(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(400, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(home);
  for (var frame = 0; frame < 6; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pump();
  await tester.tap(find.text(text));
  await tester.pump();
}

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('the three shelves show their items ($style)', (tester) async {
      final played = _Played();
      await _open(tester, _home(mornye: mornye, played: played));
      expect(tester.takeException(), isNull);

      expect(find.text('Pick up where you left off'), findsOneWidget);
      expect(find.text('New episodes'), findsOneWidget);
      expect(find.text('Your stations'), findsOneWidget);

      // The book was heard last, so it leads; each shows its time left.
      expect(
        tester.getTopLeft(find.text('Example book')).dx,
        lessThan(tester.getTopLeft(find.text('Started episode')).dx),
      );
      expect(find.text('1 h 30 min left'), findsOneWidget);
      expect(find.text('12 min left'), findsOneWidget);
      expect(find.text('Example country'), findsOneWidget);

      await _tap(tester, 'Example book');
      await _tap(tester, 'Started episode');
      await _tap(tester, 'Latest episode');
      await _tap(tester, 'Second station');
      expect(played.books, ['book-1']);
      expect(played.episodes, ['episode-1', 'episode-2']);
      expect(played.stations, [
        'radio:custom:2 among [radio:custom:1, radio:custom:2]',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Show all opens the podcasts and the radio pages ($style)', (
      tester,
    ) async {
      final played = _Played();
      await _open(tester, _home(mornye: mornye, played: played));
      await _tap(tester, 'New episodes');
      await tester.pumpAndSettle();
      expect(find.byType(PodcastsScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, 'Your stations');
      await tester.pumpAndSettle();
      expect(find.byType(RadioScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without data no shelf shows and Home says so ($style)', (
      tester,
    ) async {
      await _open(
        tester,
        _home(mornye: mornye, played: _Played(), withData: false),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Pick up where you left off'), findsNothing);
      expect(find.text('New episodes'), findsNothing);
      expect(find.text('Your stations'), findsNothing);
      expect(
        find.text(mornye ? _nothingYet : 'Your music starts here'),
        findsOneWidget,
      );
    });

    testWidgets('they do not make a Home without songs look full ($style)', (
      tester,
    ) async {
      await _open(tester, _home(mornye: mornye, played: _Played()));
      expect(find.text('Your stations'), findsOneWidget);
      expect(find.text(_nothingYet), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('they stay away with another app playing ($style)', (
      tester,
    ) async {
      await _open(
        tester,
        _home(mornye: mornye, played: _Played(), player: false),
      );
      expect(find.text('Pick up where you left off'), findsNothing);
      expect(find.text('New episodes'), findsNothing);
      expect(find.text('Your stations'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('they stay away while the Radio tab is off ($style)', (
      tester,
    ) async {
      await _open(
        tester,
        _home(mornye: mornye, played: _Played(), radio: false),
      );
      expect(find.text('Pick up where you left off'), findsNothing);
      expect(find.text('New episodes'), findsNothing);
      expect(find.text('Your stations'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a hidden shelf stays hidden ($style)', (tester) async {
      await _open(
        tester,
        _home(
          mornye: mornye,
          played: _Played(),
          layout: const HomeLayout().withVisible(HomeSection.stations, false),
        ),
      );
      expect(find.text('New episodes'), findsOneWidget);
      expect(find.text('Your stations'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  test('the Radio tab is on until switched off', () {
    expect(const AppSettings().showRadioTab, isTrue);
    expect(AppSettings.fromJson(const {}).showRadioTab, isTrue);
  });

  test('the sections need the built-in player and the Radio tab', () {
    for (final section in [
      HomeSection.spokenContinue,
      HomeSection.newEpisodes,
      HomeSection.stations,
    ]) {
      expect(const HomeLayout().shows(section), isTrue);
      for (final mornye in [false, true]) {
        expect(section.availableIn(mornye: mornye), isTrue);
        expect(section.availableIn(mornye: mornye, player: false), isFalse);
        expect(section.availableIn(mornye: mornye, radio: false), isFalse);
      }
    }
  });
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}
