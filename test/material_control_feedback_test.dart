import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/rendering.dart' show RenderParagraph, RenderProxyBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_checkbox.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/library_view_toggle.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/tooltip_finder.dart';

const _phone = Size(400, 800);
const _tablet = Size(900, 1200);

class _MeasuredChip extends SingleChildRenderObjectWidget {
  const _MeasuredChip({required super.child});

  @override
  _ChipMeasurements createRenderObject(BuildContext context) =>
      _ChipMeasurements();
}

class _ChipMeasurements extends RenderProxyBox {
  int transforms = 0;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transforms++;
    super.applyPaintTransform(child, transform);
  }
}

Widget _host(
  Widget child, {
  ThemeData? theme,
  bool reduceMotion = false,
  bool scroll = false,
}) => ProviderScope(
  child: MaterialApp(
    theme: theme ?? AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: Scaffold(
      body: scroll
          ? ListView(children: [child])
          : Center(child: SizedBox(width: 360, child: child)),
    ),
  ),
);

void _view(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// The drawn width of [finder] over its laid out width.
double _drawnScale(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  return tester.getRect(finder).width / box.size.width;
}

/// How many dp the drawn width of [finder] gives.
double _give(WidgetTester tester, Finder finder) =>
    tester.renderObject<RenderBox>(finder).size.width -
    tester.getRect(finder).width;

/// How many dp [finder]'s width gives under a finger's full press of the
/// pressable surface around it, sized by that surface.
double _fingerGive(WidgetTester tester, Finder finder) {
  final surface = tester.getSize(
    find.ancestor(of: finder, matching: find.byType(ExpressivePressable)).first,
  );
  return tester.renderObject<RenderBox>(finder).size.width *
      (1 - ExpressivePressable.touchScale(surface));
}

Future<TestGesture> _hold(WidgetTester tester, Finder finder) async {
  final gesture = await tester.startGesture(tester.getCenter(finder));
  await tester.pump(kPressTimeout);
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

void main() {
  group('AppChoiceChip', () {
    Widget chip({
      bool selected = false,
      ValueChanged<bool>? onSelected,
      Widget? leading,
      bool recommended = false,
    }) => Center(
      child: AppChoiceChip(
        key: const ValueKey('chip'),
        label: const Text('Choice'),
        selected: selected,
        onSelected: onSelected ?? (_) {},
        leading: leading,
        recommended: recommended,
      ),
    );

    Color? fill(WidgetTester tester) => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(M3EChip),
                matching: find.byType(Material),
              )
              .first,
        )
        .color;

    testWidgets('a phone chip gives under a press and nothing ticks at rest', (
      tester,
    ) async {
      _view(tester, _phone);
      var taps = 0;
      await tester.pumpWidget(_host(chip(onSelected: (_) => taps++)));
      expect(tester.binding.transientCallbackCount, 0);
      final face = find.byType(M3EChip);
      final gesture = await _hold(tester, face);
      final drawn = tester.getRect(face).width;
      final laid = tester.renderObject<RenderBox>(face).size.width;
      // A chip takes a finger's press for its size: about 0.92.
      expect(laid - drawn, closeTo(_fingerGive(tester, face), 0.1));
      expect(drawn / laid, lessThan(0.93));
      expect(taps, 0);
      // Lifting there taps the chip, and it springs back.
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(_drawnScale(tester, face), 1);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a new selection eases from the old fill to the new on the '
        'effects spring, and snaps with reduced motion', (tester) async {
      _view(tester, _phone);
      for (final reduced in [false, true]) {
        await tester.pumpWidget(
          _host(chip(), reduceMotion: reduced),
          duration: Duration.zero,
        );
        final scheme = Theme.of(
          tester.element(find.byType(Scaffold)),
        ).colorScheme;
        final quiet = reduced ? null : scheme.surfaceContainerLow;
        if (!reduced) expect(fill(tester), quiet);
        await tester.pumpWidget(
          _host(chip(selected: true), reduceMotion: reduced),
        );
        if (reduced) {
          // The framework chip, with no ease or press of ours.
          expect(find.byType(M3EChip), findsNothing);
          expect(find.byType(PressTracker), findsNothing);
          await tester.pumpWidget(const SizedBox());
          continue;
        }
        await tester.pump(const Duration(milliseconds: 16));
        final chosen = scheme.secondaryContainer;
        final mid = fill(tester)!;
        expect(mid, isNot(quiet));
        expect(mid, isNot(chosen));
        // Between the two theme roles, never past either.
        for (final (a, b, m) in [
          (quiet!.r, chosen.r, mid.r),
          (quiet.g, chosen.g, mid.g),
          (quiet.b, chosen.b, mid.b),
        ]) {
          expect(m, inInclusiveRange(math.min(a, b), math.max(a, b)));
        }
        await tester.pumpAndSettle();
        expect(fill(tester), chosen);
        expect(tester.binding.transientCallbackCount, 0);
        // And back.
        await tester.pumpWidget(_host(chip()));
        await tester.pump(const Duration(milliseconds: 16));
        expect(fill(tester), isNot(chosen));
        await tester.pumpAndSettle();
        expect(fill(tester), quiet);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('parent rebuilds leave the fill on its original clock', (
      tester,
    ) async {
      _view(tester, _phone);
      final frame = ValueNotifier(0);
      addTearDown(frame.dispose);
      await tester.pumpWidget(
        _host(
          ValueListenableBuilder(
            valueListenable: frame,
            builder: (_, i, child) => chip(selected: i > 0),
          ),
        ),
      );
      final chosen = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).colorScheme.secondaryContainer;
      for (var i = 1; i <= 30; i++) {
        frame.value = i;
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.binding.transientCallbackCount, 0);
      expect(fill(tester), chosen);
    });

    testWidgets('a tablet and a computer chip take the phone pill and give; '
        'Mornye and TV keep their old tree', (tester) async {
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        debugAndroidTvOverride = null;
      });
      for (final (name, size, theme, desktop, tv) in [
        ('tablet', _tablet, AppTheme.dark(), false, false),
        ('computer', const Size(1280, 800), AppTheme.dark(), true, false),
        ('Mornye', _phone, MornyeTheme.build(Brightness.dark), false, false),
        ('TV', const Size(1280, 720), AppTheme.dark(), false, true),
      ]) {
        debugDesktopPlatformOverride = desktop;
        debugAndroidTvOverride = tv;
        _view(tester, size);
        await tester.pumpWidget(_host(chip(), theme: theme));
        final refreshed = name == 'tablet' || name == 'computer';
        expect(
          find.byType(ExpressivePressable),
          refreshed ? findsOneWidget : findsNothing,
          reason: name,
        );
        expect(
          find.byType(PressTracker),
          refreshed ? findsWidgets : findsNothing,
          reason: name,
        );
        if (refreshed) {
          final scheme = Theme.of(
            tester.element(find.byType(Scaffold)),
          ).colorScheme;
          expect(fill(tester), scheme.surfaceContainerLow, reason: name);
          final gesture = await _hold(tester, find.byType(M3EChip));
          expect(
            _give(tester, find.byType(M3EChip)),
            closeTo(_fingerGive(tester, find.byType(M3EChip)), 0.1),
            reason: name,
          );
          await gesture.up();
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(_host(chip(selected: true), theme: theme));
        if (!refreshed) {
          expect(find.byType(PressTracker), findsNothing, reason: name);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a held press tints the fill toward chosen and a pick eases '
        'on from the tint, never back toward the rest fill', (tester) async {
      _view(tester, _phone);
      var selected = false;
      late StateSetter setState;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, set) {
              setState = set;
              return chip(
                selected: selected,
                onSelected: (value) => set(() => selected = value),
              );
            },
          ),
        ),
      );
      final scheme = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).colorScheme;
      final quiet = scheme.surfaceContainerLow;
      final chosen = scheme.secondaryContainer;
      // How far the fill is toward chosen, by its largest channel change.
      double toward(Color color) {
        double part(double a, double b, double m) =>
            (a - b).abs() < 1e-6 ? 0 : (m - a) / (b - a);
        return [
          part(quiet.r, chosen.r, color.r),
          part(quiet.g, chosen.g, color.g),
          part(quiet.b, chosen.b, color.b),
        ].reduce(math.max);
      }

      final face = find.byType(M3EChip);
      // A short touch, such as the start of a scroll, changes no fill.
      var gesture = await tester.startGesture(tester.getCenter(face));
      await tester.pump(const Duration(milliseconds: 60));
      expect(fill(tester), quiet);
      await gesture.cancel();
      await tester.pumpAndSettle();
      // A held finger tints it.
      gesture = await tester.startGesture(tester.getCenter(face));
      await tester.pump(const Duration(milliseconds: 120));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final held = toward(fill(tester)!);
      expect(held, closeTo(0.4, 0.05));
      // Released, the selection rises from the tint on every frame.
      await gesture.up();
      var last = held;
      for (final ms in [16, 34, 50, 50, 50, 100, 150]) {
        await tester.pump(Duration(milliseconds: ms));
        final now = toward(fill(tester)!);
        expect(now, greaterThanOrEqualTo(last - 1e-6), reason: '$ms ms');
        last = now;
      }
      await tester.pumpAndSettle();
      expect(selected, isTrue);
      expect(fill(tester), chosen);
      // A chosen chip held is not tinted further, and a press that slides
      // off leaves an unchosen one at rest.
      setState(() => selected = false);
      await tester.pumpAndSettle();
      expect(fill(tester), quiet);
      gesture = await tester.startGesture(tester.getCenter(face));
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.moveBy(const Offset(0, 200));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(selected, isFalse);
      expect(fill(tester), quiet);
      expect(tester.binding.transientCallbackCount, 0);
    });

    group('in a group', () {
      Widget group(int chosen, ValueChanged<int> pick, {double? width}) =>
          Center(
            child: SizedBox(
              width: width ?? 360,
              child: AppChoiceChipGroup(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < 3; i++)
                      AppChoiceChip(
                        key: ValueKey('chip $i'),
                        label: Text(['First', 'Second', 'Third'][i]),
                        selected: chosen == i,
                        onSelected: (_) => pick(i),
                      ),
                  ],
                ),
              ),
            ),
          );

      Future<void Function(int)> pumpGroup(
        WidgetTester tester, {
        double? width,
        ThemeData? theme,
      }) async {
        var chosen = 0;
        late StateSetter setState;
        await tester.pumpWidget(
          _host(
            StatefulBuilder(
              builder: (context, set) {
                setState = set;
                return group(
                  chosen,
                  (i) => set(() => chosen = i),
                  width: width,
                );
              },
            ),
            theme: theme,
          ),
        );
        return (int i) => setState(() => chosen = i);
      }

      /// The colours of the opaque rounded fills chip [i] paints.
      List<int> fillsOf(WidgetTester tester, int i) {
        final colors = <int>[];
        expect(
          tester.renderObject(find.byKey(ValueKey('chip $i'))),
          paints..everything((method, arguments) {
            final color = method == #drawRRect
                ? (arguments[1] as Paint).color
                : null;
            if (color != null && color.a > 0) colors.add(color.toARGB32());
            return true;
          }),
        );
        return colors;
      }

      Rect rectOf(WidgetTester tester, int i) =>
          tester.getRect(find.byKey(ValueKey('chip $i')));

      testWidgets('the chosen fill travels from the old chip to the new one '
          'on one line, over the chip between, and rests on it', (
        tester,
      ) async {
        _view(tester, _phone);
        final pick = await pumpGroup(tester);
        final scheme = Theme.of(
          tester.element(find.byType(Scaffold)),
        ).colorScheme;
        final chosen = scheme.secondaryContainer.toARGB32();
        final quiet = scheme.surfaceContainerLow.toARGB32();
        // At rest each chip draws its own fill and nothing ticks.
        expect(tester.binding.transientCallbackCount, 0);
        expect(rectOf(tester, 0).top, rectOf(tester, 2).top);
        expect(fillsOf(tester, 0), contains(chosen));
        expect(fillsOf(tester, 1), isNot(contains(chosen)));
        expect(fillsOf(tester, 2), [quiet]);
        final laid = [for (var i = 0; i < 3; i++) rectOf(tester, i)];
        pick(2);
        await tester.pump();
        var crossed = false;
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          // The middle chip is passed over, never chosen.
          if (fillsOf(tester, 1).contains(chosen)) crossed = true;
        }
        expect(crossed, isTrue);
        await tester.pumpAndSettle();
        expect(tester.binding.transientCallbackCount, 0);
        expect(fillsOf(tester, 0), [quiet]);
        expect(fillsOf(tester, 1), isNot(contains(chosen)));
        expect(fillsOf(tester, 2), contains(chosen));
        // The group moves nothing.
        expect([for (var i = 0; i < 3; i++) rectOf(tester, i)], laid);
      });

      testWidgets('a travelling fill shares measurements across the wrap '
          'and leaves an untouched label alone', (tester) async {
        _view(tester, _phone);
        const count = 12;
        Widget choices(int selected) => AppChoiceChipGroup(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < count; i++)
                _MeasuredChip(
                  child: AppChoiceChip(
                    label: Text('Chip $i'),
                    selected: selected == i,
                    onSelected: (_) {},
                  ),
                ),
            ],
          ),
        );
        final selected = ValueNotifier(0);
        addTearDown(selected.dispose);
        await tester.pumpWidget(
          _host(
            ValueListenableBuilder(
              valueListenable: selected,
              builder: (_, i, child) => choices(i),
            ),
          ),
        );
        selected.value = 1;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final faces = find.byType(M3EChip);
        final untouched = tester.widget<M3EChip>(faces.last);
        final measurements = tester.renderObjectList<_ChipMeasurements>(
          find.byType(_MeasuredChip),
        );
        for (final chip in measurements) {
          chip.transforms = 0;
        }
        await tester.pump(const Duration(milliseconds: 16));
        final transforms = measurements.fold<int>(
          0,
          (sum, chip) => sum + chip.transforms,
        );
        // Each label checks its coverage and each pill paints its part.
        // Measuring every neighbour again for every pill grows quadratically.
        expect(transforms, inInclusiveRange(1, 5 * count));
        expect(tester.widget<M3EChip>(faces.last), same(untouched));
        await tester.pumpAndSettle();
      });

      testWidgets('between lines of a wrap, and in Mornye, the chips '
          'cross-fade in place', (tester) async {
        _view(tester, _phone);
        // Narrow enough that each chip takes a line of its own.
        var pick = await pumpGroup(tester, width: 120);
        final scheme = Theme.of(
          tester.element(find.byType(Scaffold)),
        ).colorScheme;
        final chosen = scheme.secondaryContainer.toARGB32();
        expect(rectOf(tester, 1).top, greaterThan(rectOf(tester, 0).bottom));
        pick(2);
        await tester.pump();
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(fillsOf(tester, 1), isNot(contains(chosen)));
        }
        await tester.pumpAndSettle();
        expect(fillsOf(tester, 2), contains(chosen));
        expect(fillsOf(tester, 0), isNot(contains(chosen)));
        await tester.pumpWidget(const SizedBox());
        // Mornye keeps its own chips; the group stays out of them.
        pick = await pumpGroup(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
        );
        expect(find.byType(M3EChip), findsNothing);
        expect(find.byType(ExpressivePressable), findsNothing);
        pick(1);
        await tester.pumpAndSettle();
        expect(tester.binding.transientCallbackCount, 0);
      });

      testWidgets('a page left while the fill travels takes the group down '
          'cleanly', (tester) async {
        _view(tester, _phone);
        final pick = await pumpGroup(tester);
        pick(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        // Mid-travel, as when a pick is followed at once by Back.
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('a leading picture or dot and a recommended mark show and '
        'are heard', (tester) async {
      _view(tester, _phone);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(
          chip(
            leading: const AppChoiceChipDot(color: Color(0xFF00AA00)),
            recommended: true,
          ),
        ),
      );
      expect(find.byType(AppChoiceChipDot), findsOneWidget);
      expect(findByTooltip('Recommended'), findsOneWidget);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('chip'))),
        isSemantics(
          label: 'Choice',
          hint: 'Recommended',
          hasCheckedState: true,
        ),
      );
      // The mark adds no height to the chip.
      final marked = tester.getSize(find.byType(M3EChip));
      await tester.pumpWidget(_host(chip()));
      expect(tester.getSize(find.byType(M3EChip)).height, marked.height);
      handle.dispose();
    });

    testWidgets('a phone chip takes taps 48 dp tall without laying out '
        'larger, and two rows of a wrap split the gap', (tester) async {
      _view(tester, _phone);
      final taps = <int>[];
      await tester.pumpWidget(
        _host(
          Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(24),
              // Narrow enough that each chip takes a row of its own.
              child: SizedBox(
                width: 150,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < 2; i++)
                      AppChoiceChip(
                        key: ValueKey('chip $i'),
                        label: Text('Choice $i'),
                        selected: false,
                        onSelected: (_) => taps.add(i),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final first = tester.getRect(find.byKey(const ValueKey('chip 0')));
      final second = tester.getRect(find.byKey(const ValueKey('chip 1')));
      expect(first.height, 32);
      expect(second.top - first.bottom, 8);
      Future<void> tapAt(double y) async {
        await tester.tapAt(Offset(first.left + 30, y));
        await tester.pumpAndSettle();
      }

      // In the gap each chip takes the half nearer to it; below the wrap
      // its own bounds end the band.
      await tapAt(first.top + 4);
      await tapAt(first.bottom + 2);
      await tapAt(second.top - 2);
      await tapAt(second.bottom + 6);
      expect(taps, [0, 0, 1]);
    });
  });

  group('SettingsGroup rows', () {
    Widget rows({int count = 3, int? chosen, bool busy = false}) =>
        SettingsGroup(
          children: [
            for (var i = 0; i < count; i++)
              chosen == null
                  ? SettingsItem(
                      key: ValueKey('row $i'),
                      icon: Icons.tune,
                      title: 'Row $i',
                      subtitle: 'A description',
                      busy: busy && i == 0,
                      onTap: () {},
                    )
                  : SettingsItem.choice(
                      key: ValueKey('row $i'),
                      title: 'Row $i',
                      selected: chosen == i,
                      onTap: () {},
                    ),
          ],
        );

    /// The connected box around the row with [key].
    Finder box(String key) => find
        .ancestor(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(Material),
        )
        .first;

    testWidgets('a phone row box gives under a press and only that box', (
      tester,
    ) async {
      _view(tester, _phone);
      await tester.pumpWidget(_host(rows()));
      expect(tester.binding.transientCallbackCount, 0);
      final gesture = await _hold(tester, find.text('Row 1'));
      final laid = tester.renderObject<RenderBox>(box('row 1')).size.width;
      final drawn = tester.getRect(box('row 1')).width;
      // A phone-wide row gives its 12 dp, no more.
      expect(laid - drawn, closeTo(ExpressivePressable.largestTouchGive, 0.1));
      expect(_drawnScale(tester, box('row 0')), 1);
      expect(_drawnScale(tester, box('row 2')), 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_drawnScale(tester, box('row 1')), 1);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('in a scroll view a row box gives at once, and a scroll that '
        'takes the finger leaves it unpressed', (tester) async {
      _view(tester, _phone);
      await tester.pumpWidget(
        _host(
          Column(children: [rows(), const SizedBox(height: 2000)]),
          scroll: true,
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Row 1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      // Well inside the tap delay the box already gives, gently, as a
      // scroll may still take the finger: under a third of the full give.
      expect(_give(tester, box('row 1')), inInclusiveRange(0.5, 2));
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        _give(tester, box('row 1')),
        closeTo(ExpressivePressable.largestTouchGive, 0.3),
      );
      await gesture.moveBy(const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(_drawnScale(tester, box('row 1')), 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_drawnScale(tester, box('row 1')), 1);
    });

    testWidgets('a press repaints the row only: no row or page rebuilds', (
      tester,
    ) async {
      _view(tester, _phone);
      final builds = <int, int>{};
      var pageBuilds = 0;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) {
              pageBuilds++;
              return SettingsGroup(
                children: [
                  for (var i = 0; i < 40; i++)
                    SettingsItem(
                      title: 'Row $i',
                      onTap: () {},
                      trailing: Builder(
                        builder: (context) {
                          builds[i] = (builds[i] ?? 0) + 1;
                          return const SizedBox.square(dimension: 24);
                        },
                      ),
                    ),
                ],
              );
            },
          ),
          scroll: true,
        ),
      );
      final before = Map.of(builds);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Row 3')),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(pageBuilds, 1);
      expect(builds, before);
    });

    testWidgets('a choice check grows into the row picked and fades from the '
        'last, inside its 24 dp slot', (tester) async {
      _view(tester, _phone);
      await tester.pumpWidget(_host(rows(chosen: 0)));
      double opacityOf(int row) => tester
          .widget<AnimatedOpacity>(
            find.descendant(
              of: find.byKey(ValueKey('row $row')),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity;
      expect(opacityOf(0), 1);
      expect(opacityOf(1), 0);
      final slot = tester.getSize(
        find.descendant(
          of: find.byKey(const ValueKey('row 1')),
          matching: find.byType(SettingsChoiceMark),
        ),
      );
      expect(slot, const Size.square(24));
      final height = tester.getSize(find.byKey(const ValueKey('row 0'))).height;
      await tester.pumpWidget(_host(rows(chosen: 1)));
      await tester.pump(const Duration(milliseconds: 30));
      // Still growing, and drawn inside its slot.
      final check = find.descendant(
        of: find.byKey(const ValueKey('row 1')),
        matching: find.byType(AnimatedScale),
      );
      final growing = tester.getRect(
        find.byWidget(tester.widget<AnimatedScale>(check).child!),
      );
      expect(growing.width, lessThan(24));
      expect(opacityOf(1), 1);
      await tester.pumpAndSettle();
      expect(opacityOf(0), 0);
      expect(opacityOf(1), 1);
      expect(
        tester.getSize(find.byKey(const ValueKey('row 0'))).height,
        height,
      );
      expect(tester.binding.transientCallbackCount, 0);
      // Chosen is heard as before.
      final handle = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester.getSemantics(find.text('Row 1')),
        isSemantics(label: 'Row 1', isSelected: true),
      );
      expect(
        tester.getSemantics(find.text('Row 0')),
        isSemantics(label: 'Row 0', isSelected: false),
      );
      handle.dispose();
    });

    testWidgets('a busy row shows a spinner in its arrow\'s place, keeps its '
        'size and waits with taps', (tester) async {
      _view(tester, _phone);
      var taps = 0;
      Widget row(bool busy) => SettingsGroup(
        children: [
          SettingsItem(
            key: const ValueKey('row'),
            icon: Icons.download,
            title: 'Start',
            subtitle: 'Starts at once',
            busy: busy,
            onTap: () => taps++,
          ),
        ],
      );
      await tester.pumpWidget(_host(row(false)));
      final rest = tester.getSize(find.byKey(const ValueKey('row')));
      await tester.pumpWidget(_host(row(true)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AppLoadingIndicator), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('row'))), rest);
      await tester.tap(find.text('Start'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, 0);
      await tester.pumpWidget(_host(row(false)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(find.byType(AppLoadingIndicator), findsNothing);
    });

    testWidgets('a tablet row box gives too; a Mornye row keeps its old '
        'tree', (tester) async {
      for (final (name, size, theme) in [
        ('tablet', _tablet, AppTheme.dark()),
        ('Mornye', _phone, MornyeTheme.build(Brightness.dark)),
      ]) {
        _view(tester, size);
        await tester.pumpWidget(_host(rows(), theme: theme));
        expect(
          find.byType(ExpressivePressable),
          name == 'tablet' ? findsWidgets : findsNothing,
          reason: name,
        );
        // A tablet's arrow eases to a spinner, as a phone's does.
        expect(
          find.byType(AnimatedSwitcher),
          name == 'tablet' ? findsWidgets : findsNothing,
          reason: name,
        );
        await tester.pumpWidget(_host(rows(chosen: 0), theme: theme));
        // A tablet's check keeps its place and eases, as a phone's does.
        expect(
          find.byType(AnimatedOpacity),
          name == 'tablet' ? findsWidgets : findsNothing,
          reason: name,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a row outside a box, a switch row and a sheet option give '
        'under a press too', (tester) async {
      _view(tester, _phone);
      var taps = 0;
      for (final (name, row, face) in <(String, Widget, Finder Function())>[
        (
          'lone row',
          SettingsItem(title: 'Alone', onTap: () => taps++),
          () => find
              .ancestor(of: find.text('Alone'), matching: find.byType(InkWell))
              .first,
        ),
        (
          'switch row',
          SettingsGroup(
            children: [
              SettingsSwitchItem(
                title: 'Switch',
                value: false,
                onChanged: (_) => taps++,
              ),
            ],
          ),
          () => find
              .ancestor(
                of: find.text('Switch'),
                matching: find.byType(Material),
              )
              .first,
        ),
        (
          'sheet option',
          AppSheetOptions(
            children: [
              AppSheetOption(title: const Text('Option'), onTap: () => taps++),
            ],
          ),
          () => find
              .ancestor(
                of: find.text('Option'),
                matching: find.byType(Material),
              )
              .first,
        ),
        (
          'lone sheet option',
          AppSheetOption(title: const Text('Lone'), onTap: () => taps++),
          () => find
              .ancestor(of: find.text('Lone'), matching: find.byType(ListTile))
              .first,
        ),
        (
          'checkbox row',
          SettingsGroup(
            connected: true,
            children: [
              AppCheckboxListTile(
                title: const Text('Check'),
                value: false,
                onChanged: (_) => taps++,
              ),
              AppCheckboxListTile(
                title: const Text('Other'),
                value: true,
                onChanged: (_) {},
              ),
            ],
          ),
          () => find
              .ancestor(of: find.text('Check'), matching: find.byType(Material))
              .first,
        ),
        (
          'list tile row',
          SettingsGroup(
            children: [
              ListTile(title: const Text('Tile'), onTap: () => taps++),
              const ListTile(title: Text('Info')),
            ],
          ),
          () => find
              .ancestor(of: find.text('Tile'), matching: find.byType(Material))
              .first,
        ),
      ]) {
        await tester.pumpWidget(_host(row));
        final before = taps;
        final gesture = await _hold(tester, face());
        expect(_drawnScale(tester, face()), lessThan(1), reason: name);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(taps, before + 1, reason: name);
        expect(_drawnScale(tester, face()), 1, reason: name);
        expect(tester.binding.transientCallbackCount, 0, reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a list tile that does nothing stays still, and a finger on '
        'a row\'s own checkbox leaves the box to it', (tester) async {
      _view(tester, _phone);
      await tester.pumpWidget(
        _host(
          SettingsGroup(
            connected: true,
            children: [
              const ListTile(title: Text('Info')),
              AppCheckboxListTile(
                title: const Text('Check'),
                value: false,
                onChanged: (_) {},
              ),
            ],
          ),
        ),
      );
      Finder box(String text) => find
          .ancestor(of: find.text(text), matching: find.byType(Material))
          .first;
      var gesture = await _hold(tester, find.text('Info'));
      expect(_drawnScale(tester, box('Info')), 1);
      await gesture.up();
      await tester.pumpAndSettle();
      gesture = await _hold(tester, find.byType(M3ECheckbox));
      expect(_drawnScale(tester, box('Check')), 1);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('LibraryPill in a group', () {
    /// The opaque fills [finder] paints: its own (a path) and its share of
    /// the travelling one (a rounded rect).
    ({List<int> own, List<int> travelling}) fillsOf(
      WidgetTester tester,
      Finder finder,
    ) {
      final own = <int>[];
      final travelling = <int>[];
      expect(
        tester.renderObject(finder),
        paints..everything((method, arguments) {
          if (method == #drawPath || method == #drawRRect) {
            final color = (arguments[1] as Paint).color;
            if (color.a > 0) {
              (method == #drawPath ? own : travelling).add(color.toARGB32());
            }
          }
          return true;
        }),
      );
      return (own: own, travelling: travelling);
    }

    Finder pill(String label) => find.byWidgetPredicate(
      (widget) => widget is LibraryPill && widget.label == label,
    );

    testWidgets('in a wrap the pills keep to their labels and share a line', (
      tester,
    ) async {
      _view(tester, _phone);
      await tester.pumpWidget(
        _host(
          AppChoiceChipGroup(
            child: Wrap(
              children: [
                for (final (i, label) in ['Week', 'Month', 'Year'].indexed)
                  LibraryPill(
                    label: label,
                    selection: i == 0 ? 1 : 0,
                    selected: i == 0,
                    onTap: () {},
                  ),
              ],
            ),
          ),
        ),
      );
      final week = tester.getRect(pill('Week'));
      final year = tester.getRect(pill('Year'));
      expect(week.width, lessThan(120));
      expect(year.top, week.top);
    });

    testWidgets('the Albums | Singles pills pass the chosen fill along, and '
        'the new pill takes it over unseen', (tester) async {
      // The views are pills from a tablet up; a phone has a button group.
      _view(tester, _tablet);
      var selected = 0;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => Center(
              child: LibraryViewToggle(
                labels: const ['Albums', 'Singles'],
                selected: selected,
                onChanged: (index) => setState(() => selected = index),
              ),
            ),
          ),
        ),
      );
      final scheme = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).colorScheme;
      final chosen = scheme.secondaryContainer.toARGB32();
      final quiet = scheme.surfaceContainerLow.toARGB32();
      expect(fillsOf(tester, pill('Albums')).own, [chosen]);
      expect(fillsOf(tester, pill('Singles')).own, [quiet]);
      await tester.tap(find.text('Singles'));
      await tester.pump();
      var passed = false;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final albums = fillsOf(tester, pill('Albums'));
        final singles = fillsOf(tester, pill('Singles'));
        // Neither pill crossfades: the old one rests, the new one waits.
        expect(albums.own, [quiet]);
        expect(singles.own, [quiet]);
        if (singles.travelling.contains(chosen)) passed = true;
      }
      expect(passed, isTrue);
      await tester.pumpAndSettle();
      expect(selected, 1);
      final albums = fillsOf(tester, pill('Albums'));
      final singles = fillsOf(tester, pill('Singles'));
      expect(albums.own, [quiet]);
      expect(singles.own, [chosen]);
      expect([...albums.travelling, ...singles.travelling], isEmpty);
      expect(tester.binding.transientCallbackCount, 0);
      // No splash washes the arriving fill; a pill alone keeps the theme's.
      InkWell inkOf(Finder pill) => tester.widget<InkWell>(
        find.descendant(of: pill, matching: find.byType(InkWell)),
      );
      expect(inkOf(pill('Singles')).splashFactory, NoSplash.splashFactory);
      await tester.pumpWidget(
        _host(
          LibraryPill(
            label: 'Alone',
            selection: 0,
            selected: false,
            onTap: () {},
          ),
        ),
      );
      expect(inkOf(pill('Alone')).splashFactory, isNull);
    });

    Widget pages(int selected) => Center(
      child: LibraryViewToggle(
        labels: const ['One', 'Two', 'Three'],
        selected: selected,
        onChanged: (_) {},
      ),
    );

    testWidgets('an untouched pill stays built while the fill travels', (
      tester,
    ) async {
      _view(tester, _tablet);
      final theme = AppTheme.dark();
      await tester.pumpWidget(_host(pages(0), theme: theme));
      await tester.pumpWidget(_host(pages(1), theme: theme));
      await tester.pump(const Duration(milliseconds: 16));
      final last = tester.widget<Text>(find.text('Three'));
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget case Text(data: 'Three')) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(builds, 0);
      expect(tester.widget<Text>(find.text('Three')), same(last));
      await tester.pumpAndSettle();
    });

    testWidgets('a swipe leaves other labels in place with the latest tap', (
      tester,
    ) async {
      _view(tester, _phone);
      var picked = -1;
      Future<void> show(int step, {String last = 'C'}) => tester.pumpWidget(
        _host(
          AppChoiceChipGroup(
            child: Row(
              children: [
                for (final (i, label) in ['A', 'B', last].indexed)
                  LibraryPill(
                    label: label,
                    selection: (1 - (i - step / 10).abs()).clamp(0.0, 1.0),
                    selected: i == (step / 10).round(),
                    onTap: () => picked = step,
                  ),
              ],
            ),
          ),
        ),
      );

      await show(0);
      final untouched = tester.widget<Text>(find.text('C'));
      for (var step = 1; step <= 10; step++) {
        await show(step);
        expect(tester.widget<Text>(find.text('C')), same(untouched));
      }
      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(picked, 10);
      await show(10, last: 'D');
      expect(find.text('D'), findsOneWidget);
    });

    testWidgets('reducing motion stops a travelling choice on its target', (
      tester,
    ) async {
      _view(tester, _tablet);
      final theme = AppTheme.dark();
      await tester.pumpWidget(_host(pages(0), theme: theme));
      await tester.pumpWidget(_host(pages(1), theme: theme));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpWidget(
        _host(pages(1), theme: theme, reduceMotion: true),
      );
      final scheme = Theme.of(tester.element(pill('Two'))).colorScheme;
      expect(fillsOf(tester, pill('One')).travelling, isEmpty);
      expect(fillsOf(tester, pill('Two')).travelling, isEmpty);
      expect(fillsOf(tester, pill('Two')).own, [
        scheme.secondaryContainer.toARGB32(),
      ]);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('pills that follow a swipe keep following it', (tester) async {
      _view(tester, _phone);
      Future<void> pumpAt(double page) => tester.pumpWidget(
        _host(
          Center(
            child: AppChoiceChipGroup(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, label) in ['One', 'Two'].indexed)
                    LibraryPill(
                      label: label,
                      selection: (1 - (page - index).abs()).clamp(0.0, 1.0),
                      selected: page.round() == index,
                      onTap: () {},
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await pumpAt(0);
      final chosen = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).colorScheme.secondaryContainer.toARGB32();
      // The swipe passes the middle and settles; nothing travels.
      for (var step = 1; step <= 10; step++) {
        await pumpAt(step / 10);
        await tester.pump();
        expect(fillsOf(tester, pill('One')).travelling, isEmpty);
        expect(fillsOf(tester, pill('Two')).travelling, isEmpty);
      }
      expect(fillsOf(tester, pill('Two')).own, [chosen]);
    });
  });

  group('SettingsChoiceChip', () {
    for (final mornye in [false, true]) {
      testWidgets('choices side by side share one height, and a wrapped '
          'label keeps its icon (Mornye: $mornye)', (tester) async {
        _view(tester, _phone);
        await tester.pumpWidget(
          _host(
            Center(
              child: SizedBox(
                width: 340,
                child: SettingsChoiceGrid(
                  children: [
                    for (final (i, label) in [
                      'A rather long choice (Provider)',
                      'Short',
                      'Last',
                    ].indexed)
                      SettingsChoiceChip(
                        key: ValueKey('chip $i'),
                        icon: Icons.extension,
                        label: label,
                        isSelected: i == 1,
                        onTap: () {},
                      ),
                  ],
                ),
              ),
            ),
            theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          ),
        );
        await tester.pumpAndSettle();
        Rect chip(int i) => tester.getRect(find.byKey(ValueKey('chip $i')));
        expect(chip(0).height, greaterThan(chip(2).height));
        expect(chip(1).height, chip(0).height);
        expect(chip(2).width, chip(0).width);
        final long = find.text('A rather long choice (Provider)');
        final icon = tester.getRect(find.byType(AppIcon).first);
        expect(tester.getRect(long).left - icon.right, lessThan(12));
        // Icon and label sit centred together.
        expect(
          (icon.left + tester.getRect(long).right) / 2,
          closeTo(chip(0).center.dx, 1),
        );
        expect(tester.takeException(), isNull);
      });
    }

    Widget grid(int chosen) => SettingsChoiceGrid(
      children: [
        for (var i = 0; i < 3; i++)
          SettingsChoiceChip(
            key: ValueKey('chip $i'),
            label: 'Option $i',
            isSelected: chosen == i,
            onTap: () {},
          ),
      ],
    );

    Color? fill(WidgetTester tester, int i) => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byKey(ValueKey('chip $i')),
                matching: find.byType(Material),
              )
              .last,
        )
        .color;

    testWidgets('a phone choice moves: the old fill fades as the new one '
        'comes, and a press gives', (tester) async {
      _view(tester, _phone);
      await tester.pumpWidget(_host(grid(0)));
      final scheme = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).colorScheme;
      expect(fill(tester, 0), scheme.primaryContainer);
      expect(fill(tester, 1), scheme.surfaceContainerHigh);
      await tester.pumpWidget(_host(grid(1)));
      await tester.pump(const Duration(milliseconds: 16));
      for (final i in [0, 1]) {
        expect(fill(tester, i), isNot(scheme.primaryContainer), reason: '$i');
        expect(fill(tester, i), isNot(scheme.surfaceContainerHigh));
      }
      await tester.pumpAndSettle();
      expect(fill(tester, 0), scheme.surfaceContainerHigh);
      expect(fill(tester, 1), scheme.primaryContainer);
      final gesture = await _hold(tester, find.text('Option 2'));
      final face = find
          .descendant(
            of: find.byKey(const ValueKey('chip 2')),
            matching: find.byType(Material),
          )
          .last;
      expect(_drawnScale(tester, face), lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_drawnScale(tester, face), 1);
    });

    testWidgets('a tablet and a computer choice ease and give too; Mornye '
        'and TV change at once, as before', (tester) async {
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        debugAndroidTvOverride = null;
      });
      for (final (name, size, theme, desktop, tv) in [
        ('tablet', _tablet, AppTheme.dark(), false, false),
        ('computer', const Size(1280, 800), AppTheme.dark(), true, false),
        ('Mornye', _phone, MornyeTheme.build(Brightness.dark), false, false),
        ('TV', const Size(1280, 720), AppTheme.dark(), false, true),
      ]) {
        debugDesktopPlatformOverride = desktop;
        debugAndroidTvOverride = tv;
        _view(tester, size);
        await tester.pumpWidget(_host(grid(0), theme: theme));
        await tester.pumpWidget(_host(grid(1), theme: theme));
        await tester.pump(const Duration(milliseconds: 16));
        final refreshed = name == 'tablet' || name == 'computer';
        final chosen = fill(tester, 1);
        await tester.pumpAndSettle();
        expect(chosen == fill(tester, 1), !refreshed, reason: name);
        expect(
          find.byType(ExpressivePressable),
          refreshed ? findsWidgets : findsNothing,
          reason: name,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('TrackCard', () {
    Widget card({VoidCallback? onTap, VoidCallback? onMore}) => TrackCard(
      key: const ValueKey('card'),
      leading: const SizedBox.square(dimension: 48),
      title: 'A song',
      subtitle: const Text('An artist'),
      trailing: onMore == null
          ? null
          : IconButton(
              key: const ValueKey('more'),
              icon: const Icon(Icons.more_vert),
              onPressed: onMore,
            ),
      onTap: onTap,
    );

    Finder face() => find
        .descendant(
          of: find.byKey(const ValueKey('card')),
          matching: find.byType(InkWell),
        )
        .first;

    testWidgets('a phone row gives under a press, a press on its own button '
        'leaves it still, and nothing ticks at rest', (tester) async {
      _view(tester, _phone);
      var taps = 0;
      await tester.pumpWidget(
        _host(card(onTap: () => taps++, onMore: () {}), scroll: true),
      );
      expect(tester.binding.transientCallbackCount, 0);
      var gesture = await _hold(tester, find.text('A song'));
      final laid = tester.renderObject<RenderBox>(face()).size.width;
      expect(
        laid - tester.getRect(face()).width,
        closeTo(_fingerGive(tester, face()), 0.1),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(_drawnScale(tester, face()), 1);
      expect(tester.binding.transientCallbackCount, 0);
      gesture = await _hold(tester, find.byKey(const ValueKey('more')));
      expect(_drawnScale(tester, face()), 1);
      await gesture.up();
      await tester.pumpAndSettle();
      // In its scroll view the row gives at once, inside the tap delay.
      gesture = await tester.startGesture(
        tester.getCenter(find.text('A song')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(_give(tester, face()), inInclusiveRange(0.5, 2));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a tablet row gives too; a Mornye row keeps its old tree', (
      tester,
    ) async {
      for (final (name, size, theme) in [
        ('tablet', _tablet, AppTheme.dark()),
        ('Mornye', _phone, MornyeTheme.build(Brightness.dark)),
      ]) {
        _view(tester, size);
        await tester.pumpWidget(_host(card(onTap: () {}), theme: theme));
        expect(
          find.byType(ExpressivePressable),
          name == 'tablet' ? findsOneWidget : findsNothing,
          reason: name,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('AppIconButton', () {
    Widget heart(bool loved) => Center(
      child: AppIconButton(
        icon: const Icon(Icons.favorite_border),
        selectedIcon: const Icon(Icons.favorite),
        isSelected: loved,
        selectedSwap: GlyphSwapKind.love,
        tooltip: 'Love',
        onPressed: () {},
      ),
    );

    int glyphs(WidgetTester tester) => find
        .descendant(of: find.byType(GlyphSwap), matching: find.byType(Icon))
        .evaluate()
        .length;

    testWidgets('a phone button swaps its glyph on a spring, and at once with '
        'reduced motion', (tester) async {
      _view(tester, _phone);
      for (final reduced in [false, true]) {
        await tester.pumpWidget(_host(heart(false), reduceMotion: reduced));
        expect(glyphs(tester), 1);
        await tester.pumpWidget(_host(heart(true), reduceMotion: reduced));
        await tester.pump(const Duration(milliseconds: 16));
        // Both glyphs show while the swap runs; reduced motion has one.
        expect(glyphs(tester), reduced ? 1 : 2, reason: '$reduced');
        await tester.pumpAndSettle();
        expect(glyphs(tester), 1, reason: '$reduced');
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a tablet and a computer button swap too; Mornye and TV '
        'keep their old tree', (tester) async {
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        debugAndroidTvOverride = null;
      });
      for (final (name, size, theme, desktop, tv) in [
        ('tablet', _tablet, AppTheme.dark(), false, false),
        ('computer', const Size(1280, 800), AppTheme.dark(), true, false),
        ('Mornye', _phone, MornyeTheme.build(Brightness.dark), false, false),
        ('TV', const Size(1280, 720), AppTheme.dark(), false, true),
      ]) {
        debugDesktopPlatformOverride = desktop;
        debugAndroidTvOverride = tv;
        _view(tester, size);
        await tester.pumpWidget(_host(heart(false), theme: theme));
        await tester.pumpWidget(_host(heart(true), theme: theme));
        final refreshed = name == 'tablet' || name == 'computer';
        expect(
          find.byType(GlyphSwap),
          refreshed ? findsOneWidget : findsNothing,
          reason: name,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a dense phone button gives under the finger like the bar, '
        'a disabled one stays, and Mornye keeps the plain button', (
      tester,
    ) async {
      _view(tester, _phone);
      Widget dense({VoidCallback? onPressed}) => Center(
        child: AppIconButton(
          icon: const Icon(Icons.more_vert),
          tooltip: 'More',
          padding: EdgeInsets.zero,
          onPressed: onPressed,
        ),
      );
      final button = find.byType(IconButton);
      var taps = 0;
      await tester.pumpWidget(_host(dense(onPressed: () => taps++)));
      final gesture = await _hold(tester, button);
      expect(_drawnScale(tester, button), closeTo(0.9, 0.002));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(_drawnScale(tester, button), 1);

      await tester.pumpWidget(_host(dense()));
      final still = await _hold(tester, button);
      expect(_drawnScale(tester, button), 1);
      await still.up();
      await tester.pumpAndSettle();

      // A fresh app, so the theme does not ease over from the last one.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _host(
          dense(onPressed: () {}),
          theme: MornyeTheme.build(Brightness.dark),
        ),
      );
      expect(
        find.ancestor(of: button, matching: find.byType(ExpressivePressable)),
        findsNothing,
      );
    });
  });

  group('rows and buttons that kept only their ink', () {
    testWidgets('a custom row in a connected run presses its box at once, '
        'not when the finger is on its own button', (tester) async {
      _view(tester, _phone);
      var taps = 0;
      var buttonTaps = 0;
      Widget row(int index) => ConnectedGroupRow(
        index: index,
        count: 3,
        pressable: true,
        child: InkWell(
          key: ValueKey('row $index'),
          onTap: () => taps++,
          child: SizedBox(
            height: 64,
            child: Row(
              children: [
                const Expanded(child: Text('Song')),
                AppIconButton(
                  icon: const Icon(Icons.more_vert),
                  tooltip: 'More $index',
                  padding: EdgeInsets.zero,
                  onPressed: () => buttonTaps++,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        _host(Column(children: [for (var i = 0; i < 3; i++) row(i)])),
      );
      Finder box(int index) => find
          .ancestor(
            of: find.byKey(ValueKey('row $index')),
            matching: find.byType(Material),
          )
          .first;
      final gesture = await _hold(tester, find.byKey(const ValueKey('row 1')));
      final laid = tester.renderObject<RenderBox>(box(1)).size.width;
      expect(
        laid - tester.getRect(box(1)).width,
        closeTo(ExpressivePressable.largestTouchGive, 0.1),
      );
      expect(_drawnScale(tester, box(0)), 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);

      final onButton = await _hold(tester, find.byTooltip('More 1'));
      expect(_drawnScale(tester, box(1)), 1);
      expect(
        _drawnScale(tester, find.byTooltip('More 1')),
        closeTo(0.9, 0.002),
      );
      await onButton.up();
      await tester.pumpAndSettle();
      expect((taps, buttonTaps), (1, 1));
    });

    testWidgets('a phone button gives by its size past its corners', (
      tester,
    ) async {
      _view(tester, _phone);
      var taps = 0;
      await tester.pumpWidget(
        _host(
          Center(
            child: ExpressiveButton(
              onPressed: () => taps++,
              child: const Text('Download'),
            ),
          ),
        ),
      );
      final face = find.byType(FilledButton);
      final gesture = await _hold(tester, face);
      expect(_give(tester, face), closeTo(_fingerGive(tester, face), 0.1));
      expect(_give(tester, face), greaterThan(6.5));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(_give(tester, face), 0);
    });
  });

  group('showAppChoiceSheet', () {
    Future<List<int>> open(
      WidgetTester tester, {
      Size size = _phone,
      bool reduceMotion = false,
    }) async {
      _view(tester, size);
      final picked = <int>[];
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppChoiceSheet<int>(
                context: context,
                title: 'Pick',
                selected: 0,
                choices: [
                  for (var i = 0; i < 3; i++)
                    AppChoice(i, Icons.tune, 'Choice $i'),
                ],
                onSelected: picked.add,
              ),
              child: const Text('Open'),
            ),
          ),
          reduceMotion: reduceMotion,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      return picked;
    }

    double markOpacity(WidgetTester tester, String title) => tester
        .widget<AnimatedOpacity>(
          find.descendant(
            of: find.ancestor(
              of: find.text(title),
              matching: find.byType(ListTile),
            ),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;

    testWidgets('a phone or tablet pick moves the check, then closes one '
        'beat later and ignores taps meanwhile', (tester) async {
      for (final size in [_phone, _tablet]) {
        final picked = await open(tester, size: size);
        expect(markOpacity(tester, 'Choice 0'), 1, reason: '$size');
        expect(markOpacity(tester, 'Choice 1'), 0, reason: '$size');
        await tester.tap(find.text('Choice 1'));
        await tester.pump(const Duration(milliseconds: 16));
        // The check has moved and the sheet is still up.
        expect(markOpacity(tester, 'Choice 0'), 0, reason: '$size');
        expect(markOpacity(tester, 'Choice 1'), 1, reason: '$size');
        expect(picked, isEmpty, reason: '$size');
        await tester.tap(find.text('Choice 2'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(picked, [1], reason: '$size');
        expect(find.text('Choice 1'), findsNothing, reason: '$size');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('reduced motion picks and closes at once', (tester) async {
      for (final size in [_phone, _tablet]) {
        final picked = await open(tester, size: size, reduceMotion: true);
        await tester.tap(find.text('Choice 2'));
        await tester.pump();
        expect(picked, [2], reason: '$size');
        await tester.pumpAndSettle();
        expect(find.text('Choice 2'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('sheet resize', () {
    late StateSetter setBody;
    var tall = false;
    double? bodyHeight;

    Future<void> open(
      WidgetTester tester, {
      Size size = _phone,
      ThemeData? theme,
      bool reduceMotion = false,
      bool settle = true,
    }) async {
      _view(tester, size);
      tall = false;
      bodyHeight = null;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppBottomSheet<void>(
                context: context,
                title: 'Sheet',
                builder: (_) => StatefulBuilder(
                  builder: (context, setState) {
                    setBody = setState;
                    return SizedBox(
                      key: const ValueKey('body'),
                      height: bodyHeight ?? (tall ? 400 : 100),
                    );
                  },
                ),
              ),
              child: const Text('Open'),
            ),
          ),
          theme: theme,
          reduceMotion: reduceMotion,
        ),
      );
      await tester.tap(find.text('Open'));
      if (settle) await tester.pumpAndSettle();
    }

    double height(WidgetTester tester) =>
        tester.getSize(find.byType(BottomSheet)).height;

    /// The height the sheet's content lays out at.
    double content(WidgetTester tester) =>
        tester.getSize(find.byType(AppBottomSheet)).height;

    testWidgets('a risen sheet eases to its content\'s new height both ways, '
        'and nothing ticks at rest', (tester) async {
      for (final size in [_phone, _tablet]) {
        await open(tester, size: size);
        final short = height(tester);
        setBody(() => tall = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final rising = height(tester);
        expect(rising, greaterThan(short + 10), reason: '$size');
        expect(rising, lessThan(short + 290), reason: '$size');
        await tester.pumpAndSettle();
        expect(height(tester), closeTo(short + 300, 0.5), reason: '$size');
        expect(tester.binding.transientCallbackCount, 0, reason: '$size');
        setBody(() => tall = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(height(tester), greaterThan(short + 10), reason: '$size');
        await tester.pumpAndSettle();
        expect(height(tester), closeTo(short, 0.5), reason: '$size');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('reduced motion, and a change while the sheet still rises, '
        'take the new height at once', (tester) async {
      await open(tester, reduceMotion: true);
      final short = height(tester);
      setBody(() => tall = true);
      await tester.pump();
      expect(height(tester), closeTo(short + 300, 0.5));
      await tester.pumpWidget(const SizedBox());

      await open(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final before = content(tester);
      setBody(() => tall = true);
      await tester.pump();
      expect(content(tester), closeTo(before + 300, 0.5));
      expect(height(tester), content(tester));
      await tester.pumpAndSettle();

      // A keyboard lifts the sheet with it, frame by frame.
      for (final inset in [80.0, 160.0, 240.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(const Duration(milliseconds: 16));
        expect(height(tester), content(tester), reason: '$inset');
      }
      await tester.pumpAndSettle();
      final lifted = height(tester);
      setBody(() => tall = false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(height(tester), greaterThan(content(tester) + 10));
      await tester.pumpAndSettle();
      expect(height(tester), closeTo(lifted - 300, 0.5));
    });

    testWidgets('a sheet that drags its own height is never trailed', (
      tester,
    ) async {
      _view(tester, _phone);
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppChoiceSheet<int>(
                context: context,
                title: 'Pick',
                selected: 0,
                choices: [
                  for (var i = 0; i < 20; i++)
                    AppChoice(i, Icons.tune, 'Choice $i'),
                ],
                onSelected: (_) {},
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final own = find.byType(AppScrollableSheet);
      final start = height(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Choice 1')),
      );
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 16));
        expect(height(tester), tester.getSize(own).height, reason: 'step $i');
      }
      expect(height(tester), lessThan(start - 40));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('content that moves by itself is followed, and a later change '
        'eases again', (tester) async {
      await open(tester);
      final short = height(tester);
      for (var i = 1; i <= 40; i++) {
        setBody(() => bodyHeight = 100 + i * 5);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(height(tester), closeTo(content(tester), 6));
      await tester.pumpAndSettle();
      expect(height(tester), closeTo(short + 200, 0.5));
      setBody(() => bodyHeight = 400);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(height(tester), lessThan(content(tester) - 10));
      await tester.pumpAndSettle();
      expect(height(tester), closeTo(short + 300, 0.5));
    });

    testWidgets('a Mornye sheet eases as well; on TV it changes at once', (
      tester,
    ) async {
      addTearDown(() => debugAndroidTvOverride = null);
      for (final (name, size, theme, tv) in [
        ('Mornye', _phone, MornyeTheme.build(Brightness.dark), false),
        ('TV', const Size(1280, 720), AppTheme.dark(), true),
      ]) {
        debugAndroidTvOverride = tv;
        await open(tester, size: size, theme: theme);
        final short = height(tester);
        setBody(() => tall = true);
        await tester.pump();
        if (!tv) {
          await tester.pump(const Duration(milliseconds: 60));
          expect(height(tester), lessThan(short + 290), reason: name);
          await tester.pumpAndSettle();
        }
        expect(height(tester), closeTo(short + 300, 0.5), reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('SettingsSegmentedChoice', () {
    const numbers = ['0.5x', '0.75x', '1x', '1.25x', '1.5x'];
    const words = ['Little', 'Medium', 'Lengthy'];

    Future<void> pump(
      WidgetTester tester,
      List<String> labels, {
      required double width,
      int selected = 0,
      bool reduceMotion = false,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: SettingsSegmentedChoice<int>(
                    selected: selected,
                    onChanged: (_) {},
                    options: [
                      for (final (index, label) in labels.indexed)
                        SettingsSegmentOption(value: index, label: label),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// Every label's drawn rect lies inside what clips it, on one line.
    void expectWhole(WidgetTester tester, List<String> labels, String why) {
      for (final label in labels) {
        // The first is drawn; the group keeps an unseen copy to measure.
        final text = find.text(label).first;
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.didExceedMaxLines, isFalse, reason: '$why $label');
        final drawn = tester.getRect(text);
        final clip = tester.getRect(
          find.ancestor(of: text, matching: find.byType(InkWell)).first,
        );
        expect(
          drawn.left >= clip.left - 0.01 && drawn.right <= clip.right + 0.01,
          isTrue,
          reason: '$why $label $drawn in $clip',
        );
      }
    }

    double widthOf(WidgetTester tester, String label) => tester
        .getSize(
          find
              .ancestor(
                of: find.text(label).first,
                matching: find.byType(InkWell),
              )
              .first,
        )
        .width;

    testWidgets('five numbers and three words keep every character at '
        '277 dp and in a narrow row', (tester) async {
      _view(tester, _phone);
      for (final reduceMotion in [false, true]) {
        for (final width in [277.0, 230.0, 173.0]) {
          for (final labels in [numbers, words]) {
            await pump(
              tester,
              labels,
              width: width,
              reduceMotion: reduceMotion,
            );
            expectWhole(tester, labels, '$width $reduceMotion');
          }
        }
      }
    });

    testWidgets('a chosen segment keeps its width', (tester) async {
      _view(tester, _phone);
      for (final width in [277.0, 230.0]) {
        await pump(tester, numbers, width: width);
        final before = [for (final label in numbers) widthOf(tester, label)];
        await pump(tester, numbers, width: width, selected: 3);
        final after = [for (final label in numbers) widthOf(tester, label)];
        expect(after, before, reason: '$width');
      }
    });

    testWidgets('on a tablet a row keeps its text to a reading measure and a '
        'choice to a drawing\'s width, centred; a phone row spans the width', (
      tester,
    ) async {
      final note = List.filled(12, 'A long note that runs on').join(' ');
      for (final (size, wide) in [
        (const Size(1280, 800), true),
        (_phone, false),
      ]) {
        _view(tester, size);
        await tester.pumpWidget(
          _host(
            Column(
              children: [
                SettingsSwitchItem(
                  title: 'Pause when muted',
                  subtitle: note,
                  value: true,
                  onChanged: (_) {},
                ),
                SettingsSegmentedChoice<int>(
                  key: const ValueKey('choice'),
                  selected: 0,
                  onChanged: (_) {},
                  options: const [
                    SettingsSegmentOption(value: 0, label: 'Short'),
                    SettingsSegmentOption(value: 1, label: 'Long'),
                  ],
                ),
              ],
            ),
            scroll: true,
          ),
        );
        await tester.pumpAndSettle();
        final row = tester.getRect(find.byType(SettingsSwitchItem));
        final text = tester.getRect(find.text(note));
        final toggle = tester.getRect(find.byType(AppSwitch));
        final choice = tester.getRect(find.byKey(const ValueKey('choice')));
        final segments = tester.getRect(find.byType(M3EButtonGroup).first);
        if (wide) {
          expect(text.width, lessThanOrEqualTo(560));
          // A wider row than the cap centres the choice, as its drawings.
          expect(choice.width, greaterThan(settingsDrawingMaxWidth));
          expect(segments.width, settingsDrawingMaxWidth);
          expect(segments.center.dx, moreOrLessEquals(choice.center.dx));
        } else {
          expect(text.width, greaterThan(row.width / 2));
          expect(segments.width, choice.width);
        }
        // The switch stays at the row's end either way.
        expect(row.right - toggle.right, lessThan(32), reason: '$size');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('an unselected segment stands out from the group behind it', (
      tester,
    ) async {
      _view(tester, _phone);
      for (final theme in [AppTheme.dark(), AppTheme.light()]) {
        late Color group;
        await tester.pumpWidget(
          _host(
            Builder(
              builder: (context) {
                group = settingsGroupColor(context);
                return SettingsGroup(
                  children: [
                    SettingsSegmentedChoice<int>(
                      selected: 1,
                      onChanged: (_) {},
                      options: const [
                        SettingsSegmentOption(value: 0, label: 'First'),
                        SettingsSegmentOption(value: 1, label: 'Second'),
                      ],
                    ),
                  ],
                );
              },
            ),
            theme: theme,
          ),
        );
        await tester.pumpAndSettle();
        final decoration = tester
            .widget<M3EButtonGroup>(find.byType(M3EButtonGroup))
            .decoration;
        final fill =
            decoration?.backgroundColor?.resolve({}) ??
            theme.colorScheme.surfaceContainer;
        // The choice chips on the same pages use this tier too.
        expect(fill, theme.colorScheme.surfaceContainerHigh);
        final lighter = math.max(
          fill.computeLuminance(),
          group.computeLuminance(),
        );
        final darker = math.min(
          fill.computeLuminance(),
          group.computeLuminance(),
        );
        expect(
          (lighter + 0.05) / (darker + 0.05),
          greaterThan(1.05),
          reason: '${theme.brightness}',
        );
      }
    });

    testWidgets('labels that fit as they are keep the equal row', (
      tester,
    ) async {
      _view(tester, _phone);
      await pump(tester, const ['Short', 'Long'], width: 360);
      expect(widthOf(tester, 'Short'), widthOf(tester, 'Long'));
      expect(_drawnScale(tester, find.text('Short').first), 1);
      expect(
        tester.getTopLeft(find.text('Short').first).dy,
        tester.getTopLeft(find.text('Long').first).dy,
      );
    });
  });
}
