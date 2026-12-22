import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kPressTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/radio/radio_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/radio/radio_station_cards.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/radio/radio_tab_toolbar.dart';
import 'package:mornye/widgets/radio/radio_view.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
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
  _Radio({this.favorites = const [], this.recents = const []});

  final List<RadioStation> favorites;
  final List<RadioStation> recents;
  final played = <(RadioStation, List<RadioStation>?)>[];
  final added = <(String, String?)>[];
  final moves = <(int, int)>[];
  final imports = <List<RadioStation>>[];

  @override
  RadioState build() =>
      RadioState(favorites: favorites, recents: recents, isLoaded: true);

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

/// The buttons of Your stations in reading order, by name.
List<String> _order(WidgetTester tester, List<String> names) {
  final shown = [
    for (final name in names)
      if (find.text(name).evaluate().isNotEmpty) name,
  ];
  shown.sort((a, b) {
    final first = tester.getTopLeft(find.text(a).first);
    final second = tester.getTopLeft(find.text(b).first);
    final rows = first.dy.compareTo(second.dy);
    return rows != 0 ? rows : first.dx.compareTo(second.dx);
  });
  return shown;
}

Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(findByTooltip('Show menu').first);
  await tester.pumpAndSettle();
}

void main() {
  for (final mornye in [false, true]) {
    group(mornye ? 'Mornye' : 'Material', () {
      testWidgets('explains an empty Your stations', (tester) async {
        await _pump(tester, mornye: mornye, radio: _Radio());
        expect(find.text('Live radio'), findsWidgets);
        expect(find.text('Your stations'), findsOneWidget);
        // One line of help, not a page of it: the stations come next. A
        // Material phone boxes it in one row with a short title.
        expect(find.textContaining('Tap the heart'), findsOneWidget);
        expect(
          find.text('No saved stations yet'),
          mornye ? findsNothing : findsOneWidget,
        );
        expect(find.byType(EmptyState), findsNothing);
        expect(find.text('Recently played'), findsNothing);
        expect(find.text('Popular near you'), findsOneWidget);
        // A row of the country's list and a card of the world's.
        expect(find.text('Station A'), findsNWidgets(2));
        // Mornye captions a card's cover in small regular type.
        final caption = tester.widget<Text>(
          find.descendant(
            of: find.byType(RadioStationShelf),
            matching: find.text('Station A'),
          ),
        );
        expect(caption.style?.fontSize, mornye ? 13 : isNot(13));
        expect(find.text('Popular worldwide'), findsOneWidget);
        // Country, two genres, then codec and bitrate.
        expect(
          find.text('Germany · Jazz, Blues · MP3 128 kbps'),
          findsNWidgets(3),
        );
        await tester.scrollUntilVisible(
          find.text('By country'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('By genre'), findsOneWidget);
        // Every genre is a tile to open.
        expect(
          find.descendant(
            of: find.byType(BrowseTileGrid),
            matching: find.text('Classical'),
          ),
          findsOneWidget,
        );
        // Mornye lists them as plain rows over hairlines, Material as tiles.
        expect(
          find.descendant(
            of: find.byType(BrowseTileGrid),
            matching: find.byType(Divider),
          ),
          mornye ? findsWidgets : findsNothing,
        );
      });

      testWidgets('a genre tile gives under a press in Material only', (
        tester,
      ) async {
        await _pump(tester, mornye: mornye, radio: _Radio(), motion: true);
        final genre = find.descendant(
          of: find.byType(BrowseTileGrid),
          matching: find.text('Classical'),
        );
        await tester.scrollUntilVisible(
          genre,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final gesture = await tester.startGesture(tester.getCenter(genre));
        await tester.pump(kPressTimeout);
        // Frame by frame, as a screen draws: in a scroll view the press
        // deepens after its first frames, which one long pump skips.
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final shown = tester.getRect(genre).width;
        final laid = tester.renderObject<RenderBox>(genre).size.width;
        expect(shown, mornye ? laid : lessThan(laid));
        await gesture.cancel();
        await tester.pumpAndSettle();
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
        expect(find.textContaining('Tap the heart'), findsNothing);
        expect(find.byType(RadioPresetTile), findsNWidgets(3));
        expect(_order(tester, ['Station A', 'Station B', 'Station C']), [
          'Station C',
          'Station A',
          'Station B',
        ]);
      });

      testWidgets('a narrow phone sets the saved stations in one column', (
        tester,
      ) async {
        Rect tile(int index) =>
            tester.getRect(find.byType(RadioPresetTile).at(index));
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(favorites: [_a, _b, _c]),
          directory: _Directory(),
        );
        // The default phone keeps two.
        expect(tile(1).top, tile(0).top);
        // A 360 dp phone at the largest Interface size.
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(favorites: [_a, _b, _c]),
          directory: _Directory(),
          width: 277,
        );
        expect(tile(1).left, tile(0).left);
        expect(tile(1).top, greaterThan(tile(0).bottom));
        expect(tester.takeException(), isNull);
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
        await tester.tap(find.text('Station B'));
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
        await tester.tap(find.text('Station A'));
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
        // Saved, it is a button of Your stations and a row of the list.
        expect(find.byType(RadioPresetTile), findsOneWidget);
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
        expect(find.text('Station A'), findsOneWidget);
      });

      testWidgets('a failed search words the failure', (tester) async {
        await _pump(
          tester,
          mornye: mornye,
          radio: _Radio(),
          directory: _Directory(failure: RadioDirectoryFailure.timeout),
        );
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
        await tester.tap(findByTooltip('Add a station'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText).at(1), link);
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
        await tester.tap(findByTooltip('Add a station'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText).at(1), link);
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
        await tester.tap(findByTooltip('Add a station'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText).at(1), link);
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
        await tester.tap(findByTooltip('Add a station'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(EditableText).at(1),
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
          current: MediaItem(
            id: _a.id,
            title: _a.name,
            extras: {'kind': 'radio', 'collectionId': _a.id},
          ),
        );
        final context = tester.element(find.text('Station A'));
        final colors = Theme.of(context).colorScheme;
        if (mornye) {
          // Mornye marks the current row by the accent title alone.
          final style = tester.widget<Text>(find.text('Station A')).style;
          final other = tester.widget<Text>(find.text('Station B')).style;
          expect(style?.color, colors.primary);
          expect(other?.color, isNot(colors.primary));
        } else {
          expect(find.byType(NowPlayingIndicator), findsOneWidget);
          expect(
            find.descendant(
              of: find.ancestor(
                of: find.text('Station A'),
                matching: find.byType(Row),
              ),
              matching: find.byType(NowPlayingIndicator),
            ),
            findsOneWidget,
          );
        }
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
        await tester.longPress(find.text('Station A'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove from your stations'));
        await tester.pumpAndSettle();
        expect(radio.state.favorites, isEmpty);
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
        expect(findByTooltip('Add a station'), findsOneWidget);
        await _openMore(tester);
        expect(find.text('Import stations'), findsOneWidget);
      });
    });
  }

  testWidgets('a Material phone boxes the station rows and sets the page '
      'as Home', (tester) async {
    await _pump(tester, mornye: false, radio: _Radio(), showHeader: false);
    final row = find.byType(RadioStationTile).first;
    final card = tester.widget<TrackCard>(
      find.descendant(of: row, matching: find.byType(TrackCard)),
    );
    expect(card.style, TrackCardStyle.filled);
    final art = tester.widget<RadioStationArtwork>(
      find.descendant(of: row, matching: find.byType(RadioStationArtwork)),
    );
    expect(art.size, materialRowCoverSize);
    expect(art.borderRadius, BorderRadius.circular(materialRowCoverRadius));
    // Headings stand at the large title's 24; the heading opens the list.
    expect(tester.getTopLeft(find.text('Popular near you')).dx, 24);
    expect(find.text('Show all'), findsNothing);
    expect(find.bySemanticsLabel('Show all Popular near you'), findsOneWidget);
    // Add and More stay the tonal header buttons after the field.
    expect(find.byType(HeaderToolbarGroup), findsOneWidget);
    expect(findByTooltip('Add a station'), findsOneWidget);
    // Shelf cards take Home's 148 at radius 16.
    expect(tester.getSize(find.byType(RadioStationCard).first).width, 148);
    // The country chip opens the picker.
    await tester.tap(find.widgetWithText(ActionChip, 'Germany'));
    await tester.pumpAndSettle();
    expect(find.text('Japan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Material phone press', () {
    /// The drawn width of [text] over its laid out width.
    double scale(WidgetTester tester, Finder text) =>
        tester.getRect(text).width /
        tester.renderObject<RenderBox>(text).size.width;

    Color? fill(WidgetTester tester) => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(RadioPresetTile),
                matching: find.byType(Material),
              )
              .first,
        )
        .color;

    testWidgets('a saved station gives under a press and eases into its '
        'on-air fill', (tester) async {
      final playing = StreamController<MediaItem?>();
      addTearDown(playing.close);
      final radio = _Radio(favorites: [_a]);
      await _pump(
        tester,
        mornye: false,
        radio: radio,
        directory: _Directory(),
        playing: playing.stream,
        motion: true,
      );
      final name = find.descendant(
        of: find.byType(RadioPresetTile),
        matching: find.text('Station A'),
      );
      final colors = Theme.of(tester.element(name)).colorScheme;
      final idle = fill(tester);
      expect(idle, isNot(colors.secondaryContainer));

      final gesture = await tester.startGesture(tester.getCenter(name));
      await tester.pump(kPressTimeout);
      // Frame by frame, as a screen draws: in a scroll view the press
      // deepens after its first frames, which one long pump skips.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scale(tester, name), lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scale(tester, name), 1);
      expect(radio.played, hasLength(1));

      playing.add(
        MediaItem(
          id: _a.id,
          title: _a.name,
          extras: {'kind': 'radio', 'collectionId': _a.id},
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      // Part of the way there, not swapped.
      expect(fill(tester), isNot(idle));
      expect(fill(tester), isNot(colors.secondaryContainer));
      await tester.pump(const Duration(seconds: 1));
      expect(fill(tester), colors.secondaryContainer);
    });

    testWidgets('a station\'s heart pops in when it is saved', (tester) async {
      await _pump(tester, mornye: false, radio: _Radio(), motion: true);
      final row = find.byType(RadioStationTile).first;
      AppIconButton heart() => tester.widget<AppIconButton>(
        find.descendant(of: row, matching: find.byType(AppIconButton)),
      );
      expect(heart().selectedSwap, GlyphSwapKind.love);
      expect(heart().isSelected, isFalse);
      await tester.tap(
        find.descendant(of: row, matching: find.byType(AppIconButton)),
      );
      await tester.pumpAndSettle();
      expect(heart().isSelected, isTrue);
      final swap = tester.widget<GlyphSwap>(
        find.descendant(of: row, matching: find.byType(GlyphSwap)),
      );
      expect(swap.kind, GlyphSwapKind.love);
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

    testWidgets('sets the popular stations in three rows with a genre '
        'pull-down', (tester) async {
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
      // Section titles take Home's size on a computer.
      expect(
        tester.widget<Text>(find.text('Popular near you')).style?.fontSize,
        15,
      );
      final grid = find.byType(RadioStationGrid);
      Finder inGrid(Finder finder) =>
          find.descendant(of: grid, matching: finder);
      expect(inGrid(find.byType(RadioStationGridCell)), findsNWidgets(3));
      // Genres over the name, then the country and how it streams.
      expect(inGrid(find.text('JAZZ, BLUES')), findsNWidgets(3));
      expect(inGrid(find.text('Germany · MP3 128 kbps')), findsNWidgets(3));
      // The rows stack in one column.
      final first = tester.getTopLeft(inGrid(find.text('Station A')));
      final third = tester.getTopLeft(inGrid(find.text('Station C')));
      expect(third.dx, first.dx);
      expect(third.dy, greaterThan(first.dy));

      // The genre and country pull-downs are small capsule push buttons.
      expect(find.byType(DesktopPushButton), findsNWidgets(2));
      expect(find.widgetWithText(DesktopPushButton, 'Genres'), findsOneWidget);
      await tester.tap(find.text('Genres'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jazz').last);
      await tester.pumpAndSettle();
      expect(directory.queries.single.tag, 'jazz');
      // The pull-down names the genre it shows.
      expect(find.text('Genres'), findsNothing);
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
      // The first heading sits under the large title, with no search row.
      final title = tester.getRect(find.text('Radio'));
      final heading = tester.getRect(find.text('Your stations'));
      expect(heading.top - title.bottom, lessThan(40));

      await tester.tap(findByTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Import stations'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a station\'s More button opens its menu', (tester) async {
      final radio = _Radio();
      await _pump(tester, mornye: true, radio: radio, width: 1200);
      final more = find.descendant(
        of: find.byType(RadioStationGridCell).first,
        matching: findByTooltip('Show menu'),
      );
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to your stations'));
      await tester.pumpAndSettle();
      expect(radio.state.favorites.single.id, _a.id);
      // Saved stations make a shelf of tiles, as the world's.
      expect(find.byType(RadioPresetGrid), findsNothing);
      expect(find.byType(RadioStationShelf), findsNWidgets(2));
      // A computer captions a cover in 12pt type on a 15pt line.
      final caption = tester.widget<Text>(
        find
            .descendant(
              of: find.byType(RadioStationShelf).first,
              matching: find.text('Station A'),
            )
            .first,
      );
      expect(caption.style?.fontSize, 12);
      expect(caption.style?.height, 1.25);
    });

    testWidgets('the genres to browse are filled buttons', (tester) async {
      await _pump(tester, mornye: true, radio: _Radio(), width: 1200);
      await tester.scrollUntilVisible(
        find.text('By country'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      final browse = find.byType(BrowseTileGrid);
      expect(
        find.descendant(of: browse, matching: find.byType(CupertinoButton)),
        findsNWidgets(22),
      );
      expect(
        find.descendant(of: browse, matching: find.byType(Divider)),
        findsNothing,
      );
      expect(
        find.descendant(of: browse, matching: find.text('By genre')),
        findsOneWidget,
      );
    });
  });

  group('Material wide', () {
    /// The popular row of [name], under the list's heading.
    Finder popular(String name) => find
        .ancestor(of: find.text(name), matching: find.byType(RadioStationTile))
        .last;

    testWidgets('a tablet takes the phone look, the popular stations in two '
        'columns', (tester) async {
      await _pump(
        tester,
        mornye: false,
        radio: _Radio(),
        showHeader: false,
        width: 1000,
      );
      final card = tester.widget<TrackCard>(
        find.descendant(
          of: popular('Station A'),
          matching: find.byType(TrackCard),
        ),
      );
      expect(card.style, TrackCardStyle.filled);
      final art = tester.widget<RadioStationArtwork>(
        find.descendant(
          of: popular('Station A'),
          matching: find.byType(RadioStationArtwork),
        ),
      );
      expect(art.size, materialRowCoverSize);
      // Filled down the first column, then the second.
      final a = tester.getRect(popular('Station A'));
      final b = tester.getRect(popular('Station B'));
      final c = tester.getRect(popular('Station C'));
      expect(b.top, greaterThan(a.top));
      expect(b.left, a.left);
      expect(c.top, a.top);
      expect(c.left, greaterThan(a.center.dx));
      // The runs stand the page margin apart.
      final boxes = [
        for (final name in ['Station A', 'Station C'])
          tester.getRect(
            find
                .descendant(of: popular(name), matching: find.byType(Material))
                .first,
          ),
      ];
      expect(boxes[1].left - boxes[0].right, closeTo(16, 0.5));
      // Phone headings, chip and shelf.
      expect(find.text('Show all'), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Germany'), findsOneWidget);
      expect(tester.getSize(find.byType(RadioStationCard).first).width, 148);
      // The search row keeps a width taken in at a glance.
      final field = tester.getRect(find.byType(AppSearchField));
      expect(field.width, lessThan(600));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pane under 840 keeps one column', (tester) async {
      await _pump(
        tester,
        mornye: false,
        radio: _Radio(),
        showHeader: false,
        width: 760,
      );
      final a = tester.getRect(popular('Station A'));
      final c = tester.getRect(popular('Station C'));
      expect(c.left, a.left);
      expect(c.top, greaterThan(a.bottom));
    });

    testWidgets('a computer shows Play over a station\'s cover under the '
        'pointer', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final radio = _Radio();
      await _pump(
        tester,
        mornye: false,
        radio: radio,
        showHeader: false,
        width: 1200,
      );
      expect(tester.getSize(find.byType(RadioStationCard).first).width, 168);
      final cover = find.descendant(
        of: popular('Station B'),
        matching: find.byType(RadioStationArtwork),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(cover));
      await tester.pumpAndSettle();
      final play = find.descendant(
        of: popular('Station B'),
        matching: findByTooltip('Play'),
      );
      expect(play, findsOneWidget);
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(radio.played.single.$1.id, _b.id);
      expect(tester.takeException(), isNull);
    });
  });
}
