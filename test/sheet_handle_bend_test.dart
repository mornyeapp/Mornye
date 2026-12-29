import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/sheet_drag.dart';

const _scale = 4.0;
const _app = Key('app');

/// The handle's line as painted on screen: its rows at the middle and near
/// an end, in logical pixels, read from the composited frame.
class _Painted {
  _Painted(this.box, this.middle, this.end);

  final Rect box;
  final (double, double)? middle;
  final (double, double)? end;

  /// How far the middle's lowest painted row sits below the resting line.
  double get dip => middle!.$2 - box.bottom;

  /// How far the middle's highest painted row sits above the resting line.
  double get rise => box.top - middle!.$1;
}

Finder get _line => find.descendant(
  of: find.byType(AppSheetHandle),
  matching: find.byType(CustomPaint),
);

Future<_Painted> _paint(WidgetTester tester) async {
  final box = tester.getRect(_line);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_app));
  final (bytes, width) = (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _scale);
    final data = await image.toByteData();
    final width = image.width;
    image.dispose();
    return (data!, width);
  }))!;
  int at(double x, double y) =>
      ((y * _scale).round() * width + (x * _scale).round()) * 4;
  // The sheet beside the handle.
  final ground = at(box.left - 12, box.center.dy);
  bool ink(int offset) {
    for (var c = 0; c < 3; c++) {
      if ((bytes.getUint8(offset + c) - bytes.getUint8(ground + c)).abs() >
          10) {
        return true;
      }
    }
    return false;
  }

  (double, double)? rows(double x) {
    double? top;
    double? bottom;
    for (var y = box.top - 10; y <= box.bottom + 10; y += 1 / _scale) {
      if (!ink(at(x, y))) continue;
      top ??= y;
      bottom = y + 1 / _scale;
    }
    return top == null ? null : (top, bottom!);
  }

  return _Painted(box, rows(box.center.dx), rows(box.left + 4));
}

Future<void> _open(
  WidgetTester tester,
  Future<void> Function(BuildContext context) show, {
  bool mornye = false,
  bool reducedMotion = false,
  bool settle = true,
  Widget? body,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: RepaintBoundary(
        key: _app,
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body:
                  body ??
                  TextButton(
                    onPressed: () => show(context),
                    child: const Text('open'),
                  ),
            ),
          ),
        ),
      ),
    ),
  );
  if (body == null) await tester.tap(find.text('open'));
  if (settle) await tester.pumpAndSettle();
}

Future<void> _shortSheet(BuildContext context) => showAppBottomSheet<void>(
  context: context,
  title: 'Short',
  builder: (_) => const SizedBox(height: 260),
);

Future<void> _longSheet(BuildContext context) =>
    showAppScrollableBottomSheet<void>(
      context: context,
      title: 'Rows',
      builder: (context, controller) => ListView(
        controller: controller,
        children: [
          for (var i = 0; i < 40; i++)
            SizedBox(height: 48, child: Text('Row $i')),
        ],
      ),
    );

/// Moves [gesture] by [dy] in steps of [step], a frame between them, as a
/// finger at about 500 dp a second.
Future<void> _drag(
  WidgetTester tester,
  TestGesture gesture,
  double dy, {
  double step = 8,
}) async {
  var left = dy;
  while (left.abs() > 0.01) {
    final move = left.abs() < step ? left : step * left.sign;
    await gesture.moveBy(Offset(0, move));
    await tester.pump(const Duration(milliseconds: 16));
    left -= move;
  }
}

Future<void> _hold(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

List<String> _haptics(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add(call.arguments as String);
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
  return calls;
}

SheetDrag _sheetDrag(WidgetTester tester) =>
    tester.widget<SheetDragScope>(find.byType(SheetDragScope)).drag;

/// The painted bend matches the finger's pull while it has not armed, and
/// is deep enough to be seen.
void _follows(WidgetTester tester, _Painted painted) {
  final drag = _sheetDrag(tester);
  expect(drag.held, isTrue);
  expect(drag.armed, isFalse);
  final expected = AppSheetHandle.depthFor(drag);
  expect(expected.abs(), greaterThan(1.5));
  final shown = expected > 0 ? painted.dip : -painted.rise;
  expect(shown, moreOrLessEquals(expected, epsilon: .5));
}

class _Counting extends CustomPainter {
  const _Counting(this.painted);

  final VoidCallback painted;

  @override
  void paint(Canvas canvas, Size size) => painted();

  @override
  bool shouldRepaint(_Counting oldDelegate) => false;
}

void main() {
  testWidgets('a sheet moves without painting its contents again', (
    tester,
  ) async {
    var paints = 0;
    await _open(
      tester,
      (context) => showAppModalBottomSheet<void>(
        context: context,
        builder: (_) => AppBottomSheet(
          title: 'Sheet',
          child: CustomPaint(
            size: const Size(200, 200),
            painter: _Counting(() => paints++),
          ),
        ),
      ),
      settle: false,
    );
    await tester.pump();
    final opened = paints;
    final top = tester.getTopLeft(find.byType(AppBottomSheet)).dy;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(AppBottomSheet)).dy, lessThan(top));
    expect(paints, opened);
    final gesture = await tester.startGesture(tester.getCenter(_line));
    await _drag(tester, gesture, 40);
    expect(_sheetDrag(tester).pull, greaterThan(0));
    expect(paints, opened);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(paints, opened);
    expect(paints, greaterThan(0));
  });

  testWidgets('at rest the line is the plain 40 by 4 pill', (tester) async {
    await _open(tester, _shortSheet);
    final painted = await _paint(tester);
    expect(painted.box.size, const Size(40, 4));
    expect(painted.middle!.$1, moreOrLessEquals(painted.box.top, epsilon: .5));
    expect(painted.dip, moreOrLessEquals(0, epsilon: .5));
    expect(painted.end!.$2, moreOrLessEquals(painted.box.bottom, epsilon: .5));
  });

  testWidgets('a sheet dragged down by its handle bends the line down, '
      'deepest once a release would close, and straightens after', (
    tester,
  ) async {
    final haptics = _haptics(tester);
    await _open(tester, _shortSheet);
    final rest = tester.getRect(_line);
    final sheet = tester.getRect(find.byType(AppBottomSheet));
    final gesture = await tester.startGesture(rest.center);

    await _drag(tester, gesture, 40);
    await _hold(tester);
    var painted = await _paint(tester);
    // The sheet went with the finger; the line keeps its box.
    expect(painted.box.top, greaterThan(rest.top + 12));
    expect(painted.box.size, const Size(40, 4));
    expect(
      _sheetDrag(tester).pull,
      moreOrLessEquals(painted.box.top - rest.top, epsilon: 1),
    );
    _follows(tester, painted);
    expect(painted.end!.$2 - painted.box.bottom, lessThan(1.5));
    expect(haptics, isEmpty);

    // Past half the sheet's height a release closes it.
    await _drag(tester, gesture, sheet.height / 2);
    await _hold(tester);
    painted = await _paint(tester);
    expect(painted.dip, inInclusiveRange(4.25, 5.75));
    expect(haptics, ['HapticFeedbackType.lightImpact']);

    // Back above it, the bend relaxes and nothing ticks again.
    await _drag(tester, gesture, -sheet.height / 2);
    await _hold(tester);
    painted = await _paint(tester);
    _follows(tester, painted);
    expect(haptics, hasLength(1));

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 100));
    painted = await _paint(tester);
    expect(painted.dip, inExclusiveRange(0.2, 2.5));
    await tester.pumpAndSettle();
    painted = await _paint(tester);
    expect(painted.dip, moreOrLessEquals(0, epsilon: .5));
    expect(find.byType(AppBottomSheet), findsOneWidget);
  });

  testWidgets('a scrolling sheet dragged by its body at the top bends the '
      'line, and a pull up while it can grow raises it', (tester) async {
    final haptics = _haptics(tester);
    await _open(tester, _longSheet);
    final row = tester.getCenter(find.text('Row 3'));

    var gesture = await tester.startGesture(row);
    await _drag(tester, gesture, 48);
    await _hold(tester);
    var painted = await _paint(tester);
    _follows(tester, painted);

    // A fifth of its size down, a still release settles at its smallest.
    final screen = tester.view.physicalSize.height / 2.75;
    await _drag(tester, gesture, screen * 0.85 * 0.2);
    await _hold(tester);
    painted = await _paint(tester);
    expect(painted.dip, inInclusiveRange(4.25, 5.75));
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    await _drag(tester, gesture, -screen * 0.85 * 0.2 - 48);
    await _hold(tester);
    await gesture.up();
    await tester.pumpAndSettle();
    painted = await _paint(tester);
    expect(painted.dip, moreOrLessEquals(0, epsilon: .5));

    gesture = await tester.startGesture(tester.getCenter(find.text('Row 3')));
    await _drag(tester, gesture, -48);
    await _hold(tester);
    painted = await _paint(tester);
    _follows(tester, painted);
    expect(painted.dip, lessThan(0.5));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(haptics, hasLength(1));
  });

  testWidgets('a sheet that asked for Material\'s handle gets the shared '
      'one in the same band', (tester) async {
    await _open(
      tester,
      (context) => showAppModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => AppScrollableSheet(
          builder: (context, controller) => ListView(
            controller: controller,
            children: const [SizedBox(height: 48, child: Text('Row 0'))],
          ),
        ),
      ),
    );
    final band = tester.getRect(find.byType(AppSheetHandle));
    final line = tester.getRect(_line);
    final list = tester.getRect(find.byType(ListView));
    expect(band.height, 48);
    expect(line.top - band.top, 22);
    expect(list.top, band.bottom);

    final gesture = await tester.startGesture(line.center);
    await _drag(tester, gesture, 40);
    await _hold(tester);
    _follows(tester, await _paint(tester));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the tag editor bends its line from its fields and its header', (
    tester,
  ) async {
    await _open(
      tester,
      (context) => showAppModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (_) => EditMetadataSheet(
          colorScheme: Theme.of(context).colorScheme,
          initialValues: const {'title': 'Song'},
          filePath: '/music/song.flac',
          durationMs: 0,
          artistTagMode: 'all',
          saveTags: (metadata) async => null,
        ),
      ),
    );
    final field = find.byWidgetPredicate(
      (widget) => widget is EditableText && widget.controller.text == 'Song',
    );
    var gesture = await tester.startGesture(tester.getCenter(field));
    await _drag(tester, gesture, 56);
    await _hold(tester);
    _follows(tester, await _paint(tester));
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await _paint(tester)).dip, moreOrLessEquals(0, epsilon: .5));

    gesture = await tester.startGesture(tester.getRect(_line).center);
    await _drag(tester, gesture, 56);
    await _hold(tester);
    _follows(tester, await _paint(tester));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(EditMetadataSheet), findsOneWidget);
  });

  testWidgets('the selection panel bends its line as it is pulled down', (
    tester,
  ) async {
    await _open(
      tester,
      (_) async {},
      body: Align(
        alignment: Alignment.bottomCenter,
        child: SelectionBottomBar(
          selectedCount: 2,
          allSelected: false,
          onClose: () {},
          onToggleSelectAll: () {},
          bottomPadding: 0,
          children: const [SizedBox(height: 240)],
        ),
      ),
    );
    final gesture = await tester.startGesture(tester.getRect(_line).center);
    await _drag(tester, gesture, 48);
    await _hold(tester);
    _follows(tester, await _paint(tester));
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await _paint(tester)).dip, moreOrLessEquals(0, epsilon: .5));
  });

  testWidgets('reduced motion keeps the line straight; the tick stays', (
    tester,
  ) async {
    final haptics = _haptics(tester);
    await _open(tester, _shortSheet, reducedMotion: true);
    final sheet = tester.getRect(find.byType(AppBottomSheet));
    final gesture = await tester.startGesture(tester.getRect(_line).center);
    await _drag(tester, gesture, sheet.height / 2 + 48);
    await _hold(tester);
    final painted = await _paint(tester);
    expect(painted.dip, moreOrLessEquals(0, epsilon: .5));
    expect(haptics, hasLength(1));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Mornye keeps the still line', (tester) async {
    await _open(tester, _shortSheet, mornye: true);
    expect(_line, findsNothing);
    final handle = find.descendant(
      of: find.byType(AppSheetHandle),
      matching: find.byType(DecoratedBox),
    );
    final rest = tester.getRect(handle);
    final gesture = await tester.startGesture(rest.center);
    await _drag(tester, gesture, 40);
    await _hold(tester);
    expect(tester.getSize(handle), const Size(40, 4));
    expect(_line, findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
