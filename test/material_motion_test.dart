import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/material_motion.dart';

void main() {
  test('temporary images fit both the pixel and texture budgets', () {
    const large = Size(4000, 3000);
    const area = 4000 * 3000;
    for (final (tier, pixels) in [
      (MaterialMotionTier.low, 1280 * 720),
      (MaterialMotionTier.mid, 1600 * 900),
      (MaterialMotionTier.high, 1920 * 1080),
      (MaterialMotionTier.flagship, 3840 * 2160),
    ]) {
      final ratio = tier.snapshotRatio(large, 3);
      expect(area * ratio * ratio, closeTo(pixels, .01));
      expect(tier.snapshotRatio(const Size(100, 50), 2), 2);
      expect(tier.snapshotRatio(const Size(100, 50), 4), 3);
      expect(tier.snapshotRatio(Size.zero, double.nan), 1);
      const narrow = Size(10, 10000);
      expect(
        tier.snapshotRatio(narrow, 2) * narrow.longestSide,
        tier == MaterialMotionTier.flagship ? 8192 : 4096,
      );
    }
  });

  test('Android uses memory, architecture and cores independently of blur', () {
    MaterialMotionTier tier({
      int ram = 11500,
      int cores = 8,
      int sdk = 36,
      bool limited = false,
    }) => MaterialMotionTier.android(
      lowEnd: limited,
      ramMiB: ram,
      processors: cores,
      sdk: sdk,
    );

    expect(tier(limited: true), MaterialMotionTier.low);
    expect(tier(ram: 3072), MaterialMotionTier.low);
    expect(tier(cores: 4), MaterialMotionTier.low);
    expect(tier(ram: 5400), MaterialMotionTier.mid);
    expect(tier(sdk: 28), MaterialMotionTier.mid);
    expect(tier(cores: 5), MaterialMotionTier.mid);
    expect(tier(ram: 7600), MaterialMotionTier.high);
    expect(tier(cores: 6), MaterialMotionTier.high);
    expect(tier(sdk: 32), MaterialMotionTier.high);
    expect(tier(), MaterialMotionTier.flagship);
  });

  test('iOS and desktop use their own budgets', () {
    MaterialMotionTier phone(int ram, [int cores = 6]) =>
        MaterialMotionTier.ios(ramMiB: ram, processors: cores);
    expect(phone(2048), MaterialMotionTier.low);
    expect(phone(8192, 4), MaterialMotionTier.low);
    expect(phone(0), MaterialMotionTier.mid);
    expect(phone(4096), MaterialMotionTier.mid);
    expect(phone(6144), MaterialMotionTier.high);
    expect(phone(8192), MaterialMotionTier.flagship);
    expect(MaterialMotionTier.desktop(2), MaterialMotionTier.low);
    expect(MaterialMotionTier.desktop(4), MaterialMotionTier.mid);
    expect(MaterialMotionTier.desktop(6), MaterialMotionTier.high);
    expect(MaterialMotionTier.desktop(8), MaterialMotionTier.flagship);
  });

  testWidgets('only a budget or motion preference change updates consumers', (
    tester,
  ) async {
    var builds = 0;
    late MaterialMotionTier seen;
    late List<MaterialMotionTier> allowed;
    final target = Builder(
      builder: (context) {
        builds++;
        seen = MaterialMotionScope.of(context);
        allowed = [
          for (final tier in MaterialMotionTier.values)
            if (MaterialMotionScope.allows(context, tier)) tier,
        ];
        return const SizedBox();
      },
    );
    Future<void> show(
      MaterialMotionTier tier, {
      bool reduce = false,
      bool reduceMotion = false,
      double width = 360,
    }) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: Size(width, 800),
          disableAnimations: reduce,
          reduceMotion: reduceMotion,
        ),
        child: MaterialMotionScope(tier: tier, child: target),
      ),
    );
    await tester.pumpWidget(target);
    expect(allowed, MaterialMotionTier.values);
    for (final tier in MaterialMotionTier.values) {
      await show(tier);
      expect(seen, tier);
      expect(allowed, MaterialMotionTier.values.take(tier.index + 1));
      final before = builds;
      await show(tier, width: 600);
      expect(builds, before);
      await show(tier, reduce: true);
      expect(seen, tier);
      expect(allowed, isEmpty);
      await show(tier, reduceMotion: true);
      expect(seen, tier);
      expect(allowed, isEmpty);
    }
  });
}
