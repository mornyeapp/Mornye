import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/player_underlay.dart';

const _page = Key('page');

/// A phone: 392.7 by 850.9 logical pixels.
const _phone = Size(1080, 2340);
const _ratio = 2.75;
const _screen = 2340 / _ratio;

late BuildContext _home;

Future<void> _pumpShell(
  WidgetTester tester, {
  Size size = _phone,
  bool? still,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: MaterialMotionScope(tier: tier, child: child!),
      ),
      home: PlayerUnderlay(
        child: Builder(
          builder: (context) {
            _home = context;
            return const SizedBox.expand(key: _page);
          },
        ),
      ),
    ),
  );
}

Key _key(int level) => Key('sheet $level');

Future<void> _reduceMotion(WidgetTester tester) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pump();
  await tester.pump();
}

/// Opens a sheet [share] of the screen tall, its body keyed by [level].
Future<void> _open(
  WidgetTester tester,
  int level,
  double share, {
  BuildContext? from,
  Widget Function(BuildContext context, double height)? body,
  bool settle = true,
}) async {
  unawaited(
    showAppModalBottomSheet<void>(
      context: from ?? _home,
      isScrollControlled: true,
      builder: (context) {
        final height = MediaQuery.sizeOf(context).height * share;
        return KeyedSubtree(
          key: _key(level),
          child:
              body?.call(context, height) ??
              SizedBox(width: double.infinity, height: height),
        );
      },
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

BuildContext _in(WidgetTester tester, int level) =>
    tester.element(find.byKey(_key(level)));

/// Where sheet [level] is drawn against where it is laid out.
({double scale, double top, double laid}) _drawn(
  WidgetTester tester,
  int level,
) {
  final finder = find.byKey(_key(level));
  final rect = tester.getRect(finder);
  final size = tester.getSize(finder);
  return (
    scale: rect.width / size.width,
    top: rect.top,
    laid: _screen - size.height,
  );
}

double _depth(WidgetTester tester) {
  final finder = find.byKey(_page);
  return 1 - tester.getRect(finder).width / tester.getSize(finder).width;
}

/// How much of sheet [level] shows above its laid-out top, 0 to 1.
double _shown(WidgetTester tester, int level) =>
    (_screen - tester.getTopLeft(find.byKey(_key(level))).dy) /
    tester.getSize(find.byKey(_key(level))).height;

Future<void> _rise(WidgetTester tester, int level) async {
  for (var i = 0; i < 60 && _shown(tester, level) < .70; i++) {
    await tester.pump(const Duration(milliseconds: 8));
  }
  expect(_shown(tester, level), inExclusiveRange(.68, .82));
}

void main() {
  testWidgets('a rising sheet stays against the bottom of the display', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0, .85, settle: false);
    var previous = 0.0;
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      final shown = _shown(tester, 0);
      expect(shown, inInclusiveRange(previous - 1e-6, 1.000001));
      if (shown >= 1 - 1e-6) {
        // A clamped controller can otherwise keep ticking for the whole
        // second half of the spring although the panel already stands still.
        expect(ModalRoute.of(_in(tester, 0))!.animation!.isCompleted, isTrue);
      }
      previous = shown;
    }
    expect(previous, closeTo(1, 1e-6));
  });

  for (final stacked in [false, true]) {
    testWidgets('a finger catches a rising sheet in place (stacked $stacked)', (
      tester,
    ) async {
      await _pumpShell(tester);
      if (stacked) await _open(tester, 0, .85);
      await _open(tester, 1, .85, settle: false);
      await _rise(tester, 1);
      final sheet = find.byKey(_key(1));
      final from = tester.getTopLeft(sheet);
      final finger = await tester.startGesture(from + const Offset(100, 48));
      // Cross touch slop, with a pause in one case before moving again.
      await finger.moveBy(Offset(stacked ? 40 : 0, 32));
      if (stacked) await tester.pump(const Duration(milliseconds: 80));
      await finger.moveBy(const Offset(0, 8));
      await tester.pump();
      final held = tester.getTopLeft(sheet).dy;
      expect(held - from.dy, inInclusiveRange(7.99, 40.01));
      await finger.moveBy(const Offset(0, -6));
      await tester.pump();
      expect(tester.getTopLeft(sheet).dy, closeTo(held - 6, .01));
      await finger.up();
      await tester.pump();
      expect(tester.getTopLeft(sheet).dy, closeTo(held - 6, .01));
      await tester.pumpAndSettle();
      expect(_shown(tester, 1), closeTo(1, 1e-6));
      if (stacked) expect(_drawn(tester, 0).scale, closeTo(.95, 1e-6));
    });
  }

  testWidgets('an open sheet immediately moves away on Back', (tester) async {
    await _pumpShell(tester);
    await _open(tester, 0, .85);
    Navigator.of(_in(tester, 0)).pop();
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_shown(tester, 0), inExclusiveRange(.1, .75));
    await tester.pumpAndSettle();
    expect(find.byKey(_key(0)), findsNothing);
  });

  testWidgets('a scroll inside a rising sheet leaves its entrance running', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(
      tester,
      0,
      .85,
      settle: false,
      body: (context, height) => SizedBox(
        height: height,
        child: ListView.builder(
          itemCount: 60,
          itemExtent: 68,
          itemBuilder: (_, index) => Text('Row $index'),
        ),
      ),
    );
    await _rise(tester, 0);
    final before = _shown(tester, 0);
    final finger = await tester.startGesture(
      tester.getTopLeft(find.byKey(_key(0))) + const Offset(100, 180),
    );
    await finger.moveBy(const Offset(0, -32));
    await finger.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 64));
    expect(_shown(tester, 0), greaterThan(before));
    expect(
      tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
      greaterThan(0),
    );
    await finger.up();
    await tester.pumpAndSettle();
    expect(_shown(tester, 0), closeTo(1, 1e-6));
  });

  testWidgets('a drag that opens a dialog lets the panel finish rising', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(
      tester,
      0,
      .85,
      settle: false,
      body: (context, height) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragEnd: (_) => showDialog<void>(
          context: context,
          builder: (_) => const Dialog(child: Text('Details')),
        ),
        child: SizedBox(width: double.infinity, height: height),
      ),
    );
    await _rise(tester, 0);
    final finger = await tester.startGesture(
      tester.getTopLeft(find.byKey(_key(0))) + const Offset(90, 40),
    );
    await finger.moveBy(const Offset(0, 32));
    await tester.pump(const Duration(milliseconds: 80));
    await finger.up();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Details'))).pop();
    await tester.pumpAndSettle();
    expect(_shown(tester, 0), closeTo(1, 1e-6));
  });

  testWidgets('cancelling a catch lets the sheet finish opening', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0, .85, settle: false);
    await _rise(tester, 0);
    final before = _drawn(tester, 0).top;
    final finger = await tester.startGesture(Offset(100, before + 72));
    await finger.moveBy(const Offset(0, 32));
    await tester.pump(const Duration(milliseconds: 80));
    expect(_drawn(tester, 0).top, closeTo(before, .01));
    await finger.moveBy(
      Offset(0, .3 * tester.getSize(find.byKey(_key(0))).height),
    );
    await tester.pump();
    expect(_shown(tester, 0), lessThan(.5));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(_shown(tester, 0), closeTo(1, 1e-6));
    expect(await Navigator.of(_in(tester, 0)).maybePop(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(_key(0)), findsNothing);
  });

  testWidgets('an interrupted dismissal keeps a settled sheet on screen', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0, .85);
    final finger = await tester.startGesture(
      tester.getTopLeft(find.byKey(_key(0))) + const Offset(90, 48),
    );
    await finger.moveBy(const Offset(0, 32));
    await finger.moveBy(const Offset(0, 440));
    await tester.pump();
    expect(_shown(tester, 0), lessThan(.5));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(_shown(tester, 0), closeTo(1, 1e-6));
  });

  for (final blocked in [false, true]) {
    testWidgets('a full pull keeps the stack linked (pop blocked $blocked)', (
      tester,
    ) async {
      await _pumpShell(tester);
      await _open(tester, 0, .85);
      await _open(
        tester,
        1,
        .85,
        from: _in(tester, 0),
        body: (context, height) => PopScope<void>(
          canPop: !blocked,
          child: SizedBox(width: double.infinity, height: height),
        ),
      );
      final sheet = find.byKey(_key(1));
      final height = tester.getSize(sheet).height;
      final finger = await tester.startGesture(
        tester.getTopLeft(sheet) + const Offset(100, 48),
      );
      await finger.moveBy(const Offset(0, 32));
      await finger.moveBy(Offset(0, height + 1));
      await tester.pump();
      expect(_shown(tester, 1), closeTo(0, 1e-6));
      expect(_drawn(tester, 0).scale, 1);
      if (!blocked) {
        await finger.moveBy(Offset(0, -height * .8));
        await tester.pump();
        expect(_shown(tester, 1), closeTo(.8, 1e-6));
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(_shown(tester, 1), closeTo(1, 1e-6));
      expect(_drawn(tester, 0).scale, closeTo(.95, 1e-6));
      Navigator.of(_in(tester, 1)).pop();
      await tester.pumpAndSettle();
      expect(_drawn(tester, 0).scale, 1);
    });
  }

  for (final tier in MaterialMotionTier.values) {
    testWidgets('the ${tier.name} budget keeps sheet controls and drag', (
      tester,
    ) async {
      await _pumpShell(tester, tier: tier);
      await _open(tester, 0, .85);
      final depth = _depth(tester);
      expect(depth, tier.atLeast(MaterialMotionTier.high) ? greaterThan(0) : 0);
      await _open(tester, 1, .85, from: _in(tester, 0));
      expect(
        _drawn(tester, 0).scale,
        tier.atLeast(MaterialMotionTier.mid) ? closeTo(.95, 1e-6) : 1,
      );
      expect(_depth(tester), closeTo(depth, 1e-6));
      await tester.flingFrom(
        tester.getTopLeft(find.byKey(_key(1))) + const Offset(100, 48),
        const Offset(0, 480),
        2000,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_key(1)), findsNothing);
      expect(_drawn(tester, 0).scale, 1);
      Navigator.of(_in(tester, 0)).pop();
      await tester.pumpAndSettle();
      expect(_depth(tester), 0);
    });
  }

  testWidgets('a tall sheet over a tall one leaves its top showing', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0, 0.85);
    final page = _depth(tester);
    final rest = _drawn(tester, 0);
    expect(rest.scale, 1);
    expect(rest.top, closeTo(rest.laid, 0.01));

    // Opening: the lower stands back with it, its top always above.
    unawaited(
      showAppModalBottomSheet<void>(
        context: _in(tester, 0),
        isScrollControlled: true,
        builder: (context) => SizedBox(
          key: _key(1),
          width: double.infinity,
          height: _screen * 0.85,
        ),
      ),
    );
    await tester.pump();
    var last = 1.0;
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final lower = _drawn(tester, 0);
      expect(lower.scale, lessThanOrEqualTo(last + 1e-9));
      expect(lower.top, lessThan(tester.getTopLeft(find.byKey(_key(1))).dy));
      last = lower.scale;
    }
    await tester.pumpAndSettle();

    // Open: smaller about its top, 10 above the upper sheet's top.
    final open = _drawn(tester, 0);
    expect(open.scale, closeTo(0.95, 1e-6));
    expect(open.top, closeTo(rest.laid - 10, 0.01));
    expect(tester.getTopLeft(find.byKey(_key(1))).dy, closeTo(rest.laid, 0.01));
    // The page keeps the lower sheet's depth.
    expect(_depth(tester), closeTo(page, 1e-9));

    // Half dragged down, the lower comes half way forward.
    final upper = find.byKey(_key(1));
    final height = tester.getSize(upper).height;
    final gesture = await tester.startGesture(tester.getCenter(upper));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, height / 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final shown = _shown(tester, 1);
    expect(shown, inInclusiveRange(0.4, 0.6));
    final half = _drawn(tester, 0);
    expect(half.scale, closeTo(1 - 0.05 * shown, 1e-6));
    expect(half.top, closeTo(rest.laid - 8 * shown, 0.01));
    await gesture.moveBy(Offset(0, -height / 2));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_drawn(tester, 0).scale, closeTo(0.95, 1e-6));

    // Gone: back as laid out.
    Navigator.of(_in(tester, 1)).pop();
    await tester.pumpAndSettle();
    final after = _drawn(tester, 0);
    expect(after.scale, 1);
    expect(after.top, closeTo(rest.laid, 0.01));
  });

  testWidgets('a short sheet over a tall one only lifts and shrinks it', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0, 0.85);
    final laid = _drawn(tester, 0).laid;
    await _open(tester, 1, 0.3, from: _in(tester, 0));
    final lower = _drawn(tester, 0);
    expect(lower.scale, closeTo(0.95, 1e-6));
    expect(lower.top, closeTo(laid - 8, 0.01));
  });

  testWidgets('a tall sheet over a short one pushes it up ahead of itself', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0, 0.3);
    await _open(tester, 1, 0.85, from: _in(tester, 0));
    final upperTop = tester.getTopLeft(find.byKey(_key(1))).dy;
    final lower = _drawn(tester, 0);
    expect(lower.top, closeTo(upperTop - 10, 0.01));
    expect(lower.scale, closeTo(0.95, 1e-6));
  });

  testWidgets('three deep, each lower sheet stands one step further back', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0, 0.85);
    final laid = _drawn(tester, 0).laid;
    await _open(tester, 1, 0.85, from: _in(tester, 0));
    await _open(tester, 2, 0.85, from: _in(tester, 1));
    expect(_drawn(tester, 1).scale, closeTo(0.95, 1e-6));
    expect(_drawn(tester, 1).top, closeTo(laid - 10, 0.01));
    expect(_drawn(tester, 0).scale, closeTo(0.9, 1e-6));
    expect(_drawn(tester, 0).top, closeTo(laid - 20, 0.01));
    // A fourth goes no further back than two steps.
    await _open(tester, 3, 0.85, from: _in(tester, 2));
    expect(_drawn(tester, 0).scale, closeTo(0.9, 1e-6));
    expect(_drawn(tester, 1).scale, closeTo(0.9, 1e-6));
    Navigator.of(_in(tester, 3)).pop();
    Navigator.of(_in(tester, 2)).pop();
    await tester.pumpAndSettle();
    expect(_drawn(tester, 0).scale, closeTo(0.95, 1e-6));
  });

  testWidgets('a scrolled list and a growing sheet under it do not jump', (
    tester,
  ) async {
    await _pumpShell(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await _open(
      tester,
      0,
      0.6,
      body: (context, height) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: height,
          child: ListView(
            controller: scroll,
            children: [
              for (var i = 0; i < 40; i++)
                SizedBox(height: 48, child: Text('Row $i')),
            ],
          ),
        ),
      ),
    );
    scroll.jumpTo(300);
    await tester.pump();
    final row = tester.getTopLeft(find.text('Row 8'));
    await _open(tester, 1, 0.3, from: _in(tester, 0));
    expect(scroll.offset, 300);

    // The keyboard rises under the lower sheet: it follows, still lifted.
    tester.view.viewInsets = const FakeViewPadding(bottom: 200 * _ratio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final grown = _drawn(tester, 0);
    expect(grown.top, closeTo(grown.laid - 8, 0.01));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    Navigator.of(_in(tester, 1)).pop();
    await tester.pumpAndSettle();
    expect(scroll.offset, 300);
    expect(tester.getTopLeft(find.text('Row 8')), row);
  });

  testWidgets('nothing stands back with reduced motion', (tester) async {
    for (final still in [false, true]) {
      await _pumpShell(tester, still: still);
      await _open(tester, 0, 0.85);
      await _open(tester, 1, 0.85, from: _in(tester, 0));
      expect(_drawn(tester, 0).scale, still ? 1 : closeTo(0.95, 1e-6));
      Navigator.of(_in(tester, 1)).pop();
      Navigator.of(_in(tester, 0)).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a sheet opened still can slide out once motion returns', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _reduceMotion(tester);
    await _open(tester, 0, .85, settle: false);
    expect(_shown(tester, 0), closeTo(1, 1e-6));
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    Navigator.of(_in(tester, 0)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(_shown(tester, 0), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.byKey(_key(0)), findsNothing);
  });

  testWidgets('Reduce Motion while sheets are stacked keeps the draft and '
      'restores both scales', (tester) async {
    await _pumpShell(tester, tier: MaterialMotionTier.high);
    await _open(tester, 0, .85);
    await _open(
      tester,
      1,
      .85,
      from: _in(tester, 0),
      body: (_, height) => SizedBox(
        height: height,
        child: const Center(child: TextField()),
      ),
    );
    await tester.enterText(find.byType(TextField), 'My new playlist');
    await tester.pump();
    expect(_drawn(tester, 0).scale, closeTo(.95, 1e-6));
    expect(_depth(tester), greaterThan(0));

    await _reduceMotion(tester);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, 'My new playlist');
    expect(field.focusNode.hasFocus, isTrue);
    expect((_drawn(tester, 0).scale, _depth(tester)), (1.0, 0.0));
    Navigator.of(_in(tester, 1)).pop();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_key(1)), findsNothing);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    expect(_depth(tester), greaterThan(0));
    Navigator.of(_in(tester, 0)).pop();
    await tester.pump();
    expect(find.byKey(_key(0)), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('Reduce Motion while a sheet opens finishes its slide', (
    tester,
  ) async {
    await _pumpShell(tester);
    final result = showAppModalBottomSheet<int>(
      context: _home,
      isScrollControlled: true,
      builder: (_) =>
          SizedBox(key: _key(0), width: double.infinity, height: _screen * .85),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(_shown(tester, 0), inExclusiveRange(0, 1));
    await _reduceMotion(tester);
    expect(_shown(tester, 0), closeTo(1, 1e-6));
    expect(_depth(tester), 0);
    Navigator.of(_in(tester, 0)).pop(42);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_key(0)), findsNothing);
    expect(await result, 42);
  });

  testWidgets('Reduce Motion while dragging keeps the sheet under the finger', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0, .85);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_key(0))),
    );
    await gesture.moveBy(const Offset(0, 32));
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    final held = _shown(tester, 0);
    expect(held, inExclusiveRange(.5, 1));

    await _reduceMotion(tester);
    expect(_shown(tester, 0), closeTo(held, 1e-6));
    await gesture.moveBy(const Offset(0, 50));
    await tester.pump();
    expect(_shown(tester, 0), inExclusiveRange(.5, held));
    await gesture.up();
    await tester.pump();
    expect(_shown(tester, 0), closeTo(1, 1e-6));
    expect(_depth(tester), 0);
    await tester.flingFrom(
      tester.getTopLeft(find.byKey(_key(0))) + const Offset(100, 48),
      const Offset(0, 480),
      2000,
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_key(0)), findsNothing);
  });

  testWidgets('nothing stands back on a tablet', (tester) async {
    for (final size in [_phone, const Size(2200, 3000)]) {
      await _pumpShell(tester, size: size);
      await _open(tester, 0, 0.85);
      await _open(tester, 1, 0.85, from: _in(tester, 0));
      final lower = find.byKey(_key(0));
      expect(
        tester.getRect(lower).width / tester.getSize(lower).width,
        size == _phone ? closeTo(0.95, 1e-6) : 1,
      );
      Navigator.of(_in(tester, 1)).pop();
      Navigator.of(_in(tester, 0)).pop();
      await tester.pumpAndSettle();
    }
  });
}
