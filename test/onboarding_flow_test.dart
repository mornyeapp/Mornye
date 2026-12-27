import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_flow.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/stage_step.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/pump_frames.dart';

class _Setup implements OnboardingSetup {
  _Setup({
    this.tickets = SetupTicket.values,
    this.refusesStorage = false,
    this.backupRestored = false,
    this.failsToSave = false,
  });

  final bool refusesStorage;
  final bool failsToSave;
  final allowed = <SetupTicket>{};
  final remembered = <OnboardingPage>[];
  int saves = 0;
  int folderRequests = 0;

  @override
  final List<SetupTicket> tickets;
  @override
  bool backupRestored;
  @override
  bool get restoringBackup => false;
  @override
  String? folder;
  @override
  bool folderIsOwnChoice = false;
  @override
  String locale = 'en';

  @override
  bool isAllowed(SetupTicket ticket) => allowed.contains(ticket);
  @override
  Future<void> allow(SetupTicket ticket) async {
    if (!refusesStorage) allowed.add(ticket);
  }

  @override
  Future<void> chooseFolder() async {
    folderRequests++;
    folder = 'Music';
    folderIsOwnChoice = true;
  }

  @override
  Future<void> useDefaultFolder() async => folder = '/music/Mornye';
  @override
  void chooseLocale(String code) => locale = code;
  @override
  Future<void> restoreBackup() async => backupRestored = true;
  @override
  Future<void> rememberPage(OnboardingPage page) async => remembered.add(page);
  @override
  Future<bool> save() async {
    saves++;
    return !failsToSave;
  }
}

/// What a screen reader hears first on each step.
const _titles = {
  OnboardingPage.welcome: 'Welcome to Mornye',
  OnboardingPage.language: 'Choose your language',
  OnboardingPage.permissions: 'Three quick permissions',
  OnboardingPage.folder: 'Give your music a home',
  OnboardingPage.extensions: 'Add what you need',
  OnboardingPage.find: 'Find a song',
  OnboardingPage.save: 'Save it for anywhere',
  OnboardingPage.library: 'It all lives here',
  OnboardingPage.look: 'Make it yours',
  OnboardingPage.ready: 'Ready when you are',
};

Finder _step(OnboardingPage page) =>
    find.bySemanticsLabel(RegExp('^${_titles[page]}'));

void main() {
  var done = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    done = 0;
  });

  Future<void> open(
    WidgetTester tester, {
    _Setup? setup,
    OnboardingPage? page,
    Size size = const Size(412, 915),
    double textScale = 1,
    bool still = false,
    bool reader = false,
    bool mornye = false,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
    ValueNotifier<bool>? visible,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations:
                  still || MediaQuery.disableAnimationsOf(context),
              accessibleNavigation: reader,
              textScaler: TextScaler.linear(textScale),
            ),
            child: MaterialMotionScope(
              tier: tier,
              child: visible == null
                  ? child!
                  : ValueListenableBuilder<bool>(
                      valueListenable: visible,
                      builder: (_, enabled, child) =>
                          TickerMode(enabled: enabled, child: child!),
                      child: child,
                    ),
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
    // The button of the welcome comes last.
    await pumpFrames(tester, page == null ? 40 : 20);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await pumpFrames(tester, 24);
  }

  Future<void> next(WidgetTester tester) => tap(tester, find.text('Next'));

  testWidgets('a first run goes from the welcome to the app', (tester) async {
    final setup = _Setup();
    await open(tester, setup: setup);
    expect(_step(OnboardingPage.welcome), findsOneWidget);
    await tap(tester, find.text('Get Started'));
    expect(_step(OnboardingPage.language), findsOneWidget);
    await next(tester);
    expect(_step(OnboardingPage.permissions), findsOneWidget);
    // Storage has to be allowed first, and Next asks for it.
    await next(tester);
    expect(setup.allowed, contains(SetupTicket.storage));
    if (_step(OnboardingPage.folder).evaluate().isEmpty) await next(tester);
    expect(_step(OnboardingPage.folder), findsOneWidget);
    expect(setup.saves, 0);
    await tap(tester, find.text('Select Folder'));
    expect(setup.folderRequests, 1);
    await next(tester);
    // The folder is stored before the tour, not at its end.
    expect(setup.saves, 1);
    for (final page in [
      OnboardingPage.extensions,
      OnboardingPage.find,
      OnboardingPage.save,
      OnboardingPage.library,
      OnboardingPage.look,
    ]) {
      expect(_step(page), findsOneWidget, reason: page.name);
      await next(tester);
    }
    expect(_step(OnboardingPage.ready), findsOneWidget);
    expect(done, 0);
    await tap(tester, find.text('Open Mornye'));
    expect(done, 1);
    expect(setup.remembered.last, OnboardingPage.ready);
    // The picture above the app is gone again.
    await pumpFrames(tester, 40);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('storage and folder hold every way forward', (tester) async {
    final setup = _Setup(refusesStorage: true);
    await open(tester, setup: setup, page: OnboardingPage.permissions);
    await next(tester);
    await tester.drag(find.byType(OnboardingFlow), const Offset(-300, 0));
    await pumpFrames(tester);
    expect(_step(OnboardingPage.permissions), findsOneWidget);
    // Back stays open.
    await tester.drag(find.byType(OnboardingFlow), const Offset(300, 0));
    await pumpFrames(tester);
    expect(_step(OnboardingPage.language), findsOneWidget);
  });

  testWidgets('a folder that cannot be stored brings its step back', (
    tester,
  ) async {
    final setup = _Setup(failsToSave: true)..folder = 'Music';
    await open(tester, setup: setup, page: OnboardingPage.folder);
    await next(tester);
    expect(setup.saves, 1);
    expect(_step(OnboardingPage.folder), findsOneWidget);
  });

  testWidgets('a platform without permissions leaves their step out', (
    tester,
  ) async {
    await open(
      tester,
      setup: _Setup(tickets: const []),
      page: OnboardingPage.language,
    );
    await next(tester);
    expect(_step(OnboardingPage.folder), findsOneWidget);
  });

  testWidgets('a restored backup ends on the folder', (tester) async {
    final setup = _Setup(backupRestored: true)..folder = 'Music';
    await open(tester, setup: setup, page: OnboardingPage.folder);
    expect(find.text('Next'), findsNothing);
    await tap(tester, find.text('Open Mornye'));
    expect(setup.saves, 1);
    expect(done, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('the tour alone starts at the extensions and can be left', (
    tester,
  ) async {
    await open(tester);
    expect(_step(OnboardingPage.extensions), findsOneWidget);
    await tap(tester, find.text('Skip'));
    expect(done, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
  });

  for (final tier in MaterialMotionTier.values) {
    testWidgets('leaving the tour on ${tier.name} releases its picture '
        'as soon as motion is disabled', (tester) async {
      await open(tester, tier: tier);
      await tester.tap(find.text('Skip'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final picture = find.byWidgetPredicate(
        (widget) => widget is AbsorbPointer && widget.child is CustomPaint,
      );
      expect(
        picture,
        tier.atLeast(MaterialMotionTier.high) ? findsOneWidget : findsNothing,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      await tester.pump();
      expect(picture, findsNothing);
      expect(done, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the idle artwork runs slower on ${tier.name}', (
      tester,
    ) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      await open(tester, tier: tier, visible: visible);
      await pumpFrames(tester, 60);
      final flow = tester.state(find.byType(OnboardingFlow)) as OnboardingHost;
      var paints = 0;
      flow.stage.addListener(() => paints++);
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(
        paints,
        tier == MaterialMotionTier.flagship ? 120 : inInclusiveRange(28, 30),
      );
      final gesture = await tester.startGesture(const Offset(380, 260));
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump(const Duration(milliseconds: 8));
      paints = 0;
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(-22, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(paints, 10);
      await gesture.up();
      await pumpFrames(tester, 36);
      expect(_step(OnboardingPage.find), findsOneWidget);
      visible.value = false;
      await tester.pump();
      paints = 0;
      await pumpFrames(tester);
      expect(paints, 0);
      visible.value = true;
      await tester.pump();
      await pumpFrames(tester, 4);
      expect(paints, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final page in [
    OnboardingPage.extensions,
    OnboardingPage.library,
    OnboardingPage.save,
  ]) {
    for (final still in [false, true]) {
      testWidgets(
        'a screen reader keeps ${page.name} controls stable (still $still)',
        (tester) async {
          await open(tester, page: page, reader: true, still: still);
          List<Object?> controls() => [
            for (final button in tester.widgetList<StageButton>(
              find.byType(StageButton),
            ))
              if (button.toggled != null) button.toggled,
            for (final group in tester.widgetList<StageGroup>(
              find.byType(StageGroup),
            ))
              group.labels[group.selected],
            for (final button in tester.widgetList<StagePress>(
              find.byType(StagePress),
            ))
              (button.label, button.onPressed != null),
          ];
          final before = controls();
          expect(before, isNotEmpty);
          await pumpFrames(tester, 110);
          expect(controls(), before);
          if (still) {
            final flow =
                tester.state(find.byType(OnboardingFlow)) as OnboardingHost;
            var updates = 0;
            flow.stage.addListener(() => updates++);
            await pumpFrames(tester);
            expect(updates, 0);
          }
          if (page == OnboardingPage.save) {
            await tester.tap(find.byType(StagePress));
            await pumpFrames(tester, 80);
            expect(controls(), isNot(before));
          }
        },
      );
    }
  }

  testWidgets('the still tour sleeps until input wakes it', (tester) async {
    await open(tester, still: true);
    await pumpFrames(tester, 60);
    final flow = tester.state(find.byType(OnboardingFlow)) as OnboardingHost;
    var paints = 0;
    flow.stage.addListener(() => paints++);
    await pumpFrames(tester);
    expect(paints, 0);
    await tester.tap(find.text('Next'));
    await pumpFrames(tester, 2);
    expect(_step(OnboardingPage.find), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a still step follows a swipe after a long hold', (tester) async {
    await open(tester, still: true);
    final flow = tester.state(find.byType(OnboardingFlow)) as OnboardingHost;
    // Over a button the drag stays pending until the finger moves.
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Next')),
    );
    await pumpFrames(tester, 36);
    final resting = flow.stage.now;
    await pumpFrames(tester, 4);
    expect(flow.stage.now, resting);

    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump(const Duration(milliseconds: 16));
    // The next step is being drawn, but the current one still answers.
    expect(find.byKey(const ValueKey(OnboardingPage.find)), findsOneWidget);
    expect(_step(OnboardingPage.extensions), findsOneWidget);
    await finger.moveBy(const Offset(-140, 0));
    await finger.up();
    await pumpFrames(tester, 2);
    expect(_step(OnboardingPage.find), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a swipe follows the finger and settles on one step', (
    tester,
  ) async {
    await open(tester);
    final gesture = await tester.startGesture(const Offset(380, 260));
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.moveBy(const Offset(-60, 0));
    await pumpFrames(tester, 4);
    // Held a sixth of the way the first step still answers.
    expect(_step(OnboardingPage.extensions), findsOneWidget);
    expect(_step(OnboardingPage.find), findsNothing);
    await gesture.moveBy(const Offset(-160, 0));
    await pumpFrames(tester, 4);
    await gesture.up();
    await pumpFrames(tester);
    expect(_step(OnboardingPage.find), findsOneWidget);
    expect(_step(OnboardingPage.extensions), findsNothing);
  });

  testWidgets('a cancelled swipe leaves the folder unsaved', (tester) async {
    final setup = _Setup()..folder = 'Music';
    await open(tester, setup: setup, page: OnboardingPage.folder);
    const start = Offset(380, 260);
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-210, 0));
    await pumpFrames(tester, 4);
    expect(
      find.byKey(const ValueKey(OnboardingPage.extensions)),
      findsOneWidget,
    );
    await finger.cancel();
    await pumpFrames(tester, 24);
    expect(setup.saves, 0);
    expect(setup.remembered, isEmpty);
    expect(_step(OnboardingPage.folder), findsOneWidget);

    await tester.dragFrom(start, const Offset(-250, 0));
    await pumpFrames(tester, 24);
    expect(_step(OnboardingPage.extensions), findsOneWidget);
    expect(setup.saves, 1);
    expect(setup.remembered, [OnboardingPage.extensions]);
  });

  testWidgets('system back returns one step at a time', (tester) async {
    await open(tester, page: OnboardingPage.save);
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(_step(OnboardingPage.find), findsOneWidget);
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(_step(OnboardingPage.extensions), findsOneWidget);
  });

  testWidgets('the picked color becomes the theme of the app', (tester) async {
    await open(tester, page: OnboardingPage.look);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(OnboardingFlow)),
    );
    final before = container.read(themeProvider);
    await tap(tester, find.text('Dark'));
    await tap(
      tester,
      find.bySemanticsLabel(RegExp('^Select accent color')).last,
    );
    await pumpFrames(tester, 40);
    final after = container.read(themeProvider);
    expect(after.themeMode, ThemeMode.dark);
    expect(after.useDynamicColor, isFalse);
    expect(after.seedColorValue, isNot(before.seedColorValue));
  });

  testWidgets('reduced motion shows the next step at once', (tester) async {
    await open(tester, still: true);
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_step(OnboardingPage.find), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size, scale) in [
    ('a narrow phone with large text', const Size(277, 600), 2.0),
    ('a phone on its side', const Size(800, 360), 1.0),
    ('a tablet', const Size(1180, 820), 1.0),
  ]) {
    testWidgets('every step fits $name', (tester) async {
      final setup = _Setup()
        ..folder = 'Music'
        ..allowed.addAll(SetupTicket.values);
      await open(tester, setup: setup, size: size, textScale: scale);
      final screen = Offset.zero & size;
      await tap(tester, find.text('Get Started'));
      for (final page in OnboardingPage.values.skip(1)) {
        expect(_step(page), findsOneWidget, reason: page.name);
        expect(tester.takeException(), isNull, reason: page.name);
        for (final button in find.byType(StageButton).evaluate()) {
          final box = button.renderObject! as RenderBox;
          final rect = MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          );
          expect(screen.contains(rect.center), isTrue, reason: page.name);
        }
        if (page != OnboardingPage.ready) await next(tester);
      }
    });
  }

  for (final size in const [Size(412, 915), Size(915, 412), Size(1280, 800)]) {
    testWidgets('every step covers the one before it at $size', (tester) async {
      final setup = _Setup()
        ..folder = 'Music'
        ..allowed.addAll(SetupTicket.values);
      await open(tester, setup: setup, size: size);
      final seen = <StageStep>{};
      Future<void> turn(String button) async {
        await tester.tap(find.text(button));
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          for (final clip in tester.widgetList<ClipPath>(
            find.byType(ClipPath),
          )) {
            final clipper = clip.clipper;
            if (clipper is! StageEntranceClipper) continue;
            if (clipper.arriving() case (final step, _) when seen.add(step)) {
              // A part left open would vanish as the step comes to rest.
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

      await turn('Get Started');
      for (final page in OnboardingPage.values.skip(1)) {
        if (page != OnboardingPage.ready) await turn('Next');
      }
      // Every one but the welcome, which nothing comes before.
      expect(seen, hasLength(OnboardingPage.values.length - 1));
    });
  }

  testWidgets('every control has a name and a size a finger can hit', (
    tester,
  ) async {
    final setup = _Setup()
      ..folder = 'Music'
      ..allowed.addAll(SetupTicket.values);
    await open(tester, setup: setup);
    await tap(tester, find.text('Get Started'));
    for (final page in OnboardingPage.values.skip(1)) {
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      if (page != OnboardingPage.ready) await next(tester);
    }
  });
}
