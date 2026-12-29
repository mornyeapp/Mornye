import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_flow.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/stage_step.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_first_run.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_onboarding_setup.dart';
import 'support/pump_frames.dart';

const _titles = {
  OnboardingPage.welcome: 'Welcome to Mornye',
  OnboardingPage.language: 'Choose your language',
  OnboardingPage.folder: 'Give your music a home',
  OnboardingPage.extensions: 'Add what you need',
  OnboardingPage.find: 'Find a song',
  OnboardingPage.save: 'Save it for anywhere',
  OnboardingPage.library: 'It all lives here',
  OnboardingPage.keyboard: 'Play it by keyboard',
  OnboardingPage.look: 'Make it yours',
  OnboardingPage.ready: 'Ready when you are',
};

Finder _step(OnboardingPage page) =>
    find.bySemanticsLabel(RegExp('^${_titles[page]}'));

void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  var done = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    done = 0;
  });

  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> open(
    WidgetTester tester, {
    OnboardingSetup? setup,
    OnboardingPage? page,
    Size size = const Size(1280, 800),
    Locale locale = const Locale('en'),
    double textScale = 1,
    bool still = false,
    bool reader = false,
    bool mornye = false,
    int frames = 45,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              accessibleNavigation: reader,
              textScaler: TextScaler.linear(textScale),
            ),
            child: MaterialMotionScope(
              tier: MaterialMotionTier.flagship,
              child: child!,
            ),
          ),
          home: OnboardingFlow(
            setup: setup,
            firstPage: page,
            onDone: () async {
              done++;
              return true;
            },
          ),
        ),
      ),
    );
    await pumpFrames(tester, frames);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
    expect(tester.takeException(), isNull);
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await pumpFrames(tester, 26);
  }

  const enter = LogicalKeyboardKey.enter;
  const escape = LogicalKeyboardKey.escape;

  testWidgets('Enter goes through the whole first run', (tester) async {
    final setup = FakeOnboardingSetup(tickets: const [])..folder = 'Music';
    await open(tester, setup: setup);
    for (final page in _titles.keys) {
      expect(_step(page), findsOneWidget, reason: page.name);
      expect(done, 0);
      // The folder is stored before the tour.
      expect(setup.saves, page.isTour ? 1 : 0, reason: page.name);
      await key(tester, enter);
    }
    expect(done, 1);
    await pumpFrames(tester, 40);
    await close(tester);
  }, variant: windows);

  testWidgets('Escape goes back as far as the welcome', (tester) async {
    await open(
      tester,
      setup: FakeOnboardingSetup(tickets: const []),
      page: OnboardingPage.language,
    );
    await key(tester, escape);
    expect(_step(OnboardingPage.welcome), findsOneWidget);
    await key(tester, escape);
    expect(_step(OnboardingPage.welcome), findsOneWidget);
    await close(tester);
  }, variant: windows);

  testWidgets('Enter goes on after a click, and after Tab it presses the '
      'control with the focus', (tester) async {
    await open(tester, page: OnboardingPage.save);
    await tester.tap(find.text('Small'));
    await pumpFrames(tester, 4);
    await key(tester, enter);
    expect(_step(OnboardingPage.library), findsOneWidget);

    // From the first control with Tab.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focus = FocusManager.instance.primaryFocus!;
    expect(focus.context, isNotNull);
    await key(tester, enter);
    expect(_step(OnboardingPage.library), findsOneWidget);
    await close(tester);
  }, variant: windows);

  testWidgets('arrows go through the languages', (tester) async {
    final setup = FakeOnboardingSetup(tickets: const []);
    await open(tester, setup: setup, page: OnboardingPage.language);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(setup.locale, 'de');
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(setup.locale, 'en');
    await close(tester);
  }, variant: windows);

  testWidgets('the real keys play the song of the keyboard page', (
    tester,
  ) async {
    await open(tester, page: OnboardingPage.keyboard, reader: true);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(OnboardingFlow)),
    );
    await key(tester, LogicalKeyboardKey.space);
    expect(find.bySemanticsLabel(l10n.linkDevicePlaying), findsOneWidget);
    await key(tester, LogicalKeyboardKey.space);
    expect(find.bySemanticsLabel(l10n.linkDevicePaused), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(find.bySemanticsLabel('Volume 60%'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.bySemanticsLabel('Midnight Arcade'), findsOneWidget);
    // The shortcuts of the app and the media keys come as commands.
    DesktopFirstRun.onCommand!(DesktopCommand.volumeDown);
    await tester.pump();
    expect(find.bySemanticsLabel('Volume 50%'), findsOneWidget);
    expect(_step(OnboardingPage.keyboard), findsOneWidget);
    await key(tester, enter);
    expect(_step(OnboardingPage.look), findsOneWidget);
    await close(tester);
    expect(DesktopFirstRun.onCommand, isNull);
  }, variant: windows);

  testWidgets('a letter goes into the field of the search', (tester) async {
    await open(tester, page: OnboardingPage.find, reader: true);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN, character: 'n');
    await tester.pump();
    expect(field.controller.text, 'n');
    await tester.enterText(find.byType(EditableText), 'night');
    await pumpFrames(tester, 6);
    // The arrows and Space stay with the text.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(_step(OnboardingPage.find), findsOneWidget);
    await key(tester, enter);
    expect(_step(OnboardingPage.save), findsOneWidget);
    await close(tester);
  }, variant: windows);

  testWidgets('dropped folders are taken in, other files are not', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('mornye-drop-');
    addTearDown(() => root.deleteSync(recursive: true));
    final albums = Directory('${root.path}/Albums')..createSync();
    final live = Directory('${root.path}/Live')..createSync();
    final note = File('${root.path}/note.txt')..createSync();
    final setup = FakeOnboardingSetup(tickets: const [], songs: 24)
      ..folder = 'Music';
    await open(tester, setup: setup, page: OnboardingPage.folder);
    expect(DesktopFirstRun.takesFolders, isTrue);

    Future<void> drop(List<String> paths, {int frames = 30}) async {
      final target = tester.widget<DropTarget>(find.byType(DropTarget));
      await tester.runAsync(() async {
        target.onDragDone!(
          DropDoneDetails(
            files: [for (final path in paths) DropItemFile(path)],
            localPosition: const Offset(900, 300),
            globalPosition: const Offset(900, 300),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await pumpFrames(tester, frames);
    }

    await drop([note.path]);
    expect(setup.taken, isEmpty);
    await drop([albums.path, live.path]);
    expect(setup.taken, [albums.path, live.path]);
    expect(find.textContaining('Albums'), findsWidgets);
    expect(_step(OnboardingPage.folder), findsOneWidget);

    // Going on while a folder is still flying in stores that one.
    await drop([live.path], frames: 1);
    expect(setup.folder, albums.path);
    await key(tester, enter);
    expect(setup.savedFolder, live.path);
    expect(_step(OnboardingPage.extensions), findsOneWidget);
    await close(tester);
  }, variant: windows);

  testWidgets('a click on the line goes to its step', (tester) async {
    await open(tester, page: OnboardingPage.extensions);
    final skip = tester.getRect(find.text('Skip'));
    // Shortly before its end, where the look is.
    await tester.tapAt(Offset(skip.left - 150, skip.center.dy));
    await pumpFrames(tester, 50);
    expect(_step(OnboardingPage.look), findsOneWidget);
    await close(tester);
  }, variant: windows);

  testWidgets('Skip ends at the last page of the tour', (tester) async {
    await open(tester, page: OnboardingPage.extensions);
    await tester.tap(find.text('Skip'));
    await pumpFrames(tester, 60);
    expect(_step(OnboardingPage.ready), findsOneWidget);
    expect(done, 0);
    await key(tester, enter);
    expect(done, 1);
    await pumpFrames(tester, 40);
    await close(tester);
  }, variant: windows);

  testWidgets('with reduced motion a page is there at once', (tester) async {
    await open(
      tester,
      setup: FakeOnboardingSetup(tickets: const []),
      still: true,
      frames: 2,
    );
    double opacityOf(String text) => tester
        .widgetList<Opacity>(
          find.ancestor(of: find.text(text), matching: find.byType(Opacity)),
        )
        .fold(1, (all, widget) => all * widget.opacity);
    expect(opacityOf('Get Started'), 1);
    expect(opacityOf('Restore a backup'), 1);
    await tester.sendKeyEvent(enter);
    await pumpFrames(tester, 2);
    expect(_step(OnboardingPage.language), findsOneWidget);
    await close(tester);
  }, variant: windows);

  for (final size in const [Size(1280, 800), Size(620, 760)]) {
    testWidgets('every page covers the one before it at $size', (tester) async {
      await open(
        tester,
        setup: FakeOnboardingSetup(tickets: const [])..folder = 'Music',
        size: size,
      );
      final seen = <StageStep>{};
      for (var page = 1; page < _titles.length; page++) {
        await tester.sendKeyEvent(enter);
        for (var i = 0; i < 90; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          for (final clip in tester.widgetList<ClipPath>(
            find.byType(ClipPath),
          )) {
            final clipper = clip.clipper;
            if (clipper is! StageEntranceClipper) continue;
            if (clipper.arriving() case (final step, _) when seen.add(step)) {
              // A part left open would vanish as the page comes to rest.
              final cover = step.entrance(1);
              final Size(:width, :height) = step.stage.size;
              for (var x = 1.0; x < width; x += 12) {
                for (var y = 1.0; y < height; y += 12) {
                  final at = Offset(x, y);
                  expect(cover.contains(at), isTrue, reason: '$step at $at');
                }
              }
            }
          }
        }
      }
      expect(seen, hasLength(_titles.length - 1));
      await close(tester);
    }, variant: windows);
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'every page fits every window, ${mornye ? 'Mornye' : 'Material'}'
      ' style',
      (tester) async {
        for (final (size, locale, scale) in [
          (const Size(360, 480), const Locale('en'), 1.0),
          (const Size(620, 760), const Locale('de'), 1.0),
          (const Size(800, 600), const Locale('ru'), 1.5),
          (const Size(1920, 1080), const Locale('ja'), 1.0),
        ]) {
          for (final page in _titles.keys) {
            await open(
              tester,
              setup: FakeOnboardingSetup(tickets: const [], songs: 3)
                ..folder = '/a/long/way/to/the/folder/of/the/music'
                ..folderIsOwnChoice = true,
              page: page,
              size: size,
              locale: locale,
              textScale: scale,
              mornye: mornye,
              frames: 30,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '${page.name}, $size, $locale',
            );
          }
        }
        await close(tester);
      },
      variant: windows,
    );
  }
}
