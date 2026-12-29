import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/material_motion.dart';

/// Known chips: how many cores run at which top speed in MHz, whether they
/// are ARMv8.2 or newer, and how the app has to see them.
const _chips = <(String, Map<int, int>, bool, PhoneChip)>[
  // Eight small cores, or large ones of an old kind.
  ('Exynos 850', {2002: 8}, true, PhoneChip.slow),
  ('Helio G37', {2300: 4, 1800: 4}, false, PhoneChip.slow),
  ('Snapdragon 680', {2400: 4, 1900: 4}, false, PhoneChip.slow),
  ('Snapdragon 685', {2803: 4, 1900: 4}, false, PhoneChip.slow),
  // Two large cores beside six small ones.
  ('Unisoc T606', {1612: 2, 1613: 6}, true, PhoneChip.slow),
  ('Unisoc T616', {2002: 2, 1820: 6}, true, PhoneChip.slow),
  ('Helio G80', {2000: 2, 1800: 6}, true, PhoneChip.slow),
  ('Helio G85', {2000: 2, 1800: 6}, true, PhoneChip.slow),
  ('Helio G88', {2000: 2, 1800: 6}, true, PhoneChip.slow),
  ('Helio G99', {2200: 2, 2000: 6}, true, PhoneChip.slow),
  ('Snapdragon 4 Gen 1', {2016: 2, 1804: 6}, true, PhoneChip.slow),
  ('Snapdragon 4 Gen 2', {2208: 2, 1958: 6}, true, PhoneChip.slow),
  ('Snapdragon 695', {2208: 2, 1804: 6}, true, PhoneChip.slow),
  ('Snapdragon 732G', {2304: 2, 1804: 6}, true, PhoneChip.slow),
  ('Dimensity 700', {2200: 2, 2000: 6}, true, PhoneChip.slow),
  ('Dimensity 6020', {2200: 2, 2000: 6}, true, PhoneChip.slow),
  ('Dimensity 6100+', {2200: 2, 2000: 6}, true, PhoneChip.slow),
  ('Dimensity 6300', {2400: 2, 2000: 6}, true, PhoneChip.slow),
  ('Exynos 1280', {2400: 2, 2002: 6}, true, PhoneChip.slow),
  // Four large ones, but at 2.2 GHz.
  ('Snapdragon 6 Gen 1', {2208: 4, 1804: 4}, true, PhoneChip.slow),
  // The middle keeps what its memory gives.
  ('Snapdragon 765G', {2400: 1, 2208: 1, 1804: 6}, true, PhoneChip.ordinary),
  ('Snapdragon 778G', {2400: 1, 2208: 3, 1804: 4}, true, PhoneChip.ordinary),
  ('Snapdragon 7 Gen 1', {2400: 4, 1804: 4}, true, PhoneChip.ordinary),
  ('Exynos 1380', {2400: 4, 2002: 4}, true, PhoneChip.ordinary),
  ('Dimensity 7050', {2600: 2, 2000: 6}, true, PhoneChip.ordinary),
  ('Unisoc T820', {2700: 1, 2300: 3, 2100: 4}, true, PhoneChip.ordinary),
  ('Exynos 990', {2730: 2, 2504: 2, 2002: 4}, true, PhoneChip.fast),
  ('Snapdragon 845', {2803: 4, 1766: 4}, true, PhoneChip.fast),
  ('Tensor G1', {2802: 2, 2253: 2, 1803: 4}, true, PhoneChip.fast),
  ('Snapdragon 865', {2841: 1, 2419: 3, 1804: 4}, true, PhoneChip.fast),
  ('Snapdragon 888', {2841: 1, 2419: 3, 1804: 4}, true, PhoneChip.fast),
  ('Dimensity 8100', {2850: 4, 2000: 4}, true, PhoneChip.fast),
  ('Exynos 2100', {2912: 1, 2808: 3, 2210: 4}, true, PhoneChip.fast),
  ('Snapdragon 7+ Gen 2', {2918: 1, 2496: 3, 1804: 4}, true, PhoneChip.fast),
  ('Snapdragon 860', {2956: 1, 2419: 3, 1785: 4}, true, PhoneChip.fast),
  ('Snapdragon 8 Gen 1', {2995: 1, 2496: 3, 1785: 4}, true, PhoneChip.fast),
  ('Dimensity 9000', {3050: 1, 2850: 3, 1800: 4}, true, PhoneChip.fast),
  ('Snapdragon 870', {3187: 1, 2419: 3, 1804: 4}, true, PhoneChip.fast),
];

void main() {
  test('temporary images fit both the pixel and texture budgets', () {
    const large = Size(4000, 3000);
    const area = 4000 * 3000;
    for (final (tier, pixels) in [
      (MaterialMotionTier.low, 1280 * 720),
      (MaterialMotionTier.mid, 1600 * 900),
      (MaterialMotionTier.high, 2400 * 1080),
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
    // As sharp as the screen of most phones.
    expect(
      MaterialMotionTier.high.snapshotRatio(
        const Size(1080, 2400) / 2.625,
        2.625,
      ),
      closeTo(2.625, 1e-9),
    );
  });

  test('Android uses memory, architecture and cores independently of blur', () {
    MaterialMotionTier tier({
      int ram = 11500,
      int cores = 8,
      int sdk = 36,
      bool limited = false,
      PhoneChip chip = PhoneChip.ordinary,
    }) => MaterialMotionTier.android(
      lowEnd: limited,
      ramMiB: ram,
      processors: cores,
      sdk: sdk,
      chip: chip,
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

    expect(tier(chip: PhoneChip.slow), MaterialMotionTier.mid);
    expect(tier(ram: 7600, chip: PhoneChip.slow), MaterialMotionTier.mid);
    expect(tier(ram: 3000, chip: PhoneChip.slow), MaterialMotionTier.low);
    expect(tier(ram: 5400, chip: PhoneChip.fast), MaterialMotionTier.high);
    expect(tier(ram: 3700, chip: PhoneChip.fast), MaterialMotionTier.mid);
    expect(tier(ram: 3000, chip: PhoneChip.fast), MaterialMotionTier.low);
    expect(tier(chip: PhoneChip.fast), MaterialMotionTier.flagship);
  });

  test('the cores tell a slow chip from a fast one', () {
    for (final (name, speeds, modern, chip) in _chips) {
      final cores = [
        for (final MapEntry(key: speed, value: count) in speeds.entries)
          for (var i = 0; i < count; i++) speed * 1000,
      ];
      expect(cores, hasLength(8), reason: name);
      expect(PhoneChip.of(cores, modern: modern), chip, reason: name);
    }
    // What cannot be read keeps the rule by memory.
    final hidden = List<int?>.filled(8, null);
    for (final modern in [null, true]) {
      expect(PhoneChip.of(hidden, modern: modern), PhoneChip.ordinary);
    }
    // The sleeping core may be the fast one, unless a fast one is awake.
    expect(
      PhoneChip.of([for (var i = 0; i < 7; i++) 1804000, null], modern: true),
      PhoneChip.ordinary,
    );
    expect(PhoneChip.of([null, 2850000], modern: true), PhoneChip.fast);
    expect(PhoneChip.of([2803000], modern: null), PhoneChip.ordinary);
  });

  test('iOS and desktop use their own budgets', () {
    MaterialMotionTier phone(int ram, [int cores = 6]) =>
        MaterialMotionTier.ios(ramMiB: ram, processors: cores);
    expect(phone(2048), MaterialMotionTier.low);
    expect(phone(8192, 4), MaterialMotionTier.low);
    expect(phone(0), MaterialMotionTier.mid);
    expect(phone(3072), MaterialMotionTier.low);
    expect(phone(3400), MaterialMotionTier.mid);
    // iPhone 12 and 13.
    expect(phone(3700), MaterialMotionTier.high);
    expect(phone(4096), MaterialMotionTier.high);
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
