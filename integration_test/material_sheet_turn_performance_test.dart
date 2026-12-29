import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/sheet_pages.dart';

import 'performance_probe.dart';

/// Uses engine frames on an isolated device. The first two frames of a
/// page establish its actual position before reversing the transition.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  testWidgets('Material sheet steps and quick Back', (tester) async {
    final probe = PerformanceProbe(binding, tester, suite: 'sheet_turns');
    final builds = [0, 0, 0];
    Widget page(int index) {
      builds[index]++;
      return SizedBox(
        key: ValueKey('page$index'),
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var row = 0; row < [3, 7, 4][index]; row++)
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    const Icon(Icons.music_note),
                    Text('Option $index, row $row'),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    final pages = SheetPagesController((_) => page(0));
    addTearDown(pages.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: MaterialMotionScope(
          tier: MaterialMotionTier.mid,
          child: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SheetPages(controller: pages),
            ),
          ),
        ),
      ),
    );
    final jumps = <double>[];
    final heights = <double>[];
    final first = find.byKey(const ValueKey('page0'));
    double x() => tester.getTopLeft(first).dx;
    double height() => tester.getSize(find.byType(SheetPages)).height;
    Future<void> frame() =>
        binding.endOfFrame.timeout(const Duration(seconds: 3));
    // The launch frame can take longer than the turn itself. Use actual
    // engine ticks rather than assuming a timer saw the last frame.
    Future<void> rest() async {
      final elapsed = Stopwatch()..start();
      do {
        await frame();
        if (elapsed.elapsed > const Duration(seconds: 6)) {
          fail('The menu never came to rest');
        }
      } while (binding.hasScheduledFrame || binding.transientCallbackCount > 0);
    }

    await binding.waitUntilFirstFrameRasterized.timeout(
      const Duration(seconds: 10),
    );
    await rest();

    await probe.measure('back_during_open', () async {
      pages.open((_) => page(1));
      await frame();
      await frame();
      final before = x();
      pages.back();
      await frame();
      jumps.add((x() - before).abs());
      await rest();
      expect(height(), 144);
    });

    await probe.measure('back_next_frame', () async {
      pages.open((_) => page(1));
      await frame();
      pages.back();
      await frame();
      heights.add(height());
      await rest();
      expect(height(), 144);
    });

    pages.open((_) => page(1));
    await rest();
    final hidden = builds.first;
    await probe.measure('turn_over_hidden_page', () async {
      pages.open((_) => page(2));
      await rest();
      pages.back();
      await rest();
      expect(height(), 336);
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await probe.finish(
      metadata: {
        'scope': 'Synthetic menu on engine frames. Samples include warmup.',
        'back_delta_dp': jumps,
        'back_height_dp': heights,
        'hidden_builds': builds.first - hidden,
      },
    );
  });
}
