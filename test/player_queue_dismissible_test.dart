import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/player_queue_dismissible.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final direction in TextDirection.values) {
      testWidgets(
        'Mornye queue swipe expands and follows $brightness $direction',
        (tester) async {
          var removals = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: MornyeTheme.build(brightness),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Directionality(
                textDirection: direction,
                child: Scaffold(
                  body: Center(
                    child: PlayerQueueDismissible(
                      onRemove: () => removals++,
                      child: const SizedBox(
                        key: ValueKey('song'),
                        width: 320,
                        height: 64,
                        child: Text('Queued song'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final song = find.byKey(const ValueKey('song'));
          final original = tester.getRect(song);
          final sign = direction == TextDirection.ltr ? -1.0 : 1.0;
          final icon = find.byIcon(CupertinoIcons.trash);
          final gesture = await tester.startGesture(original.center);
          await gesture.moveBy(Offset(sign * 20, 0));
          await gesture.moveBy(Offset(sign * 80, 0));
          await tester.pump();

          final background = find
              .ancestor(of: icon, matching: find.byType(DecoratedBox))
              .first;
          expect(tester.getRect(background), original);
          final decoration = tester.widget<DecoratedBox>(background).decoration;
          expect(
            (decoration as BoxDecoration).color,
            CupertinoColors.systemRed.resolveFrom(tester.element(icon)),
          );
          final shifted = tester.getRect(song);
          final exposedCenter = direction == TextDirection.ltr
              ? (shifted.right + original.right) / 2
              : (shifted.left + original.left) / 2;
          expect(tester.getCenter(icon).dx, closeTo(exposedCenter, 0.1));

          // A short, slow swipe returns to the row without removing it.
          await tester.pump(const Duration(milliseconds: 300));
          await gesture.up();
          await tester.pumpAndSettle();
          expect(removals, 0);
          expect(tester.getRect(song), original);
          expect(icon.hitTestable(), findsNothing);

          // A quarter dp at a time through the bend where the icon starts
          // following the edge. Each step should move it a similar amount.
          final held = await tester.startGesture(original.center);
          await held.moveBy(Offset(sign * 20, 0));
          await held.moveBy(Offset(sign * 185, 0));
          await tester.pump();
          final start = tester.getCenter(icon);
          var last = start.dx;
          double? previous;
          for (var i = 0; i < 36; i++) {
            await held.moveBy(Offset(sign / 4, 0));
            await tester.pump(const Duration(microseconds: 8333));
            final now = tester.getCenter(icon).dx;
            final distance = (now - last) * sign;
            expect(distance, greaterThan(0));
            if (previous != null) {
              expect((distance - previous).abs(), lessThan(.02));
            }
            previous = distance;
            last = now;
          }
          await held.moveBy(Offset(-9 * sign, 0));
          await tester.pump();
          expect(tester.getCenter(icon), offsetMoreOrLessEquals(start));
          await held.cancel();
          await tester.pumpAndSettle();
          expect(removals, 0);
          expect(tester.getRect(song), original);

          final fullSwipe = await tester.startGesture(original.center);
          await fullSwipe.moveBy(Offset(sign * 20, 0));
          await fullSwipe.moveBy(Offset(sign * 256, 0));
          await tester.pump();
          final edge = direction == TextDirection.ltr
              ? tester.getRect(song).right
              : tester.getRect(song).left;
          expect(tester.getCenter(icon).dx, closeTo(edge - sign * 36, 0.1));
          expect(tester.getCenter(icon).dy, original.center.dy);
          expect(removals, 0);

          await fullSwipe.up();
          await tester.pumpAndSettle();
          expect(removals, 1);
          // If the queue update is deferred/rejected, the row remains usable.
          expect(tester.getRect(song), original);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
