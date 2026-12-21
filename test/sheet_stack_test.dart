import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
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
  bool still = false,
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
        child: child!,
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

/// Opens a sheet [share] of the screen tall, its body keyed by [level].
Future<void> _open(
  WidgetTester tester,
  int level,
  double share, {
  BuildContext? from,
  Widget Function(BuildContext context, double height)? body,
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
  await tester.pumpAndSettle();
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

void main() {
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
