import 'dart:ui' show PointerDeviceKind;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/audiobooks/audiobook_wall.dart';
import 'package:mornye/widgets/podcasts/podcast_wall.dart';
import 'package:mornye/widgets/radio/media_wall.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';
import 'package:mornye/widgets/radio/radio_wall.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _Radio extends RadioNotifier {
  @override
  RadioState build() => RadioState(isLoaded: true);
}

const _count = 40;

String _art(int index) => 'https://art.example.com/$index.png';

RadioStation _station(int i, {String? name}) => RadioStation(
  id: 'radio:$i',
  name: name ?? 'Station $i',
  streamUrl: 'https://stream.example.com/$i',
  artUrl: _art(i),
);

final _stations = [for (var i = 0; i < _count; i++) _station(i)];

Widget _radio([List<RadioStation>? edited]) {
  final stations = edited ?? _stations;
  for (final station in stations) {
    RadioLogos.debugSetLook(
      station.artUrl,
      const RadioLogoLook(fill: Color(0xFF884422), side: 128),
    );
  }
  return RadioLogoWall(stations: stations);
}

Widget _podcasts() => PodcastCoverWall(
  shows: [
    for (var i = 0; i < _count; i++)
      (
        title: 'Show $i',
        author: 'Author',
        imageUrl: _art(i),
        feedUrl: 'https://feed.example.com/$i',
        newEpisodes: 0,
      ),
  ],
);

final _books = [
  for (var i = 0; i < _count; i++)
    Audiobook(
      id: 'book:$i',
      folderId: 'folder',
      rootSource: '/books/$i',
      title: 'Book $i',
      coverPath: '/covers/$i.png',
      parts: const [],
      addedAt: DateTime(2026),
    ),
];

Widget _audiobooks() => AudiobookCoverWall(books: _books);

/// The width each cover on the wall is decoded at.
List<int?> _decodeWidths(WidgetTester tester) {
  final web = tester.widgetList<CachedNetworkImage>(
    find.byType(CachedNetworkImage),
  );
  if (web.isNotEmpty) return [for (final image in web) image.memCacheWidth];
  return [
    for (final image in tester.widgetList<Image>(find.byType(Image)))
      (image.image as ResizeImage).width,
  ];
}

Future<void> _pump(
  WidgetTester tester, {
  required bool mornye,
  required Widget child,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(2400, 1600);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(const AppSettings()),
        ),
        radioProvider.overrideWith(_Radio.new),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Lets the walls' timers end.
Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  setUp(() {
    debugDesktopPlatformOverride = true;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() {
    debugDesktopPlatformOverride = null;
    RadioLogos.debugClear();
  });

  for (final mornye in [false, true]) {
    testWidgets('a sweep releases the hidden controls and their tickers '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      var builds = 0;
      await _pump(
        tester,
        mornye: mornye,
        child: Row(
          children: [
            for (var i = 0; i < 6; i++)
              SizedBox.square(
                dimension: 160,
                child: MediaWallTile(
                  artwork: const ColoredBox(color: Colors.blue),
                  onTap: () {},
                  detail: (_) {
                    builds++;
                    return MediaWallDetail(
                      title: 'Item $i',
                      line: 'Details',
                      controls: const [
                        SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      const outside = Offset(1000, 200);
      await mouse.addPointer(location: outside);
      final controls = find.byType(MediaWallDetail, skipOffstage: false);
      expect(controls, findsNothing);
      for (var i = 0; i < 6; i++) {
        await mouse.moveTo(tester.getCenter(find.byType(MediaWallTile).at(i)));
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('Item $i'), findsOneWidget);
      }
      await mouse.moveTo(outside);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(controls, findsNothing);
      expect(tester.hasRunningAnimations, isFalse);

      // A tile passed over between two frames has nothing to fade.
      await mouse.moveTo(tester.getCenter(find.byType(MediaWallTile).first));
      await mouse.moveTo(outside);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(controls, findsNothing);
      expect(builds, 6);

      // The old overlay is gone, but both pointer and keys can bring it back.
      await mouse.moveTo(tester.getCenter(find.byType(MediaWallTile).first));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Item 0'), findsOneWidget);
      await mouse.moveTo(outside);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.pump();
      expect(controls, findsOneWidget);
      await _leave(tester);
    });
  }

  testWidgets('a low tier trades the moving mark for the controls at once', (
    tester,
  ) async {
    await _pump(
      tester,
      mornye: false,
      child: MaterialMotionScope(
        tier: MaterialMotionTier.low,
        child: SizedBox.square(
          dimension: 160,
          child: MediaWallTile(
            artwork: const ColoredBox(color: Colors.blue),
            onTap: () {},
            mark: const CircularProgressIndicator(),
            detail: (_) => const Text('Details'),
          ),
        ),
      ),
    );
    final mark = find.byType(CircularProgressIndicator);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    const outside = Offset(300, 300);
    await mouse.addPointer(location: outside);
    await mouse.moveTo(tester.getCenter(find.byType(MediaWallTile)));
    await tester.pump();
    expect(find.text('Details'), findsOneWidget);
    expect(TickerMode.valuesOf(tester.element(mark)).enabled, isFalse);
    await mouse.moveTo(outside);
    await tester.pump();
    expect(find.text('Details'), findsNothing);
    expect(TickerMode.valuesOf(tester.element(mark)).enabled, isTrue);
    await _leave(tester);
  });

  for (final (name, wall) in [
    ('radio', _radio),
    ('podcast', _podcasts),
    ('audiobook', _audiobooks),
  ]) {
    for (final mornye in [false, true]) {
      testWidgets('a resize keeps the tiles and covers of the $name wall '
          '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
        final width = ValueNotifier<double>(900);
        addTearDown(width.dispose);
        await _pump(
          tester,
          mornye: mornye,
          // The page makes a new wall of the same items at each width.
          child: ValueListenableBuilder(
            valueListenable: width,
            builder: (context, width, _) => SizedBox(
              width: width,
              child: CustomScrollView(slivers: [wall()]),
            ),
          ),
        );

        final tile = find.byType(MediaWallTile);
        final before = _decodeWidths(tester);
        final widgets = tester.widgetList(tile).toList();
        final side = tester.getSize(tile.last).width;
        expect(before.last, (side * 2).round());

        for (var i = 0; i < 20; i++) {
          width.value++;
          await tester.pump(const Duration(milliseconds: 16));
          expect(_decodeWidths(tester), before);
        }
        expect(tester.widgetList(tile).toList(), widgets);

        // At rest each cover is decoded once more, at the size it now has.
        final grown = tester.getSize(tile.last).width;
        expect(grown, greaterThan(side + 2));
        await tester.pump(const Duration(milliseconds: 200));
        expect(_decodeWidths(tester).last, (grown * 2).round());

        await _leave(tester);
      });
    }
  }

  testWidgets('a station edited under the same id is drawn again', (
    tester,
  ) async {
    final stations = ValueNotifier(_stations);
    addTearDown(stations.dispose);
    await _pump(
      tester,
      mornye: true,
      child: ValueListenableBuilder(
        valueListenable: stations,
        builder: (context, stations, _) =>
            CustomScrollView(slivers: [_radio(stations)]),
      ),
    );
    RadioStation shown(int index) => tester
        .widgetList<RadioStationArtwork>(find.byType(RadioStationArtwork))
        .elementAt(index)
        .station;
    expect(shown(2).name, 'Station 2');
    final untouched = tester.widget(find.byType(MediaWallTile).at(3));

    stations.value = [..._stations]..[2] = _station(2, name: 'Renamed');
    await tester.pump();
    expect(shown(2).name, 'Renamed');
    expect(tester.widget(find.byType(MediaWallTile).at(3)), untouched);

    // One that left the wall is dropped, and the rest move up.
    stations.value = [..._stations]..removeAt(2);
    await tester.pump();
    expect(shown(2).name, 'Station 3');

    await _leave(tester);
  });
}
