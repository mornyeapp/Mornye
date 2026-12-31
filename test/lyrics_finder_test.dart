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
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_lyrics_sidecar.dart';
import 'support/fixed_settings.dart';

class _DelayedSettings extends FixedSettingsNotifier {
  final _ready = Completer<void>();
  int _syncs = 0;

  @override
  Future<void> syncLyricsSettingsToBackend({AppSettings? settings}) {
    _syncs++;
    return _ready.future;
  }
}

class _Events extends SourceMetadataEvents {
  @override
  Future<void> publish(String source) async {}
}

class _NoExtensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

const _phone = Size(412, 915);
const _tablet = Size(1280, 800);

Map<String, dynamic> _timed(String words) => {
  'lyrics': '[00:01.00]$words',
  'sync_type': 'LINE_SYNCED',
};

final _take = find.byKey(LyricsFinderFooter.takeKey);

/// The words on show, below the title and the list of providers.
Finder _words(String text) => find.descendant(
  of: find.byKey(const ValueKey('lyrics-finder')),
  matching: find.text(text, findRichText: true),
);

Finder _provider(String id) => find.byKey(ValueKey('lyrics-provider-$id'));

bool _canTake(WidgetTester tester) => switch (tester.widget(_take)) {
  DesktopPushButton(:final onPressed) => onPressed != null,
  final widget => (widget as dynamic).onPressed != null,
};

/// Frame by frame: a provider that still loads never lets the page settle.
Future<void> _frames(WidgetTester tester) async {
  for (var frame = 0; frame < 60; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Opens the finder for a song; the answer goes to [onAnswer].
Future<void> _open(
  WidgetTester tester, {
  required LyricsProviderLoader load,
  required LyricsProviderFetcher fetch,
  void Function(FoundLyrics? found)? onAnswer,
  Size size = _phone,
  bool mornye = false,
  bool computer = false,
  bool saves = true,
  bool replaces = false,
  String? prefer,
  bool preferBestTiming = true,
}) async {
  debugDesktopPlatformOverride = computer;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        extensionProvider.overrideWith(_NoExtensions.new),
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            AppSettings(lyricsPreferBestTiming: preferBestTiming),
          ),
        ),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final found = await showLyricsFinder(
                  context,
                  const LyricsFinderSong(title: 'Song', artist: 'Artist'),
                  loadProviders: load,
                  fetch: fetch,
                  saves: saves,
                  replaces: replaces,
                  prefer: prefer,
                );
                onAnswer?.call(found);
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
  await _frames(tester);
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
    expect(lyricsPreviewLines(lrc, limit: 0), isEmpty);
    expect(lyricsPreviewLines('[ar:One]\rA\r\nB\nC', limit: 2), ['A', 'B']);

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
    expect(kind(_timed('Line')), LyricsResultKind.synced);
    expect(kind(_timed('Line<00:02.00>')), LyricsResultKind.synced);
    expect(
      kind({'lyrics': '[00:01.00]<00:01.00>Word', 'sync_type': 'WORD_SYNCED'}),
      LyricsResultKind.wordSynced,
    );
    expect(kind(_timed('Line\n[ar:<00:02.00>Name]')), LyricsResultKind.synced);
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

  test('a timing label without usable times keeps the plain preview', () {
    const source = '[ar:Artist]\nFirst line\nSecond line';
    final result = LyricsProviderResult.fromBridge({
      'lyrics': source,
      'sync_type': 'LINE_SYNCED',
    });
    expect(result.words!.synced, isFalse);
    expect(result.words!.lines.map((line) => line.text), [
      'First line',
      'Second line',
    ]);
    expect(result.lineCount, 2);
    expect(result.text, source);
  });

  group('the first lyrics on show', () {
    const plain = {'lyrics': 'Words', 'sync_type': 'UNSYNCED'};

    Future<LyricsSearch> search(
      WidgetTester tester,
      Map<String, Future<Map<String, dynamic>>> answers, {
      String? prefer,
    }) async {
      final search = LyricsSearch(
        load: () async => [...answers.keys],
        fetch: (provider) => answers[provider]!,
        prefer: prefer,
      );
      addTearDown(search.dispose);
      unawaited(search.start());
      await tester.pump();
      await tester.pump();
      return search;
    }

    testWidgets('are the first timed ones, then plain ones', (tester) async {
      final timed = await search(tester, {
        'one': Future.value(plain),
        'two': Future.value(_timed('Two')),
        'three': Future.value(_timed('Three')),
      });
      expect(timed.shown, 1);
      expect(timed.done, isTrue);
      final untimed = await search(tester, {
        'one': Future.value({'instrumental': true}),
        'two': Future.value(plain),
      });
      expect(untimed.shown, 1);
    });

    testWidgets('prefer nearby word timing and keep manual choices', (
      tester,
    ) async {
      final later = Completer<Map<String, dynamic>>();
      final found = await search(tester, {
        'one': Future.value(_timed('First')),
        'two': later.future,
      });
      await tester.pump(const Duration(milliseconds: 100));
      expect(found.shown, isNull);
      later.complete(_timed('<00:01.00>Second <00:01.25>answer'));
      await tester.pump();
      expect(found.shown, 1);
      expect(found.result!.words!.lines.single.words, hasLength(2));

      final delayed = Completer<Map<String, dynamic>>();
      final picked = await search(tester, {
        'one': Future.value(_timed('First')),
        'two': delayed.future,
      });
      picked.show(0);
      delayed.complete(_timed('<00:01.00>Second'));
      await tester.pump();
      expect(picked.shown, 0);
    });

    testWidgets('a late word result does not replace the line preview', (
      tester,
    ) async {
      final later = Completer<Map<String, dynamic>>();
      final found = await search(tester, {
        'one': Future.value(_timed('First')),
        'two': later.future,
      });
      await tester.pump(LyricsSearch.wordWait);
      expect(found.shown, 0);
      later.complete(_timed('<00:01.00>Second'));
      await tester.pump();
      expect(found.shown, 0);
      expect(found.resultAt(1)?.kind, LyricsResultKind.wordSynced);
    });

    testWidgets('wait a moment for a provider further up', (tester) async {
      final slow = Completer<Map<String, dynamic>>();
      final found = await search(tester, {
        'one': slow.future,
        'two': Future.value(_timed('Two')),
      });
      expect(found.shown, isNull);
      await tester.pump(LyricsSearch.timedWait);
      expect(found.shown, 1);
      // They stay on show when the slow one answers after all.
      slow.complete(_timed('One'));
      await tester.pump();
      expect(found.shown, 1);
      found.show(0);
      expect(found.result!.lyrics, contains('One'));
    });

    testWidgets('are the plain ones once the rest takes too long', (
      tester,
    ) async {
      final found = await search(tester, {
        'one': Completer<Map<String, dynamic>>().future,
        'two': Future.value(plain),
      });
      await tester.pump(LyricsSearch.timedWait);
      expect(found.shown, isNull);
      await tester.pump(LyricsSearch.anyWait);
      expect(found.shown, 1);
    });

    testWidgets('are those of the provider picked before', (tester) async {
      final found = await search(tester, {
        'one': Future.value(_timed('One')),
        'two': Future.value(_timed('Two')),
      }, prefer: 'two');
      expect(found.shown, 1);
    });

    testWidgets('are none when nobody answers', (tester) async {
      final offline = await search(tester, {
        'one': Future.value({'unavailable': true}),
      });
      expect(offline.shown, isNull);
      expect(offline.unreachable, isTrue);
      final missing = await search(tester, {
        'one': Future.value({'unavailable': true}),
        'two': Future.value(const {}),
      });
      expect(missing.unreachable, isFalse);
    });
  });

  for (final preferBest in [true, false]) {
    testWidgets(
      'choosing lyrics keeps word timing with best timing $preferBest',
      (tester) async {
        final answers = <FoundLyrics?>[];
        const enhanced = '<00:01.00>One <00:01.45>two<00:02.00>';
        await _open(
          tester,
          preferBestTiming: preferBest,
          load: () async => ['extension:first', 'extension:second'],
          fetch: (id) async =>
              _timed(id == 'extension:first' ? 'First' : enhanced),
          onAnswer: answers.add,
        );
        expect(_words('First'), preferBest ? findsNothing : findsOneWidget);
        if (!preferBest) {
          await tester.ensureVisible(_provider('extension:second'));
          await tester.tap(_provider('extension:second'));
          await _frames(tester);
        }
        expect(find.textContaining('Word-synced'), findsWidgets);
        await tester.tap(_take);
        await tester.pumpAndSettle();
        expect(answers.single?.provider, 'extension:second');
        expect(answers.single?.text, '[00:01.00]$enhanced');
      },
    );
  }

  testWidgets('a late answer leaves the words already being read in place', (
    tester,
  ) async {
    final slow = Completer<Map<String, dynamic>>();
    await _open(
      tester,
      load: () async => ['extension:first', 'extension:second'],
      fetch: (id) => id == 'extension:first'
          ? Future.value(_timed('First answer'))
          : slow.future,
    );
    final word = find.text('First answer');
    final before = tester.widget<Text>(word);
    final place = tester.getTopLeft(word);
    slow.complete(_timed('Another answer'));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Text>(word), same(before));
    expect(tester.getTopLeft(word), place);

    await tester.ensureVisible(_provider('extension:second'));
    await tester.tap(_provider('extension:second'));
    await _frames(tester);
    expect(word, findsNothing);
    expect(_words('Another answer'), findsOneWidget);
  });

  for (final (name, size, mornye, computer) in [
    ('Material phone', _phone, false, false),
    ('Cupertino phone', _phone, true, false),
    ('Material tablet', _tablet, false, false),
    ('Cupertino tablet', _tablet, true, false),
    ('Material computer', _tablet, false, true),
    ('Cupertino computer', _tablet, true, true),
  ]) {
    testWidgets('a $name shows the lyrics and takes them only at the end', (
      tester,
    ) async {
      final slow = Completer<Map<String, dynamic>>();
      final answers = <FoundLyrics?>[];
      await _open(
        tester,
        size: size,
        mornye: mornye,
        computer: computer,
        onAnswer: answers.add,
        load: () async => [
          'lrclib',
          'genius',
          'extension:example.offline',
          'extension:example.lyrics',
        ],
        fetch: (provider) => switch (provider) {
          'lrclib' => Future.value(_timed('From the first')),
          'genius' => Future.value(const {}),
          'extension:example.offline' => Future.error(Exception('offline')),
          _ => slow.future,
        },
      );
      expect(find.text('Song · Artist'), findsOneWidget);
      expect(_words('From the first'), findsOneWidget);
      expect(find.textContaining('Synced'), findsWidgets);
      expect(_canTake(tester), isTrue);

      final wide = size == _tablet;
      expect(
        find.byType(AppChoiceChip),
        wide ? findsNothing : findsNWidgets(4),
      );
      expect(
        find.byType(DesktopPlainRow),
        mornye && computer ? findsNWidgets(4) : findsNothing,
      );
      expect(
        find.byType(SettingsItem),
        wide && !(mornye && computer) ? findsNWidgets(4) : findsNothing,
      );

      // Neither one without lyrics nor one that still looks can be shown.
      for (final id in ['genius', 'extension:example.lyrics']) {
        await tester.ensureVisible(_provider(id));
        await tester.tap(_provider(id), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 300));
        expect(_words('From the first'), findsOneWidget);
      }

      // Another answer changes the words, and nothing else.
      final place = tester.getRect(_take);
      slow.complete({'lyrics': 'Plain words', 'sync_type': 'UNSYNCED'});
      await tester.pumpAndSettle();
      await tester.tap(_provider('extension:example.lyrics'));
      await tester.pumpAndSettle();
      expect(_words('From the first'), findsNothing);
      expect(_words('Plain words'), findsOneWidget);
      expect(find.textContaining('No timing'), findsOneWidget);
      // The wide test font wraps the hint in a computer's narrower column.
      if (!computer) expect(tester.getRect(_take), place);
      expect(answers, isEmpty);

      await tester.tap(_take);
      await tester.pumpAndSettle();
      expect(answers.single!.text, 'Plain words');
      expect(answers.single!.provider, 'extension:example.lyrics');
      expect(find.byType(LyricsFinder), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a $name leaves the song alone on Cancel', (tester) async {
      final answers = <FoundLyrics?>[];
      await _open(
        tester,
        size: size,
        mornye: mornye,
        computer: computer,
        onAnswer: answers.add,
        load: () async => ['lrclib'],
        fetch: (_) async => _timed('Words'),
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answers, [null]);
    });
  }

  for (final (name, size, scale) in [
    ('narrow split screen', const Size(360, 440), 1.0),
    ('landscape phone', const Size(740, 360), 1.0),
    ('phone with larger text', const Size(390, 620), 1.5),
    ('phone at double text size', const Size(412, 780), 2.0),
    ('small landscape window', const Size(652, 375), 1.3),
    ('compact display', const Size(320, 480), 1.3),
  ]) {
    for (final mornye in [false, true]) {
      final style = mornye ? 'Cupertino' : 'Material';
      testWidgets('lyrics can be checked on a $name ($style)', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        tester.view.padding = const FakeViewPadding(bottom: 24);
        tester.view.viewPadding = const FakeViewPadding(bottom: 24);
        final answers = <FoundLyrics?>[];
        await _open(
          tester,
          size: size,
          mornye: mornye,
          replaces: true,
          onAnswer: answers.add,
          load: () async => ['one', 'two'],
          fetch: (provider) async => _timed('Line'),
        );
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(_take).bottom,
          lessThanOrEqualTo(size.height - 24),
        );
        expect(_take.hitTestable(), findsOneWidget);
        final warning = find.textContaining('replaces the lyrics');
        expect(warning, findsOneWidget);
        final firstPosition = tester.getRect(_take);
        final preview = _words('Line');
        await tester.ensureVisible(preview);
        await tester.pumpAndSettle();
        expect(preview.hitTestable(), findsOneWidget);
        expect(tester.getRect(_take), firstPosition);
        expect(answers, isEmpty);
        await tester.tap(_take);
        await tester.pumpAndSettle();
        expect(answers.single!.text, '[00:01.00]Line');
      });
    }
  }

  testWidgets('without lyrics there is nothing to save, but another try', (
    tester,
  ) async {
    var tries = 0;
    await _open(
      tester,
      load: () async => ['lrclib'],
      fetch: (_) async => switch (tries++) {
        0 => {'unavailable': true},
        1 => const {},
        _ => _timed('Found after all'),
      },
    );
    expect(find.textContaining("reach the lyrics"), findsOneWidget);
    expect(_canTake(tester), isFalse);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No lyrics found'), findsWidgets);
    expect(_canTake(tester), isFalse);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(_words('Found after all'), findsOneWidget);
    expect(_canTake(tester), isTrue);
  });

  testWidgets('no provider at all points to the settings', (tester) async {
    await _open(tester, load: () async => [], fetch: (_) async => const {});
    expect(find.textContaining('No lyrics providers'), findsOneWidget);
    expect(_canTake(tester), isFalse);
  });

  testWidgets('an instrumental song can be saved as one', (tester) async {
    final answers = <FoundLyrics?>[];
    await _open(
      tester,
      onAnswer: answers.add,
      load: () async => ['lrclib'],
      fetch: (_) async => {'instrumental': true},
    );
    expect(find.text('Instrumental'), findsWidgets);
    await tester.tap(_take);
    await tester.pumpAndSettle();
    expect(answers.single!.text, '[instrumental:true]');
  });

  testWidgets('the last button says what it does', (tester) async {
    await _open(
      tester,
      load: () async => ['lrclib'],
      fetch: (_) async => _timed('Words'),
      replaces: true,
    );
    expect(find.text('Save lyrics'), findsOneWidget);
    expect(find.textContaining('replaces the lyrics'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _open(
      tester,
      load: () async => ['lrclib'],
      fetch: (_) async => _timed('Words'),
      saves: false,
    );
    expect(find.text('Use these lyrics'), findsOneWidget);
    expect(find.text('Save lyrics'), findsNothing);
  });

  Future<(PlayerMetadataController, List<(String, String)>)> player(
    WidgetTester tester, {
    required bool mornye,
    String source = '/music/song.flac',
    String lyrics = '[00:01.00]Wrong words',
    Object? failure,
    _DelayedSettings? settings,
    VoidCallback? onLoad,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final saved = <(String, String)>[];
    final metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (_) async => {'lyrics': lyrics},
      parseLyrics: (raw) async => LyricsParser.parse(raw),
      saveOnlineLyrics: (source, raw) async {
        if (failure != null) throw failure;
        saved.add((source, raw));
      },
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
          if (source.startsWith('http')) 'lyrics': lyrics,
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionProvider.overrideWith(_NoExtensions.new),
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          if (settings != null) settingsProvider.overrideWith(() => settings),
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
                      loadProviders: () async {
                        onLoad?.call();
                        return ['lrclib', 'genius'];
                      },
                      fetch: (provider) async => _timed('From $provider'),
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
    final style = mornye ? 'Cupertino' : 'Material';

    testWidgets('a late list of providers leaves the footer above system bars '
        '($style)', (tester) async {
      const ratio = 2.625;
      const insets = FakeViewPadding(top: 74, bottom: 63);
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = ratio
        ..viewPadding = insets
        ..padding = insets;
      addTearDown(tester.view.reset);

      final settings = _DelayedSettings();
      final (_, saved) = await player(
        tester,
        mornye: mornye,
        settings: settings,
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      for (var i = 0; i < 22; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      settings._ready.complete();
      await tester.pumpAndSettle(const Duration(microseconds: 8333));
      expect(_canTake(tester), isTrue);
      expect(
        tester.getRect(_take).bottom,
        lessThanOrEqualTo((2400 - insets.bottom) / ratio),
      );
      expect(_take.hitTestable(), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(LyricsFinder), findsNothing);
      expect(saved, isEmpty);
    });

    testWidgets('the playing song gets the chosen lyrics once they are saved '
        '($style)', (tester) async {
      final (metadata, saved) = await player(tester, mornye: mornye);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Song · Artist, Guest'), findsOneWidget);
      expect(find.textContaining('replaces the lyrics'), findsOneWidget);
      expect(_words('From lrclib'), findsOneWidget);
      await tester.tap(_provider('genius'));
      await tester.pumpAndSettle();
      expect(_words('From genius'), findsOneWidget);
      expect(saved, isEmpty);
      expect(metadata.lyrics.lines.single.text, 'Wrong words');

      await tester.tap(_take);
      await tester.pumpAndSettle();
      expect(saved, [('/music/song.flac', '[00:01.00]From genius')]);
      expect(metadata.lyrics.lines.single.text, 'From genius');
      expect(find.text('Lyrics saved'), findsOneWidget);
    });

    testWidgets('the lyrics menu offers other lyrics for a file only '
        '($style)', (tester) async {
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

  testWidgets('the finder opens while lyrics settings are still syncing', (
    tester,
  ) async {
    final settings = _DelayedSettings();
    var reads = 0;
    final (_, saved) = await player(
      tester,
      mornye: false,
      settings: settings,
      onLoad: () => reads++,
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    expect(find.byType(LyricsFinder), findsOneWidget);
    expect(reads, 0);
    await _frames(tester);
    expect(_canTake(tester), isFalse);
    expect(reads, 0);
    settings._ready.complete();
    await tester.pumpAndSettle();
    expect(settings._syncs, 1);
    expect(reads, 1);
    expect(_canTake(tester), isTrue);
    await tester.tap(_take);
    await tester.pumpAndSettle();
    expect(saved, [('/music/song.flac', '[00:01.00]From lrclib')]);
  });

  testWidgets('closing during lyrics settings sync skips the lookup', (
    tester,
  ) async {
    final settings = _DelayedSettings();
    var reads = 0;
    final (_, saved) = await player(
      tester,
      mornye: true,
      settings: settings,
      onLoad: () => reads++,
    );
    await tester.tap(find.text('open'));
    await _frames(tester);
    expect(find.byType(LyricsFinder), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    settings._ready.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LyricsFinder), findsNothing);
    expect(settings._syncs, 1);
    expect(reads, 0);
    expect(saved, isEmpty);
  });

  testWidgets('a cancelled search writes nothing', (tester) async {
    final (metadata, saved) = await player(tester, mornye: false, lyrics: '');
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('replaces the lyrics'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(metadata.lyrics.isEmpty, isTrue);
  });

  testWidgets('lyrics go to the song they were found for', (tester) async {
    final (metadata, saved) = await player(tester, mornye: false);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    unawaited(
      metadata.load(
        const MediaItem(
          id: 'next',
          title: 'Next',
          artist: 'Artist',
          extras: {'source': '/music/next.flac'},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(_take);
    await tester.pumpAndSettle();
    expect(saved, [('/music/song.flac', '[00:01.00]From lrclib')]);
    expect(metadata.lyrics.lines.single.text, 'Wrong words');
  });

  testWidgets('a file that cannot be written keeps its lyrics and says so', (
    tester,
  ) async {
    final (metadata, _) = await player(
      tester,
      mornye: false,
      failure: StateError('Read-only file'),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(_take);
    await tester.pumpAndSettle();
    expect(metadata.lyrics.lines.single.text, 'Wrong words');
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Lyrics saved'), findsNothing);
  });

  testWidgets('a stream shows the lyrics without writing them', (tester) async {
    final (metadata, saved) = await player(
      tester,
      mornye: false,
      source: 'https://example.com/song.mp3',
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Use these lyrics'), findsOneWidget);
    await tester.tap(_take);
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(metadata.lyrics.lines.single.text, 'From lrclib');
  });
}
