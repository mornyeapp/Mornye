import 'dart:async';
import 'dart:math' show max;

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kPressTimeout;
import 'package:flutter/rendering.dart' show RenderSliverToBoxAdapter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/radio/radio_screen.dart';
import 'package:mornye/theme/app_scroll_physics.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/radio/media_wall.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/radio/radio_station_cards.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';
import 'package:mornye/widgets/radio/radio_tab_toolbar.dart';
import 'package:mornye/widgets/radio/radio_tuner.dart';
import 'package:mornye/widgets/radio/radio_view.dart';
import 'package:mornye/widgets/song_menu/lifted_cover.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart' show backButton, openSurfaces;
import 'support/painted_objects.dart';
import 'support/tooltip_finder.dart';

RadioStation _station(String key, {String country = 'Germany'}) => RadioStation(
  id: RadioStation.directoryIdFor('uuid-$key'),
  directoryId: 'uuid-$key',
  name: 'Station $key',
  streamUrl: 'https://$key.example.com/live',
  country: country,
  tags: const ['jazz', 'blues', 'news'],
  codec: 'MP3',
  bitrate: 128,
);

final _a = _station('A');
final _b = _station('B');
final _c = _station('C');

/// Saved stations in memory; records what the screen asked for.
class _Radio extends RadioNotifier {
  _Radio({
    this.favorites = const [],
    this.recents = const [],
    this.loaded = true,
  });

  final List<RadioStation> favorites;
  final List<RadioStation> recents;

  /// False waits for [load].
  final bool loaded;
  final played = <(RadioStation, List<RadioStation>?)>[];
  final added = <(String, String?)>[];
  final moves = <(int, int)>[];
  final imports = <List<RadioStation>>[];

  @override
  RadioState build() => loaded ? _saved : RadioState();

  RadioState get _saved =>
      RadioState(favorites: favorites, recents: recents, isLoaded: true);

  void load() => state = _saved;

  @override
  Future<bool> toggleFavorite(RadioStation station) async {
    if (state.isFavorite(station.id)) {
      state = state.copyWith(
        favorites: [
          for (final saved in state.favorites)
            if (saved.id != station.id) saved,
        ],
      );
      return false;
    }
    state = state.copyWith(favorites: [...state.favorites, station]);
    return true;
  }

  @override
  Future<void> play(RadioStation station, {List<RadioStation>? among}) async {
    played.add((station, among));
  }

  @override
  Future<RadioStation> addCustom(String url, {String? name}) async {
    final station = RadioStation.custom(url, name: name);
    added.add((url, name));
    state = state.copyWith(favorites: [...state.favorites, station]);
    return station;
  }

  final renames = <(String, String)>[];

  @override
  Future<bool> rename(String stationId, String name) async {
    renames.add((stationId, name));
    return true;
  }

  @override
  Future<int> importStations(List<RadioStation> stations) async {
    imports.add(stations);
    state = state.copyWith(favorites: [...state.favorites, ...stations]);
    return stations.length;
  }

  @override
  Future<void> reorderFavorites(int oldIndex, int newIndex) async {
    moves.add((oldIndex, newIndex));
  }

  @override
  Future<int> refreshFavorites() async => 0;
}

/// A directory that answers from [stations] or fails with [failure].
class _Directory extends RadioDirectory {
  _Directory({this.stations = const [], this.failure});

  final List<RadioStation> stations;
  RadioDirectoryFailure? failure;
  bool countriesFail = false;
  final queries = <RadioStationQuery>[];

  Future<List<RadioStation>> _answer(int limit) async {
    final failure = this.failure;
    if (failure != null) throw RadioDirectoryException(failure);
    return stations.take(limit).toList();
  }

  @override
  Future<List<RadioStation>> search(RadioStationQuery query) async {
    final popular = query.name.isEmpty && query.tag.isEmpty;
    if (popular && query.offset == 0) return _answer(query.limit);
    queries.add(query);
    final failure = this.failure;
    if (failure != null) throw RadioDirectoryException(failure);
    if (query.offset > 0) return const [];
    final name = query.name.toLowerCase();
    return [
      for (final station in stations)
        if (station.name.toLowerCase().contains(name)) station,
    ];
  }

  @override
  Future<List<RadioStation>> topInCountry(
    String countryCode, {
    RadioStationOrder order = RadioStationOrder.clicks,
    int limit = 50,
    int offset = 0,
  }) => _answer(limit);

  @override
  Future<List<RadioStation>> topByClicks({int limit = 50}) => _answer(limit);

  @override
  Future<List<RadioCountry>> countries() async {
    if (countriesFail) {
      throw const RadioDirectoryException(RadioDirectoryFailure.offline);
    }
    return _countries;
  }

  static const _countries = [
    RadioCountry(name: 'Germany', code: 'DE', stationCount: 3),
    RadioCountry(name: 'Japan', code: 'JP', stationCount: 2),
  ];

  @override
  Future<List<RadioTag>> tags({int limit = 100}) async => const [
    RadioTag(name: 'jazz', stationCount: 5),
  ];
}

class _Files extends RadioStationFiles {
  _Files(this.text);

  final String text;
  String? exported;

  @override
  Future<RadioPickedFile?> pick() async => (name: 'list.m3u', text: text);

  @override
  Future<bool> export(String text, {Rect? origin}) async {
    exported = text;
    return true;
  }
}

Future<void> _pump(
  WidgetTester tester, {
  required bool mornye,
  required _Radio radio,
  _Directory? directory,
  StreamProbe? probe,
  List<Uri>? probed,
  _Files? files,
  MediaItem? current,
  Stream<MediaItem?>? playing,
  bool showHeader = true,
  double width = 390,
  bool inTab = false,
  bool motion = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        radioProvider.overrideWith(() => radio),
        radioDirectoryProvider.overrideWithValue(
          directory ?? _Directory(stations: [_a, _b, _c]),
        ),
        radioListenerCountryProvider.overrideWithValue('DE'),
        radioStreamProbeProvider.overrideWithValue((url) async {
          probed?.add(url);
          return probe ??
              FailedStreamProbe(
                StreamOpenException(StreamOpenFailure.network, url: url),
              );
        }),
        radioStationFilesProvider.overrideWithValue(files ?? _Files('')),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => playing ?? Stream.value(current),
        ),
        playbackPlayingProvider.overrideWith((ref) => true),
        playbackLoadingProvider.overrideWith((ref) => false),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        // The app's own on Android.
        scrollBehavior: const MaterialScrollBehavior().copyWith(
          physics: const AndroidGlideScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Still skeletons and indicators, so the tree settles.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: !motion),
          child: child!,
        ),
        home: inTab
            ? Scaffold(
                body: RadioTabScope(
                  labels: const ['Live radio', 'Podcasts', 'Audiobooks'],
                  selected: 0,
                  onSelected: (_) {},
                  child: const RadioView(showHeader: false),
                ),
              )
            : showHeader
            ? const RadioScreen()
            : const Scaffold(body: RadioView(showHeader: false)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(findByTooltip('Show menu').first);
  await tester.pumpAndSettle();
}

/// Shows the search field, which a Material phone keeps behind a button.
Future<void> _openSearch(WidgetTester tester, {required bool mornye}) async {
  if (mornye) return;
  await tester.tap(findByTooltip('Search stations'));
  await tester.pumpAndSettle();
}

/// Opens Add a station, which a Material phone keeps in More.
Future<void> _openAdd(WidgetTester tester, {required bool mornye}) async {
  if (mornye) {
    await tester.tap(findByTooltip('Add a station'));
  } else {
    await _openMore(tester);
    await tester.tap(find.text('Add a station'));
  }
  await tester.pumpAndSettle();
}

/// The first field of Add a station. Mornye's page has its search before it.
Finder _linkField({required bool mornye}) =>
    find.byType(EditableText).at(mornye ? 1 : 0);

MediaItem _playing(RadioStation station) => MediaItem(
  id: station.id,
  title: station.name,
  extras: {'kind': 'radio', 'collectionId': station.id},
);

/// [station]'s logo in a row of the page.
Finder _logo(RadioStation station) => find.descendant(
  of: find.byType(RadioLogoRow),
  matching: find.byWidgetPredicate(
    (widget) => widget is RadioLogoTile && widget.station == station,
  ),
);

/// [station]'s logo on the dial.
Finder _dialLogo(RadioStation station) => find.descendant(
  of: find.byType(RadioTuner),
  matching: find.byWidgetPredicate(
    (widget) => widget is RadioStationArtwork && widget.station == station,
  ),
);

final _column = find.byKey(const ValueKey('media-wall-column'));

Finder _inColumn(String label) =>
    find.descendant(of: _column, matching: find.text(label));

void main() {
  testWidgets('a Material phone builds unchanged Radio filters once', (
    tester,
  ) async {
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is ChoiceChipRow) builds++;
    };
    // Two stations leave the default genre list intact. The country
    // changes from its code to its name while the stations load.
    await _pump(
      tester,
      mornye: false,
      radio: _Radio(),
      directory: _Directory(stations: [_a, _b]),
      showHeader: false,
      motion: true,
    );
    expect(find.text('Germany'), findsWidgets);
    expect(find.byType(RadioTuner), findsOneWidget);
    expect(builds, 1);
  });

  for (final mornye in [false, true]) {
    group(mornye ? 'Mornye' : 'Material', () {
      testWidgets('starts with the popular stations until one is saved', (
        tester,
      ) async {
        await _pump(tester, mornye: mornye, radio: _Radio());
        expect(find.text('Live radio'), findsWidgets);
        // The dial has what is popular; no heading stands over nothing.
        expect(find.byType(RadioTuner), findsOneWidget);
        expect(find.text('Your stations'), findsNothing);
        expect(find.text('No saved stations yet'), findsNothing);
        expect(find.textContaining('Tap the heart'), findsNothing);
        expect(find.byType(EmptyState), findsNothing);
        expect(find.text('Recently played'), findsNothing);
        expect(find.text('Popular near you'), findsOneWidget);
        expect(find.byType(RadioLogoTile), findsNWidgets(3));
        // Mornye captions a card's cover in small regular type.
        final caption = tester.widget<Text>(
          find.descendant(
            of: find.byType(RadioStationShelf),
            matching: find.text('Station A'),
          ),
        );
        expect(caption.style?.fontSize, mornye ? 13 : isNot(13));
        expect(find.text('Popular worldwide'), findsOneWidget);
        // Where it is from and what it plays, never how it is encoded.
        expect(find.text('Germany · Jazz, Blues'), findsOneWidget);
        expect(find.textContaining('kbps'), findsNothing);
        // The chips hold the genres, so Browse only leads to the lists.
        await tester.scrollUntilVisible(
          find.text('By country'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('By genre'), findsOneWidget);
        expect(find.byType(BrowseTileGrid), findsNothing);
      });

      testWidgets('the country button ends the heading in Mornye and leads '
          'the chips in Material', (tester) async {
        await _pump(tester, mornye: mornye, radio: _Radio());
        final button = find.byType(ExpressiveButton);
        // A Material phone leads them with the country as a quiet chip.
        expect(
          find.descendant(of: find.byType(ChoiceChipRow), matching: button),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(ChoiceChipRow),
            matching: find.widgetWithText(ActionChip, 'Germany'),
          ),
          mornye ? findsNothing : findsOneWidget,
        );
        final heading = find.ancestor(
          of: find.text('Popular near you'),
          matching: find.byType(RadioSectionHeading),
        );
        expect(
          find.descendant(
            of: heading,
            matching: find.byIcon(CupertinoIcons.chevron_up_chevron_down),
          ),
          mornye ? findsOneWidget : findsNothing,
        );
        // A heading that opens a list is marked with a chevron in Mornye.
        expect(
          find.descendant(
            of: heading,
            matching: find.byIcon(CupertinoIcons.forward),
          ),
          mornye ? findsOneWidget : findsNothing,
        );
      });

      testWidgets('a refresh names a country that opened as its code', (
        tester,
      ) async {
        final directory = _Directory(stations: [_a])..countriesFail = true;
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: directory,
        );
        expect(find.text('DE'), findsOneWidget);
        directory.countriesFail = false;
        await tester
            .widget<AppRefreshIndicator>(find.byType(AppRefreshIndicator))
            .onRefresh();
        await tester.pumpAndSettle();
        expect(find.text('DE'), findsNothing);
        expect(find.text('Germany'), findsWidgets);
      });

      testWidgets('a genre chip narrows the popular list in place', (
        tester,
      ) async {
        final directory = _Directory(stations: [_a, _b]);
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: directory,
        );
        expect(directory.queries, isEmpty);
        final chips = find.byType(ChoiceChipRow);
        final jazz = find.descendant(of: chips, matching: find.text('Jazz'));
        await tester.ensureVisible(jazz);
        await tester.pumpAndSettle();
        await tester.tap(jazz);
        await tester.pumpAndSettle();
        final query = directory.queries.single;
        expect(query.tag, 'jazz');
        expect(query.countryCode, 'DE');
        expect(find.text('Popular near you'), findsOneWidget);
        expect(find.text('Station B'), findsWidgets);

        final all = find.descendant(of: chips, matching: find.text('All'));
        await tester.ensureVisible(all);
        await tester.pumpAndSettle();
        await tester.tap(all);
        await tester.pumpAndSettle();
        expect(directory.queries, hasLength(1));
        expect(tester.takeException(), isNull);
      });

      testWidgets('lists the saved stations in their order', (tester) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(favorites: [_c, _a, _b]),
          directory: _Directory(),
        );
        final tiles = tester.widgetList<RadioLogoTile>(
          find.descendant(
            of: find.byType(RadioLogoRow),
            matching: find.byType(RadioLogoTile),
          ),
        );
        expect([for (final tile in tiles) tile.station], [_c, _a, _b]);
      });

      testWidgets('a tap plays the station with its list as the queue', (
        tester,
      ) async {
        final radio = _Radio(favorites: [_a, _b, _c]);
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
        );
        await tester.tap(_logo(_b));
        await tester.pumpAndSettle();
        expect(radio.played, hasLength(1));
        final (station, among) = radio.played.single;
        expect(station, _b);
        expect(among, [_a, _b, _c]);
      });

      testWidgets('recently played lists the recents and plays among them', (
        tester,
      ) async {
        final radio = _Radio(recents: [_b, _a]);
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
        );
        expect(find.text('Recently played'), findsOneWidget);
        await tester.tap(_logo(_a));
        await tester.pumpAndSettle();
        expect(radio.played.single.$2, [_b, _a]);
      });

      testWidgets('the heart saves and unsaves with undo', (tester) async {
        final radio = _Radio();
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(stations: [_a]),
        );
        await tester.tap(findByTooltip('Add to your stations'));
        await tester.pumpAndSettle();
        expect(radio.state.favorites, [_a]);
        // Saved, it is a logo of Your stations too.
        expect(find.byType(RadioLogoRow), findsOneWidget);
        expect(findByTooltip('Remove from your stations'), findsOneWidget);

        await tester.tap(findByTooltip('Remove from your stations'));
        await tester.pumpAndSettle();
        expect(radio.state.favorites, isEmpty);
        expect(find.text('Removed Station A'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(radio.state.favorites, [_a]);
      });

      testWidgets('search shows results in place, then none', (tester) async {
        final directory = _Directory(stations: [_a, _station('Jazz One')]);
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: directory,
        );
        await _openSearch(tester, mornye: mornye);
        await tester.enterText(find.byType(EditableText).first, 'jazz');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.text('Station Jazz One'), findsOneWidget);
        expect(find.text('Your stations'), findsNothing);
        expect(directory.queries.last.name, 'jazz');

        await tester.enterText(find.byType(EditableText).first, 'nothing');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.text('No stations found'), findsOneWidget);

        if (mornye) return;
        // Back closes a Material phone's field, and the page returns.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(AppSearchField), findsNothing);
        expect(find.byType(RadioTuner), findsOneWidget);
      });

      testWidgets('a directory failure offers Try again', (tester) async {
        final directory = _Directory(
          stations: [_a],
          failure: RadioDirectoryFailure.offline,
        );
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: directory,
        );
        // A Material phone says it in the shared notice: what failed, then why.
        expect(find.text('Could not load stations'), findsOneWidget);
        expect(find.byType(ErrorCard), mornye ? findsNothing : findsOneWidget);
        const offline =
            'You are offline. Connect to the internet and try again.';
        expect(find.text(offline), findsOneWidget);
        expect(find.text('Station A'), findsNothing);

        directory.failure = null;
        await tester.tap(find.text(mornye ? 'Try again' : 'Retry'));
        await tester.pumpAndSettle();
        expect(find.text(offline), findsNothing);
        expect(find.text('Station A'), findsWidgets);
      });

      testWidgets('a failed search words the failure', (tester) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: _Directory(failure: RadioDirectoryFailure.timeout),
        );
        await _openSearch(tester, mornye: mornye);
        await tester.enterText(find.byType(EditableText).first, 'jazz');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(
          find.text('The station directory took too long to answer.'),
          findsOneWidget,
        );
        expect(find.text('Try again'), findsOneWidget);
      });

      testWidgets('adds a station by its link', (tester) async {
        final radio = _Radio();
        final probed = <Uri>[];
        final link = 'https://stream.example.com/live';
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
          probed: probed,
          probe: AudioStreamProbe(
            url: Uri.parse(link),
            finalUrl: Uri.parse(link),
            contentType: 'audio/mpeg',
            icy: const IcyHeaders(name: 'Example FM', bitrate: 128),
          ),
        );
        await _openAdd(tester, mornye: mornye);
        if (!mornye) {
          // The form is the next page of More.
          expect(openSurfaces(), 1);
          await tester.tap(backButton());
          await tester.pumpAndSettle();
          expect(find.text('Import stations').hitTestable(), findsOne);
          await tester.tap(find.text('Add a station'));
          await tester.pumpAndSettle();
        }
        await tester.enterText(_linkField(mornye: mornye), link);
        await tester.pump();
        await tester.tap(find.text('Check link'));
        await tester.pumpAndSettle();
        expect(probed, [Uri.parse(link)]);
        expect(find.text('Found Example FM'), findsOneWidget);

        await tester.tap(find.text('Add station'));
        await tester.pumpAndSettle();
        expect(radio.added, [(link, 'Example FM')]);
        expect(find.text('Added Example FM to your stations'), findsOneWidget);
      });

      testWidgets('words a link that is not audio', (tester) async {
        final link = 'https://example.com/station';
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: _Directory(),
          probe: FailedStreamProbe(
            StreamOpenException(
              StreamOpenFailure.notAudio,
              url: Uri.parse(link),
            ),
          ),
        );
        await _openAdd(tester, mornye: mornye);
        await tester.enterText(_linkField(mornye: mornye), link);
        await tester.pump();
        await tester.tap(find.text('Check link'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            "This link does not lead to audio. Paste the stream link, not "
            "the station's web page.",
          ),
          findsOneWidget,
        );
        expect(find.text('Add anyway'), findsNothing);
        expect(find.text('Add station'), findsNothing);
      });

      testWidgets('words a server error and offers Add anyway', (tester) async {
        final radio = _Radio();
        final link = 'https://down.example.com/live';
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
          probe: FailedStreamProbe(
            StreamOpenException(
              StreamOpenFailure.unavailable,
              url: Uri.parse(link),
              statusCode: 404,
            ),
          ),
        );
        await _openAdd(tester, mornye: mornye);
        await tester.enterText(_linkField(mornye: mornye), link);
        await tester.pump();
        await tester.tap(find.text('Check link'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'The server did not send a stream for this link (error 404).',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Add anyway'));
        await tester.pumpAndSettle();
        expect(radio.added, [(link, null)]);
      });

      testWidgets('a link that is not a web link is refused unprobed', (
        tester,
      ) async {
        final probed = <Uri>[];
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: _Directory(),
          probed: probed,
        );
        await _openAdd(tester, mornye: mornye);
        await tester.enterText(
          _linkField(mornye: mornye),
          'ftp://example.com/live',
        );
        await tester.pump();
        await tester.tap(find.text('Check link'));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a link that starts with http:// or https://.'),
          findsOneWidget,
        );
        expect(probed, isEmpty);
      });

      testWidgets('import reports how many stations were added', (
        tester,
      ) async {
        final radio = _Radio();
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
          files: _Files(
            '#EXTM3U\n'
            '#EXTINF:-1,First\nhttps://one.example.com/live\n'
            '#EXTINF:-1,Second\nhttps://two.example.com/live\n',
          ),
        );
        await _openMore(tester);
        await tester.tap(find.text('Import stations'));
        await tester.pumpAndSettle();
        expect(radio.imports.single.map((station) => station.name), [
          'First',
          'Second',
        ]);
        expect(find.text('Added 2 stations'), findsOneWidget);
      });

      testWidgets('export hands over the M3U text', (tester) async {
        final files = _Files('');
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(favorites: [_a]),
          directory: _Directory(),
          files: files,
        );
        await _openMore(tester);
        await tester.tap(find.text('Export stations'));
        await tester.pumpAndSettle();
        expect(files.exported, contains('https://A.example.com/live'));
      });

      testWidgets('marks the playing station', (tester) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(favorites: [_a, _b]),
          directory: _Directory(),
          current: _playing(_a),
        );
        Finder mark(RadioStation station) => find.descendant(
          of: _logo(station),
          matching: find.byType(NowPlayingIndicator),
        );
        expect(mark(_a), findsOneWidget);
        expect(mark(_b), findsNothing);
        // The dial says it too, beside the song on air.
        expect(
          find.descendant(
            of: find.byType(RadioTuner),
            matching: find.byType(NowPlayingIndicator),
          ),
          findsOneWidget,
        );
      });

      testWidgets('a long press on a saved station opens its menu', (
        tester,
      ) async {
        final radio = _Radio(favorites: [_a]);
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
        );
        await tester.longPress(_logo(_a));
        await tester.pumpAndSettle();
        // The menu shows the station as its tile does, name mark included.
        expect(
          find.descendant(
            of: find.byType(CoverFlight),
            matching: find.byType(RadioStationArtwork),
          ),
          mornye ? findsNothing : findsWidgets,
        );
        await tester.tap(
          find.text(mornye ? 'Remove from your stations' : 'Loved'),
        );
        await tester.pumpAndSettle();
        expect(radio.state.favorites, isEmpty);
        // A Material phone says so in place; the menu stays.
        if (!mornye) expect(find.text('Love'), findsOneWidget);
      });

      testWidgets('a saved station takes another name from its menu', (
        tester,
      ) async {
        final radio = _Radio(favorites: [_a]);
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
        );
        await tester.longPress(_logo(_a));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rename station'));
        await tester.pumpAndSettle();
        if (!mornye) {
          // The name is asked on a page of the menu, with Back to it.
          expect(openSurfaces(), 1);
          await tester.tap(backButton());
          await tester.pumpAndSettle();
          expect(radio.renames, isEmpty);
          await tester.tap(find.text('Rename station').hitTestable());
          await tester.pumpAndSettle();
          expect(openSurfaces(), 1);
        }
        final field = find.byType(EditableText).last;
        expect(tester.widget<EditableText>(field).controller.text, _a.name);
        await tester.enterText(field, 'Morning station');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(radio.renames, [(_a.id, 'Morning station')]);
      });

      testWidgets('without the page header Add and More follow the search', (
        tester,
      ) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: _Directory(),
          showHeader: false,
        );
        expect(find.text('Live radio'), findsNothing);
        // A Material phone hands its tools to the tab's title line.
        expect(
          findByTooltip('Add a station'),
          mornye ? findsOneWidget : findsNothing,
        );
        if (!mornye) return;
        await _openMore(tester);
        expect(find.text('Import stations'), findsOneWidget);
      });

      testWidgets('turning the dial tunes in while radio plays', (
        tester,
      ) async {
        final radio = _Radio(favorites: [_a, _b, _c]);
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
          current: _playing(_a),
        );
        Finder name(RadioStation station) => find.descendant(
          of: find.byType(RadioTuner),
          matching: find.text(station.name),
        );
        expect(name(_a), findsOneWidget);
        await tester.drag(_dialLogo(_a), const Offset(-150, 0));
        await tester.pumpAndSettle();
        expect(name(_b), findsOneWidget);
        // It waits a moment, in case the dial turns on.
        expect(radio.played, isEmpty);
        await tester.pump(const Duration(milliseconds: 400));
        expect(radio.played.single.$1, _b);
      });

      testWidgets('turning the dial starts nothing on its own', (tester) async {
        final radio = _Radio(favorites: [_a, _b, _c]);
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          directory: _Directory(),
        );
        // The ticks turn it as the logos do.
        await tester.drag(
          find.byKey(const ValueKey('radio-dial')),
          const Offset(-40, 0),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        expect(radio.played, isEmpty);
        // A tap on the logo at the needle plays it among the dial's.
        await tester.tap(_dialLogo(_b));
        await tester.pumpAndSettle();
        expect(radio.played.single.$1, _b);
        expect(radio.played.single.$2, [_a, _b, _c]);
      });

      testWidgets('turning the dial builds nothing and repaints the tuner '
          'only', (tester) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(favorites: [_a, _b, _c]),
          directory: _Directory(),
        );
        final logo = _dialLogo(_a);
        final gesture = await tester.startGesture(tester.getCenter(logo));
        await gesture.moveBy(const Offset(-24, 0));
        await tester.pump();
        final before = tester.getRect(logo);
        late List<Object> painted;
        final built = await builtWidgets(() async {
          painted = await paintedObjects(() async {
            await gesture.moveBy(const Offset(-12, 0));
            await tester.pump();
          });
        });
        // It still gives way as it leaves the needle.
        expect(tester.getRect(logo).center.dx, lessThan(before.center.dx));
        expect(tester.getRect(logo).width, lessThan(before.width));
        expect(built, isEmpty);
        expect(painted, isNotEmpty);
        // Every part of the page stands in one of these.
        expect(painted.whereType<RenderSliverToBoxAdapter>(), isEmpty);
        await gesture.up();
        await tester.pumpAndSettle();
      });

      for (final count in [5, 12]) {
        testWidgets('a flick rests on a station, of $count', (tester) async {
          await _pump(
            tester,
            mornye: mornye,
            radio: _Radio(),
            directory: _Directory(
              stations: [for (var n = 0; n < count; n++) _station('$n')],
            ),
          );
          final logos = find.descendant(
            of: find.byType(RadioTuner),
            matching: find.byType(PageView),
          );
          double page() => tester.widget<PageView>(logos).controller!.page!;
          for (final part in [
            logos,
            find.byKey(const ValueKey('radio-dial')),
          ]) {
            final from = page();
            await tester.timedDrag(
              part,
              const Offset(-60, 0),
              const Duration(milliseconds: 100),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(page(), greaterThan(from));
            expect(page(), moreOrLessEquals(page().roundToDouble()));
          }
        });
      }

      testWidgets('the dial opens on the station played last', (tester) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(recents: [_c]),
          directory: _Directory(
            stations: [for (var n = 0; n < 9; n++) _station('$n'), _a, _b, _c],
          ),
        );
        expect(
          find.descendant(
            of: find.byType(RadioTuner),
            matching: find.text('Station C'),
          ),
          findsOneWidget,
        );
        expect(
          tester.getCenter(_dialLogo(_c)).dx,
          closeTo(tester.getCenter(find.byType(RadioTuner)).dx, 1),
        );
      });
    });
  }

  testWidgets('a Material phone sets the popular logos three across', (
    tester,
  ) async {
    await _pump(tester, mornye: false, radio: _Radio(), showHeader: false);
    final tiles = find.byType(RadioLogoTile);
    final first = tester.getRect(tiles.at(0));
    expect(first.left, 16);
    expect(tester.getRect(tiles.at(2)).top, first.top);
    expect(tester.getRect(tiles.at(2)).right, closeTo(390 - 16, 0.5));
    // Headings stand at the large title's 24; the heading opens the list.
    expect(tester.getTopLeft(find.text('Popular near you')).dx, 24);
    expect(find.text('Show all'), findsNothing);
    expect(find.bySemanticsLabel('Show all Popular near you'), findsOneWidget);
    // Shelf cards take Home's 148 at radius 16.
    expect(tester.getSize(find.byType(RadioStationCard).first).width, 148);
    // The country chip opens the picker.
    final country = find.widgetWithText(ActionChip, 'Germany');
    await tester.ensureVisible(country);
    await tester.pumpAndSettle();
    await tester.tap(country);
    await tester.pumpAndSettle();
    expect(find.text('Japan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material phone keeps two buttons on its title line, with '
      'Add in More', (tester) async {
    await _pump(tester, mornye: false, radio: _Radio());
    final tools = find.descendant(
      of: find.byType(HeaderToolbarGroup),
      matching: find.byType(IconButton),
    );
    expect(tools, findsNWidgets(2));
    expect(findByTooltip('Search stations'), findsOneWidget);
    await _openMore(tester);
    expect(find.text('Add a station'), findsOneWidget);
  });

  testWidgets('what a link leads to opens its room in the sheet', (
    tester,
  ) async {
    final link = 'https://example.com/station';
    await _pump(
      tester,
      mornye: false,
      motion: true,
      radio: _Radio(),
      directory: _Directory(),
      probe: FailedStreamProbe(
        StreamOpenException(
          StreamOpenFailure.unavailable,
          url: Uri.parse(link),
          statusCode: 404,
        ),
      ),
    );
    await _openAdd(tester, mornye: false);
    final field = _linkField(mornye: false);
    await tester.enterText(field, link);
    await tester.pumpAndSettle();
    // The button stands under the result, the sheet on the bottom edge.
    double room() =>
        tester.getTopLeft(find.text('Check link')).dy -
        tester.getTopLeft(field).dy;
    final from = room();
    await tester.tap(find.text('Check link'));
    var last = from;
    var step = 0.0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      step = max(step, (room() - last).abs());
      last = room();
    }
    expect(last - from, greaterThan(20));
    expect(step, lessThan((last - from) * .5));

    // Another link folds the result away again.
    await tester.enterText(field, '$link/live');
    await tester.pumpAndSettle();
    expect(room(), moreOrLessEquals(from));
    expect(find.text('Add anyway').hitTestable(), findsNothing);
  });

  group('Material phone press', () {
    /// The drawn width of [text] over its laid out width.
    double scale(WidgetTester tester, Finder text) =>
        tester.getRect(text).width /
        tester.renderObject<RenderBox>(text).size.width;

    testWidgets('a saved station gives under a press', (tester) async {
      final radio = _Radio(favorites: [_a]);
      await _pump(
        tester,
        mornye: false,
        radio: radio,
        directory: _Directory(),
        motion: true,
      );
      final mark = find.descendant(
        of: _logo(_a),
        matching: find.byType(RadioStationArtwork),
      );
      final gesture = await tester.startGesture(tester.getCenter(mark));
      await tester.pump(kPressTimeout);
      // Frame by frame, as a screen draws: in a scroll view the press
      // deepens after its first frames, which one long pump skips.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scale(tester, mark), lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scale(tester, mark), 1);
      expect(radio.played, hasLength(1));
    });

    testWidgets('a station\'s heart pops in when it is saved', (tester) async {
      await _pump(tester, mornye: false, radio: _Radio(), motion: true);
      final button = find.descendant(
        of: find.byType(RadioTuner),
        matching: find.byType(AppIconButton),
      );
      AppIconButton heart() => tester.widget<AppIconButton>(button);
      expect(heart().selectedSwap, GlyphSwapKind.love);
      expect(heart().isSelected, isFalse);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(heart().isSelected, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a heading that opens its list gives under a press', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MediaSectionHeading(
              title: 'Popular',
              onShowAll: () => opened++,
            ),
          ),
        ),
      );
      final title = find.text('Popular');
      final gesture = await tester.startGesture(tester.getCenter(title));
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 200));
      expect(scale(tester, title), lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scale(tester, title), 1);
      expect(opened, 1);
    });
  });

  group('Mornye computer', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() => debugDesktopPlatformOverride = null);

    testWidgets('sets the stations as a wall beside a column of genres', (
      tester,
    ) async {
      final directory = _Directory(stations: [_a, _b, _c]);
      await _pump(
        tester,
        mornye: true,
        radio: _Radio(),
        directory: directory,
        width: 1200,
      );
      expect(find.byType(ChoiceChipRow), findsNothing);
      // The search is a short toolbar field, not a bar across the page.
      final search = tester.getSize(find.byType(AppSearchField));
      expect(search.height, AppSearchField.compactHeight);
      expect(search.width, lessThanOrEqualTo(320));
      expect(find.byType(RadioTuner), findsNothing);
      final column = tester.getRect(_column);
      final wall = tester.getRect(find.byType(MediaWallTile).first);
      expect(wall.left, greaterThan(column.right));
      expect(wall.top, closeTo(column.top + 10, 0.5));

      await tester.tap(_inColumn('Jazz'));
      await tester.pumpAndSettle();
      expect(directory.queries.last.tag, 'jazz');
      expect(directory.queries.last.countryCode, 'DE');
      expect(tester.takeException(), isNull);
    });

    testWidgets('in the Radio tab, the search and buttons join the '
        'toolbar', (tester) async {
      await _pump(
        tester,
        mornye: true,
        radio: _Radio(),
        width: 1200,
        inTab: true,
      );
      for (final part in [
        find.byType(MornyeSegmentedControl),
        find.byType(AppSearchField),
        findByTooltip('Add a station'),
        findByTooltip('More'),
      ]) {
        expect(tester.getCenter(part).dy, closeTo(26, 0.5));
      }
      expect(tester.getSize(find.byType(AppSearchField)).width, 220);
      // The wall sits under the large title, with no search row.
      final title = tester.getRect(find.text('Radio'));
      final wall = tester.getRect(find.byType(MediaWallTile).first);
      expect(wall.top - title.bottom, lessThan(60));

      await tester.tap(findByTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Import stations'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  for (final mornye in [false, true]) {
    group('${mornye ? 'Mornye' : 'Material'} computer wall', () {
      setUp(() => debugDesktopPlatformOverride = true);
      tearDown(() => debugDesktopPlatformOverride = null);

      Future<TestGesture> point(WidgetTester tester, Finder at) async {
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(at));
        await tester.pumpAndSettle();
        return mouse;
      }

      testWidgets('leads with the station on air, twice as large', (
        tester,
      ) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(recents: [_b]),
          showHeader: false,
          width: 1200,
          current: _playing(_b),
        );
        final lead = find.byKey(const ValueKey('radio-wall-lead'));
        final logo = tester.widget<RadioStationArtwork>(
          find.descendant(of: lead, matching: find.byType(RadioStationArtwork)),
        );
        expect(logo.station, _b);
        final other = tester.getSize(find.byKey(ValueKey(_a.id)).first);
        expect(
          tester.getSize(lead).width,
          closeTo(other.width * 2 + MediaWallLayout.gap, 0.5),
        );
      });

      testWidgets('shows a station and its heart under the pointer, and '
          'plays it on a click', (tester) async {
        final radio = _Radio();
        await _pump(
          tester,
          mornye: mornye,
          radio: radio,
          showHeader: false,
          width: 1200,
        );
        final tile = find.byType(MediaWallTile).at(1);
        expect(find.byKey(const ValueKey('media-wall-detail')), findsNothing);
        await point(tester, tile);
        expect(
          find.descendant(
            of: tile,
            matching: find.text('Germany · Jazz, Blues'),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: tile,
            matching: findByTooltip('Add to your stations'),
          ),
        );
        await tester.pumpAndSettle();
        expect(radio.state.favorites, [_b]);
        expect(radio.played, isEmpty);
        await tester.tapAt(tester.getTopLeft(tile) + const Offset(30, 60));
        await tester.pumpAndSettle();
        expect(radio.played.single.$1, _b);
      });

      testWidgets('the column opens the saved and the recent stations', (
        tester,
      ) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(recents: [_c, _b]),
          showHeader: false,
          width: 1200,
        );
        List<RadioStation> shown() => [
          for (final tile in tester.widgetList<RadioStationArtwork>(
            find.byType(RadioStationArtwork),
          ))
            tile.station,
        ];
        await tester.tap(_inColumn('Recently played'));
        await tester.pumpAndSettle();
        expect(shown(), [_c, _b]);
        // Nothing saved yet: the wall says how to.
        await tester.tap(_inColumn('Your stations'));
        await tester.pumpAndSettle();
        expect(find.text('No saved stations yet'), findsOneWidget);
        await tester.tap(_inColumn('All'));
        await tester.pumpAndSettle();
        // The one played last leads.
        expect(shown().first, _c);
      });

      testWidgets('the column holds still while the wall scrolls', (
        tester,
      ) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: _Directory(
            stations: [for (var n = 0; n < 90; n++) _station('$n')],
          ),
          showHeader: false,
          width: 1000,
        );
        final all = tester.getRect(_inColumn('All'));
        final tile = tester.getTopLeft(find.byType(MediaWallTile).first);
        await tester.dragFrom(const Offset(700, 900), const Offset(0, -60));
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byType(MediaWallTile).first).dy,
          lessThan(tile.dy),
        );
        await tester.dragFrom(const Offset(700, 900), const Offset(0, -300));
        await tester.pumpAndSettle();
        final moved = tester.getRect(_inColumn('All'));
        expect(moved.top, lessThanOrEqualTo(all.top));
        expect(moved.top, greaterThan(all.top - 120));
        // Still there to click.
        await tester.tap(_inColumn('Jazz'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('a narrow pane sets the choices as chips', (tester) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          showHeader: false,
          width: 520,
        );
        expect(_column, findsNothing);
        expect(find.byType(ChoiceChipRow), findsOneWidget);
        expect(find.byType(MediaWallTile), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('a tablet takes the phone look with more logos a row', (
    tester,
  ) async {
    await _pump(
      tester,
      mornye: false,
      radio: _Radio(),
      directory: _Directory(
        stations: [for (var n = 0; n < 12; n++) _station('$n')],
      ),
      showHeader: false,
      width: 1000,
    );
    expect(find.byType(RadioTuner), findsOneWidget);
    final tiles = find.byType(RadioLogoTile);
    final top = tester.getTopLeft(tiles.first).dy;
    final across = [
      for (var i = 0; i < tiles.evaluate().length; i++)
        if (tester.getTopLeft(tiles.at(i)).dy == top) i,
    ];
    expect(across.length, greaterThan(4));
    // The heart stays by the name.
    final heart = tester.getCenter(
      find.descendant(
        of: find.byType(RadioTuner),
        matching: find.byType(AppIconButton),
      ),
    );
    expect(heart.dx - 500, lessThan(240));
    expect(find.widgetWithText(ActionChip, 'Germany'), findsOneWidget);
    expect(tester.getSize(find.byType(RadioStationCard).first).width, 148);
    expect(tester.takeException(), isNull);
  });

  /// How much of [at] shows, as the fades around it have it.
  double shown(WidgetTester tester, Finder at) {
    var opacity = 1.0;
    tester.element(at).visitAncestorElements((element) {
      opacity *= switch (element.widget) {
        Opacity(:final opacity) => opacity,
        FadeTransition(:final opacity) => opacity.value,
        SliverFadeTransition(:final opacity) => opacity.value,
        _ => 1,
      };
      return true;
    });
    return opacity;
  }

  final popular = find.text('Popular near you');

  testWidgets('a Material phone brings the saved stations in with the '
      'rest of the page', (tester) async {
    final radio = _Radio(favorites: [_a], recents: [_b], loaded: false);
    await _pump(tester, mornye: false, radio: radio, motion: true);
    radio.load();
    await tester.pump();
    expect(shown(tester, popular.last), lessThan(0.5));
    expect(shown(tester, find.text('Your stations')), lessThan(0.5));
    final top = tester.getTopLeft(popular.last).dy;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(popular).dy, top);
    expect(shown(tester, popular), 1);
  });

  testWidgets('the first saved station opens its row, the last one closes '
      'it', (tester) async {
    final radio = _Radio();
    await _pump(tester, mornye: false, radio: radio, motion: true);
    final without = tester.getTopLeft(popular).dy;
    await radio.toggleFavorite(_a);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(popular).dy, closeTo(without, 20));
    await tester.pumpAndSettle();
    final withRow = tester.getTopLeft(popular).dy;
    expect(withRow, greaterThan(without + 80));
    await radio.toggleFavorite(_a);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(popular).dy, closeTo(withRow, 20));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(popular).dy, without);
    expect(find.text('Your stations'), findsNothing);
  });

  testWidgets('a station that takes a place beside the dial\'s needle fades '
      'in', (tester) async {
    // As many as make the dial turn round.
    final radio = _Radio(
      favorites: [for (final key in 'ABCEFGH'.split('')) _station(key)],
    );
    await _pump(
      tester,
      mornye: false,
      radio: radio,
      directory: _Directory(),
      motion: true,
    );
    await radio.importStations([_station('D')]);
    await tester.pump();
    // The new last one stands before the first, the others stay.
    expect(shown(tester, _dialLogo(_station('D')).first), 0);
    expect(shown(tester, _dialLogo(_b).first), 1);
    await tester.pumpAndSettle();
    expect(shown(tester, _dialLogo(_station('D')).first), 1);
  });

  testWidgets('a computer\'s column waits for what the listener played', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final radio = _Radio(recents: [_a], loaded: false);
    await _pump(
      tester,
      mornye: false,
      radio: radio,
      showHeader: false,
      width: 1200,
      motion: true,
    );
    expect(_inColumn('Your stations'), findsNothing);
    radio.load();
    await tester.pumpAndSettle();
    expect(_inColumn('Your stations'), findsOneWidget);
    expect(_inColumn('Recently played'), findsOneWidget);
    debugDesktopPlatformOverride = null;
  });

  testWidgets('the country opens under the name it had last time', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    PageChoices.restore(await SharedPreferences.getInstance());
    addTearDown(PageChoices.debugReset);
    PageChoices.setRadioCountryName('DE', 'Germany');
    final directory = _Directory(stations: [_a, _b])..countriesFail = true;
    await _pump(tester, mornye: false, radio: _Radio(), directory: directory);
    expect(find.widgetWithText(ActionChip, 'Germany'), findsOneWidget);
    // Another country's name is not taken for it.
    expect(PageChoices.radioCountryName('JP'), isNull);
  });
}
