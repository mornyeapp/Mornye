import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/lyrics_provider_picker.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Events extends SourceMetadataEvents {
  @override
  Future<void> publish(String source) async {}
}

class _NoExtensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

/// Frame by frame: the results ease in only once the sheet has shown, and a
/// provider that still loads never lets the page settle.
Future<void> _openSheet(WidgetTester tester) async {
  for (var frame = 0; frame < 60; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  test('previews drop timestamps, word timing and header tags', () {
    const lrc =
        '[ar:Example Artist]\n[ti:Example]\n\n'
        '[00:01.00]<00:01.00>First <00:01.50>line\n'
        '[00:02.00]Second line\n[00:03.00]Third line\n[00:04.00]Fourth';
    expect(lyricsPreviewLines(lrc), [
      'First line',
      'Second line',
      'Third line',
    ]);
    expect(lyricsPreviewLines(lrc, limit: -1), hasLength(4));

    // Singer marks and backing vocal groups stay out of the preview.
    const multiPerson =
        '[00:01.00]v1:<00:01.00>Lead line\n'
        '[bg:<00:01.20>Backing<00:01.80>]\n'
        '[00:02.00]v2:Answer line';
    expect(lyricsPreviewLines(multiPerson), ['Lead line', 'Answer line']);
  });

  test('results are classified by their timing', () {
    LyricsResultKind kind(Map<String, dynamic> result) =>
        LyricsProviderResult.fromBridge(result).kind;
    expect(
      kind({'lyrics': '[00:01.00]<00:01.00>Word', 'sync_type': 'LINE_SYNCED'}),
      LyricsResultKind.wordSynced,
    );
    expect(
      kind({'lyrics': '[00:01.00]Line', 'sync_type': 'LINE_SYNCED'}),
      LyricsResultKind.synced,
    );
    expect(
      kind({'lyrics': 'Line', 'sync_type': 'UNSYNCED'}),
      LyricsResultKind.plain,
    );
    expect(
      kind({'lyrics': '[instrumental:true]', 'instrumental': true}),
      LyricsResultKind.instrumental,
    );
    expect(kind({'lyrics': '[ar:Only tags]'}), LyricsResultKind.none);
    final outage = LyricsProviderResult.fromBridge({'unavailable': true});
    expect(outage.kind, LyricsResultKind.unavailable);
    expect(outage.usable, isFalse);
  });

  for (final mornye in [false, true]) {
    testWidgets('lists each provider in order and returns the chosen lyrics '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final slow = Completer<Map<String, dynamic>>();
      String? chosen;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [extensionProvider.overrideWith(_NoExtensions.new)],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    chosen = await showLyricsProviderPicker(
                      context,
                      title: 'Song',
                      artist: 'Artist',
                      loadProviders: () async => [
                        'lrclib',
                        'genius',
                        'extension:example.offline',
                        'extension:example.lyrics',
                      ],
                      fetch: (provider) => switch (provider) {
                        'lrclib' => Future.value({
                          'lyrics': '[00:01.00]From LRCLIB',
                          'sync_type': 'LINE_SYNCED',
                        }),
                        'genius' => Future.error(Exception('lyrics not found')),
                        'extension:example.offline' => Future.value({
                          'unavailable': true,
                        }),
                        _ => slow.future,
                      },
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await _openSheet(tester);

      expect(find.text('LRCLIB'), findsOneWidget);
      expect(find.text('Genius'), findsOneWidget);
      expect(find.text('example.lyrics'), findsOneWidget);
      expect(find.text('From LRCLIB'), findsOneWidget);
      expect(find.textContaining('Synced'), findsOneWidget);
      expect(find.text('No lyrics found'), findsOneWidget);
      expect(find.text('Unavailable'), findsOneWidget);
      await tester.tap(find.text('Unavailable'));
      await tester.pump();
      expect(chosen, isNull);

      // A provider that has not answered yet cannot be chosen.
      await tester.tap(find.text('example.lyrics'));
      await tester.pump();
      expect(chosen, isNull);

      final first = find.byType(SettingsItem).first;
      final answered = tester.widget<SettingsItem>(first);
      slow.complete({'lyrics': 'Plain words', 'sync_type': 'UNSYNCED'});
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Plain text'), findsOneWidget);
      expect(tester.widget<SettingsItem>(first), same(answered));

      await tester.tap(find.text('From LRCLIB'));
      await tester.pumpAndSettle();
      expect(chosen, '[00:01.00]From LRCLIB');
    });
  }

  Future<(PlayerMetadataController, List<String>)> player(
    WidgetTester tester, {
    required bool mornye,
    String source = '/music/song.flac',
  }) async {
    SharedPreferences.setMockInitialValues({});
    final saved = <String>[];
    final metadata = PlayerMetadataController(
      readMetadata: (_) async => {'lyrics': '[00:01.00]Wrong words'},
      parseLyrics: (raw) async => LyricsParser.parse(raw),
      saveOnlineLyrics: (_, raw) async => saved.add(raw),
      metadataEvents: _Events(),
    );
    addTearDown(metadata.dispose);
    await metadata.load(
      MediaItem(
        id: source,
        title: 'Song',
        artist: 'Artist, Guest',
        extras: {
          'source': source,
          if (source.startsWith('http')) 'lyrics': '[00:01.00]Wrong words',
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionProvider.overrideWith(_NoExtensions.new),
          initialSettingsProvider.overrideWithValue(const AppSettings()),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: [
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => choosePlayerLyrics(
                      context,
                      metadata,
                      loadProviders: () async => ['lrclib', 'genius'],
                      fetch: (provider) async => {
                        'lyrics': '[00:02.00]From $provider',
                        'sync_type': 'LINE_SYNCED',
                      },
                    ),
                    child: const Text('open'),
                  ),
                ),
                LyricsOptionsButton(
                  metadata: metadata,
                  colorScheme: const ColorScheme.dark(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (metadata, saved);
  }

  for (final mornye in [false, true]) {
    testWidgets('other lyrics are saved with the playing song once confirmed '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final (metadata, saved) = await player(tester, mornye: mornye);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Song · Artist, Guest'), findsOneWidget);
      await tester.tap(find.text('From lrclib'));
      await tester.pumpAndSettle();
      expect(find.text('Replace the lyrics?'), findsOneWidget);

      // Declined, the list stays open for another look.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      expect(find.text('From genius'), findsOneWidget);

      await tester.tap(find.text('From genius'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(saved, ['[00:02.00]From genius']);
      expect(metadata.lyrics.lines.single.text, 'From genius');
      expect(find.text('Lyrics saved'), findsOneWidget);
    });

    testWidgets('the lyrics menu offers other lyrics for a file only '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      await player(tester, mornye: mornye);
      await tester.tap(find.byType(LyricsOptionsButton));
      await tester.pumpAndSettle();
      expect(find.text('Choose lyrics'), findsOneWidget);
      expect(find.text('Edit lyrics'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      final (metadata, _) = await player(
        tester,
        mornye: mornye,
        source: 'https://example.com/song.mp3',
      );
      expect(canChoosePlayerLyrics(metadata), isFalse);
    });
  }

  for (final (device, size) in [
    ('phone', const Size(412, 915)),
    ('tablet', const Size(1280, 800)),
  ]) {
    testWidgets('a Material $device checks the chosen lyrics before closing', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? chosen;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [extensionProvider.overrideWith(_NoExtensions.new)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    chosen = await showLyricsProviderPicker(
                      context,
                      title: 'Song',
                      artist: 'Artist',
                      loadProviders: () async => ['lrclib', 'genius'],
                      fetch: (provider) async => provider == 'lrclib'
                          ? {
                              'lyrics': '[00:01.00]From LRCLIB',
                              'sync_type': 'LINE_SYNCED',
                            }
                          : const {},
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await _openSheet(tester);
      Finder mark(String provider) => find.descendant(
        of: find.byKey(ValueKey('lyrics-provider-$provider')),
        matching: find.byWidgetPredicate(
          (widget) => widget is SettingsChoiceMark && widget.selected,
        ),
      );
      expect(mark('lrclib'), findsNothing);

      await tester.tap(find.text('From LRCLIB'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(chosen, isNull);
      expect(mark('lrclib'), findsOneWidget);
      // Taps while the check shows do not choose again.
      await tester.tap(find.text('From LRCLIB'));
      await tester.pumpAndSettle();
      expect(chosen, '[00:01.00]From LRCLIB');
      expect(find.text('LRCLIB'), findsNothing);
    });
  }

  for (final computer in [true, false]) {
    testWidgets(
      computer
          ? 'a Mornye computer panel lists providers as plain rows'
          : 'a Mornye phone keeps its grouped provider list',
      (tester) async {
        debugDesktopPlatformOverride = computer;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        String? chosen;
        var done = false;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [extensionProvider.overrideWith(_NoExtensions.new)],
            child: MaterialApp(
              theme: MornyeTheme.build(Brightness.dark),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      chosen = await showLyricsProviderPicker(
                        context,
                        title: 'Song',
                        artist: 'Artist',
                        loadProviders: () async => ['lrclib', 'genius'],
                        fetch: (provider) async => provider == 'lrclib'
                            ? {
                                'lyrics': '[00:01.00]From LRCLIB',
                                'sync_type': 'LINE_SYNCED',
                              }
                            : const {},
                      );
                      done = true;
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
        await _openSheet(tester);

        final panel = find.byKey(const ValueKey('lyrics-picker-desktop'));
        if (!computer) {
          expect(panel, findsNothing);
          expect(find.byType(SettingsGroup), findsOneWidget);
          return;
        }
        expect(panel, findsOneWidget);
        expect(find.byType(SettingsGroup), findsNothing);
        expect(find.byType(DesktopPlainRow), findsNWidgets(2));
        final name = tester.widget<Text>(find.text('LRCLIB'));
        expect(name.style?.fontSize, 13);
        expect(
          tester.widget<Text>(find.textContaining('Synced')).style?.fontSize,
          11,
        );
        // Contents line up with the panel title, 24 pt in.
        expect(
          tester.getTopLeft(find.byType(DesktopPlainRow).first).dx -
              tester.getTopLeft(panel).dx,
          24,
        );

        // Cancel closes the panel without lyrics; a result returns its own.
        await tester.tap(find.widgetWithText(DesktopPushButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(done, isTrue);
        expect(chosen, isNull);
        await tester.tap(find.text('open'));
        await tester.pump();
        await _openSheet(tester);
        await tester.tap(find.text('From LRCLIB'));
        await tester.pumpAndSettle();
        expect(chosen, '[00:01.00]From LRCLIB');
      },
    );
  }
}
