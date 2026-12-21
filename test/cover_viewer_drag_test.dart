import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart' show debugAndroidTvOverride;
import 'package:mornye/widgets/cover_viewer.dart';

const _cover = ValueKey('cover');
const _app = Key('app');

/// The viewer's close point on a 900 tall window: 120, below 15 % of it.
const _noReturn = 120.0;

List<Object?> _haptics(WidgetTester tester) {
  final played = <Object?>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') played.add(call.arguments);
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

Future<void> _openViewer(
  WidgetTester tester, {
  bool mornye = false,
  bool still = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: RepaintBoundary(
        key: _app,
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: GestureDetector(
                  key: _cover,
                  behavior: HitTestBehavior.opaque,
                  // A song with no picture: the viewer draws its placeholder.
                  onTap: () => Navigator.of(context).push(
                    PageRouteBuilder<void>(
                      opaque: false,
                      pageBuilder: (_, _, _) => CoverViewer(
                        title: 'Album',
                        resolve: ({cover, songFile}) async => null,
                      ),
                    ),
                  ),
                  child: const SizedBox.square(dimension: 200),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(_cover));
  await tester.pumpAndSettle();
  expect(find.byType(CoverViewer), findsOneWidget);
}

/// The picture's box on screen, as the drag moves and shrinks it.
Rect _picture(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byType(InteractiveViewer),
        matching: find.byType(Positioned),
      )
      .first,
);

/// How far in from the picture's top left corner, along its diagonal, the
/// picture's own colour starts: 0 for a square corner.
Future<double> _cornerCut(WidgetTester tester) async {
  final box = _picture(tester);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_app));
  final (bytes, width) = (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData();
    final width = image.width;
    image.dispose();
    return (data!, width);
  }))!;
  Color at(double x, double y) {
    final i = (y.round() * width + x.round()) * 4;
    return Color.fromARGB(
      255,
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  final fill = at(box.left + box.width * 0.1, box.center.dy);
  bool isFill(Color c) =>
      ((c.r - fill.r).abs() + (c.g - fill.g).abs() + (c.b - fill.b).abs()) *
          255 <
      12;
  for (var d = 0.0; d < 30; d++) {
    if (isFill(at(box.left + 1 + d, box.top + 1 + d))) return d;
  }
  return 30;
}

/// Puts a finger on the picture and moves it past the pan slop, which the
/// viewer never sees as drag.
Future<TestGesture> _grab(WidgetTester tester) async {
  final gesture = await tester.startGesture(_picture(tester).center);
  await _dragOn(tester, gesture, 36);
  return gesture;
}

/// Drags the picture down [by] in steps, a frame each.
Future<void> _dragOn(
  WidgetTester tester,
  TestGesture gesture,
  double by,
) async {
  final step = by.sign * 6;
  for (var moved = 0.0; moved.abs() < by.abs(); moved += step) {
    await gesture.moveBy(Offset(0, step));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  tearDown(() => debugAndroidTvOverride = null);

  testWidgets('Material: the corners round with the drag and the tick plays '
      'where letting go closes', (tester) async {
    final played = _haptics(tester);
    await _openViewer(tester);
    expect(await _cornerCut(tester), 0);

    final gesture = await _grab(tester);
    await _dragOn(tester, gesture, _noReturn * 0.5);
    final half = await _cornerCut(tester);
    expect(half, greaterThan(0));
    expect(played, isEmpty, reason: 'nothing ticks before the close point');

    await _dragOn(tester, gesture, _noReturn * 0.6);
    final full = await _cornerCut(tester);
    expect(full, greaterThan(half));
    expect(played, ['HapticFeedbackType.lightImpact']);

    // Held there, nothing more plays and the corners stay round.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(await _cornerCut(tester), full);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsNothing);
    expect(played, hasLength(1), reason: 'the release adds no second tick');
  });

  testWidgets('Material: brought back under the close point it springs '
      'back square', (tester) async {
    final played = _haptics(tester);
    await _openViewer(tester);
    final gesture = await _grab(tester);
    await _dragOn(tester, gesture, _noReturn * 1.2);
    expect(played, hasLength(1));
    await _dragOn(tester, gesture, -_noReturn * 0.9);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsOneWidget);
    expect(await _cornerCut(tester), 0);
    expect(played, hasLength(1));
  });

  testWidgets('Material: a short fling closes with its tick on the release', (
    tester,
  ) async {
    final played = _haptics(tester);
    await _openViewer(tester);
    await tester.fling(
      find.byType(InteractiveViewer),
      const Offset(0, 80),
      1500,
    );
    expect(played, ['HapticFeedbackType.lightImpact']);
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsNothing);
  });

  testWidgets('Material with reduced motion: the corners still follow the '
      'finger and the tick plays at the close point', (tester) async {
    final played = _haptics(tester);
    await _openViewer(tester, still: true);
    final gesture = await _grab(tester);
    await _dragOn(tester, gesture, _noReturn * 0.5);
    expect(await _cornerCut(tester), greaterThan(0));
    expect(played, isEmpty);
    await _dragOn(tester, gesture, _noReturn * 0.6);
    expect(played, ['HapticFeedbackType.lightImpact']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsNothing);
    expect(played, hasLength(1));
  });

  for (final (name, mornye, tv) in [
    ('Mornye', true, false),
    ('TV', false, true),
  ]) {
    testWidgets('$name keeps square corners and ticks on the release', (
      tester,
    ) async {
      debugAndroidTvOverride = tv;
      final played = _haptics(tester);
      await _openViewer(tester, mornye: mornye);
      final gesture = await _grab(tester);
      await _dragOn(tester, gesture, _noReturn * 1.2);
      expect(await _cornerCut(tester), 0);
      expect(played, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(CoverViewer), findsNothing);
      expect(played, ['HapticFeedbackType.lightImpact']);
    });
  }
}
