import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';

final _selecting = ValueNotifier(false);
final _mounted = ValueNotifier(true);

/// A page that shows its bar while [_selecting] and goes away with
/// [_mounted].
class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final _overlay = SelectionOverlayController();
  var _taps = 0;

  @override
  void initState() {
    super.initState();
    _selecting.addListener(_sync);
  }

  void _sync() {
    if (_selecting.value) {
      _overlay.show(
        context,
        (_) => SizedBox(
          height: 150,
          child: TextButton(
            onPressed: () => _taps++,
            child: Text('Bar $_taps'),
          ),
        ),
      );
    } else {
      _overlay.hide();
    }
  }

  @override
  void dispose() {
    _selecting.removeListener(_sync);
    _overlay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

Widget _shell({bool mornye = false}) {
  final chromeKey = GlobalKey();
  return MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
    home: SelectionOverlayHost(
      bottomBarKey: chromeKey,
      child: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: _mounted,
          builder: (_, mounted, _) =>
              mounted ? const _Page() : const SizedBox.expand(),
        ),
        bottomNavigationBar: SizedBox(
          key: chromeKey,
          height: 140,
          child: const SelectionCoveredChrome(child: Text('Chrome')),
        ),
      ),
    ),
  );
}

double _barOpacity(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find
          .descendant(
            of: find.byType(AnimatedSelectionBottomBar),
            matching: find.byType(FadeTransition),
          )
          .first,
    )
    .opacity
    .value;

double _chromeOpacity(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find.descendant(
        of: find.byType(SelectionCoveredChrome),
        matching: find.byType(FadeTransition),
      ),
    )
    .opacity
    .value;

void main() {
  setUp(() {
    MotionPace.speed = 1;
    _selecting.value = false;
    _mounted.value = true;
  });

  testWidgets('a Material phone bar fades out over the chrome as it comes '
      'back, and takes no taps meanwhile', (tester) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_shell());
    expect(_chromeOpacity(tester), 1);
    final chromeRest = tester.getTopLeft(find.text('Chrome')).dy;

    _selecting.value = true;
    await tester.pump();
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      // One move on one clock: what the bar gains the chrome loses, and
      // the chrome sinks as the bar rises.
      expect(_chromeOpacity(tester), inExclusiveRange(0, 1));
      expect(
        _barOpacity(tester) + _chromeOpacity(tester),
        moreOrLessEquals(1, epsilon: 0.01),
      );
      expect(
        tester.getTopLeft(find.text('Chrome')).dy,
        greaterThan(chromeRest),
      );
    }
    await tester.pumpAndSettle();
    expect(_chromeOpacity(tester), 0);
    expect(_barOpacity(tester), 1);

    _selecting.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Not cut: the bar is still there, on its way out, on the chrome's
    // clock the other way.
    expect(find.text('Bar 0'), findsOneWidget);
    expect(_barOpacity(tester), inExclusiveRange(0.3, 1));
    expect(_chromeOpacity(tester), inExclusiveRange(0, 0.7));
    expect(
      _barOpacity(tester) + _chromeOpacity(tester),
      moreOrLessEquals(1, epsilon: 0.01),
    );
    await tester.tap(find.text('Bar 0'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Bar 0'), findsNothing);
    expect(_chromeOpacity(tester), 1);

    // Shown again, the bar was not tapped while it left.
    _selecting.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Bar 0'), findsOneWidget);
  });

  testWidgets('a bar covered while it leaves stays gone, and a selection '
      'made again shows whole', (tester) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_shell());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    Future<void> leaveUnderCover() async {
      _selecting.value = true;
      await tester.pumpAndSettle();
      _selecting.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      navigator.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const SizedBox()),
      );
      await tester.pumpAndSettle();
      navigator.pop();
    }

    await leaveUnderCover();
    await tester.pumpAndSettle();
    expect(find.text('Bar 0'), findsNothing);
    expect(_chromeOpacity(tester), 1);

    await leaveUnderCover();
    // The page asks for its selection back as the cover goes.
    await tester.pump();
    _selecting.value = true;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Bar 0'), findsOneWidget);
    expect(_barOpacity(tester), 1);
  });

  testWidgets('a dialog over a phone bar leaves it in place, and a selection '
      'ended under it still plays the exit', (tester) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_shell());
    _selecting.value = true;
    await tester.pumpAndSettle();
    final dialog = showDialog<void>(
      context: tester.element(find.byType(_Page)),
      builder: (_) => const AlertDialog(title: Text('Delete?')),
    );
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(_barOpacity(tester), 1);
      expect(_chromeOpacity(tester), 0);
    }
    expect(find.text('Bar 0').hitTestable(), findsNothing);
    _selecting.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(_barOpacity(tester), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.text('Bar 0'), findsNothing);
    expect(_chromeOpacity(tester), 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await dialog;
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bar whose page goes away leaves at once', (tester) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_shell());
    _selecting.value = true;
    await tester.pumpAndSettle();
    _mounted.value = false;
    await tester.pump();
    await tester.pump();
    expect(find.byType(AnimatedSelectionBottomBar), findsNothing);
  });

  testWidgets('Mornye keeps the instant exit', (tester) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_shell(mornye: true));
    _selecting.value = true;
    await tester.pumpAndSettle();
    _selecting.value = false;
    await tester.pump();
    expect(find.byType(AnimatedSelectionBottomBar), findsNothing);
  });

  testWidgets('a Material tablet bar leaves as the phone bar does', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_shell());
    _selecting.value = true;
    await tester.pumpAndSettle();
    _selecting.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('Bar 0'), findsOneWidget);
    expect(_barOpacity(tester), inExclusiveRange(0.3, 1));
    await tester.pumpAndSettle();
    expect(find.text('Bar 0'), findsNothing);
  });
}
