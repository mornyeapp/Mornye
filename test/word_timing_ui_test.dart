import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/word_timing_provider.dart';
import 'package:mornye/screens/settings/word_timing_settings_page.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/services/word_timing/word_timing_pack.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/word_timing/word_timing_picture.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyrics_translation_provider_test.dart' show MemoryLyricsAiKeyStore;
import 'support/menu_flow.dart';
import 'support/word_timing_fakes.dart';

void main() {
  final english = wordTimingPackFor('en')!;
  late FakePackStore packs;
  late FakeTimesStore times;
  late FakeTimer timer;
  late PlayerMetadataController metadata;

  Future<ProviderContainer> show(
    WidgetTester tester,
    Widget home, {
    MenuForm form = MenuForm.phone,
    bool mornye = false,
    Iterable<String> here = const [],
  }) async {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = form == MenuForm.computer;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view
      ..physicalSize = form.size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    packs = FakePackStore(here);
    times = FakeTimesStore();
    timer = FakeTimer();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          lyricsAiKeyStoreProvider.overrideWithValue(
            MemoryLyricsAiKeyStore({}),
          ),
          wordTimingPackStoreProvider.overrideWithValue(packs),
          wordTimesStoreProvider.overrideWithValue(times),
          songWordTimerProvider.overrideWithValue(timer),
          wordTimingHttpClientProvider.overrideWithValue(FakeClient.new),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return ProviderScope.containerOf(tester.element(find.byWidget(home)));
  }

  /// The picture and the bars move for as long as they are on show.
  Future<void> turn(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> openMenu(
    WidgetTester tester, {
    MenuForm form = MenuForm.phone,
    bool mornye = false,
    Iterable<String> here = const [],
    String lyrics = lineLyrics,
  }) async {
    metadata = await songWithLyrics(lyrics);
    addTearDown(metadata.dispose);
    final container = await show(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomRight,
          child: LyricsOptionsButton(
            metadata: metadata,
            colorScheme: const ColorScheme.dark(),
          ),
        ),
      ),
      form: form,
      mornye: mornye,
      here: here,
    );
    await tester.tap(find.byType(LyricsOptionsButton));
    await turn(tester);
    return container;
  }

  final row = find.text('Word by word');
  final about = find.textContaining('light up a whole line at a time');

  for (final form in MenuForm.values) {
    for (final mornye in [false, true]) {
      testWidgets('a ${form.name} gets the language, listens and steps aside '
          '(mornye: $mornye)', (tester) async {
        final container = await openMenu(tester, form: form, mornye: mornye);
        final open = openSurfaces();
        await tester.tap(row.hitTestable().last);
        await turn(tester);
        expect(about.hitTestable(), findsOneWidget);
        expect(find.byType(WordTimingPicture), findsOneWidget);
        expect(find.textContaining('30.7 MB'), findsOneWidget);
        expect(find.text('English'), findsOneWidget);
        if (!mornye) expect(openSurfaces(), open);
        expect(packs.arriving, isNull, reason: 'nothing comes unasked');

        await tester.tap(find.text('Download').hitTestable());
        await turn(tester);
        expect(find.textContaining('Keep listening'), findsOneWidget);
        packs.progress!(english.size ~/ 2);
        await tester.pump();
        expect(find.textContaining('/ 30.7 MB'), findsOneWidget);
        packs.arriving!.complete();
        await turn(tester);
        expect(find.text('Listening to the song'), findsWidgets);
        timer.find();
        await turn(tester);
        await turn(tester);
        expect(find.byType(WordTimingPicture), findsNothing);
        final shown = container
            .read(lyricsTranslationProvider.notifier)
            .shown(metadata.lyrics);
        expect(shown.wordSynced, isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a downloaded language makes the row a switch', (tester) async {
    final container = await openMenu(tester, here: [english.id]);
    expect(find.byType(AppSwitch), findsOneWidget);
    await tester.tap(row.hitTestable().last);
    await turn(tester);
    expect(openSurfaces(), 0);
    expect(timer.heard, hasLength(1));
    timer.find();
    await turn(tester);

    final key = wordTimesKey(metadata.lyrics);
    for (final on in [false, true]) {
      await tester.tap(find.byType(LyricsOptionsButton));
      await turn(tester);
      expect(
        find.text('Timed on this device'),
        on ? findsNothing : findsOneWidget,
      );
      expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, !on);
      await tester.tap(row.hitTestable().last);
      await turn(tester);
      expect(container.read(wordTimingProvider).songs[key]!.shown, on);
    }
    expect(timer.heard, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a miss is said, and another language can be tried', (
    tester,
  ) async {
    await openMenu(tester, here: [english.id]);
    await tester.tap(row.hitTestable().last);
    await turn(tester);
    timer.miss();
    await turn(tester);
    const missed = 'Could not follow the voice. Nothing was changed.';
    expect(find.text(missed), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await turn(tester);

    // The row leads to the page now.
    await tester.tap(find.byType(LyricsOptionsButton));
    await turn(tester);
    expect(find.byType(AppSwitch), findsNothing);
    await tester.tap(row.hitTestable().last);
    await turn(tester);
    await tester.tap(find.byKey(const ValueKey('word-timing-language')));
    await turn(tester);
    final spanish = find.byKey(const ValueKey('word-timing-language-es'));
    // What is here already is offered first.
    expect(spanish.hitTestable(), findsOneWidget);
    await tester.tap(spanish);
    await turn(tester);
    expect(find.text('Español'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('word-timing-start')));
    await turn(tester);
    expect(timer.heard.last.$3, 'es');
    timer.miss();
    await turn(tester);
    expect(find.text(missed).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving the page keeps the download; Cancel ends it', (
    tester,
  ) async {
    final container = await openMenu(tester);
    await tester.tap(row.hitTestable().last);
    await turn(tester);
    await tester.tap(find.text('Download').hitTestable());
    await turn(tester);
    await tester.tap(backButton());
    await turn(tester);
    packs.progress!(english.size ~/ 2 + 1);
    await tester.pump();
    await tester.pump();
    expect(find.text('Downloading, 50%'), findsWidgets);
    await tester.tap(row.hitTestable().last);
    await turn(tester);
    await tester.tap(find.byKey(const ValueKey('word-timing-cancel')));
    await turn(tester);
    expect(container.read(wordTimingProvider).job, isNull);
    expect(about.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lyrics in a language they do not tell ask for it', (
    tester,
  ) async {
    await openMenu(tester, lyrics: '[00:01.00]La la la\n[00:05.00]Oh oh oh');
    await tester.tap(row.hitTestable().last);
    await turn(tester);
    expect(find.text('Choose Language'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('word-timing-start')));
    await turn(tester);
    expect(packs.arriving, isNull);
  });

  for (final form in MenuForm.values) {
    for (final mornye in [false, true]) {
      testWidgets('settings on a ${form.name} get and delete a language '
          '(mornye: $mornye)', (tester) async {
        final container = await show(
          tester,
          const WordTimingSettingsPage(),
          form: form,
          mornye: mornye,
        );
        await turn(tester);
        final pack = find.byKey(ValueKey('word-timing-pack-${english.id}'));
        await tester.ensureVisible(pack);
        await tester.pump();
        await tester.tap(find.byTooltip('Download ${english.names}'));
        await turn(tester);
        packs.progress!(english.size ~/ 2 + 1);
        await tester.pump();
        expect(find.text('Downloading, 50%'), findsOneWidget);
        packs.arriving!.complete();
        await turn(tester);
        expect(find.text('35.2 MB on this device'), findsOneWidget);

        await tester.tap(find.byTooltip('Delete ${english.names}'));
        await turn(tester);
        await tester.tap(find.text('Delete').hitTestable());
        await turn(tester);
        expect(packs.packs, isEmpty);
        expect(find.text('30.7 MB'), findsOneWidget);

        expect(container.read(settingsProvider).lyricsTimeWords, isFalse);
        final automatic = find.text('Time songs as they play');
        await tester.ensureVisible(automatic);
        await tester.pump();
        await tester.tap(automatic);
        await turn(tester);
        expect(container.read(settingsProvider).lyricsTimeWords, isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
