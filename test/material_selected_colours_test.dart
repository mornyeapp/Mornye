import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';

import 'support/search_results_fixture.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  testWidgets('the floating bar marks its tab with the selected container', (
    tester,
  ) async {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(theme.brightness),
          theme: theme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: 360,
                child: FloatingNavigationBar(
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.search),
                      label: 'Search',
                    ),
                  ],
                  selectedIndex: 0,
                  onDestinationSelected: (_) {},
                  blur: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scheme = theme.colorScheme;
      final pills = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(FloatingNavigationBar),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<ShapeDecoration>()
          .where((decoration) => decoration.shape is StadiumBorder);
      expect(pills.single.color, scheme.secondaryContainer);
      final label = tester
          .renderObject<RenderParagraph>(find.text('Home'))
          .text
          .style
          ?.color;
      expect(label, scheme.onSecondaryContainer);
      expect(
        _contrast(label!, scheme.secondaryContainer),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  for (final (form, size, desktop) in [
    ('phone', const Size(430, 1400), false),
    ('tablet', const Size(900, 1400), false),
    ('computer', const Size(1280, 1000), true),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('a provider artist keeps the artist shape and a tonal '
          'placeholder on a $form (${brightness.name})', (tester) async {
        await pumpSearchFixture(
          tester,
          size: size,
          mornye: false,
          desktop: desktop,
          brightness: brightness,
        );
        final scheme = Theme.of(
          tester.element(find.byType(HomeTab)),
        ).colorScheme;
        final artists = find.textContaining(RegExp(r'^Found artist \d$'));
        expect(artists, findsWidgets);
        final shapes = find.byWidgetPredicate(
          (widget) => widget is AppShapeClip && widget.kind == AppShapes.artist,
        );
        expect(
          shapes,
          findsNWidgets(tester.widgetList(artists).length),
          reason: 'every artist row clips its picture to the artist shape',
        );
        for (var i = 0; i < tester.widgetList(shapes).length; i++) {
          final shape = shapes.at(i);
          expect(
            find.descendant(of: shape, matching: find.byType(ClipPath)),
            findsOneWidget,
          );
          final placeholder = tester.widget<Container>(
            find.descendant(of: shape, matching: find.byType(Container)).first,
          );
          expect(placeholder.color, scheme.secondaryContainer);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
