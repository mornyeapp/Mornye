import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/on_screen_listener.dart';

class _Controller extends ScrollController {
  @override
  _Position createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _Position(physics: physics, context: context, oldPosition: oldPosition);

  int get listeners => (position as _Position).listeners;
}

class _Position extends ScrollPositionWithSingleContext {
  _Position({
    required super.physics,
    required super.context,
    required super.oldPosition,
  });

  int listeners = 0;

  @override
  void addListener(VoidCallback listener) {
    listeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners--;
    super.removeListener(listener);
  }
}

class _CountTransforms extends SingleChildRenderObjectWidget {
  const _CountTransforms({required this.count, required super.child});

  final VoidCallback count;

  @override
  RenderObject createRenderObject(BuildContext context) => _Box(count);
}

class _Box extends RenderProxyBox {
  _Box(this.count);

  final VoidCallback count;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    count();
    super.applyPaintTransform(child, transform);
  }
}

void main() {
  for (final direction in TextDirection.values) {
    testWidgets('a cached shelf follows both scroll axes (${direction.name})', (
      tester,
    ) async {
      final page = ScrollController();
      final shelf = ScrollController();
      final order = ValueNotifier(direction);
      addTearDown(page.dispose);
      addTearDown(shelf.dispose);
      addTearDown(order.dispose);
      final calls = <bool>[];
      final target = OnScreenListener(
        onChanged: calls.add,
        child: const SizedBox(width: 120, height: 56),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder(
            valueListenable: order,
            builder: (context, direction, child) =>
                Directionality(textDirection: direction, child: child!),
            child: ListView(
              controller: page,
              children: [
                SizedBox(
                  height: 338,
                  child: ListView.builder(
                    controller: shelf,
                    scrollDirection: Axis.horizontal,
                    itemCount: 5,
                    itemExtent: 380,
                    itemBuilder: (context, i) => Align(
                      alignment: AlignmentDirectional.topStart,
                      child: i == 0 ? target : const SizedBox(),
                    ),
                  ),
                ),
                const SizedBox(height: 1400),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(calls, isEmpty);
      // The section still paints, but its top row has left the screen.
      page.jumpTo(180);
      await tester.pump();
      expect(calls, [false]);
      shelf.jumpTo(180);
      await tester.pump();
      page.jumpTo(0);
      await tester.pump();
      expect(calls, [false]);
      shelf.jumpTo(0);
      await tester.pump();
      expect(calls, [false, true]);
      // The list can mirror a retained child without painting it again.
      order.value = direction == TextDirection.ltr
          ? TextDirection.rtl
          : TextDirection.ltr;
      await tester.pump();
      shelf.jumpTo(120);
      await tester.pump();
      expect(calls, [false, true, false]);
      shelf.jumpTo(119);
      await tester.pump();
      expect(calls, [false, true, false, true]);
      expect(find.byWidget(target), findsOneWidget);
    });
  }

  testWidgets('a page shares one scroll listener across distant rows', (
    tester,
  ) async {
    final page = _Controller();
    addTearDown(page.dispose);
    var transforms = 0;
    final calls = <(int, bool)>[];
    Future<void> show(int count) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: page,
              child: Column(
                children: [
                  for (var i = 0; i < count; i++)
                    _CountTransforms(
                      count: () => transforms++,
                      child: OnScreenListener(
                        onChanged: (seen) => calls.add((i, seen)),
                        child: const SizedBox(width: 300, height: 100),
                      ),
                    ),
                  const SizedBox(height: 1400),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await show(0);
    final empty = page.listeners;
    await show(1);
    final one = page.listeners;
    await show(200);
    final many = page.listeners;
    calls.clear();
    transforms = 0;
    expect(tester.binding.hasScheduledFrame, isFalse);
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }
    expect(transforms, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    for (var i = 1; i <= 8; i++) {
      page.jumpTo(i * 16);
      await tester.pump();
    }
    expect(calls, [(6, true), (0, false), (7, true)]);
    expect(one, empty + 1);
    expect(many, one);
    expect(transforms, lessThan(32));
    calls.clear();
    transforms = 0;
    page.jumpTo(18000);
    await tester.pump();
    expect(calls, [
      for (var i = 1; i <= 7; i++) (i, false),
      for (var i = 180; i < 186; i++) (i, true),
    ]);
    expect(transforms, lessThan(40));
    await show(0);
    expect(page.listeners, empty);
  });

  for (final sliver in [false, true]) {
    testWidgets(
      'a stationary viewport resizes over a column (sliver $sliver)',
      (tester) async {
        final height = ValueNotifier(80.0);
        final calls = <bool>[];
        addTearDown(height.dispose);
        final content = Column(
          children: [
            const SizedBox(height: 120),
            OnScreenListener(
              onChanged: calls.add,
              child: const SizedBox(width: 100, height: 60),
            ),
            const SizedBox(height: 1200),
          ],
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: ValueListenableBuilder(
                valueListenable: height,
                builder: (_, value, child) =>
                    SizedBox(height: value, child: child),
                child: sliver
                    ? CustomScrollView(
                        slivers: [SliverToBoxAdapter(child: content)],
                      )
                    : SingleChildScrollView(child: content),
              ),
            ),
          ),
        );
        expect(calls, [false]);
        height.value = 400;
        await tester.pump();
        expect(calls, [false, true]);
        height.value = 80;
        await tester.pump();
        expect(calls, [false, true, false]);
      },
    );
  }

  testWidgets('a trailing indicator beside a rail uses window coordinates', (
    tester,
  ) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    final calls = <bool>[];
    final target = OnScreenListener(
      onChanged: calls.add,
      child: const SizedBox.square(dimension: 16),
    );
    // Profile's songs sit in a pane whose MediaQuery excludes the rail.
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            const SizedBox(width: 96),
            Expanded(
              child: MediaQuery(
                data: const MediaQueryData(size: Size(704, 600)),
                child: ListView(
                  controller: page,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 44),
                        child: target,
                      ),
                    ),
                    const SizedBox(height: 1200),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    expect(tester.getTopLeft(find.byWidget(target)).dx, 740);
    expect(calls, isEmpty);
    page.jumpTo(16);
    await tester.pump();
    expect(calls, [false]);
    page.jumpTo(15);
    await tester.pump();
    expect(calls, [false, true]);
  });

  testWidgets('a smaller viewport clips the row and its horizontal shelf', (
    tester,
  ) async {
    final page = ScrollController();
    final shelf = ScrollController();
    addTearDown(page.dispose);
    addTearDown(shelf.dispose);
    final calls = <bool>[];
    final target = OnScreenListener(
      onChanged: calls.add,
      child: const SizedBox.square(dimension: 56),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 200,
            child: ListView(
              controller: page,
              children: [
                SizedBox(
                  height: 56,
                  child: ListView(
                    controller: shelf,
                    scrollDirection: Axis.horizontal,
                    children: [target, const SizedBox(width: 1000)],
                  ),
                ),
                const SizedBox(height: 1000),
              ],
            ),
          ),
        ),
      ),
    );
    expect(calls, isEmpty);
    // The whole row remains inside the window, above the viewport.
    page.jumpTo(100);
    await tester.pump();
    expect(
      tester.getTopLeft(find.byWidget(target, skipOffstage: false)).dy,
      100,
    );
    expect(calls, [false]);
    shelf.jumpTo(100);
    await tester.pump();
    page.jumpTo(0);
    await tester.pump();
    expect(calls, [false]);
    shelf.jumpTo(55);
    await tester.pump();
    expect(calls, [false, true]);
    shelf.jumpTo(56);
    await tester.pump();
    expect(calls, [false, true, false]);
  });

  testWidgets('a retained row follows a resized section above it', (
    tester,
  ) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    final above = ValueNotifier(100.0);
    addTearDown(above.dispose);
    final calls = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: page,
            children: [
              // An unrelated indicator can stay in place the whole time.
              OnScreenListener(
                onChanged: (_) {},
                child: const SizedBox(height: 40),
              ),
              ValueListenableBuilder(
                valueListenable: above,
                builder: (context, height, _) => SizedBox(height: height - 40),
              ),
              OnScreenListener(
                onChanged: calls.add,
                child: const SizedBox(height: 100),
              ),
              // The total height stays unchanged, so no scroll metrics
              // notification is sent when the row moves.
              ValueListenableBuilder(
                valueListenable: above,
                builder: (context, height, _) =>
                    SizedBox(height: 2200 - height),
              ),
            ],
          ),
        ),
      ),
    );
    // The row stays in the cache of a 600 px viewport.
    above.value = 700;
    await tester.pump();
    expect(calls, [false]);
    page.jumpTo(16);
    await tester.pump();
    expect(calls, [false]);
    above.value = 100;
    await tester.pump();
    expect(calls, [false, true]);
    page.jumpTo(0);
    await tester.pump();
    // In a single frame a small scroll and a large resize can coincide.
    above.value = 700;
    page.jumpTo(16);
    await tester.pump();
    expect(calls, [false, true, false]);
    above.value = 100;
    page.jumpTo(0);
    await tester.pump();
    expect(calls, [false, true, false, true]);
  });

  testWidgets('a scrolling row follows a resized sliver or viewport', (
    tester,
  ) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    final above = ValueNotifier(100.0);
    addTearDown(above.dispose);
    final room = ValueNotifier(600.0);
    addTearDown(room.dispose);
    final calls = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: room,
            builder: (_, height, child) =>
                SizedBox(height: height, child: child),
            child: CustomScrollView(
              controller: page,
              slivers: [
                SliverToBoxAdapter(
                  child: ValueListenableBuilder(
                    valueListenable: above,
                    builder: (_, height, _) => SizedBox(height: height),
                  ),
                ),
                SliverList.list(
                  children: [
                    OnScreenListener(
                      onChanged: calls.add,
                      child: const SizedBox(height: 100),
                    ),
                    const SizedBox(height: 2000),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The retained row stays at offset zero within its own sliver.
    above.value = 700;
    page.jumpTo(16);
    await tester.pump();
    expect(calls, [false]);
    above.value = 100;
    page.jumpTo(0);
    await tester.pump();
    expect(calls, [false, true]);

    // The window itself stays the same size as the viewport shrinks.
    room.value = 80;
    page.jumpTo(16);
    await tester.pump();
    expect(calls, [false, true, false]);
    room.value = 600;
    page.jumpTo(0);
    await tester.pump();
    expect(calls, [false, true, false, true]);
  });

  testWidgets('a taller Profile header moves a retained song out of view', (
    tester,
  ) async {
    final header = ValueNotifier(500.0);
    addTearDown(header.dispose);
    final calls = <bool>[];
    final target = OnScreenListener(
      onChanged: calls.add,
      child: const SizedBox.square(dimension: 16),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: ValueListenableBuilder(
                valueListenable: header,
                builder: (_, height, _) => SizedBox(height: height),
              ),
            ),
            SliverToBoxAdapter(
              child: FadeTransition(
                opacity: kAlwaysCompleteAnimation,
                child: Column(
                  children: [
                    const SizedBox(height: 90),
                    target,
                    const SizedBox(height: 1200),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    expect(tester.getTopLeft(find.byWidget(target)).dy, 590);
    expect(calls, isEmpty);
    // The note gains a line. The song section keeps its layer and size.
    header.value = 521;
    await tester.pump();
    expect(
      tester.getTopLeft(find.byWidget(target, skipOffstage: false)).dy,
      611,
    );
    expect(calls, [false]);
    header.value = 500;
    await tester.pump();
    expect(calls, [false, true]);
  });

  for (final action in ['complete', 'cancel', 'cover']) {
    testWidgets('a retained queue row follows the sheet entrance '
        '($action)', (tester) async {
      tester.view.physicalSize = const Size(390, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const Scaffold()),
      );
      final page = ScrollController();
      addTearDown(page.dispose);
      final first = <bool>[];
      final calls = <bool>[];
      var transforms = 0;
      final target = OnScreenListener(
        onChanged: calls.add,
        child: const SizedBox(height: 44),
      );
      // The same viewport slides in with the sheet. Its rows have no
      // reason to repaint as their position in the window changes.
      final queue = SizedBox(
        height: 340,
        child: ListView(
          controller: page,
          children: [
            OnScreenListener(
              onChanged: first.add,
              child: const SizedBox(height: 112),
            ),
            _CountTransforms(count: () => transforms++, child: target),
            const SizedBox(height: 1800),
          ],
        ),
      );
      final home = tester.element(find.byType(Scaffold));
      final navigator = Navigator.of(home);
      final closed = showAppModalBottomSheet<void>(
        context: home,
        isScrollControlled: true,
        builder: (_) => queue,
      );
      await tester.pump();
      expect(first, [false]);
      expect(calls, [false]);
      transforms = 0;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(transforms, 0);
      if (action == 'cover') {
        final cover = navigator.push<void>(
          PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => const SizedBox(),
          ),
        );
        await tester.pumpAndSettle();
        expect(calls, [false]);
        expect(transforms, 0);
        navigator.pop();
        await tester.pumpAndSettle();
        await cover;
      }
      if (action != 'cancel') {
        await tester.pumpAndSettle();
        expect(transforms, 1);
        expect(tester.getRect(find.byWidget(target)).bottom, lessThan(600));
        expect(first, [false, true]);
        expect(calls, [false, true]);
        page.jumpTo(156);
        await tester.pump();
        expect(calls.last, isFalse);
        page.jumpTo(155);
        await tester.pump();
        expect(calls.last, isTrue);
      }
      navigator.pop();
      await tester.pumpAndSettle();
      await closed;
      expect(find.byWidget(target, skipOffstage: false), findsNothing);
      if (action == 'cancel') expect(calls, [false]);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('a row can slide into place and reset for new results', (
    tester,
  ) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    final calls = <bool>[];
    final target = OnScreenListener(
      onChanged: calls.add,
      child: const SizedBox(height: 100),
    );
    Future<void> show(double shift, Color color, {double rest = 1800}) =>
        tester.pumpWidget(
          MaterialApp(
            home: ListView(
              controller: page,
              children: [
                Transform.translate(
                  offset: Offset(0, shift),
                  child: RepaintBoundary(
                    child: ColoredBox(color: color, child: target),
                  ),
                ),
                SizedBox(height: rest),
              ],
            ),
          ),
        );
    await show(600, Colors.blue);
    await show(0, Colors.teal);
    expect(calls, [false, true]);
    page.jumpTo(120);
    await tester.pump();
    expect(calls.last, isFalse);
    // A new batch of sleeves can reset the offset without a scroll event.
    page.position.correctPixels(0);
    await show(0, Colors.blue, rest: 2000);
    expect(tester.getTopLeft(find.byWidget(target, skipOffstage: false)).dy, 0);
    expect(calls.last, isTrue);
    page.jumpTo(120);
    await tester.pump();
    expect(calls.last, isFalse);
  });

  testWidgets('changing list length estimates skip distant cached rows', (
    tester,
  ) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    var transforms = 0;
    final calls = <(int, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            controller: page,
            itemCount: 5000,
            scrollCacheExtent: const ScrollCacheExtent.pixels(4000),
            itemBuilder: (context, i) => _CountTransforms(
              count: () => transforms++,
              child: OnScreenListener(
                onChanged: (seen) => calls.add((i, seen)),
                child: SizedBox(height: 95.0 + (i % 7) * 3),
              ),
            ),
          ),
        ),
      ),
    );
    calls.clear();
    transforms = 0;
    for (var i = 1; i <= 8; i++) {
      page.jumpTo(i * 96);
      await tester.pump();
    }
    expect(calls.where((call) => call.$2), [
      for (var i = 6; i <= 13; i++) (i, true),
    ]);
    expect(transforms, lessThan(64));
  });

  testWidgets('a replacement position takes over and disposal stops updates', (
    tester,
  ) async {
    final first = ScrollController();
    final second = _Controller();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final calls = <bool>[];
    final target = OnScreenListener(
      onChanged: calls.add,
      child: const SizedBox(width: 300, height: 100),
    );
    Future<void> show(ScrollController controller, {bool active = true}) =>
        tester.pumpWidget(
          MaterialApp(
            home: ListView(
              controller: controller,
              addAutomaticKeepAlives: false,
              addRepaintBoundaries: false,
              addSemanticIndexes: false,
              children: [
                KeepAlive(
                  keepAlive: true,
                  child: TickerMode(
                    enabled: active,
                    child: RepaintBoundary(child: target),
                  ),
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        );
    await show(first);
    first.jumpTo(100);
    await tester.pump();
    expect(calls, [false]);
    await show(second);
    expect(first.hasClients, isFalse);
    second.jumpTo(99);
    await tester.pump();
    expect(calls, [false, true]);
    second.jumpTo(1300);
    await tester.pump();
    expect(find.byWidget(target, skipOffstage: false), findsOneWidget);
    // A page can be covered and uncovered while the kept row has no
    // usable paint transform.
    final watchingFromAfar = second.listeners;
    await show(second, active: false);
    expect(second.listeners, watchingFromAfar - 1);
    await show(second);
    expect(second.listeners, watchingFromAfar);
    expect(calls, [false, true, false]);
    second.jumpTo(0);
    await tester.pump();
    expect(calls, [false, true, false, true]);
    final watched = second.listeners;
    await show(second, active: false);
    expect(second.listeners, watched - 1);
    await show(second);
    expect(second.listeners, watched);
    second.jumpTo(100);
    await tester.pumpWidget(const SizedBox());
    final before = calls.length;
    await tester.pump();
    expect(calls, hasLength(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a kept tab resumes its horizontal shelf after the page jump', (
    tester,
  ) async {
    final tabs = PageController();
    final shelf = ScrollController();
    final active = ValueNotifier(true);
    addTearDown(tabs.dispose);
    addTearDown(shelf.dispose);
    addTearDown(active.dispose);
    final calls = <bool>[];
    final target = OnScreenListener(
      onChanged: calls.add,
      child: const SizedBox(width: 80),
    );
    final tab = KeepAlive(
      keepAlive: true,
      child: ValueListenableBuilder(
        valueListenable: active,
        builder: (_, enabled, child) =>
            TickerMode(enabled: enabled, child: child!),
        child: ListView(
          controller: shelf,
          scrollDirection: Axis.horizontal,
          children: [target, const SizedBox(width: 1200)],
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PageView.custom(
          controller: tabs,
          childrenDelegate: SliverChildListDelegate(
            [tab, const SizedBox()],
            addAutomaticKeepAlives: false,
            addRepaintBoundaries: false,
            addSemanticIndexes: false,
          ),
        ),
      ),
    );
    expect(calls, isEmpty);
    active.value = false;
    await tester.pump();
    tabs.jumpToPage(1);
    await tester.pump();
    expect(find.byWidget(target, skipOffstage: false), findsOneWidget);
    // Material selects the tab while the previous page is still fading out.
    active.value = true;
    await tester.pump();
    expect(calls, [false]);
    tabs.jumpToPage(0);
    await tester.pump();
    expect(tester.getTopLeft(find.byWidget(target)), Offset.zero);
    expect(calls, [false, true]);
    shelf.jumpTo(80);
    await tester.pump();
    expect(calls, [false, true, false]);
  });

  testWidgets('tells when the page scrolls its child away and back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final page = ScrollController();
    addTearDown(page.dispose);
    final calls = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          controller: page,
          child: Column(
            children: [
              const SizedBox(height: 100),
              OnScreenListener(
                onChanged: calls.add,
                child: const SizedBox(height: 300, width: 400),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    // On screen from the start: nothing to tell.
    expect(calls, isEmpty);

    // Its last rows still show.
    page.jumpTo(390);
    await tester.pump();
    page.jumpTo(395);
    await tester.pump();
    expect(calls, isEmpty);

    // One jump past its last row is enough.
    page.jumpTo(420);
    await tester.pump();
    expect(calls, [false]);

    page.jumpTo(200);
    await tester.pump();
    expect(calls, [false, true]);
  });

  testWidgets('a section above that grows or shrinks without a scroll '
      'moves the child off and back on', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final above = ValueNotifier<double>(100);
    addTearDown(above.dispose);
    final calls = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          child: Column(
            children: [
              ValueListenableBuilder<double>(
                valueListenable: above,
                builder: (context, height, _) => SizedBox(height: height),
              ),
              OnScreenListener(
                onChanged: calls.add,
                child: const SizedBox(height: 300, width: 400),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(calls, isEmpty);

    above.value = 1000;
    await tester.pump();
    await tester.pump();
    expect(calls, [false]);

    above.value = 100;
    await tester.pump();
    await tester.pump();
    expect(calls, [false, true]);
  });

  for (final size in [0.8, 1.3]) {
    testWidgets('the screen edge is where it shows at Interface size $size', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final page = ScrollController();
      addTearDown(page.dispose);
      final calls = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              AdaptiveUiScaler(userScale: size, child: child!),
          home: SingleChildScrollView(
            controller: page,
            child: Column(
              children: [
                const SizedBox(height: 1100),
                OnScreenListener(
                  onChanged: calls.add,
                  child: const SizedBox(height: 300, width: 200),
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      // Below the bottom edge of the 800 px window.
      expect(calls, [false]);

      // Its top 100 px show above the bottom edge.
      page.jumpTo(1100 - (800 / size - 100));
      await tester.pump();
      await tester.pump();
      expect(calls, [false, true]);
    });
  }

  testWidgets('a page that opens scrolled past the child says so', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final page = ScrollController(initialScrollOffset: 900);
    addTearDown(page.dispose);
    final calls = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          controller: page,
          child: Column(
            children: [
              OnScreenListener(
                onChanged: calls.add,
                child: const SizedBox(height: 300, width: 400),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(calls, [false]);
  });
}
