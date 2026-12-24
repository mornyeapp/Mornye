import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout;
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, debugDisableShadows;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart' show debugAndroidTvOverride;
import 'package:mornye/widgets/reorder_lift.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/settings_group.dart';

const _scale = 2.0;
const _app = Key('app');
const _count = 6;

class _Frame {
  _Frame(this.bytes, this.width);

  final ByteData bytes;
  final int width;

  Color at(double x, double y) {
    final i = ((y * _scale).round() * width + (x * _scale).round()) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  static bool near(Color a, Color b, [int tolerance = 6]) =>
      ((a.r - b.r) * 255).abs() <= tolerance &&
      ((a.g - b.g) * 255).abs() <= tolerance &&
      ((a.b - b.b) * 255).abs() <= tolerance;

  /// The painted width of [fill] along row [y].
  double span(double y, Color fill, [int tolerance = 6]) {
    double? left;
    double? right;
    for (var x = 0.0; x < width / _scale; x += 1 / _scale) {
      if (!near(at(x, y), fill, tolerance)) continue;
      left ??= x;
      right = x + 1 / _scale;
    }
    return left == null ? 0 : right! - left;
  }
}

Future<_Frame> _frame(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_app));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _scale);
    final data = await image.toByteData();
    final frame = _Frame(data!, image.width);
    image.dispose();
    return frame;
  }))!;
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

List<String> _haptics(WidgetTester tester) {
  final played = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        played.add(call.arguments as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return played;
}

Key _row(int index) => ValueKey('row-$index');

/// A connected list of filled rows that reorders through the shared proxy,
/// as the app's playlist, priority and Home layout lists do. The rows are
/// primary unless [groupFill], so a shadow is never taken for a row.
Future<void> _host(
  WidgetTester tester, {
  bool mornye = false,
  bool dark = false,
  bool groupFill = false,
  bool reducedMotion = false,
  bool handles = false,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final order = [for (var i = 0; i < _count; i++) i];
  await tester.pumpWidget(
    RepaintBoundary(
      key: _app,
      child: MaterialApp(
        theme: mornye
            ? MornyeTheme.build(Brightness.light)
            : dark
            ? AppTheme.dark()
            : AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reducedMotion),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: SizedBox(height: 120)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverReorderableList(
                    proxyDecorator: ScaledDragProxy.plain,
                    onReorderStart: reorderPickUpTick(context),
                    itemCount: order.length,
                    onReorderItem: (from, to) =>
                        setState(() => order.insert(to, order.removeAt(from))),
                    itemBuilder: (context, index) {
                      final row = Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: groupFill
                                ? settingsGroupColor(context)
                                : Theme.of(context).colorScheme.primary,
                            borderRadius: connectedRowRadius(
                              context,
                              first: index == 0,
                              last: index == order.length - 1,
                            ),
                          ),
                          child: SizedBox(
                            height: 56,
                            child: Center(child: Text('Row ${order[index]}')),
                          ),
                        ),
                      );
                      return handles
                          ? ReorderableDragStartListener(
                              key: _row(order[index]),
                              index: index,
                              child: row,
                            )
                          : ReorderableDelayedDragStartListener(
                              key: _row(order[index]),
                              index: index,
                              child: row,
                            );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Paints real shadows for the rest of the test.
void _realShadows() {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
}

double _light(Color c) => (c.r + c.g + c.b) / 3 * 255;

/// The dragged row as painted: its width along its middle, whether the
/// corner of the row at [grown] size is rounded off, and how much darker
/// than [rest] the list is just under it. A grown row is fully lifted, so it
/// wears the pressed tone.
Future<(double, bool, double)> _lifted(
  WidgetTester tester,
  Rect row, {
  double grown = 1,
  _Frame? rest,
  int tolerance = 6,
}) async {
  final frame = await _frame(tester);
  final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
  final fill = grown > 1
      ? Color.alphaBlend(
          scheme.onSurface.withValues(alpha: ReorderLift.tone),
          scheme.primary,
        )
      : scheme.primary;
  final width = frame.span(row.center.dy, fill, tolerance);
  // A mid-list row's corner is 4 dp, so 1.5 dp in from it is fill.
  final drawn = Rect.fromCenter(
    center: row.center,
    width: row.width * grown,
    height: row.height * grown,
  );
  final corner = !_Frame.near(
    frame.at(drawn.left + 1.5, drawn.top + 1.5),
    fill,
  );
  final under = Offset(row.center.dx, drawn.bottom + 3);
  final shade = rest == null
      ? 0.0
      : _light(rest.at(under.dx, under.dy)) -
            _light(frame.at(under.dx, under.dy));
  return (width, corner, shade);
}

void main() {
  testWidgets('a held row lifts off the list, stays lifted while held and '
      'settles on its slot', (tester) async {
    _realShadows();
    final played = _haptics(tester);
    await _host(tester);
    final rest = tester.getRect(find.byKey(_row(2)));
    final restFrame = await _frame(tester);
    final (restWidth, restCorner, _) = await _lifted(tester, rest);
    expect(restCorner, isFalse);

    final gesture = await tester.startGesture(rest.center);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    expect(played, ['HapticFeedbackType.selectionClick']);
    await _frames(tester, 3);
    // Partway up, the tone is partway too.
    final (early, _, _) = await _lifted(tester, rest, tolerance: 12);
    expect(early, inExclusiveRange(restWidth, restWidth * 1.03 + 1));

    await _frames(tester, 30);
    var (width, corner, shade) = await _lifted(
      tester,
      rest,
      grown: 1.03,
      rest: restFrame,
    );
    expect(width, closeTo(restWidth * 1.03, 1.5));
    expect(corner, isTrue);
    expect(shade, greaterThan(4));

    // Held still for a long while, it keeps its lift.
    await _frames(tester, 60);
    (width, corner, shade) = await _lifted(
      tester,
      rest,
      grown: 1.03,
      rest: restFrame,
    );
    expect(width, closeTo(restWidth * 1.03, 1.5));
    expect(corner, isTrue);
    expect(shade, greaterThan(4));

    await gesture.up();
    await tester.pumpAndSettle();
    (width, corner, shade) = await _lifted(tester, rest, rest: restFrame);
    expect(width, restWidth);
    expect(corner, isFalse);
    expect(shade, 0);
    expect(played, hasLength(1));
  });

  testWidgets('a mouse drag by the handle lifts the row too', (tester) async {
    await _host(tester, handles: true);
    final rest = tester.getRect(find.byKey(_row(2)));
    final (restWidth, _, _) = await _lifted(tester, rest);
    final gesture = await tester.startGesture(
      rest.center,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 6));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, -6));
    await _frames(tester, 30);
    final (width, corner, _) = await _lifted(tester, rest, grown: 1.03);
    expect(width, closeTo(restWidth * 1.03, 1.5));
    expect(corner, isTrue);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion lifts the row at once', (tester) async {
    await _host(tester, reducedMotion: true);
    final rest = tester.getRect(find.byKey(_row(2)));
    final (restWidth, _, _) = await _lifted(tester, rest);
    final gesture = await tester.startGesture(rest.center);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 16));
    final (width, corner, _) = await _lifted(tester, rest, grown: 1.03);
    expect(width, closeTo(restWidth * 1.03, 1.5));
    expect(corner, isTrue);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('on a dark page the held row takes a lighter tone', (
    tester,
  ) async {
    _realShadows();
    await _host(tester, dark: true, groupFill: true);
    final rest = tester.getRect(find.byKey(_row(2)));
    final spot = Offset(rest.left + 24, rest.center.dy);
    final before = await _frame(tester);
    final gesture = await tester.startGesture(rest.center);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await _frames(tester, 30);
    final held = await _frame(tester);
    final lighter =
        _light(held.at(spot.dx, spot.dy)) - _light(before.at(spot.dx, spot.dy));
    expect(lighter, greaterThan(10));
    await gesture.up();
    await tester.pumpAndSettle();
    final after = await _frame(tester);
    expect(after.at(spot.dx, spot.dy), before.at(spot.dx, spot.dy));
  });

  Future<void> expectUnchanged(
    WidgetTester tester, {
    bool mornye = false,
  }) async {
    _realShadows();
    final played = _haptics(tester);
    await _host(tester, mornye: mornye);
    final rest = tester.getRect(find.byKey(_row(2)));
    final before = await _frame(tester);
    final gesture = await tester.startGesture(rest.center);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await _frames(tester, 30);
    final held = await _frame(tester);
    for (var x = 0.0; x < 392; x += 1) {
      for (final y in [rest.top + 1, rest.center.dy, rest.bottom + 4]) {
        expect(held.at(x, y), before.at(x, y), reason: 'at $x, $y');
      }
    }
    expect(played, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('Mornye drags the row as it is, without a tick', (tester) async {
    await expectUnchanged(tester, mornye: true);
  });

  testWidgets('TV drags the row as it is, without a tick', (tester) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    await expectUnchanged(tester);
  });
}
