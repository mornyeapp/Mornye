import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3ENavigationRail;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/shell_navigation_service.dart' show ShellTab;
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';

import 'support/search_results_fixture.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

const _destinations = [
  NavigationDestination(
    icon: Icon(Icons.home_outlined),
    selectedIcon: Icon(Icons.home),
    label: 'Home',
  ),
  NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
];

void main() {
  test('artist and badge clips fit their exact bounds at every size', () {
    for (final kind in AppShapes.values) {
      expect(kind.pathFor(Rect.zero).getBounds(), Rect.zero);
      for (final rect in const [
        Rect.fromLTWH(10, 5, 40, 40),
        Rect.fromLTWH(0, 0, 256, 180),
      ]) {
        final bounds = kind.pathFor(rect).getBounds();
        expect(bounds.left, closeTo(rect.left, 0.001));
        expect(bounds.top, closeTo(rect.top, 0.001));
        expect(bounds.right, closeTo(rect.right, 0.001));
        expect(bounds.bottom, closeTo(rect.bottom, 0.001));
      }
    }
  });

  testWidgets('badges morph on a shape change and respect reduced motion', (
    tester,
  ) async {
    Widget badge(AppShapes shape, {bool reduced = false}) => MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Center(
          child: AppShapeBadge(
            kind: shape,
            size: 64,
            color: Colors.blue,
            child: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    double perimeter() {
      final clip = tester.widget<ClipPath>(
        find.descendant(
          of: find.byType(AppShapeBadge),
          matching: find.byType(ClipPath),
        ),
      );
      final path = clip.clipper!.getClip(const Size.square(64));
      return path.computeMetrics().single.length;
    }

    await tester.pumpWidget(badge(AppShapes.brand));
    await tester.pumpAndSettle();
    final initial = perimeter();
    await tester.pumpWidget(badge(AppShapes.badge));
    await tester.pump(const Duration(milliseconds: 50));
    final middle = perimeter();
    await tester.pumpAndSettle();
    expect(middle, isNot(closeTo(initial, 0.01)));
    expect(middle, isNot(closeTo(perimeter(), 0.01)));
    await tester.pumpWidget(badge(AppShapes.artist, reduced: true));
    final reduced = perimeter();
    await tester.pump(const Duration(milliseconds: 50));
    expect(perimeter(), reduced);
  });

  test('the chosen pill takes the dim fixed secondary in light only', () {
    final light = AppTheme.light().colorScheme;
    final chosen = navigationPillColors(light);
    expect(chosen.fill, light.secondaryFixedDim);
    expect(chosen.content, light.onSecondaryFixed);
    // It reads against the bar by more than hue.
    expect(
      _contrast(chosen.fill, light.surfaceContainerHigh),
      greaterThan(1.3),
    );
    expect(_contrast(chosen.content, chosen.fill), greaterThanOrEqualTo(4.5));
    final dark = AppTheme.dark().colorScheme;
    expect(navigationPillColors(dark).fill, dark.secondaryContainer);
    expect(navigationPillColors(dark).content, dark.onSecondaryContainer);
  });

  testWidgets('the floating bar marks its tab with the chosen pill', (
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
                  destinations: _destinations,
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
      final chosen = navigationPillColors(theme.colorScheme);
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
      expect(pills.single.color, chosen.fill);
      // The bar itself is a pill too: its ends are half circles.
      final bar = tester.widget<FloatingChromeSurface>(
        find.descendant(
          of: find.byType(FloatingNavigationBar),
          matching: find.byType(FloatingChromeSurface),
        ),
      );
      expect(
        bar.borderRadius,
        BorderRadius.circular(FloatingNavigationBar.height / 2),
      );
      final label = tester
          .renderObject<RenderParagraph>(find.text('Home'))
          .text
          .style
          ?.color;
      expect(label, chosen.content);
      expect(_contrast(label!, chosen.fill), greaterThanOrEqualTo(4.5));
    }
  });

  for (final reduced in [false, true]) {
    testWidgets('the tablet rail marks its tab with the chosen pill '
        '(reduced motion: $reduced)', (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(theme.brightness),
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
            home: Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: ExpressiveNavigationRail.width,
                    child: ExpressiveNavigationRail(
                      destinations: _destinations,
                      selectedIndex: 0,
                      onDestinationSelected: (_) {},
                      backgroundColor: theme.colorScheme.surfaceContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final chosen = navigationPillColors(theme.colorScheme);
        final reason = '${theme.brightness}';
        if (reduced) {
          final rail = tester.widget<NavigationRail>(
            find.byType(NavigationRail),
          );
          expect(rail.indicatorColor, chosen.fill, reason: reason);
          expect(rail.selectedIconTheme?.color, chosen.content);
        } else {
          final fills = tester
              .widgetList<DecoratedBox>(
                find.descendant(
                  of: find.byType(M3ENavigationRail),
                  matching: find.byType(DecoratedBox),
                ),
              )
              .map((box) => box.decoration)
              .whereType<BoxDecoration>()
              .where((decoration) => decoration.color == chosen.fill);
          expect(fills, isNotEmpty, reason: reason);
          expect(
            IconTheme.of(tester.element(find.byIcon(Icons.home))).color,
            chosen.content,
            reason: reason,
          );
        }
      }
    });
  }

  testWidgets('the computer sidebar marks its tab with the chosen pill', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            key: ValueKey(theme.brightness),
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.centerLeft,
                child: DesktopNavigationRail(
                  destinations: const [
                    DesktopDestination(
                      tab: ShellTab.home,
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home,
                      label: 'Home',
                    ),
                    DesktopDestination(
                      tab: ShellTab.search,
                      icon: Icons.search,
                      selectedIcon: Icons.search,
                      label: 'Search',
                    ),
                  ],
                  selected: ShellTab.home,
                  onSelected: (_) {},
                  extended: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chosen = navigationPillColors(theme.colorScheme);
      final fill = tester
          .widget<DecoratedBox>(
            find.byKey(const ValueKey('desktop-rail-indicator')),
          )
          .decoration;
      expect((fill as ShapeDecoration).color, chosen.fill);
      final label = tester
          .renderObject<RenderParagraph>(find.text('Home'))
          .text
          .style
          ?.color;
      expect(label, chosen.content, reason: '${theme.brightness}');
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
