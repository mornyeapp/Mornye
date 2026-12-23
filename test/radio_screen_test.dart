import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/radio/radio_browse_screen.dart';
import 'package:mornye/screens/radio/radio_screen.dart';
import 'package:mornye/screens/radio/radio_station_list_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

RadioStation _station(int n) => RadioStation(
  id: RadioStation.directoryIdFor('uuid-$n'),
  directoryId: 'uuid-$n',
  name: 'Station $n',
  streamUrl: 'https://s$n.example.com/live',
);

class _Radio extends RadioNotifier {
  _Radio({this.favorites = const []});

  final List<RadioStation> favorites;
  final moves = <(int, int)>[];
  final played = <List<RadioStation>?>[];

  @override
  RadioState build() => RadioState(favorites: favorites, isLoaded: true);

  @override
  Future<void> reorderFavorites(int oldIndex, int newIndex) async {
    moves.add((oldIndex, newIndex));
    final next = [...state.favorites];
    next.insert(newIndex, next.removeAt(oldIndex));
    state = state.copyWith(favorites: next);
  }

  @override
  Future<void> play(RadioStation station, {List<RadioStation>? among}) async {
    played.add(among);
  }

  @override
  Future<int> refreshFavorites() async => 0;
}

/// Pages of [total] stations for any query; top lists by country code.
class _Directory extends RadioDirectory {
  _Directory({this.total = 60});

  final int total;
  final queries = <RadioStationQuery>[];
  final topCountries = <String>[];

  @override
  Future<List<RadioStation>> search(RadioStationQuery query) async {
    if (query.name.isEmpty && query.tag.isEmpty && query.limit == 100) {
      return _top(query.countryCode);
    }
    queries.add(query);
    final end = (query.offset + query.limit).clamp(0, total);
    return [for (var n = query.offset; n < end; n++) _station(n)];
  }

  Future<List<RadioStation>> _top(String countryCode) async {
    topCountries.add(countryCode);
    return [
      RadioStation(
        id: RadioStation.directoryIdFor('top-$countryCode'),
        directoryId: 'top-$countryCode',
        name: 'Top of $countryCode',
        streamUrl: 'https://top.example.com/$countryCode',
      ),
    ];
  }

  @override
  Future<List<RadioCountry>> countries() async => const [
    RadioCountry(name: 'Germany', code: 'DE', stationCount: 3),
    RadioCountry(name: 'Japan', code: 'JP', stationCount: 2),
  ];

  @override
  Future<List<RadioTag>> tags({int limit = 100}) async => const [
    RadioTag(name: 'jazz', stationCount: 5),
    RadioTag(name: 'news', stationCount: 3),
  ];
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required bool mornye,
  required _Radio radio,
  required _Directory directory,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        radioProvider.overrideWith(() => radio),
        radioDirectoryProvider.overrideWithValue(directory),
        radioListenerCountryProvider.overrideWithValue('DE'),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream<MediaItem?>.value(null),
        ),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final mornye in [false, true]) {
    group(mornye ? 'Mornye' : 'Material', () {
      testWidgets('a station list loads the next page near its end', (
        tester,
      ) async {
        final directory = _Directory();
        final radio = _Radio();
        await _pump(
          tester,
          const RadioStationListScreen(
            title: 'Jazz',
            query: RadioStationQuery(tag: 'jazz'),
          ),
          mornye: mornye,
          radio: radio,
          directory: directory,
        );
        expect(find.text('Jazz'), findsWidgets);
        expect(directory.queries.map((query) => query.offset), [0]);

        await tester.scrollUntilVisible(
          find.text('Station 59'),
          400,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Station 59'), findsOneWidget);
        // The short second page ends the list: no third request.
        expect(directory.queries.map((query) => query.offset), [0, 50]);
        expect(directory.queries.every((query) => query.tag == 'jazz'), isTrue);

        // Every loaded station is the queue.
        await tester.tap(find.text('Station 59'));
        await tester.pumpAndSettle();
        expect(radio.played.single, hasLength(60));
      });

      testWidgets('a genre opens its stations', (tester) async {
        final directory = _Directory(total: 2);
        await _pump(
          tester,
          const RadioGenresScreen(),
          mornye: mornye,
          radio: _Radio(),
          directory: directory,
        );
        expect(find.text('Jazz'), findsOneWidget);
        expect(find.text('News'), findsOneWidget);
        // A Material phone boxes them with the 52dp tiles of the media rows.
        final row = tester.widget<TrackCard>(
          find.ancestor(
            of: find.text('Jazz'),
            matching: find.byType(TrackCard),
          ),
        );
        expect(
          row.style,
          mornye ? isNot(TrackCardStyle.filled) : TrackCardStyle.filled,
        );
        if (!mornye) expect(row.leadingWidth, materialRowCoverSize);

        await tester.enterText(find.byType(EditableText), 'ne');
        await tester.pumpAndSettle();
        expect(find.text('Jazz'), findsNothing);

        await tester.tap(find.text('News'));
        await tester.pumpAndSettle();
        expect(find.text('Station 1'), findsOneWidget);
        expect(directory.queries.single.tag, 'news');
      });

      testWidgets('a country opens its stations', (tester) async {
        final directory = _Directory(total: 1);
        await _pump(
          tester,
          const RadioCountriesScreen(),
          mornye: mornye,
          radio: _Radio(),
          directory: directory,
        );
        await tester.tap(find.text('Japan'));
        await tester.pumpAndSettle();
        expect(find.text('Station 0'), findsOneWidget);
        expect(directory.queries.single.countryCode, 'JP');
      });

      testWidgets('the country picker changes the popular list', (
        tester,
      ) async {
        final directory = _Directory();
        await _pump(
          tester,
          const RadioScreen(),
          mornye: mornye,
          radio: _Radio(),
          directory: directory,
        );
        expect(find.text('Popular near you'), findsOneWidget);
        expect(find.text('Top of DE'), findsWidgets);

        final country = find.text('Germany');
        await tester.ensureVisible(country);
        await tester.pumpAndSettle();
        await tester.tap(country);
        await tester.pumpAndSettle();
        expect(find.text('Choose a country'), findsOneWidget);
        expect(find.text('Worldwide'), findsOneWidget);
        await tester.tap(find.text('Japan'));
        await tester.pumpAndSettle();
        expect(find.text('Popular in Japan'), findsOneWidget);
        expect(find.text('Top of JP'), findsWidgets);
        expect(directory.topCountries.last, 'JP');
      });

      testWidgets('Edit order moves a station', (tester) async {
        final radio = _Radio(favorites: [_station(1), _station(2)]);
        await _pump(
          tester,
          const RadioScreen(),
          mornye: mornye,
          radio: radio,
          directory: _Directory(total: 0),
        );
        await tester.tap(findByTooltip('Show menu').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit order'));
        await tester.pumpAndSettle();
        expect(find.text('Drag stations to change their order.'), findsOne);
        // Hearts give way to drag handles while editing.
        expect(findByTooltip('Remove from your stations'), findsNothing);

        final handle = find.byKey(const ValueKey('order:radio:uuid-1'));
        await tester.timedDrag(
          find.descendant(of: handle, matching: find.byType(Icon)).last,
          const Offset(0, 160),
          const Duration(milliseconds: 600),
        );
        await tester.pumpAndSettle();
        expect(radio.moves, [(0, 1)]);
        expect(
          tester.getTopLeft(find.text('Station 2')).dy,
          lessThan(tester.getTopLeft(find.text('Station 1')).dy),
        );

        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.text('Drag stations to change their order.'), findsNothing);
      });

      testWidgets('a computer lists genres as plain rows only in Mornye', (
        tester,
      ) async {
        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
        final directory = _Directory(total: 2);
        await _pump(
          tester,
          const RadioGenresScreen(),
          mornye: mornye,
          radio: _Radio(),
          directory: directory,
        );
        final rows = find.byType(DesktopPlainRow);
        if (!mornye) {
          expect(rows, findsNothing);
          expect(find.byType(TrackCard), findsNWidgets(2));
          return;
        }
        expect(find.byType(TrackCard), findsNothing);
        expect(
          tester.widgetList<DesktopPlainRow>(rows).map((row) => row.rule),
          [true, false],
        );
        expect(find.text('5 stations'), findsOneWidget);
        // The filter is the short toolbar field.
        expect(
          tester.getSize(find.byType(AppSearchField)).height,
          AppSearchField.compactHeight,
        );
        await tester.enterText(find.byType(EditableText), 'ne');
        await tester.pumpAndSettle();
        expect(find.text('Jazz'), findsNothing);
        await tester.tap(find.text('News'));
        await tester.pumpAndSettle();
        expect(directory.queries.single.tag, 'news');
        expect(tester.takeException(), isNull);
      });

      if (mornye) {
        testWidgets('a loading genre row has the plain row height', (
          tester,
        ) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: MornyeTheme.build(Brightness.dark),
              home: const Scaffold(
                body: Column(
                  children: [RadioPlainRowSkeleton(index: 0, count: 2)],
                ),
              ),
            ),
          );
          expect(
            tester.getSize(find.byType(RadioPlainRowSkeleton)).height,
            DesktopPlainRow.minHeight,
          );
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('a computer lists stations as small rows only in Mornye', (
        tester,
      ) async {
        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
        final radio = _Radio(favorites: [_station(1)]);
        await _pump(
          tester,
          const RadioStationListScreen(
            title: 'Jazz',
            query: RadioStationQuery(tag: 'jazz'),
          ),
          mornye: mornye,
          radio: radio,
          directory: _Directory(total: 3),
        );
        final rows = find.byType(DesktopMediaRow);
        if (!mornye) {
          expect(rows, findsNothing);
          expect(find.byType(TrackCard), findsNWidgets(3));
          return;
        }
        expect(find.byType(TrackCard), findsNothing);
        expect(rows, findsNWidgets(3));
        expect(tester.getSize(rows.first).height, 48);
        expect(
          tester.widgetList<DesktopMediaRow>(rows).map((row) => row.rule),
          [true, true, false],
        );
        // The saved station's heart offers to remove it; the others to add.
        expect(findByTooltip('Remove from your stations'), findsOneWidget);
        expect(findByTooltip('Add to your stations'), findsNWidgets(2));
        // A click plays the station with the list as its queue.
        await tester.tap(find.text('Station 2'));
        await tester.pumpAndSettle();
        expect(radio.played.single, hasLength(3));
        expect(tester.takeException(), isNull);
      });

      testWidgets('a loading station row has its row height on a computer', (
        tester,
      ) async {
        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
        await tester.pumpWidget(
          MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            home: const Scaffold(
              body: Column(
                children: [RadioStationSkeleton(index: 0, count: 2)],
              ),
            ),
          ),
        );
        final height = tester.getSize(find.byType(RadioStationSkeleton)).height;
        // Mornye matches its 48 pt desktop row; Material keeps its card row.
        expect(height, mornye ? 48 : greaterThan(48));
        expect(tester.takeException(), isNull);
      });
    });
  }
}
