import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/song_details/fact_tile.dart';
import 'package:mornye/widgets/song_details/song_pager.dart';
import 'package:mornye/widgets/song_details/song_words.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

const _tags = {
  'date': '2025-10-17',
  'genre': 'Dream pop',
  'label': 'Example Label',
  'isrc': 'QZABC2500123',
  'bpm': 96,
};

LocalLibraryItem _song(String id, String title, {int? totalTracks = 9}) =>
    LocalLibraryItem(
      id: id,
      filePath: 'content://library/document/$id.flac',
      trackName: title,
      artistName: 'Artist',
      albumName: 'Album',
      scannedAt: DateTime(2026, 11, 3),
      format: 'flac',
      trackNumber: 3,
      totalTracks: totalTracks,
      duration: 222,
      bitDepth: 24,
      sampleRate: 96000,
    );

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  List<LocalLibraryItem>? songs,
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final items = songs ?? [_song('first', 'First')];
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TrackMetadataScreen(
          localItem: items.first,
          localNavigationItems: items,
          navigationIndex: 0,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Lyrics a file lacks are asked for once more after a moment.
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

Finder _heading(String title) => find.descendant(
  of: find.byType(SongSectionHeading),
  matching: find.text(title),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var tags = <String, Object>{};
  var exists = true;
  String? copied;

  setUp(() {
    tags = {..._tags};
    exists = true;
    copied = null;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'safStat' => jsonEncode({'exists': exists, 'size': 4096}),
        'readAudioMetadata' || 'readFileMetadata' => jsonEncode(tags),
        'extractCoverToFile' => jsonEncode({'error': 'No cover'}),
        'getLyricsLRCWithSource' => jsonEncode({'lyrics': '', 'source': ''}),
        'getEnabledLyricsProviders' => jsonEncode(['lrclib']),
        'getLyricsFromProvider' => jsonEncode({
          'lyrics': '[00:01.00]Found online\n[00:05.00]Second line',
          'sync_type': 'LINE_SYNCED',
        }),
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    debugDesktopPlatformOverride = null;
  });

  testWidgets('a phone lists sound, lyrics, facts and file under the cover', (
    tester,
  ) async {
    await _pump(tester, const Size(412, 3200));

    final tops = [
      for (final title in ['Sound', 'Lyrics', 'About', 'File'])
        tester.getTopLeft(_heading(title)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('24-bit, 96 kHz'), findsOneWidget);
    expect(find.text('Song 3 of 9'), findsOneWidget);
    expect(find.byType(TrackDial), findsOneWidget);
    expect(find.text('96 BPM'), findsOneWidget);
    expect(find.text('first.flac'), findsOneWidget);
    expect(find.text('Check'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap on a fact copies it and says so for a moment', (
    tester,
  ) async {
    await _pump(tester, const Size(412, 3200));

    await tester.tap(find.text('Example Label'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(copied, 'Example Label');
    expect(find.text('Copied'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Copied'), findsNothing);

    // A code is shown in its groups and copied without them.
    await tester.tap(find.text('QZ-ABC-25-00123'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(copied, 'QZABC2500123');
  });

  testWidgets('lyrics the file lacks are looked for online and open whole', (
    tester,
  ) async {
    await _pump(tester, const Size(412, 1600));

    expect(find.text('No lyrics found in this file'), findsOneWidget);
    await tester.tap(find.text('Look online'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save lyrics'));
    await tester.pumpAndSettle();
    expect(find.text('Found online'), findsOneWidget);
    expect(find.text('LRCLIB'), findsOneWidget);

    await tester.tap(find.text('Found online'));
    await tester.pumpAndSettle();
    expect(find.byType(SongWordsSheet), findsOneWidget);
    expect(find.text('Save to file'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SongWordsSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a gone file says so and offers itself again', (tester) async {
    exists = false;
    await _pump(tester, const Size(412, 2400));

    expect(find.text('The file is no longer here'), findsOneWidget);
    expect(findByTooltip('Re-download'), findsOneWidget);
    expect(findByTooltip('Play'), findsNothing);
    expect(find.text('Check'), findsNothing);
    expect(find.text('The lyrics were in the file'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one missing detail is common, two are worth looking up', (
    tester,
  ) async {
    tags.remove('genre');
    await _pump(tester, const Size(412, 3200));
    expect(find.text('Find them'), findsNothing);

    tags.remove('label');
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, const Size(412, 3200));
    expect(find.text('Missing: Genre, Label'), findsOneWidget);
    expect(find.text('Find them'), findsOneWidget);
  });

  // The second is an 800 dp tablet as the app draws it, a fifth larger.
  for (final size in const [Size(800, 1280), Size(667, 1067)]) {
    testWidgets('an upright tablet sets the sections in two columns ($size)', (
      tester,
    ) async {
      await _pump(tester, size);

      final sound = tester.getTopLeft(_heading('Sound'));
      final lyrics = tester.getTopLeft(_heading('Lyrics'));
      expect(lyrics.dy, sound.dy);
      expect(lyrics.dx, greaterThan(size.width / 2));
      expect(tester.getTopLeft(_heading('File')).dx, sound.dx);
      expect(tester.getTopLeft(_heading('About')).dx, lyrics.dx);
      expect(find.byType(SongWordsSection), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  // The second is what an 800 dp tablet leaves beside its bar, drawn a fifth
  // larger.
  for (final size in const [Size(1280, 800), Size(971, 667)]) {
    testWidgets('a tablet on its side keeps the lyrics beside the facts '
        '($size)', (tester) async {
      const bars = FakeViewPadding(top: 20, bottom: 20);
      tester.view.padding = bars;
      tester.view.viewPadding = bars;
      await _pump(tester, size);

      final column = tester.getRect(find.byType(SongWordsColumn));
      expect(find.byType(SongWordsSection), findsNothing);
      expect(column.left, greaterThan(tester.getRect(_heading('Sound')).right));
      // They stay while the facts scroll under the bar.
      await tester.drag(find.text('24-bit, 96 kHz'), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(SongWordsColumn)), column);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (width, beside) in [(1204.0, true), (908.0, false)]) {
    testWidgets('a computer window of ${width.toInt()} turns songs from its '
        'bar and with the arrow keys', (tester) async {
      debugDesktopPlatformOverride = true;
      await _pump(
        tester,
        Size(width, 860),
        songs: [_song('first', 'First'), _song('second', 'Second')],
      );

      expect(
        find.byType(SongWordsColumn),
        beside ? findsOneWidget : findsNothing,
      );
      expect(find.text('1 of 2'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.text('Second'), findsWidgets);
      // The last song has nothing after it.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('2 of 2'), findsOneWidget);

      await tester.tap(findByTooltip('Previous track'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      debugDesktopPlatformOverride = null;
    });
  }

  testWidgets('a pull that is let go early keeps the song', (tester) async {
    await _pump(
      tester,
      const Size(412, 915),
      songs: [_song('first', 'First'), _song('second', 'Second')],
    );

    await tester.timedDragFrom(
      const Offset(300, 300),
      const Offset(-60, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(find.text('First'), findsWidgets);
    expect(find.text('Second'), findsNothing);

    await tester.flingFrom(const Offset(300, 300), const Offset(-200, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsWidgets);
    expect(find.text('First'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the title eases back after a pull instead of flashing', (
    tester,
  ) async {
    await _pump(
      tester,
      const Size(412, 915),
      songs: [_song('first', 'First'), _song('second', 'Second')],
    );
    double strength() => tester
        .widget<FadeTransition>(
          find
              .descendant(
                of: find.byType(PulledWords).first,
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;

    final hand = await tester.startGesture(const Offset(300, 300));
    for (var i = 0; i < 9; i++) {
      await hand.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 30));
    }
    final faded = strength();
    expect(faded, lessThan(0.6));

    await hand.up();
    await tester.pump();
    expect(strength(), closeTo(faded, 0.05));
    await tester.pumpAndSettle();
    // Lyrics a file lacks are asked for once more after a moment.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(strength(), 1);
    expect(find.text('Second'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large type gives each fact a line', (tester) async {
    await _pump(tester, const Size(360, 5200), textScale: 2);

    expect(
      tester.getTopLeft(find.text('Dream pop')).dx,
      tester.getTopLeft(find.text('Example Label')).dx,
    );
    expect(tester.takeException(), isNull);
  });
}
