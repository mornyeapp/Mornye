import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyrics_translation_provider_test.dart' show MemoryLyricsAiKeyStore;
import 'support/menu_flow.dart';

class _NoCache extends LyricsTranslationCache {
  @override
  Future<LyricsTranslationResult?> read(String key) async => null;

  @override
  Future<void> write(String key, LyricsTranslationResult result) async {}

  @override
  Future<int> count() async => 0;
}

class _NoEvents extends SourceMetadataEvents {
  @override
  Future<void> publish(String source) async {}
}

const _song = MediaItem(
  id: '/music/song.flac',
  title: 'Tidewater',
  artist: 'Example Artist',
  duration: Duration(minutes: 3),
  extras: {'source': '/music/song.flac'},
);

void main() {
  late List<String> saved;
  late List<bool> reports;
  Completer<void>? writing;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    saved = [];
    reports = [];
    writing = null;
  });

  Future<PlayerMetadataController> metadata() async {
    final metadata = PlayerMetadataController(
      readMetadata: (_) async => {
        'lyrics': '[00:01.00]First line\n[00:05.00]Second line',
      },
      parseLyrics: (raw) async => LyricsParser.parse(raw),
      saveOnlineLyrics: (_, raw) async {
        await writing?.future;
        saved.add(raw);
      },
      metadataEvents: _NoEvents(),
    );
    addTearDown(metadata.dispose);
    await metadata.load(_song);
    return metadata;
  }

  /// Shows the options button over the lyrics of [_song] and opens its menu.
  Future<int> openOptions(
    WidgetTester tester, [
    MenuForm form = MenuForm.phone,
  ]) async {
    debugDesktopPlatformOverride = form == MenuForm.computer;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view
      ..physicalSize = form.size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lyrics = await metadata();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(lyricsAiModel: 'example-model'),
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          lyricsAiKeyStoreProvider.overrideWithValue(
            MemoryLyricsAiKeyStore({'openai': 'sk-test-1234'}),
          ),
          lyricsTranslationCacheProvider.overrideWithValue(_NoCache()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomRight,
              child: LyricsOptionsButton(
                metadata: lyrics,
                colorScheme: const ColorScheme.dark(),
                onOpenChanged: reports.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(LyricsOptionsButton));
    await tester.pumpAndSettle();
    return openSurfaces();
  }

  Future<void> choose(WidgetTester tester, String row) async {
    await tester.tap(find.text(row).hitTestable().last);
    await turnPage(tester);
  }

  for (final form in MenuForm.values) {
    testWidgets('a ${form.name} keeps the lyrics menu for what its rows open', (
      tester,
    ) async {
      final open = await openOptions(tester, form);
      expect(reports, [true]);
      for (final (row, page) in [
        ('Lyrics timing', 'All songs'),
        ('Other Language…', 'Translate Into'),
        // An editor has a dialog of its own on a computer.
        if (form != MenuForm.computer) ...[
          ('Edit lyrics', 'Second line'),
          ('Add translation', 'Second line'),
        ],
      ]) {
        await choose(tester, row);
        expect(find.text(page).hitTestable(), findsWidgets, reason: row);
        expect(openSurfaces(), open, reason: row);
        await tester.tap(backButton());
        await turnPage(tester);
        expect(find.text(page).hitTestable(), findsNothing, reason: row);
        expect(find.text(row).hitTestable(), findsWidgets, reason: row);
        expect(openSurfaces(), open, reason: row);
      }
      // The player's controls stay up until the sheet has closed.
      expect(reports, [true]);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(openSurfaces(), open - 1);
      expect(reports, [true, false]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no way out of the editor loses typed lyrics unasked', (
    tester,
  ) async {
    final open = await openOptions(tester);
    await choose(tester, 'Edit lyrics');
    final field = find.widgetWithText(TextField, 'First line');
    await tester.enterText(field, 'Other words');
    await tester.pump();

    final question = find.text('Discard Changes?').hitTestable();
    for (final (way, leave) in [
      ('Back', () => tester.tap(backButton())),
      ('Cancel', () => tester.tap(find.text('Cancel').hitTestable())),
      ('system Back', () => tester.binding.handlePopRoute()),
      ('beside the sheet', () => tester.tapAt(const Offset(200, 20))),
      (
        'pulled down',
        () => tester.fling(
          find.text('Edit lyrics').hitTestable(),
          const Offset(0, 500),
          2000,
        ),
      ),
    ]) {
      await leave();
      await turnPage(tester);
      expect(question, findsOneWidget, reason: way);
      expect(openSurfaces(), open, reason: way);
      await tester.tap(find.text('Cancel').hitTestable());
      await turnPage(tester);
      expect(question, findsNothing, reason: way);
      expect(find.text('Other words').hitTestable(), findsOneWidget);
    }

    // Given up, the menu is there again.
    await tester.tap(backButton());
    await turnPage(tester);
    await tester.tap(find.text('Discard').hitTestable());
    await turnPage(tester);
    expect(find.text('Lyrics timing').hitTestable(), findsOneWidget);
    expect(openSurfaces(), open);
    expect(saved, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved lyrics close the sheet, which waits for the writing', (
    tester,
  ) async {
    writing = Completer<void>();
    final open = await openOptions(tester);
    await choose(tester, 'Edit lyrics');
    await tester.enterText(
      find.widgetWithText(TextField, 'First line'),
      'Other words',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lyrics-editor-save')));
    await tester.pump();
    // Beside the sheet: it stays while the file is written.
    await tester.tapAt(const Offset(200, 20));
    await turnPage(tester);
    expect(openSurfaces(), open);
    expect(find.text('Discard Changes?'), findsNothing);
    writing!.complete();
    await tester.pumpAndSettle();
    expect(saved.single, contains('Other words'));
    expect(openSurfaces(), open - 1);
    expect(find.text('Lyrics saved'), findsOneWidget);
    expect(reports, [true, false]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a computer edits lyrics in one dialog, question included', (
    tester,
  ) async {
    final open = await openOptions(tester, MenuForm.computer);
    await choose(tester, 'Edit lyrics');
    expect(find.text('Second line').hitTestable(), findsOneWidget);
    expect(openSurfaces(), open);
    expect(reports, [true]);
    await tester.enterText(
      find.widgetWithText(TextField, 'First line'),
      'Other words',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Close').hitTestable());
    await turnPage(tester);
    expect(find.text('Discard Changes?').hitTestable(), findsOneWidget);
    expect(openSurfaces(), open);
    await tester.tap(find.text('Discard').hitTestable());
    await tester.pumpAndSettle();
    expect(openSurfaces(), open - 1);
    expect(reports, [true, false]);
    expect(saved, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final form in MenuForm.values) {
    testWidgets('a ${form.name} chooses other lyrics in the menu', (
      tester,
    ) async {
      final lyrics = await metadata();
      await openMenuFlow(
        tester,
        form: form,
        choose: 'Choose lyrics',
        rows: (context, ref) => [
          ContextMenuAction(
            icon: Icons.manage_search,
            label: 'Choose lyrics',
            kind: MenuKind.roomyValue,
            onSelected: () => choosePlayerLyrics(
              context,
              lyrics,
              loadProviders: () async => ['first', 'second'],
              fetch: (provider) async => {
                'lyrics': '[00:02.00]Words of the $provider',
                'sync_type': 'LINE_SYNCED',
              },
            ),
          ),
          ContextMenuAction(
            icon: Icons.info_outline,
            label: 'Other row',
            onSelected: () {},
          ),
        ],
      );
      final open = openSurfaces();
      final save = find.text('Save lyrics').hitTestable();
      expect(save, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lyrics-provider-second')));
      await turnPage(tester);
      expect(
        find.text('Words of the second', findRichText: true).hitTestable(),
        findsWidgets,
      );
      expect(find.textContaining('replaces the lyrics'), findsOneWidget);
      expect(openSurfaces(), open);

      expect(saved, isEmpty);

      if (form != MenuForm.computer) {
        // Back leads to the menu.
        await tester.tap(backButton());
        await turnPage(tester);
        expect(save, findsNothing);
        expect(find.text('Other row').hitTestable(), findsOneWidget);
        expect(openSurfaces(), open);
        await choose(tester, 'Choose lyrics');
        await tester.tap(find.byKey(const ValueKey('lyrics-provider-second')));
        await turnPage(tester);
      }
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved.single, contains('Words of the second'));
      expect(openSurfaces(), 0);
      expect(find.text('Lyrics saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
