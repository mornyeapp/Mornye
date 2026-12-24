import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/library_view_toggle.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    double selection, {
    bool reducedMotion = false,
    Size size = const Size(400, 800),
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: Center(
              child: LibraryPill(
                label: 'Albums',
                selection: selection,
                selected: selection > 0.5,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// How far the fill has gone from the resting colour to the chosen one.
  double fill(WidgetTester tester) {
    final context = tester.element(find.byType(LibraryPill));
    final colors = Theme.of(context).colorScheme;
    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(LibraryPill),
            matching: find.byType(Material),
          )
          .last,
    );
    final from = colors.surfaceContainerLow;
    final to = colors.secondaryContainer;
    final shown = material.color!;
    // The fill's place on the line between the two, over all three channels.
    final span = [to.r - from.r, to.g - from.g, to.b - from.b];
    final gone = [shown.r - from.r, shown.g - from.g, shown.b - from.b];
    var along = 0.0, length = 0.0;
    for (var i = 0; i < 3; i++) {
      along += gone[i] * span[i];
      length += span[i] * span[i];
    }
    return along / length;
  }

  for (final (name, size) in [
    ('tablet', const Size(1280, 800)),
    ('computer', const Size(1280, 800)),
  ]) {
    testWidgets('a $name pill crossfades as a phone pill does', (tester) async {
      debugDesktopPlatformOverride = name == 'computer';
      addTearDown(() => debugDesktopPlatformOverride = null);
      await pump(tester, 0, size: size);
      await pump(tester, 1, size: size);
      await tester.pump(const Duration(milliseconds: 40));
      expect(fill(tester), inExclusiveRange(0.05, 0.95));
      await tester.pumpAndSettle();
      expect(fill(tester), closeTo(1, 1e-3));
      // Reduced motion still swaps at once.
      await pump(tester, 0, size: size, reducedMotion: true);
      expect(fill(tester), closeTo(0, 1e-3));
    });
  }

  testWidgets('a jump between pages crossfades the fill', (tester) async {
    await pump(tester, 0);
    expect(fill(tester), closeTo(0, 1e-3));
    await pump(tester, 1);
    await tester.pump(const Duration(milliseconds: 40));
    final midway = fill(tester);
    expect(midway, inExclusiveRange(0.05, 0.95));
    var last = midway;
    var took = const Duration(milliseconds: 40);
    while (fill(tester) < 1 - 1e-3) {
      await tester.pump(const Duration(milliseconds: 8));
      took += const Duration(milliseconds: 8);
      // On the effects spring: it never passes the chosen colour.
      expect(fill(tester), greaterThanOrEqualTo(last - 1e-6));
      expect(fill(tester), lessThanOrEqualTo(1 + 1e-3));
      last = fill(tester);
      expect(took, lessThan(const Duration(milliseconds: 400)));
    }
    await tester.pumpAndSettle();
    expect(fill(tester), closeTo(1, 1e-3));
  });

  testWidgets('reducing motion settles a pill during its crossfade', (
    tester,
  ) async {
    final theme = AppTheme.light();
    await pump(tester, 0, theme: theme);
    await pump(tester, 1, theme: theme);
    await tester.pump(const Duration(milliseconds: 40));
    expect(fill(tester), inExclusiveRange(0.05, 0.95));
    await pump(tester, 1, theme: theme, reducedMotion: true);
    expect(fill(tester), closeTo(1, 1e-3));
    expect(tester.binding.transientCallbackCount, 0);
    await pump(tester, 1, theme: theme);
    expect(fill(tester), closeTo(1, 1e-3));
  });

  testWidgets('a swipe is followed step by step', (tester) async {
    await pump(tester, 0);
    for (var step = 1; step <= 10; step++) {
      await pump(tester, step / 10);
      expect(fill(tester), closeTo(step / 10, 1e-2));
    }
  });

  testWidgets('a step during a crossfade goes on from what is shown', (
    tester,
  ) async {
    await pump(tester, 0);
    await pump(tester, 1);
    await tester.pump(const Duration(milliseconds: 40));
    final shown = fill(tester);
    await pump(tester, 0.9);
    expect(fill(tester), closeTo(shown, 0.05));
    await tester.pumpAndSettle();
    expect(fill(tester), closeTo(0.9, 1e-3));
  });

  testWidgets('reduced motion and the animation speed', (tester) async {
    await pump(tester, 0, reducedMotion: true);
    await pump(tester, 1, reducedMotion: true);
    expect(fill(tester), closeTo(1, 1e-3));
    await tester.pumpWidget(const SizedBox());

    addTearDown(() => MotionPace.speed = 1);
    final took = <double, int>{};
    for (final speed in [1.0, 0.5]) {
      MotionPace.speed = speed;
      await pump(tester, 0);
      await pump(tester, 1);
      await tester.pump();
      var frames = 0;
      while (fill(tester) < 0.99) {
        await tester.pump(const Duration(milliseconds: 8));
        frames++;
      }
      took[speed] = frames;
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
    expect(took[0.5], closeTo(took[1.0]! * 2, 3));
  });
}
