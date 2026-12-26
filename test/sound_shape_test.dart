import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/screens/equalizer/equalizer_line.dart';
import 'package:mornye/screens/equalizer/sound_shape.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';

/// A shelf has no Q handles. Only sampling its curve needs its Q.
class _Shelf extends EqualizerFilter {
  _Shelf(double hz)
    : super(type: EqualizerFilterType.lowShelf, frequency: hz, gain: 3);

  int reads = 0;

  @override
  double get q {
    reads++;
    return super.q;
  }
}

const _size = Size(390, 280);

Widget _page(
  ValueNotifier<EqualizerSettings> settings, {
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  bool reduced = false,
  bool visible = true,
  bool blocked = false,
  Size size = _size,
  List<EqualizerFilter> correction = const [],
}) {
  final held = ValueNotifier<double?>(null);
  addTearDown(held.dispose);
  return MaterialApp(
    theme: AppTheme.light(),
    themeAnimationDuration: Duration.zero,
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(size: size, disableAnimations: reduced),
      child: MaterialMotionScope(
        tier: tier,
        child: TickerMode(
          enabled: visible,
          child: Center(
            child: SizedBox.fromSize(
              size: size,
              child: ValueListenableBuilder(
                valueListenable: settings,
                builder: (_, value, _) => SoundShape(
                  settings: value,
                  onChanged: (next) => settings.value = next,
                  held: held,
                  selected: 0,
                  onSelected: (_) {},
                  outline: SoftShape.circle,
                  correction: correction,
                  blocked: blocked,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Offset _at(WidgetTester tester, double hz, double gain) =>
    tester.getTopLeft(find.byType(SoundShape)) +
    Offset(
      24 + SoundAxis.placeOf(hz) * (_size.width - 48),
      _size.height * (.46 - gain / 15 * .34),
    );

List<Path> _paths(WidgetTester tester) {
  final shape = find.descendant(
    of: find.byType(SoundShape),
    matching: find.byType(CustomPaint),
  );
  final canvas = TestRecordingCanvas();
  tester
      .widget<CustomPaint>(shape)
      .painter!
      .paint(canvas, tester.getSize(shape));
  return [
    for (final call in canvas.invocations)
      if (call.invocation.memberName == #drawPath)
        call.invocation.positionalArguments.first as Path,
  ];
}

void main() {
  testWidgets('the sound behind stands out in every theme', (tester) async {
    double light(Color color) => color.computeLuminance() + .05;
    for (final brightness in Brightness.values) {
      for (final (seed, variant) in const [
        (Colors.black, DynamicSchemeVariant.monochrome),
        (Colors.green, DynamicSchemeVariant.tonalSpot),
        (Colors.deepPurple, DynamicSchemeVariant.vibrant),
        (Colors.orange, DynamicSchemeVariant.neutral),
      ]) {
        final scheme = ColorScheme.fromSeed(
          seedColor: seed,
          brightness: brightness,
          dynamicSchemeVariant: variant,
        );
        late SoundShapeColors colors;
        await tester.pumpWidget(
          Theme(
            data: brightness == Brightness.dark
                ? AppTheme.dark(dynamicScheme: scheme)
                : AppTheme.light(dynamicScheme: scheme),
            child: Builder(
              builder: (context) {
                colors = SoundShapeColors.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        final (front, behind) = (light(colors.shape), light(colors.taken));
        expect(
          front > behind ? front / behind : behind / front,
          greaterThan(1.9),
          reason: '$brightness ${variant.name}',
        );
      }
    }
  });

  testWidgets('a rising grip reuses the measured shape and shelf', (
    tester,
  ) async {
    final shelf = _Shelf(1000);
    final settings = ValueNotifier(
      EqualizerSettings(enabled: true, parametric: true, filters: [shelf]),
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(_page(settings));
    await tester.pumpAndSettle();
    final before = _paths(tester);
    shelf.reads = 0;
    final finger = await tester.startGesture(_at(tester, 1000, 3));
    for (var frame = 0; frame < 24; frame++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    final after = _paths(tester);
    expect(shelf.reads, 0);
    expect(after.take(3), orderedEquals(before.take(3)));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('pulling one filter updates its sound without sampling others', (
    tester,
  ) async {
    final others = List.generate(12, (index) => _Shelf(40 + 20.0 * index));
    final settings = ValueNotifier(
      EqualizerSettings(
        enabled: true,
        parametric: true,
        filters: [const EqualizerFilter(), ...others],
      ),
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(_page(settings));
    await tester.pumpAndSettle();
    final before = _paths(tester);
    for (final filter in others) {
      filter.reads = 0;
    }
    final finger = await tester.startGesture(_at(tester, 1000, 0));
    for (var gain = 1; gain <= 10; gain++) {
      await finger.moveTo(_at(tester, 1000, gain.toDouble()));
      expect(settings.value.filters.first.gain, gain);
      await tester.pump(const Duration(milliseconds: 16));
    }
    final after = _paths(tester);
    expect(others.fold(0, (total, item) => total + item.reads), 0);
    expect(after.first, same(before.first));
    expect(after[1], isNot(same(before[1])));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'the drawn response follows the filters through edits and removal',
    (tester) async {
      final settings = ValueNotifier(
        const EqualizerSettings(enabled: true, parametric: true),
      );
      addTearDown(settings.dispose);
      await tester.pumpWidget(_page(settings, reduced: true));
      const low = EqualizerFilter(frequency: 180, gain: 6, q: .5);
      const high = EqualizerFilter(
        type: EqualizerFilterType.highShelf,
        frequency: 3300,
        gain: -3,
      );
      for (final filters in [
        [low, high],
        [low, high.copyWith(enabled: false)],
        [low, low],
        [high, low.copyWith(q: 2)],
        [high],
      ]) {
        settings.value = settings.value.copyWith(filters: filters);
        await tester.pump();
        final path = _paths(tester)[1];
        final curve = soundCurve(settings.value);
        for (var i = 10; i < curve.length - 1; i += 10) {
          // Halfway along a quadratic from one midpoint to the next.
          final gain = (curve[i - 1] + 6 * curve[i] + curve[i + 1]) / 8;
          final x = 24 + i / (curve.length - 1) * (_size.width - 48);
          final y = _size.height * (.46 - gain / 15 * .34);
          expect(path.contains(Offset(x, y + .25)), isTrue);
          expect(path.contains(Offset(x, y - .25)), isFalse);
        }
      }
    },
  );

  testWidgets('moving a band keeps the other thirty accessible controls', (
    tester,
  ) async {
    final settings = ValueNotifier(
      EqualizerSettings(enabled: true, gains: List.filled(31, 0)),
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(_page(settings));
    await tester.pumpAndSettle();
    final sliders = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.slider == true,
    );
    final before = tester.widgetList<Semantics>(sliders).toList();
    expect(before, hasLength(31));
    before[15].properties.onIncrease!();
    expect(settings.value.gains[15], .5);
    await tester.pump();
    final after = tester.widgetList<Semantics>(sliders).toList();
    expect(after[15].properties.value, '+0.5 dB');
    final changed = [
      for (final (i, slider) in after.indexed)
        if (!identical(before[i], slider)) i,
    ];
    expect(changed, [15]);
    await tester.pumpAndSettle();
  });

  testWidgets('a low tier follows the preset without waiting on the far end', (
    tester,
  ) async {
    for (final tier in [MaterialMotionTier.low, MaterialMotionTier.mid]) {
      final settings = ValueNotifier(const EqualizerSettings(enabled: true));
      addTearDown(settings.dispose);
      await tester.pumpWidget(_page(settings, tier: tier));
      await tester.pumpAndSettle();
      final point = Offset(_size.width * .8, _size.height * .4);
      expect(_paths(tester)[1].contains(point), isFalse);
      settings.value = settings.value.copyWith(gains: List.filled(10, 6));
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(_paths(tester)[1].contains(point), tier == MaterialMotionTier.low);
      await tester.pumpAndSettle();
      expect(_paths(tester)[1].contains(point), isTrue);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a long drag keeps both the gain and the frequency readable', (
    tester,
  ) async {
    final settings = ValueNotifier(
      const EqualizerSettings(
        enabled: true,
        parametric: true,
        filters: [EqualizerFilter(frequency: 300, gain: 4)],
      ),
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(_page(settings));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(_at(tester, 300, 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    for (var i = 1; i <= 60; i++) {
      await finger.moveTo(_at(tester, 300.0 + i * 120, 4));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
    }
    expect(settings.value.filters.first.frequency, 7500);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'the drawing follows corrections, resizing and blocked controls',
    (tester) async {
      final settings = ValueNotifier(const EqualizerSettings(enabled: true));
      addTearDown(settings.dispose);
      await tester.pumpWidget(_page(settings, reduced: true));
      final before = _paths(tester);
      const correction = [EqualizerFilter(frequency: 1000, gain: 8)];
      await tester.pumpWidget(
        _page(settings, reduced: true, correction: correction),
      );
      final corrected = _paths(tester);
      final point = Offset(
        24 + SoundAxis.placeOf(1000) * (_size.width - 48),
        150,
      );
      expect(before.first.contains(point), isTrue);
      expect(corrected.first.contains(point), isFalse);
      expect(corrected[1].contains(point), isTrue);

      const wide = Size(560, 300);
      await tester.pumpWidget(
        _page(settings, reduced: true, correction: correction, size: wide),
      );
      for (final path in _paths(tester).take(2)) {
        expect(path.getBounds().bottomRight, Offset(wide.width, wide.height));
      }
      await tester.pumpWidget(
        _page(settings, reduced: true, correction: correction, blocked: true),
      );
      final blocked = _paths(tester);
      expect(blocked[1].contains(point), isFalse);
      final sliders = tester.widgetList<Semantics>(
        find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.slider == true,
        ),
      );
      expect(sliders, hasLength(10));
      for (final slider in sliders) {
        expect(slider.properties.enabled, isFalse);
        expect(slider.properties.onIncrease, isNull);
        expect(slider.properties.onDecrease, isNull);
      }
    },
  );

  testWidgets(
    'hiding the equalizer or reducing motion finishes an active wave',
    (tester) async {
      for (final visible in [false, true]) {
        final settings = ValueNotifier(const EqualizerSettings(enabled: true));
        addTearDown(settings.dispose);
        await tester.pumpWidget(_page(settings));
        await tester.pumpAndSettle();
        settings.value = settings.value.copyWith(gains: List.filled(10, 6));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        const point = Offset(320, 112);
        expect(_paths(tester)[1].contains(point), isFalse);
        await tester.pumpWidget(
          _page(settings, visible: visible, reduced: visible),
        );
        expect(_paths(tester)[1].contains(point), isTrue);
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
