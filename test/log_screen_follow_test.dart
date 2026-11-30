import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/screens/settings/log_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/tooltip_finder.dart';

LogEntry _entry(int index) => LogEntry(
  timestamp: DateTime(2026, 1, 1, 12, 0, index % 60),
  level: 'INFO',
  tag: 'Test',
  message: 'Entry $index',
);

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final enabled = LogBuffer.loggingEnabled;
      LogBuffer.loggingEnabled = true;
      addTearDown(() => LogBuffer.loggingEnabled = enabled);
      LogBuffer().clear();
      LogBuffer().addAll([for (var i = 0; i < 120; i++) _entry(i)]);
      addTearDown(LogBuffer().clear);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LogScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Stops the page's native log timer before the test ends.
      addTearDown(() => tester.pumpWidget(const SizedBox()));
    }

    final list = find.byWidgetPredicate(
      (widget) => widget is Scrollable && widget.axis == Axis.vertical,
    );
    // Read anew each time: a page may replace its scroll position.
    ScrollPosition position(WidgetTester tester) =>
        tester.state<ScrollableState>(list.first).position;

    Future<void> log(WidgetTester tester, int index) async {
      LogBuffer().add(_entry(index));
      await tester.pump();
      await tester.pumpAndSettle();
    }

    testWidgets('new entries are followed from the newest row ($style)', (
      tester,
    ) async {
      await open(tester);
      await log(tester, 200);
      expect(position(tester).extentAfter, lessThan(1));
      await log(tester, 201);
      expect(position(tester).extentAfter, lessThan(1));
    });

    testWidgets('a reader scrolled back is left where they are ($style)', (
      tester,
    ) async {
      await open(tester);
      await log(tester, 200);
      expect(position(tester).extentAfter, lessThan(1));

      // Back to older entries.
      await tester.drag(list.first, const Offset(0, 500));
      await tester.pumpAndSettle();
      final reading = position(tester).pixels;
      expect(position(tester).extentAfter, greaterThan(300));

      await log(tester, 201);
      await log(tester, 202);
      expect(position(tester).pixels, closeTo(reading, 1));

      // Back at the newest row, the page follows again.
      // Twice: the lazy list learns its last rows' height on the way.
      for (var i = 0; i < 2; i++) {
        await tester.drag(list.first, const Offset(0, -700));
        await tester.pumpAndSettle();
      }
      expect(position(tester).extentAfter, lessThan(1));
      await log(tester, 203);
      expect(position(tester).extentAfter, lessThan(1));
    });

    testWidgets('turning Auto-scroll on returns to the newest row ($style)', (
      tester,
    ) async {
      await open(tester);
      await log(tester, 200);
      await tester.drag(list.first, const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(position(tester).extentAfter, greaterThan(300));

      await tester.tap(findByTooltip('Auto-scroll ON').first);
      await tester.pumpAndSettle();
      expect(position(tester).extentAfter, greaterThan(300));
      await tester.tap(findByTooltip('Auto-scroll OFF').first);
      await tester.pumpAndSettle();
      expect(position(tester).extentAfter, lessThan(1));
      await log(tester, 201);
      expect(position(tester).extentAfter, lessThan(1));
    });

    testWidgets('scrolling down from the top is not pulled back ($style)', (
      tester,
    ) async {
      await open(tester);
      expect(position(tester).pixels, 0);
      await tester.drag(list.first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(position(tester).pixels, greaterThan(200));
      final reading = position(tester).pixels;
      await log(tester, 200);
      expect(position(tester).pixels, closeTo(reading, 1));
    });
  }

  testWidgets('no logs is a note in the desktop form', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LogBuffer().clear();
    addTearDown(LogBuffer().clear);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MornyeSettingsForm(child: LogScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    for (final text in [
      'No logs yet',
      'Logs will appear here as you use the app',
    ]) {
      expect(
        find.ancestor(
          of: find.text(text),
          matching: find.byType(SettingsInfoCard),
        ),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });
}
