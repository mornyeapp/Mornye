import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_flow.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/theme/app_theme.dart';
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
    bool mornye = false,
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
              disableAnimations: still,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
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
