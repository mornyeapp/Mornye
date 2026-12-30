import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart' show debugAndroidTvOverride;
import 'package:mornye/widgets/player_queue_dismissible.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/swipe_delete_dismissible.dart';
import 'package:mornye/widgets/swipe_glyph.dart';

const _scale = 2.0;
const _app = Key('app');
const _row = Key('row');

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

  static double distance(Color a, Color b) =>
      ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs()) * 255;

  /// The painted height of whatever stands out from [fill] in [window].
  double ink(Rect window, Color fill) {
    double? top;
    double? bottom;
    for (var y = window.top; y < window.bottom; y += 1 / _scale) {
      for (var x = window.left; x < window.right; x += 1 / _scale) {
        if (distance(at(x, y), fill) < 90) continue;
        top ??= y;
        bottom = y + 1 / _scale;
        break;
      }
    }
    return top == null ? 0 : bottom! - top;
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

enum _Kind { delete, queue, playNext }

Future<void> _host(
  WidgetTester tester,
  _Kind kind, {
  bool mornye = false,
  bool reducedMotion = false,
  bool enabled = true,
  VoidCallback? onRemove,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  const row = SizedBox(
    key: _row,
    width: double.infinity,
    height: 64,
    child: ColoredBox(color: Colors.white),
  );
  final Widget swipe = switch (kind) {
    _Kind.delete => SwipeDeleteDismissible(
      dismissKey: const ValueKey('song'),
      onDismissed: (_) {},
      confirmDismiss: (_) async {
        onRemove?.call();
        return false;
      },
      child: row,
    ),
    _Kind.queue => PlayerQueueDismissible(
      enabled: enabled,
      onRemove: onRemove ?? () {},
      child: row,
    ),
    _Kind.playNext => QueueSwipe(
      actions: QueueSwipeActions(({required playNext}) async => true),
      child: row,
    ),
  };
  await tester.pumpWidget(
    RepaintBoundary(
      key: _app,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reducedMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Column(children: [const SizedBox(height: 200), swipe]),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Swipes the row [by] dp in steps, a frame each, and holds it there.
Future<TestGesture> _swipe(WidgetTester tester, double by) async {
  final row = tester.getRect(find.byKey(_row));
  final gesture = await tester.startGesture(
    Offset(by < 0 ? row.right - 60 : row.left + 60, row.center.dy),
  );
  final step = by.sign * 6;
  for (var moved = 0.0; moved.abs() < by.abs(); moved += step) {
    await gesture.moveBy(Offset(step, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  return gesture;
}

Future<void> _moveOn(
  WidgetTester tester,
  TestGesture gesture,
  double by,
) async {
  final step = by.sign * 6;
  for (var moved = 0.0; moved.abs() < by.abs(); moved += step) {
    await gesture.moveBy(Offset(step, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// The glyph's painted height, measured where the swipe uncovers it.
Future<double> _glyph(WidgetTester tester, _Kind kind) async {
  final frame = await _frame(tester);
  final row = find.byKey(_row);
  // Clear of the strip's rounded corners; a popped glyph is under 40 tall.
  final band = Rect.fromLTRB(
    0,
    tester.getRect(row).top + 11,
    392,
    tester.getRect(row).bottom - 11,
  );
  final window = kind == _Kind.playNext
      // The strip opens from the start: its glyph comes first, 20 in.
      ? Rect.fromLTRB(6, band.top, 50, band.bottom)
      : Rect.fromLTRB(392 - 16 - 20 - 40, band.top, 392 - 16 - 4, band.bottom);
  final fill = frame.at(window.center.dx, band.top + 2);
  return frame.ink(window, fill);
}

/// Crosses the threshold and reads the glyph every frame for 400 ms while
/// the finger holds still: its largest height and where it settles.
Future<(double, double, double)> _arm(
  WidgetTester tester,
  _Kind kind,
  TestGesture gesture,
  double rest,
) async {
  final short = await _glyph(tester, kind);
  await _moveOn(tester, gesture, rest);
  var peak = 0.0;
  for (var i = 0; i < 25; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    final size = await _glyph(tester, kind);
    if (size > peak) peak = size;
  }
  final settled = await _glyph(tester, kind);
  return (short, peak, settled);
}

void main() {
  tearDown(() => debugAndroidTvOverride = null);

  // Removal commits at 40 % of the row; play next at a quarter of it.
  const removal = -392 * 0.4;
  const playNext = 392 * 0.25;

  for (final kind in [_Kind.delete, _Kind.queue]) {
    for (final mornye in [false, true]) {
      testWidgets('cancelling a ${kind.name} swipe keeps the row ($mornye)', (
        tester,
      ) async {
        var calls = 0;
        await _host(tester, kind, mornye: mornye, onRemove: () => calls++);
        final row = find.byKey(_row);
        final rest = tester.getRect(row);
        final first = await _swipe(tester, -270);
        await first.cancel();
        await tester.pump();
        // A tap as it returns cannot turn the cancellation into a release.
        await tester.tapAt(rest.center);
        await tester.pumpAndSettle();
        expect(calls, 0);
        expect(tester.getRect(row), rest);
        final again = await _swipe(tester, -270);
        await again.up();
        await tester.pumpAndSettle();
        expect(calls, 1);
      });
    }
  }

  testWidgets('locking a moving row also guards reduced motion', (
    tester,
  ) async {
    var calls = 0;
    Future<void> show(bool enabled) => _host(
      tester,
      _Kind.queue,
      reducedMotion: true,
      enabled: enabled,
      onRemove: () => calls++,
    );
    await show(true);
    final row = find.byKey(_row);
    final rest = tester.getRect(row);
    final first = await _swipe(tester, -230);
    await first.up();
    await show(false);
    expect(calls, 0);
    expect(tester.getRect(row), rest);
    await show(true);
    final again = await _swipe(tester, -230);
    await again.up();
    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('cancelling a fully exposed download never confirms it', (
    tester,
  ) async {
    var calls = 0;
    await _host(tester, _Kind.delete, onRemove: () => calls++);
    final row = find.byKey(_row);
    final rest = tester.getRect(row);
    final finger = await _swipe(tester, -440);
    expect(tester.getRect(row).right, closeTo(rest.left, .01));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(tester.getRect(row), rest);
  });

  for (final (kind, commit) in [
    (_Kind.delete, removal),
    (_Kind.queue, removal),
    (_Kind.playNext, playNext),
  ]) {
    testWidgets('${kind.name} grows without rebuilding the action', (
      tester,
    ) async {
      await _host(tester, kind);
      final gesture = await _swipe(tester, commit * 0.55);
      await tester.pumpAndSettle();
      final row = find.byKey(_row);
      final left = tester.getTopLeft(row).dx;
      final before = await _glyph(tester, kind);
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      try {
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          if (element.widget is SwipeGlyph) builds++;
        };
        for (var i = 0; i < 12; i++) {
          await gesture.moveBy(Offset(commit * .035, 0));
          await tester.pump(const Duration(microseconds: 8333));
        }
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }
      expect(tester.getTopLeft(row).dx, closeTo(left + commit * .42, .01));
      expect(await _glyph(tester, kind), greaterThan(before + 1));
      expect(builds, 0);
      await gesture.cancel();
      await tester.pumpAndSettle();
    });

    testWidgets('${kind.name}: the glyph grows, pops once as the swipe arms '
        'and settles while held', (tester) async {
      await _host(tester, kind);
      final gesture = await _swipe(tester, commit * 0.5);
      final (half, peak, settled) = await _arm(
        tester,
        kind,
        gesture,
        commit * 0.6,
      );
      expect(settled, greaterThan(half + 2), reason: 'grows with the swipe');
      expect(peak, greaterThan(settled * 1.15), reason: 'pops as it arms');
      // Still held: the armed size stays.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(await _glyph(tester, kind), closeTo(settled, 1));
      await gesture.up();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the queue strip deepens once letting go would remove', (
    tester,
  ) async {
    await _host(tester, _Kind.queue);
    final scheme = AppTheme.light().colorScheme;
    final row = tester.getRect(find.byKey(_row));
    final spot = Offset(row.right - 8, row.top + 6);
    final gesture = await _swipe(tester, removal * 0.6);
    expect(
      _Frame.distance(
        (await _frame(tester)).at(spot.dx, spot.dy),
        scheme.errorContainer,
      ),
      lessThan(8),
    );
    await _moveOn(tester, gesture, removal * 0.6);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      _Frame.distance(
        (await _frame(tester)).at(spot.dx, spot.dy),
        scheme.error,
      ),
      lessThan(8),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion arms without a pop', (tester) async {
    await _host(tester, _Kind.delete, reducedMotion: true);
    final gesture = await _swipe(tester, removal * 0.5);
    final (half, peak, settled) = await _arm(
      tester,
      _Kind.delete,
      gesture,
      removal * 0.6,
    );
    expect(peak, closeTo(settled, 1));
    expect(settled, closeTo(half, 1));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('TV grows the glyph as before, without a pop', (tester) async {
    debugAndroidTvOverride = true;
    await _host(tester, _Kind.delete);
    final gesture = await _swipe(tester, removal * 0.5);
    final (half, peak, settled) = await _arm(
      tester,
      _Kind.delete,
      gesture,
      removal * 0.6,
    );
    expect(settled, greaterThan(half + 2));
    expect(peak, closeTo(settled, 1));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Mornye keeps its own strips', (tester) async {
    for (final kind in [_Kind.queue, _Kind.playNext]) {
      await _host(tester, kind, mornye: true);
      // Short of committing: the strip shows, nothing is queued.
      final gesture = await _swipe(
        tester,
        (kind == _Kind.queue ? removal : playNext) * 0.6,
      );
      expect(tester.getRect(find.byKey(_row)).left, isNot(0));
      expect(find.byType(SwipeGlyph), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
    }
  });
}
