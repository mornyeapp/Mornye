import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';

void main() {
  testWidgets('the pane beside the content never grows past its width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final contentWidths = <double>[];
    late StateSetter rebuild;
    DesktopInspectorPanel? panel;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      contentWidths.add(constraints.maxWidth);
                      return const SizedBox.expand();
                    },
                  ),
                ),
                DesktopInspectorTransition(
                  panel: panel,
                  builder: (context, panel) => const SizedBox(
                    key: ValueKey('pane'),
                    width: desktopInspectorWidth,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    expect(contentWidths.last, 1000);

    // The Material open spring overshoots; the pane must not slide past
    // its slot on the way, and the content lays out once at its final
    // width, or its breakpoints flip twice.
    rebuild(() => panel = DesktopInspectorPanel.lyrics);
    contentWidths.clear();
    final paneLefts = <double>[];
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      paneLefts.add(tester.getTopLeft(find.byKey(const ValueKey('pane'))).dx);
    }
    const settled = 1000 - desktopInspectorWidth;
    expect(contentWidths.toSet(), {settled});
    expect(paneLefts.last, settled);
    expect(paneLefts.where((left) => left < settled), isEmpty);
    // The first opening animates too: the pane slides in over frames.
    expect(paneLefts.where((left) => left > settled), isNotEmpty);
  });

  for (final mornye in [false, true]) {
    testWidgets('${mornye ? 'Mornye' : 'Material'}: a pane reversed mid-move '
        'goes on from where it is', (tester) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final contentWidths = <double>[];
      late StateSetter rebuild;
      DesktopInspectorPanel? panel;
      await tester.pumpWidget(
        MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.light) : null,
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        contentWidths.add(constraints.maxWidth);
                        return const SizedBox.expand();
                      },
                    ),
                  ),
                  DesktopInspectorTransition(
                    panel: panel,
                    builder: (context, panel) => const SizedBox(
                      key: ValueKey('pane'),
                      width: desktopInspectorWidth,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );

      // Mornye's pane pushes the content aside; Material's slides into a
      // slot the content gave up at once.
      double position() => mornye
          ? contentWidths.last
          : tester.getTopLeft(find.byKey(const ValueKey('pane'))).dx;

      /// The largest change of the pane's position between two frames.
      Future<double> largestStep(int frames) async {
        var largest = 0.0;
        for (var i = 0; i < frames; i++) {
          final before = position();
          await tester.pump(const Duration(milliseconds: 16));
          largest = math.max(largest, (position() - before).abs());
        }
        return largest;
      }

      const settled = 1000 - desktopInspectorWidth;
      rebuild(() => panel = DesktopInspectorPanel.lyrics);
      await tester.pump();
      await largestStep(5);
      expect(position(), inExclusiveRange(settled, 1000));

      // Closing mid-open, then opening mid-close: no frame jumps.
      rebuild(() => panel = null);
      expect(await largestStep(4), lessThan(desktopInspectorWidth / 5));
      rebuild(() => panel = DesktopInspectorPanel.lyrics);
      expect(await largestStep(4), lessThan(desktopInspectorWidth / 5));
      // Material's content kept its width through both turns.
      if (!mornye) expect(contentWidths.last, settled);

      await tester.pumpAndSettle();
      expect(contentWidths.last, settled);
      expect(position(), settled);
    });
  }

  testWidgets('Mornye moves the pane in 250 ms, easing in and out both ways', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late StateSetter rebuild;
    DesktopInspectorPanel? panel;
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Expanded(child: SizedBox.expand()),
                DesktopInspectorTransition(
                  panel: panel,
                  builder: (context, panel) =>
                      const SizedBox(width: mornyeInspectorWidth),
                ),
              ],
            );
          },
        ),
      ),
    );
    double width() =>
        tester.getSize(find.byType(DesktopInspectorTransition)).width;

    rebuild(() => panel = DesktopInspectorPanel.upNext);
    await tester.pump();
    // Slow to start, halfway at half time, slow to land.
    await tester.pump(const Duration(milliseconds: 25));
    expect(width(), lessThan(mornyeInspectorWidth * 0.05));
    await tester.pump(const Duration(milliseconds: 100));
    expect(width(), closeTo(mornyeInspectorWidth / 2, 1));
    await tester.pump(const Duration(milliseconds: 125));
    expect(width(), mornyeInspectorWidth);

    rebuild(() => panel = null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    expect(width(), closeTo(mornyeInspectorWidth / 2, 1));
    await tester.pump(const Duration(milliseconds: 125));
    await tester.pump();
    expect(width(), 0);
  });
}
