import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/player_lyrics_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_lyrics_sidecar.dart';
import 'support/fake_backend.dart';
import 'support/fixed_settings.dart';

class _Events extends SourceMetadataEvents {
  @override
  Future<void> publish(String source) async {}
}

class _NoLyrics extends PlayerMetadataController {
  _NoLyrics({this.search = true});

  final bool search;
  int searches = 0;
  bool _reading = false;

  @override
  bool get loading => _reading;

  void changeSong() {
    _reading = true;
    notifyListeners();
  }

  @override
  bool get canSearchOnline => search;

  /// The first step of a search.
  @override
  PlayerLyricsEdit? beginLyricsEdit() {
    searches++;
    return null;
  }
}

Future<_NoLyrics> _pump(
  WidgetTester tester, {
  required double height,
  required double covered,
  bool search = true,
}) async {
  final metadata = _NoLyrics(search: search);
  final preview = PlaybackSeekPreview();
  addTearDown(metadata.dispose);
  addTearDown(preview.dispose);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: height,
              child: LyricsCoveredBottom(
                height: covered,
                child: PlayerLyricsSection(
                  metadata: metadata,
                  seekPreview: preview,
                  colorScheme: const ColorScheme.dark(),
                  isActive: true,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return metadata;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mornye in [false, true]) {
    testWidgets(
      'one song\'s lyrics fade into the next one\'s (Mornye=$mornye)',
      (tester) async {
        final reads = <String, Completer<Map<String, dynamic>>>{};
        final metadata = PlayerMetadataController(
          sidecar: const EmptyLyricsSidecar(),
          lrcFile: const EmptyLyricsSidecar(),
          readMetadata: (path) => (reads[path] = Completer()).future,
          parseLyrics: (raw) async => LyricsParser.parse(raw),
        );
        final preview = PlaybackSeekPreview();
        addTearDown(metadata.dispose);
        addTearDown(preview.dispose);
        Future<void> load(String song) async {
          unawaited(
            metadata.load(
              MediaItem(
                id: song,
                title: song,
                extras: {'source': '/music/$song.flac'},
              ),
            ),
          );
          await tester.pump();
        }

        void answer(String song) =>
            reads['/music/$song.flac']!.complete({'lyrics': 'Words of $song'});

        double shown(Finder finder) => tester
            .widgetList<FadeTransition>(
              find.ancestor(of: finder, matching: find.byType(FadeTransition)),
            )
            .fold(1, (shown, fade) => shown * fade.opacity.value);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: PlayerLyricsSection(
                  metadata: metadata,
                  seekPreview: preview,
                  colorScheme: const ColorScheme.dark(),
                  isActive: true,
                ),
              ),
            ),
          ),
        );
        await load('one');
        answer('one');
        await tester.pumpAndSettle();
        expect(find.text('Words of one'), findsOneWidget);

        await load('two');
        await tester.pump(const Duration(milliseconds: 40));
        expect(shown(find.text('Words of one')), inExclusiveRange(0, 1));
        // A short wait needs no spinner.
        final wait = tester.widget<Opacity>(
          find.ancestor(
            of: find.byType(AppLoadingIndicator),
            matching: find.byType(Opacity),
          ),
        );
        expect(wait.opacity, 0);
        answer('two');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(shown(find.text('Words of two')), inExclusiveRange(0, 1));
        await tester.pumpAndSettle();
        expect(find.text('Words of one'), findsNothing);
        expect(shown(find.text('Words of two')), 1);
      },
    );
  }

  final search = find.widgetWithText(ExpressiveButton, 'Search online');

  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      testWidgets('Search online shows lyrics before they are saved '
          '(desktop=$desktop, Mornye=$mornye)', (tester) async {
        debugDesktopPlatformOverride = desktop;
        addTearDown(() => debugDesktopPlatformOverride = null);
        SharedPreferences.setMockInitialValues({});
        answerBackend(
          tester,
          (method, _) async => switch (method) {
            'getEnabledLyricsProviders' => ['lrclib'],
            'getLyricsFromProvider' => {
              'lyrics': '[00:01.00]Found lyrics',
              'sync_type': 'LINE_SYNCED',
            },
            _ => null,
          },
        );
        final writes = <(String, String)>[];
        final metadata = PlayerMetadataController(
          sidecar: const EmptyLyricsSidecar(),
          lrcFile: const EmptyLyricsSidecar(),
          readMetadata: (_) async => const {},
          parseLyrics: (raw) async => LyricsParser.parse(raw),
          saveOnlineLyrics: (source, raw) async => writes.add((source, raw)),
          metadataEvents: _Events(),
        );
        final preview = PlaybackSeekPreview();
        addTearDown(metadata.dispose);
        addTearDown(preview.dispose);
        await metadata.load(
          MediaItem(
            id: 'song',
            title: 'Song',
            artist: 'Artist',
            extras: const {'source': '/music/song.flac'},
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: PlayerLyricsSection(
                  metadata: metadata,
                  seekPreview: preview,
                  colorScheme: const ColorScheme.dark(),
                  isActive: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(find.byType(LyricsFinder), findsOneWidget);
        expect(writes, isEmpty);
        expect(metadata.lyrics.isEmpty, isTrue);
        await tester.tap(find.text('Save lyrics'));
        await tester.pumpAndSettle();
        expect(writes, [('/music/song.flac', '[00:01.00]Found lyrics')]);
        expect(find.byType(LyricsFinder), findsNothing);
        expect(metadata.lyrics.lines.single.text, 'Found lyrics');
        expect(search, findsNothing);
      });
    }
  }

  testWidgets("a Mornye phone writes lyrics in the player's text colour", (
    tester,
  ) async {
    const scheme = ColorScheme.dark(onSurface: Color(0xFFFAFAFA));
    final metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (_) async => const {},
      parseLyrics: (raw) async => LyricsParser.parse(raw),
    );
    final preview = PlaybackSeekPreview();
    addTearDown(metadata.dispose);
    addTearDown(preview.dispose);
    await metadata.load(
      const MediaItem(
        id: 'song',
        title: 'Song',
        extras: {'source': '/music/song.flac'},
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PlayerLyricsSection(
              metadata: metadata,
              seekPreview: preview,
              colorScheme: scheme,
              isActive: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final label = find.descendant(
      of: find.byKey(const ValueKey('lyrics-write')),
      matching: find.byType(RichText),
    );
    expect(label, findsWidgets);
    for (final text in tester.widgetList<RichText>(label)) {
      expect(text.text.style?.color, scheme.onSurface);
    }
  });

  testWidgets('a Mornye computer says no lyrics in a gray line and capsules', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final metadata = _NoLyrics();
    final preview = PlaybackSeekPreview();
    addTearDown(metadata.dispose);
    addTearDown(preview.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PlayerLyricsSection(
              metadata: metadata,
              seekPreview: preview,
              colorScheme: const ColorScheme.dark(),
              isActive: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppIcon), findsNothing);
    final line = tester.widget<Text>(find.text('No lyrics in this file'));
    expect(line.style?.fontSize, 13);
    final capsule = find.descendant(
      of: search,
      matching: find.byType(DesktopPushButton),
    );
    expect(capsule, findsOneWidget);
    expect(tester.getSize(capsule).height, DesktopPushButton.height);
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(metadata.searches, 1);
  });

  testWidgets('no-lyrics state centers above the covered controls', (
    tester,
  ) async {
    await _pump(tester, height: 600, covered: 300);

    final button = tester.getRect(search);
    expect(button.bottom, lessThanOrEqualTo(300));
    // Centered in the visible 300 px, not the whole 600 px area.
    final message = tester.getCenter(find.text('No lyrics in this file'));
    expect(message.dy, closeTo(150, 40));
  });

  // The lyrics pane of a 360 dp phone at the largest Interface size.
  for (final (height, icon) in [(72.0, false), (160.0, true)]) {
    testWidgets('a Material pane $height tall shows the words '
        '${icon ? 'under the icon' : 'without the icon'}', (tester) async {
      await _pump(tester, height: height, covered: 0, search: false);
      expect(find.byType(AppIcon), icon ? findsOneWidget : findsNothing);
      final words = tester.getRect(find.text('No lyrics in this file'));
      expect(words.top, greaterThanOrEqualTo(0));
      expect(words.bottom, lessThanOrEqualTo(height));
    });
  }

  testWidgets('a held lyrics search is retired with the song', (tester) async {
    final metadata = await _pump(tester, height: 580, covered: 0);
    final finger = await tester.startGesture(tester.getCenter(search));
    metadata.changeSong();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    await finger.up();
    await tester.pump();
    expect(metadata.searches, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a short visible area scrolls to the search button', (
    tester,
  ) async {
    final metadata = await _pump(tester, height: 300, covered: 220);

    await tester.dragUntilVisible(
      search,
      find.byType(SingleChildScrollView),
      const Offset(0, -40),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(search).bottom, lessThanOrEqualTo(80));

    await tester.tap(search);
    expect(metadata.searches, 1);
  });
}
