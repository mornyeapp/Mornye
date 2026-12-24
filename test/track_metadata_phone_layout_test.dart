import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';

import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

Future<void> _pump(WidgetTester tester, Size size, {ThemeData? theme}) async {
  // The view's size, which MediaQuery reports, decides the phone layout.
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: theme ?? AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TrackMetadataScreen(
          item: DownloadHistoryItem(
            id: 'phone-song',
            trackName: 'Song',
            artistName: 'Artist',
            albumName: 'Album',
            filePath: 'content://library/document/song.flac',
            service: 'example-provider',
            downloadedAt: DateTime(2026, 8, 5),
            format: 'flac',
            bitDepth: 24,
            sampleRate: 96000,
            label: 'Example Label',
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _groupOf(Finder finder) =>
    find.ancestor(of: finder, matching: find.byType(SettingsGroup));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'safStat' => jsonEncode({'exists': true, 'size': 4096}),
        'readAudioMetadata' ||
        'readFileMetadata' ||
        'getSafFileModTimes' => '{}',
        'extractCoverToFile' => jsonEncode({'error': 'No cover'}),
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('Mornye names the song in the toolbar once its title has left', (
    tester,
  ) async {
    await _pump(
      tester,
      const Size(411, 800),
      theme: MornyeTheme.build(Brightness.dark),
    );
    final toolbar = find.byType(NavigationToolbar);
    double shown() => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.descendant(of: toolbar, matching: find.text('Song')),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    final title = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.data == 'Song' &&
          widget.style?.fontSize != 17,
    );
    expect(shown(), 0);
    final left =
        tester.getRect(title.first).bottom - tester.getRect(toolbar).bottom;

    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(left + 16);

    await tester.pumpAndSettle();
    expect(shown(), 1);
  });

  testWidgets('a phone shows each section as a label over a connected group', (
    tester,
  ) async {
    await _pump(tester, const Size(393, 2600));

    // A route only needs to search the header for the flying cover.
    final facts = find.byKey(const ValueKey('metadata_content_phone-song'));
    final excluded = find.byWidgetPredicate(
      (widget) => widget is HeroMode && !widget.enabled,
    );
    expect(find.ancestor(of: facts, matching: excluded), findsOneWidget);
    expect(
      find.descendant(of: facts, matching: find.byType(Hero)),
      findsNothing,
    );
    final cover = find.byWidgetPredicate(
      (widget) => widget is Hero && widget.tag == 'cover_phone-song',
    );
    expect(cover, findsOneWidget);
    expect(find.ancestor(of: cover, matching: excluded), findsNothing);

    for (final title in ['Metadata', 'Release', 'File Info', 'Lyrics']) {
      expect(
        find.widgetWithText(SettingsSectionHeader, title),
        findsOneWidget,
        reason: title,
      );
    }
    // A fact, the file's details and the lyrics action are rows of groups.
    expect(_groupOf(find.text('Example Label')), findsOneWidget);
    expect(_groupOf(find.text('FLAC')), findsOneWidget);
    expect(_groupOf(find.text('Location')), findsOneWidget);
    // The file had no lyrics, so the row offers them online and says why.
    final fetch = tester.widget<SettingsItem>(
      find.widgetWithText(SettingsItem, 'Fetch from Online'),
    );
    expect(fetch.subtitle, 'No lyrics found in this file');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a delayed tag read replaces the cached phone facts', (
    tester,
  ) async {
    final tags = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'safStat' => jsonEncode({'exists': true, 'size': 4096}),
        'readAudioMetadata' || 'readFileMetadata' => tags.future,
        'extractCoverToFile' => jsonEncode({'error': 'No cover'}),
        _ => '{}',
      };
    });
    await _pump(tester, const Size(393, 852));
    expect(_groupOf(find.text('Example Label')), findsOneWidget);
    tags.complete(jsonEncode({'label': 'Updated Label', 'title': 'New Song'}));
    await tester.pumpAndSettle();
    expect(_groupOf(find.text('Updated Label')), findsOneWidget);
    expect(_groupOf(find.text('New Song')), findsOneWidget);
    expect(find.text('Example Label'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone groups the More menu and opens copies from one row', (
    tester,
  ) async {
    await _pump(tester, const Size(393, 852));
    var detailsBuilds = 0;
    final saved = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is TrackMetadataScreen) detailsBuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = saved);
    await tester.tap(findByTooltip('Show menu').first);
    await tester.pumpAndSettle();
    expect(detailsBuilds, 0);

    // The rows sit in several groups, and those that act at once carry no
    // arrow; the copy items wait behind one Copy row.
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(SettingsGroup),
      ),
      findsAtLeastNWidgets(3),
    );
    final playNext = tester.widget<SettingsItem>(
      find.widgetWithText(SettingsItem, 'Play next'),
    );
    expect(playNext.showChevron, isFalse);
    expect(find.text('Copy file path'), findsNothing);

    final copy = find.byKey(const ValueKey('metadata-menu-copy'));
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(find.text('Copy track name'), findsOneWidget);
    expect(find.text('Copy file path'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tablet keeps the menu as one group and the section cards', (
    tester,
  ) async {
    await _pump(tester, const Size(800, 1280));
    expect(find.byType(SettingsSectionHeader), findsNothing);

    await tester.tap(findByTooltip('Show menu').first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(SettingsGroup),
      ),
      findsOneWidget,
    );
    expect(find.text('Copy file path'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
