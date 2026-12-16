import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

import 'support/fixed_settings.dart';

Map<String, Object?> _row(
  String day,
  String key, {
  String artist = 'Artist',
  int minutes = 10,
}) => {
  'day': day,
  'track_key': key,
  'title': 'Song $key',
  'artist': artist,
  'album': 'Album',
  'artwork': null,
  'milliseconds': minutes * 60000,
  'plays': 1,
};

final _range = ListeningRewindRange.of(
  ListeningRewindPeriod.weeks,
  DateTime(2026, 10, 14, 21),
);

ListeningRewind _sample({bool empty = false}) => ListeningRewind.compute(
  range: _range,
  summary: empty
      ? const ListeningSummary()
      : ListeningSummary.fromRows([
          _row('2026-10-01', 'a', minutes: 30),
          _row('2026-10-03', 'b', minutes: 15),
          _row('2026-10-05', 'c', artist: 'Other', minutes: 40),
        ]),
  previousMilliseconds: 0,
);

void main() {
  setUp(() {
    debugDesktopPlatformOverride = true;
    debugDesktopTitleBarInContentOverride = true;
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopTitleBarInContentOverride = null;
  });

  Future<void> pumpRewind(
    WidgetTester tester, {
    required bool mornye,
    bool empty = false,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          listeningRewindProvider.overrideWith(
            (ref, period) async => _sample(empty: empty),
          ),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Reduced motion: no auto-advance, so the story waits.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const ListeningRewindScreen(
            period: ListeningRewindPeriod.weeks,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double page(WidgetTester tester) =>
      tester.widget<PageView>(find.byType(PageView)).controller!.page!;

  Finder glyphButton(IconData icon) => find.ancestor(
    of: find.byIcon(icon),
    matching: find.byType(CupertinoButton),
  );

  testWidgets('a Mornye computer gives the story window chrome', (
    tester,
  ) async {
    await pumpRewind(tester, mornye: true);

    // Close is a small glyph button after the window controls.
    final close = glyphButton(CupertinoIcons.xmark);
    expect(close, findsOneWidget);
    expect(tester.getSize(close), const Size.square(28));
    expect(
      tester.getTopLeft(close).dx,
      greaterThanOrEqualTo(desktopWindowControlsWidth),
    );
    expect(tester.getCenter(close).dy, desktopTitleBarHeight / 2);
    expect(find.byType(DesktopWindowDragArea), findsOneWidget);

    // The story bars stay a centered column in a wide window.
    final bars = find.descendant(
      of: find.byType(ExcludeSemantics),
      matching: find.byType(Row),
    );
    final barsRect = tester.getRect(bars.first);
    expect(barsRect.width, lessThanOrEqualTo(480));
    expect(barsRect.center.dx, 700);

    // No back on the first slide; the right edge moves on.
    expect(glyphButton(CupertinoIcons.chevron_left), findsNothing);
    await tester.tap(glyphButton(CupertinoIcons.chevron_right));
    await tester.pumpAndSettle();
    expect(page(tester), 1);
    await tester.tap(glyphButton(CupertinoIcons.chevron_left));
    await tester.pumpAndSettle();
    expect(page(tester), 0);
  });

  testWidgets('the last slide offers Share as the accent push button', (
    tester,
  ) async {
    await pumpRewind(tester, mornye: true);
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    controller.jumpToPage(99);
    await tester.pumpAndSettle();

    final share = find.ancestor(
      of: find.text('Share'),
      matching: find.byType(DesktopPushButton),
    );
    expect(share, findsOneWidget);
    expect(tester.widget<DesktopPushButton>(share).accent, isTrue);
    expect(find.byType(AppActionButton), findsNothing);
    expect(glyphButton(CupertinoIcons.chevron_right), findsNothing);

    // Its panel ends in two capsules, the card as the accent one.
    await tester.tap(share);
    await tester.pumpAndSettle();
    final card = find.widgetWithText(DesktopPushButton, 'Share summary card');
    final slide = find.widgetWithText(DesktopPushButton, 'Share this slide');
    expect(tester.widget<DesktopPushButton>(card).accent, isTrue);
    expect(tester.widget<DesktopPushButton>(slide).accent, isFalse);
    expect(tester.getCenter(card).dy, tester.getCenter(slide).dy);
    expect(tester.getRect(slide).right, lessThan(tester.getRect(card).left));
    expect(find.byType(AppActionButton), findsNothing);
  });

  testWidgets('an empty Rewind says so in a short gray line', (tester) async {
    await pumpRewind(tester, mornye: true, empty: true);
    final strings = AppLocalizations.of(
      tester.element(find.byType(ListeningRewindScreen)),
    );
    final line = tester.widget<Text>(find.text(strings.listeningRewindEmpty));
    expect(line.style?.fontSize, 13);
    expect(line.style?.color?.a, lessThan(1));
    expect(glyphButton(CupertinoIcons.xmark), findsOneWidget);
  });

  testWidgets('Material on a computer keeps the story chrome', (tester) async {
    await pumpRewind(tester, mornye: false);
    expect(find.byType(DesktopWindowDragArea), findsNothing);
    expect(find.byIcon(CupertinoIcons.chevron_right), findsNothing);
    tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(99);
    await tester.pumpAndSettle();
    expect(find.byType(AppActionButton), findsOneWidget);
    expect(find.byType(DesktopPushButton), findsNothing);
  });
}
