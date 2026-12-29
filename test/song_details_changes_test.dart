import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/song_details/fact_run.dart';
import 'package:mornye/widgets/song_details/song_words.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _frame = Duration(milliseconds: 20);

LocalLibraryItem _song(String id, String title) => LocalLibraryItem(
  id: id,
  filePath: 'content://library/document/$id.flac',
  trackName: title,
  artistName: 'Artist',
  albumName: 'Album',
  scannedAt: DateTime(2026, 11, 3),
  format: 'flac',
  trackNumber: 3,
  totalTracks: 9,
  duration: 222,
  bitDepth: 24,
  sampleRate: 96000,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final first = _song('first', 'First');
  final second = _song('second', 'Second');
  late Map<String, Map<String, Object>> tags;
  late Map<String, String> lyrics;
  Completer<void>? slow;

  setUp(() {
    slow = null;
    tags = {
      first.filePath: {'label': 'First Records', 'bpm': 96},
      second.filePath: {'label': 'Second Records', 'bpm': 103},
    };
    lyrics = {
      first.filePath: '[00:01.00]Words of the first',
      second.filePath: '[00:01.00]Words of the second',
    };
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(paths, (_) async => null);
    messenger.setMockMethodCallHandler(channel, (call) async {
      final file = call.arguments is Map
          ? (call.arguments as Map)['file_path']
          : null;
      switch (call.method) {
        case 'safStat':
          return jsonEncode({'exists': true, 'size': 4096});
        case 'readAudioMetadata' || 'readFileMetadata':
          await slow?.future;
          return jsonEncode(tags[file] ?? const <String, Object>{});
        case 'extractCoverToFile':
          return jsonEncode({'error': 'No cover'});
        case 'getLyricsLRCWithSource':
          await slow?.future;
          return jsonEncode({'lyrics': lyrics[file] ?? '', 'source': ''});
      }
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(paths, null);
  });

  Future<void> show(
    WidgetTester tester, {
    bool mornye = false,
    Size size = const Size(412, 3200),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TrackMetadataScreen(
            localItem: first,
            localNavigationItems: [first, second],
            navigationIndex: 0,
          ),
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    // Lyrics a file lacks are asked for once more after a moment.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  Future<void> turn(WidgetTester tester) =>
      tester.flingFrom(const Offset(300, 200), const Offset(-200, 0), 1200);

  testWidgets('the page turns to all the file of the next song says', (
    tester,
  ) async {
    await show(tester);
    await settle(tester);
    expect(find.text('First Records'), findsOneWidget);

    // Nothing more can be read while the page turns.
    slow = Completer();
    await turn(tester);
    await tester.pump(_frame);
    expect(find.text('Second Records'), findsOneWidget);
    expect(find.text('103 BPM'), findsOneWidget);
    expect(find.text('File size'), findsOneWidget);
    slow!.complete();
    await settle(tester);
    expect(find.text('Second Records'), findsOneWidget);
  });

  testWidgets('the lyrics card stays while its words come', (tester) async {
    slow = Completer();
    await show(tester);
    await tester.pumpAndSettle();
    RenderObject card() => tester.renderObject(
      find
          .descendant(
            of: find.byType(SongWordsSection),
            matching: find.byType(Material),
          )
          .first,
    );
    final waiting = card();

    slow!.complete();
    await settle(tester);
    expect(find.text('Words of the first'), findsOneWidget);
    expect(card(), same(waiting));
  });

  testWidgets('the lyric tools stay while the next words are read', (
    tester,
  ) async {
    await show(tester, size: const Size(1280, 800));
    await settle(tester);
    final copy = find.descendant(
      of: find.byType(SongWordsColumn),
      matching: find.byTooltip('Copy lyrics'),
    );
    expect(copy.hitTestable(), findsOneWidget);

    slow = Completer();
    await turn(tester);
    for (var i = 0; i < 20; i++) {
      await tester.pump(_frame);
      expect(copy, findsOneWidget);
    }
    expect(copy.hitTestable(), findsNothing);
    slow!.complete();
    await settle(tester);
    expect(copy.hitTestable(), findsOneWidget);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    testWidgets('an edited song keeps its facts until they are read ($style)', (
      tester,
    ) async {
      await show(tester, mornye: mornye);
      await settle(tester);

      tags[first.filePath] = {'bpm': 120};
      lyrics[first.filePath] = '[00:01.00]Other words';
      slow = Completer();
      unawaited(SourceMetadataEvents.instance.publish(first.filePath));
      for (var i = 0; i < 10; i++) {
        await tester.pump(_frame);
        expect(find.text('First Records'), findsOneWidget);
        expect(find.textContaining('Words of the first'), findsOneWidget);
      }

      slow!.complete();
      await settle(tester);
      expect(find.text('First Records'), findsNothing);
      expect(find.textContaining('120'), findsOneWidget);
      expect(find.textContaining('Other words'), findsOneWidget);
    });
  }

  testWidgets('a page that looks for the lyrics itself does not offer to', (
    tester,
  ) async {
    slow = Completer();
    await show(tester, mornye: true);
    for (var i = 0; i < 20; i++) {
      expect(find.text('Load Lyrics'), findsNothing);
      await tester.pump(_frame);
    }
    slow!.complete();
    await settle(tester);
    expect(find.textContaining('Words of the first'), findsOneWidget);
  });

  testWidgets('the page that leaves still shows the song before', (
    tester,
  ) async {
    await show(tester, mornye: true);
    await settle(tester);
    await turn(tester);
    await tester.pump(_frame);
    await tester.pump(_frame);

    expect(find.text('First Records'), findsOneWidget);
    expect(find.text('Second Records'), findsOneWidget);
    await settle(tester);
    expect(find.text('First Records'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a fact that goes fades where it stood', (tester) async {
    Future<void> facts(List<String> names) => tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: FactRun(
              cells: [
                for (final name in names)
                  FactCell(name, SizedBox(height: 60, child: Text(name))),
              ],
            ),
          ),
        ),
      ),
    );
    await facts(['one', 'two', 'three', 'four']);
    final place = tester.getTopLeft(find.text('two'));

    await facts(['one', 'three', 'four']);
    await tester.pump(_frame);
    expect(tester.getTopLeft(find.text('two')), place);
    expect(find.text('two').hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('two'), findsNothing);

    // One that is back before it has gone is a fact again.
    await facts(['one', 'four']);
    await tester.pump(_frame);
    await facts(['one', 'three', 'four']);
    await tester.pumpAndSettle();
    expect(find.text('three').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
