import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart' show debugAndroidTvOverride;
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';

const _app = Key('app');

/// A spot of the page above any sheet, where only the scrim covers it.
const _spot = Offset(200, 60);

Future<void> _pumpPage(
  WidgetTester tester, {
  bool still = false,
  bool mornye = false,
  required Future<void> Function(BuildContext context) show,
}) async {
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
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: TextButton(
                  onPressed: () => show(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _rows(BuildContext context) => showAppScrollableBottomSheet<void>(
  context: context,
  title: 'Rows',
  builder: (context, controller) => ListView(
    controller: controller,
    children: [
      for (var i = 0; i < 40; i++) SizedBox(height: 48, child: Text('Row $i')),
    ],
  ),
);

/// How dark the scrim makes the page at [_spot]: 0 with no scrim.
Future<double> _shade(WidgetTester tester, {Color? page}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_app));
  final pixel = (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData();
    final i = (_spot.dy.round() * image.width + _spot.dx.round()) * 4;
    final rgb = [data!.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2)];
    image.dispose();
    return rgb;
  }))!;
  final ground =
      page ??
      Theme.of(tester.element(find.text('open'))).scaffoldBackgroundColor;
  final g = [
    (ground.r * 255).round(),
    (ground.g * 255).round(),
    (ground.b * 255).round(),
  ];
  return [for (var c = 0; c < 3; c++) g[c] - pixel[c]].reduce((a, b) => a + b) /
      3;
}

Future<List<int>> _bytes(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_app));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData();
    final rect = <int>[];
    // The page band above the sheet.
    for (var y = 0; y < 200; y++) {
      for (var x = 0; x < image.width; x++) {
        final i = (y * image.width + x) * 4;
        rect.addAll([data!.getUint8(i), data.getUint8(i + 1)]);
        rect.addAll([data.getUint8(i + 2), data.getUint8(i + 3)]);
      }
    }
    image.dispose();
    return rect;
  }))!;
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

Future<void> _drag(WidgetTester tester, TestGesture gesture, double dy) async {
  var left = dy;
  while (left.abs() > 0.01) {
    final move = left.abs() < 6 ? left : 6 * left.sign;
    await gesture.moveBy(Offset(0, move));
    await tester.pump(const Duration(milliseconds: 16));
    left -= move;
  }
}

void main() {
  tearDown(() => debugAndroidTvOverride = null);

  for (final still in [false, true]) {
    final name = still ? 'Material with reduced motion' : 'Material';

    testWidgets('$name: the scrim lightens as a scrolling sheet is pulled '
        'toward closing and comes back with it', (tester) async {
      final haptics = _haptics(tester);
      await _pumpPage(tester, still: still, show: _rows);
      await _open(tester);
      final rest = await _shade(tester);
      expect(rest, greaterThan(20));
      final before = await _bytes(tester);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Row 3')),
      );
      var pulled = 60.0;
      await _drag(tester, gesture, pulled);
      final early = await _shade(tester);
      expect(early, lessThan(rest));

      // Pulled on to where letting go closes: the scrim keeps what the
      // route's own drag keeps at its close point, about four fifths.
      while (haptics.isEmpty) {
        await _drag(tester, gesture, 6);
        pulled += 6;
      }
      final armed = await _shade(tester);
      expect(armed, lessThan(early));
      expect(armed / rest, inInclusiveRange(0.72, 0.88));

      await _drag(tester, gesture, 60);
      pulled += 60;
      expect(await _shade(tester), lessThan(armed));

      // Back up to where it rested, the scrim is whole again.
      await _drag(tester, gesture, -pulled);
      expect(await _shade(tester), moreOrLessEquals(rest, epsilon: 1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Row 3'), findsOneWidget);
      expect(await _bytes(tester), before);
    });
  }

  testWidgets('Material: let go past the close point, the sheet closes '
      'and the scrim does not come back first', (tester) async {
    final haptics = _haptics(tester);
    await _pumpPage(tester, show: _rows);
    await _open(tester);
    final rest = await _shade(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Row 3')),
    );
    while (haptics.isEmpty) {
      await _drag(tester, gesture, 6);
    }
    final armed = await _shade(tester);
    await gesture.up();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(await _shade(tester), lessThan(armed + 1));
    }
    await tester.pumpAndSettle();
    expect(find.text('Row 3'), findsNothing);
    expect(rest, greaterThan(armed));
  });

  Future<void> showSheet(BuildContext context) => showAppModalBottomSheet<void>(
    context: context,
    builder: (_) => const SizedBox(width: double.infinity, height: 300),
  );

  Future<void> checkTint(
    WidgetTester tester, {
    required bool mornye,
    bool dialog = false,
  }) async {
    const content = Key('dialog');
    await _pumpPage(
      tester,
      mornye: mornye,
      show: dialog
          ? (context) => showAppDialog<void>(
              context: context,
              builder: (_) => const Center(
                child: SizedBox.square(key: content, dimension: 100),
              ),
            )
          : showSheet,
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final start = await _shade(tester);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is ModalBarrier) builds++;
    };
    try {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(await _shade(tester), greaterThan(start));
    expect(builds, 0);
    await tester.pumpAndSettle();
    final target = dialog ? find.byKey(content) : find.byType(BottomSheet);
    final route = ModalRoute.of(tester.element(target))!;
    final barrier = tester.widget<ModalBarrier>(
      find.byWidgetPredicate(
        (widget) =>
            widget is ModalBarrier &&
            widget.semanticsLabel == route.barrierLabel,
      ),
    );
    expect(barrier.semanticsLabel, isNotEmpty);
    expect(barrier.dismissible, isTrue);
    if (!dialog) {
      expect(barrier.semanticsOnTapHint, isNotEmpty);
      expect(barrier.clipDetailsNotifier, isNotNull);
    }
    await tester.tapAt(_spot);
    await tester.pumpAndSettle();
    expect(target, findsNothing);
  }

  testWidgets(
    'Material dialogs keep their dismissal target while the tint changes',
    (tester) => checkTint(tester, mornye: false, dialog: true),
  );

  testWidgets(
    'Material: only the tint changes as the sheet rises',
    (tester) => checkTint(tester, mornye: false),
  );
  testWidgets(
    'Mornye changes only the tint as its sheet rises',
    (tester) => checkTint(tester, mornye: true),
  );

  testWidgets(
    'Mornye keeps the start of a late sheet entrance and follows a drag',
    (tester) async {
      await _pumpPage(tester, mornye: true, show: showSheet);
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final sheet = find.byType(BottomSheet);
      final route = ModalRoute.of(tester.element(sheet))!;
      expect(route.animation!.value, inExclusiveRange(0, 0.1));
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(sheet).dy;
      final drag = await tester.startGesture(tester.getCenter(sheet));
      await drag.moveBy(const Offset(0, 30));
      await tester.pump();
      final pulled = tester.getTopLeft(sheet).dy;
      await drag.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(tester.getTopLeft(sheet).dy, moreOrLessEquals(pulled + 40));
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(sheet).dy, top);
      await tester.fling(sheet, const Offset(0, 90), 1500);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
    },
  );

  testWidgets('Mornye with reduced motion opens and closes the sheet at once', (
    tester,
  ) async {
    await _pumpPage(tester, mornye: true, still: true, show: showSheet);
    await tester.tap(find.text('open'));
    await tester.pump();
    final sheet = find.byType(BottomSheet);
    expect(
      ModalRoute.of(tester.element(sheet))!.animation!.isCompleted,
      isTrue,
    );
    await tester.tapAt(_spot);
    await tester.pump();
    expect(sheet, findsNothing);
  });

  testWidgets('Material: the scrim at rest is the one a plain sheet has', (
    tester,
  ) async {
    var app = false;
    const content = Key('content');
    await _pumpPage(
      tester,
      show: (context) => app
          ? showAppModalBottomSheet<void>(
              context: context,
              builder: (_) => const SizedBox(key: content, height: 300),
            )
          : showModalBottomSheet<void>(
              context: context,
              useRootNavigator: true,
              builder: (_) => const SizedBox(key: content, height: 300),
            ),
    );
    await _open(tester);
    final plain = await _bytes(tester);
    Navigator.of(tester.element(find.byKey(content))).pop();
    await tester.pumpAndSettle();
    app = true;
    await _open(tester);
    expect(await _bytes(tester), plain);
  });

  testWidgets('TV keeps the whole scrim while its scrolling sheet is pulled', (
    tester,
  ) async {
    debugAndroidTvOverride = true;
    await _pumpPage(tester, show: _rows);
    await _open(tester);
    final rest = await _shade(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Row 3')),
    );
    await _drag(tester, gesture, 150);
    expect(await _shade(tester), moreOrLessEquals(rest, epsilon: 0.5));
    await _drag(tester, gesture, -150);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
