import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/mornye_bar_anchor.dart';

final _navigator = GlobalKey<NavigatorState>();
const _leaving = Key('leaving');
const _arriving = Key('arriving');
const _content = Key('content');

const _leavingRest = Rect.fromLTWH(300, 50, 44, 44);
const _arrivingRest = Rect.fromLTWH(16, 50, 44, 44);

Widget _page({required Key button, required Rect rest}) => Stack(
  children: [
    Positioned.fromRect(
      rect: rest,
      child: MornyeBarAnchor(
        child: SizedBox.expand(
          key: button,
          child: const ColoredBox(color: Colors.red),
        ),
      ),
    ),
    Positioned(
      left: 100,
      top: 200,
      width: 50,
      height: 50,
      child: SizedBox.expand(
        key: button == _arriving ? _content : null,
        child: const ColoredBox(color: Colors.blue),
      ),
    ),
  ],
);

Future<void> _pump(WidgetTester tester, ThemeData theme) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: _navigator,
      theme: theme.copyWith(platform: TargetPlatform.iOS),
      home: _page(button: _leaving, rest: _leavingRest),
    ),
  );
  _navigator.currentState!.push(
    SteadyPageRoute<void>(
      builder: (_) => _page(button: _arriving, rest: _arrivingRest),
    ),
  );
  await tester.pump();
}

/// Whether a touch in the middle of [button]'s resting place reaches it.
bool _hits(WidgetTester tester, Key button, Rect rest) {
  final box = tester.renderObject(find.byKey(button, skipOffstage: false));
  final result = HitTestResult();
  tester.binding.hitTestInView(result, rest.center, tester.view.viewId);
  return result.path.any((entry) => identical(entry.target, box));
}

void main() {
  testWidgets('a Mornye page slides under its bar buttons, which cross-fade '
      'in place', (tester) async {
    await _pump(tester, MornyeTheme.build(Brightness.light));
    final route = ModalRoute.of(
      tester.element(find.byKey(_arriving, skipOffstage: false)),
    )!;
    while (route.animation!.value < 0.15) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final t = route.animation!.value;
    expect(t, lessThan(0.4));

    // The page moves; its button and the one below stay where they rest.
    expect(tester.getRect(find.byKey(_content)).left, greaterThan(100));
    expect(tester.getRect(find.byKey(_arriving)), _arrivingRest);
    // The leaving button shrinks away about its middle first.
    final leaving = tester.getRect(find.byKey(_leaving, skipOffstage: false));
    expect(leaving.center, _leavingRest.center);
    expect(
      leaving.width,
      moreOrLessEquals(
        _leavingRest.width *
            (1 -
                const Interval(0, 0.4, curve: Curves.easeInCubic).transform(t)),
      ),
    );
    expect(_hits(tester, _leaving, _leavingRest), isFalse);

    while (route.animation!.value < 0.6) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The arriving one grows in where it rests.
    final arriving = tester.getRect(find.byKey(_arriving));
    expect(arriving.center, _arrivingRest.center);
    expect(arriving.width, inExclusiveRange(0, _arrivingRest.width));

    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(_arriving)), _arrivingRest);
    expect(_hits(tester, _arriving, _arrivingRest), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material page takes its buttons along', (tester) async {
    await _pump(tester, AppTheme.light());
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getRect(find.byKey(_arriving)).left, greaterThan(16));
    await tester.pumpAndSettle();
  });
}
