import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/song_file_ahead.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/collection_hero/hero_flight.dart';
import 'package:mornye/widgets/collection_hero/hero_sliver.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _path = 'content://library/document/song.flac';
const _frame = Duration(milliseconds: 25);

final _song = LocalLibraryItem(
  id: 'song',
  filePath: _path,
  trackName: 'Song',
  artistName: 'Artist',
  albumName: 'Album',
  scannedAt: DateTime(2026, 11, 3),
  format: 'flac',
  duration: 222,
  bitDepth: 24,
  sampleRate: 96000,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Completer<void>? slow;
  var exists = true;

  setUp(() {
    slow = null;
    exists = true;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'safStat':
          return jsonEncode({'exists': exists, 'size': 4096});
        case 'readAudioMetadata' || 'readFileMetadata':
          await slow?.future;
          return jsonEncode({'title': 'Song', 'explicit': true});
        case 'extractCoverToFile':
          return jsonEncode({'error': 'No cover'});
        case 'getLyricsLRCWithSource':
          return jsonEncode({'lyrics': '', 'source': ''});
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// Opens the song from a row, with its file read since the tap.
  Future<NavigatorState> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 40);
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    final heroes = coverHeroController();
    addTearDown(heroes.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HeroControllerScope(
            controller: heroes,
            child: Navigator(
              key: navigator,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => const Scaffold(
                  body: Align(
                    alignment: Alignment.centerLeft,
                    child: Hero(
                      tag: 'cover_lib_song',
                      child: SizedBox.square(
                        dimension: 56,
                        child: ColoredBox(color: Colors.teal),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(SongFileAhead.read(_path));
    await tester.pump(_frame);
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => TrackMetadataScreen(localItem: _song),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(_frame);
    return navigator.currentState!;
  }

  RenderHeroSliver header(WidgetTester tester) =>
      tester.allRenderObjects.whereType<RenderHeroSliver>().first;

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    // Lyrics a file lacks are asked for once more after a moment.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  testWidgets('a song comes in with its badge and check', (tester) async {
    await open(tester);

    expect(find.byType(ExplicitBadge), findsOneWidget);
    expect(find.text('Check'), findsOneWidget);
    await settle(tester);
    expect(find.byType(ExplicitBadge), findsOneWidget);
  });

  testWidgets('a badge read late grows beside a title that stays', (
    tester,
  ) async {
    slow = Completer();
    await open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    slow!.complete();
    var grown = <double>[];
    for (var i = 0; i < 50; i++) {
      await tester.pump(_frame);
      final badge = find.byType(ExplicitBadge);
      if (badge.evaluate().isEmpty) continue;
      grown.add(
        tester
            .widget<Opacity>(
              find.ancestor(of: badge, matching: find.byType(Opacity)).first,
            )
            .opacity,
      );
    }
    expect(grown.first, lessThan(0.5));
    expect(grown.last, 1);
    expect(grown, [...grown]..sort());
    await settle(tester);
  });

  testWidgets('the cover of a file that is gone pales on its way', (
    tester,
  ) async {
    exists = false;
    final navigator = await open(tester);
    ColorFilter? flying() {
      final filter = find.descendant(
        of: find.byType(HeroCoverFlight),
        matching: find.byType(ColorFiltered),
      );
      return filter.evaluate().isEmpty
          ? null
          : tester.widget<ColorFiltered>(filter).colorFilter;
    }

    await settle(tester);
    final pale = tester
        .widget<ColorFiltered>(find.byType(ColorFiltered).first)
        .colorFilter;

    navigator.pop();
    await tester.pump();
    final seen = <ColorFilter>{};
    for (var i = 0; i < 20; i++) {
      await tester.pump(_frame);
      if (flying() case final filter?) seen.add(filter);
    }
    expect(seen.length, greaterThan(4));
    expect(seen.last, isNot(pale));
    await settle(tester);
  });

  testWidgets('the cover opens around the button before it lands', (
    tester,
  ) async {
    final navigator = await open(tester);

    double bite() => header(tester).bite?.radius ?? 0;
    expect(bite(), 0);
    var opened = false;
    for (var i = 0; i < 20; i++) {
      final flight = find.byType(HeroCoverFlight);
      if (flight.evaluate().isEmpty) break;
      final size = tester.getSize(flight);
      expect(size.width, moreOrLessEquals(size.height, epsilon: 0.5));
      opened |= bite() > 10;
      await tester.pump(_frame);
    }
    expect(opened, isTrue);
    await settle(tester);
    expect(find.byType(HeroCoverFlight), findsNothing);

    navigator.pop();
    await tester.pump();
    await tester.pump(_frame);
    final back = tester.getSize(find.byType(HeroCoverFlight));
    expect(back.width, moreOrLessEquals(back.height, epsilon: 0.5));
    await settle(tester);
  });
}
