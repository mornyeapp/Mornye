import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/player_length_clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _clock(num seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PageChoices.restore(await SharedPreferences.getInstance());
  });

  tearDown(PageChoices.debugReset);

  Future<void> pump(WidgetTester tester, int seconds, {int length = 200}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: PlayerLengthClock(
                seconds: seconds,
                length: length,
                format: _clock,
                style: null,
                scrubbing: false,
              ),
            ),
          ),
        ),
      );

  testWidgets('the clock keeps its space while waiting for the duration', (
    tester,
  ) async {
    final clock = find.byType(PlayerLengthClock);
    await pump(tester, 0, length: 0);
    final pending = tester.getRect(clock);
    expect(find.text('0:00'), findsOneWidget);
    expect(
      find.descendant(of: clock, matching: find.byType(GestureDetector)),
      findsNothing,
    );
    await pump(tester, 0);
    expect(tester.getRect(clock), pending);
    expect(find.text('3:20'), findsOneWidget);
  });

  testWidgets('a tap turns the length into what is left, and back', (
    tester,
  ) async {
    await pump(tester, 20);
    expect(find.text('3:20'), findsOneWidget);

    await tester.tap(find.byType(PlayerLengthClock));
    await tester.pumpAndSettle();
    expect(find.text('\u22123:00'), findsOneWidget);
    expect(find.text('3:20'), findsNothing);

    await pump(tester, 21);
    await tester.pump();
    expect(find.text('\u22122:59'), findsOneWidget);

    await tester.tap(find.byType(PlayerLengthClock));
    await tester.pumpAndSettle();
    expect(find.text('3:20'), findsOneWidget);
  });

  testWidgets('the choice is kept for the next player', (tester) async {
    await pump(tester, 20);
    await tester.tap(find.byType(PlayerLengthClock));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await pump(tester, 80);
    expect(find.text('\u22122:00'), findsOneWidget);
  });
}
