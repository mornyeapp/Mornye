import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/tutorial_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/onboarding_page.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();

  @override
  void setTutorialComplete() {}
}

Widget _tutorial({bool mornye = false}) => ProviderScope(
  overrides: [settingsProvider.overrideWith(_Settings.new)],
  child: MaterialApp(
    locale: const Locale('en'),
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const MediaQuery(
      data: MediaQueryData(size: Size(393, 851), disableAnimations: true),
      child: TutorialScreen(),
    ),
  ),
);

/// Buttons drawn filled: neither text nor tonal nor outlined.
int _filledButtons(WidgetTester tester) => tester
    .widgetList<ExpressiveButton>(find.byType(ExpressiveButton))
    .where((b) => !b.text && !b.tonal && !b.outlined)
    .length;

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(393, 851);
    view.devicePixelRatio = 1;
  });
  tearDown(
    () => TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
        .reset(),
  );

  testWidgets('a Material phone page opens with the large title over one '
      'connected run of tips', (tester) async {
    await tester.pumpWidget(_tutorial());
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingHeading), findsWidgets);
    // The three welcome tips are one run of boxes, not loose rows.
    expect(
      find.descendant(
        of: find.byType(OnboardingRows),
        matching: find.byType(OnboardingRowBox),
      ),
      findsNWidgets(3),
    );
    final title = tester.widget<Text>(find.text('Welcome to Mornye!'));
    expect(title.style?.fontSize, 34);
    expect(title.style?.fontWeight, FontWeight.w700);
    // One filled action on the screen: Next.
    expect(_filledButtons(tester), 1);
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('Skip steps aside on the last page, where Get Started finishes', (
    tester,
  ) async {
    await tester.pumpWidget(_tutorial());
    await tester.pumpAndSettle();
    for (var page = 0; page < 5; page++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Get Started'), findsOneWidget);
    final skip = find.ancestor(
      of: find.text('Skip for now'),
      matching: find.byType(IgnorePointer),
    );
    expect(tester.widget<IgnorePointer>(skip.first).ignoring, isTrue);
    // The closing line sits under the settings tips, not in a tinted card.
    expect(
      find.text(
        "You're ready. Select your extensions, then search or paste a "
        'supported link.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the download sample fills a ring in its tonal circle', (
    tester,
  ) async {
    await tester.pumpWidget(_tutorial());
    await tester.pumpAndSettle();
    for (var page = 0; page < 2; page++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.bySemanticsLabel('Start download'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Start download'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.bySemanticsLabel('Download in progress'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.bySemanticsLabel('Download completed'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.bySemanticsLabel('Start download'), findsOneWidget);
  });

  testWidgets('a Mornye phone keeps its own walkthrough', (tester) async {
    await tester.pumpWidget(_tutorial(mornye: true));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingHeading), findsNothing);
    expect(find.byType(OnboardingRowBox), findsNothing);
  });
}
