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
    final style = mornye ? 'Mornye' : 'Material';
    const lyrics = DesktopInspectorPanel.lyrics;
    const queue = DesktopInspectorPanel.upNext;
    Widget scene(DesktopInspectorPanel? panel, {bool reduced = false}) =>
        MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.light) : null,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Align(
              alignment: Alignment.centerRight,
              child: DesktopInspectorTransition(
                panel: panel,
                overlay: true,
                builder: (context, panel) => SizedBox(
                  key: ValueKey(panel.name),
                  width: desktopInspectorWidth,
                  child: TextButton(onPressed: () {}, child: Text(panel.name)),
                ),
              ),
            ),
          ),
        );

    testWidgets('$style reuses the lyrics pane when a switch reverses', (
      tester,
    ) async {
      final pane = find.byKey(ValueKey(lyrics.name));
      final next = find.byKey(ValueKey(queue.name));
      await tester.pumpWidget(scene(lyrics));
      final first = tester.element(pane);
      await tester.pumpWidget(scene(queue));
      await tester.pump(const Duration(milliseconds: 32));
      expect(next, findsOneWidget);
      double alpha() => tester
          .widget<FadeTransition>(
            find
                .ancestor(of: pane, matching: find.byType(FadeTransition))
                .first,
          )
          .opacity
          .value;
      final before = alpha();
      expect(before, inExclusiveRange(0, 1));
      await tester.pumpWidget(scene(lyrics));
      expect(pane, findsOneWidget);
      expect(tester.element(pane), same(first));
      expect(alpha(), closeTo(before, 0.0001));
      await tester.pumpAndSettle();
      expect(next, findsNothing);
      expect(tester.element(pane), same(first));
    });

    testWidgets('$style hides the old pane from input while it fades', (
      tester,
    ) async {
      await tester.pumpWidget(scene(lyrics));
      expect(find.semantics.byLabel(lyrics.name), findsOne);
      await tester.pumpWidget(scene(queue));
      // The queue cannot take a click while only the lyrics are painted.
      expect(find.text(lyrics.name).hitTestable(), findsNothing);
      expect(find.text(queue.name).hitTestable(), findsNothing);
      await tester.pump(const Duration(milliseconds: 32));
      expect(find.text(queue.name).hitTestable(), findsOneWidget);
      expect(find.semantics.byLabel(lyrics.name), findsNothing);
      expect(find.semantics.byLabel(queue.name), findsOne);
      await tester.pumpAndSettle();
      await tester.pumpWidget(scene(null));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text(queue.name), findsOneWidget);
      expect(find.text(queue.name).hitTestable(), findsNothing);
      expect(find.semantics.byLabel(queue.name), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('$style shields the page until the overlay leaves', (
      tester,
    ) async {
      final taps = <String>[];
      Widget overlay(DesktopInspectorPanel? panel) => MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : null,
        home: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps.add('page'),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: DesktopInspectorTransition(
                panel: panel,
                overlay: true,
                builder: (context, panel) => SizedBox(
                  width: desktopInspectorWidth,
                  child: TextButton(
                    onPressed: () => taps.add(panel.name),
                    child: Text(panel.name),
                  ),
                ),
              ),
            ),
          ],
        ),
      );

      await tester.pumpWidget(overlay(lyrics));
      final point = tester.getCenter(find.text(lyrics.name));
      await tester.pumpWidget(overlay(queue));
      // Neither the old controls nor the page under the transparent new
      // panel should receive the click.
      await tester.tapAt(point);
      expect(taps, isEmpty);
      await tester.pumpAndSettle();
      await tester.tapAt(point);
      expect(taps, [queue.name]);
      taps.clear();
      final button = find.byType(TextButton);
      final before = tester.getRect(button);
      await tester.pumpWidget(overlay(null));
      await tester.pump(const Duration(milliseconds: 16));
      final moving = tester.getRect(button);
      expect(moving.contains(point), isTrue);
      await tester.tapAt(point);
      expect(taps, isEmpty);
      // The part of the page already uncovered takes clicks immediately.
      expect(moving.left, greaterThan(before.left));
      await tester.tapAt(Offset((moving.left + before.left) / 2, point.dy));
      expect(taps, ['page']);
      taps.clear();
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      await tester.tapAt(point);
      expect(taps, ['page']);
    });

    testWidgets('$style settles a panel switch behind Now Playing', (
      tester,
    ) async {
      Widget shell(DesktopInspectorPanel panel, {bool hidden = false}) =>
          Visibility(
            visible: !hidden,
            maintainState: true,
            child: scene(panel),
          );

      await tester.pumpWidget(shell(lyrics));
      await tester.pumpWidget(shell(lyrics, hidden: true));
      await tester.pumpWidget(shell(queue, hidden: true));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(shell(queue));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text(lyrics.name), findsNothing);
      expect(find.text(queue.name).hitTestable(), findsOneWidget);

      // A switch already under way must not resume on the next reveal.
      await tester.pumpWidget(shell(lyrics));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text(queue.name), findsOneWidget);
      await tester.pumpWidget(shell(lyrics, hidden: true));
      await tester.pumpWidget(shell(lyrics));
      expect(find.text(queue.name), findsNothing);
      expect(find.text(lyrics.name).hitTestable(), findsOneWidget);
    });

    testWidgets('$style slides the overlay without rebuilding its widgets', (
      tester,
    ) async {
      await tester.pumpWidget(scene(null));
      await tester.pumpWidget(scene(lyrics));
      final pane = find.byKey(ValueKey(lyrics.name));
      final start = tester.getTopLeft(pane);
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element
                .findAncestorWidgetOfExactType<DesktopInspectorTransition>() !=
            null) {
          builds++;
        }
      };
      try {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(microseconds: 8333));
        }
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }
      expect(tester.getTopLeft(pane).dx, lessThan(start.dx));
      expect(builds, 0);
      await tester.pumpAndSettle();
    });

    testWidgets('$style settles a pane when motion is turned off', (
      tester,
    ) async {
      await tester.pumpWidget(scene(lyrics));
      await tester.pumpWidget(scene(null));
      await tester.pump(const Duration(milliseconds: 32));
      expect(find.text(lyrics.name), findsOneWidget);
      await tester.pumpWidget(scene(null, reduced: true));
      expect(find.text(lyrics.name), findsNothing);
      await tester.pumpWidget(scene(lyrics));
      await tester.pump(const Duration(milliseconds: 32));
      await tester.pumpWidget(scene(lyrics, reduced: true));
      final right = tester.getTopRight(find.byKey(ValueKey(lyrics.name))).dx;
      expect(right, tester.getSize(find.byType(MaterialApp)).width);
      await tester.pumpWidget(scene(queue));
      await tester.pump(const Duration(milliseconds: 32));
      await tester.pumpWidget(scene(queue, reduced: true));
      expect(find.text(lyrics.name), findsNothing);
      expect(find.text(queue.name), findsOneWidget);
      await tester.pumpAndSettle();
    });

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
