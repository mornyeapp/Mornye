import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_head.dart';
import 'package:mornye/screens/repo/shelf/shelf_parts.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';

void main() {
  const tick = Duration(microseconds: 8333);
  const icon = Icon(Icons.play_arrow);
  const label = '2026';

  Widget page(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: Center(child: child)),
  );

  // Check the actual clip, not just the radius requested by the outer tween.
  double corner(WidgetTester tester, Finder target) {
    final surface = find
        .ancestor(of: target, matching: find.byType(Material))
        .first;
    final material = tester.widget<Material>(surface);
    final physical = tester.widget<PhysicalShape>(
      find.ancestor(of: target, matching: find.byType(PhysicalShape)).first,
    );
    final clip = physical.clipper as ShapeBorderClipper;
    final border = clip.shape as RoundedRectangleBorder;
    expect(border.borderRadius, material.borderRadius);
    return border.borderRadius.resolve(TextDirection.ltr).topLeft.x;
  }

  testWidgets(
    'a player key follows its press and release without a second tween',
    (tester) async {
      await tester.pumpWidget(
        page(
          SizedBox.square(
            dimension: 60,
            child: LookKey(
              icon: icon,
              tooltip: 'Play',
              corners: const [30, 30, 30, 30],
              color: Colors.blue,
              foreground: Colors.white,
              onPressed: () {},
            ),
          ),
        ),
      );
      final target = find.byWidget(icon);
      final initial = corner(tester, target);
      final finger = await tester.startGesture(tester.getCenter(target));
      await tester.pump(const Duration(milliseconds: 110));
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(tick);
        expect(corner(tester, target), lessThan(initial));
      }
      await finger.up();
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(tick);
        corner(tester, target);
      }
      await tester.pumpAndSettle();
      expect(corner(tester, target), initial);
    },
  );

  for (final desk in [true, false]) {
    final name = desk ? 'statistics period' : 'repository row';
    testWidgets('a $name keeps the clip with the selection on a reversal', (
      tester,
    ) async {
      Future<void> select(bool selected) => tester.pumpWidget(
        page(
          desk
              ? DeskPeriods(
                  selected: selected ? ListeningSpan.year : ListeningSpan.week,
                  year: 2026,
                  month: 'March',
                  onSelected: (_) {},
                )
              : ShelfGroupRow(
                  first: false,
                  last: false,
                  selected: selected,
                  child: const SizedBox(
                    width: 180,
                    height: 60,
                    child: Text(label),
                  ),
                ),
        ),
      );
      await select(false);
      await tester.pumpAndSettle();
      final target = find.text(label);
      final initial = corner(tester, target);
      await select(true);
      for (var i = 0; i < 5; i++) {
        await tester.pump(tick);
        expect(corner(tester, target), greaterThan(initial));
      }
      await select(false);
      for (var i = 0; i < 8; i++) {
        await tester.pump(tick);
        corner(tester, target);
      }
      await tester.pumpAndSettle();
      expect(corner(tester, target), initial);
    });
  }
}
