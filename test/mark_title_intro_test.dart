import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/motion/mark_title_intro.dart';

const _title = 'Good evening';

Widget _app({
  ThemeData? theme,
  bool reduceMotion = false,
  ValueNotifier<bool>? shown,
}) {
  final visible = shown ?? ValueNotifier(true);
  return MaterialApp(
    theme: theme ?? AppTheme.dark(),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: ValueListenableBuilder(
          valueListenable: visible,
          builder: (context, on, child) =>
              TickerMode(enabled: on, child: child!),
          child: Scaffold(
            body: CustomScrollView(
              slivers: [
                const MarkTitleIntro(
                  child: AppSliverHeader.tabRoot(title: _title),
                ),
                SliverToBoxAdapter(child: Container(height: 3000)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void _phone(WidgetTester tester, {Size size = const Size(1080, 2340)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

/// Whether the title paints through the intro's mark.
bool _marked(WidgetTester tester) =>
    tester.renderObject(find.text(_title)).parent.runtimeType.toString() ==
    '_RenderMarkTitle';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 80 && tester.binding.transientCallbackCount > 0; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  tearDown(() => MarkTitleIntro.armed = false);

  testWidgets('a launch turns the mark into the title once', (tester) async {
    _phone(tester);
    MarkTitleIntro.armed = true;
    await tester.pumpWidget(_app());
    final rest = tester.getRect(find.text(_title));

    expect(MarkTitleIntro.armed, isFalse);
    expect(_marked(tester), isTrue);
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 500));
    // Paint only: the title keeps its place through the turn.
    expect(tester.getRect(find.text(_title)), rest);

    await _settle(tester);
    expect(_marked(tester), isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.getRect(find.text(_title)), rest);

    // A second Home, as after a rebuild, does not play it again.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app());
    expect(_marked(tester), isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('without a launch nothing plays', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app());
    expect(_marked(tester), isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('reduced motion shows the title at once', (tester) async {
    _phone(tester);
    MarkTitleIntro.armed = true;
    await tester.pumpWidget(_app(reduceMotion: true));
    expect(MarkTitleIntro.armed, isFalse);
    expect(_marked(tester), isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('Mornye and tablets show the title at once', (tester) async {
    _phone(tester);
    MarkTitleIntro.armed = true;
    await tester.pumpWidget(_app(theme: MornyeTheme.build(Brightness.dark)));
    expect(_marked(tester), isFalse);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(const SizedBox());
    // 1455 by 873 points: a tablet.
    _phone(tester, size: const Size(4000, 2400));
    MarkTitleIntro.armed = true;
    await tester.pumpWidget(_app());
    expect(_marked(tester), isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a hidden Home keeps the launch until it shows', (tester) async {
    _phone(tester);
    MarkTitleIntro.armed = true;
    final shown = ValueNotifier(false);
    await tester.pumpWidget(_app(shown: shown));
    expect(MarkTitleIntro.armed, isTrue);
    expect(_marked(tester), isFalse);

    shown.value = true;
    await tester.pump();
    expect(MarkTitleIntro.armed, isFalse);
    expect(_marked(tester), isTrue);
    await _settle(tester);
  });

  testWidgets('left mid-way it holds, and is done on return', (tester) async {
    _phone(tester);
    MarkTitleIntro.armed = true;
    final shown = ValueNotifier(true);
    await tester.pumpWidget(_app(shown: shown));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_marked(tester), isTrue);

    shown.value = false;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.transientCallbackCount, 0);
    expect(_marked(tester), isTrue);

    shown.value = true;
    await tester.pump(const Duration(milliseconds: 16));
    expect(_marked(tester), isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('the mark rides the title through a scroll', (tester) async {
    _phone(tester);
    MarkTitleIntro.armed = true;
    await tester.pumpWidget(_app());
    for (var i = 0; i < 26; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final gesture = await tester.startGesture(const Offset(200, 400));
    for (var i = 0; i < 3; i++) {
      await gesture.moveBy(const Offset(0, -14));
      await tester.pump(const Duration(milliseconds: 16));
      expect(_marked(tester), isTrue);
    }
    await gesture.up();
    await _settle(tester);
    expect(_marked(tester), isFalse);
    expect(tester.takeException(), isNull);
  });
}
