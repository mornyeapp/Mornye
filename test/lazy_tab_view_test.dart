import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/lazy_tab_view.dart';
import 'package:mornye/widgets/motion_header_banner.dart';

// A single long pump simulates a missed frame at the start of a tab fade.
Future<void> _advance(WidgetTester tester, int milliseconds) async {
  for (var left = milliseconds; left > 0; left -= 10) {
    await tester.pump(Duration(milliseconds: left < 10 ? left : 10));
  }
}

void main() {
  testWidgets('root flights use only the selected tab during a quick switch', (
    tester,
  ) async {
    final root = GlobalKey<NavigatorState>();
    final selected = ValueNotifier(0);
    addTearDown(selected.dispose);
    final tabs = [for (var i = 0; i < 3; i++) GlobalKey<NavigatorState>()];
    final flights = <(int, HeroFlightDirection)>{};
    Widget cover(int tab) => Hero(
      tag: 'cover-$tab',
      flightShuttleBuilder: (_, _, direction, _, _) {
        flights.add((tab, direction));
        return const SizedBox.square(dimension: 48);
      },
      child: const SizedBox.square(dimension: 48),
    );
    final pages = [
      for (var tab = 0; tab < tabs.length; tab++)
        KeyedSubtree(
          key: ValueKey(tab),
          child: Navigator(
            key: tabs[tab],
            observers: [MaterialApp.createMaterialHeroController()],
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => Center(child: cover(tab)),
            ),
          ),
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: root,
        home: ValueListenableBuilder<int>(
          valueListenable: selected,
          builder: (_, index, _) => LazyTabView(
            index: index,
            fade: const AppMotionSpec(
              Duration(milliseconds: 140),
              Curves.linear,
            ),
            children: pages,
          ),
        ),
      ),
    );
    selected.value = 1;
    await tester.pumpAndSettle();
    selected.value = 2;
    await tester.pump();
    // All three tabs are mounted, one still fading out.
    root.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => Row(children: [for (var i = 0; i < 3; i++) cover(i)]),
      ),
    );
    await tester.pumpAndSettle();
    root.currentState!.pop();
    await tester.pumpAndSettle();
    expect(flights, {
      (2, HeroFlightDirection.push),
      (2, HeroFlightDirection.pop),
    });

    // A parked tab's own navigator can still fly its cover when resumed.
    tabs.first.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => Align(child: cover(0))),
    );
    await tester.pump();
    selected.value = 0;
    await tester.pumpAndSettle();
    expect(flights, contains((0, HeroFlightDirection.push)));
    tabs.first.currentState!.pop();
    await tester.pumpAndSettle();
    expect(flights, contains((0, HeroFlightDirection.pop)));
  });

  testWidgets(
    'Search preloads at idle without mounting other tabs or taking focus',
    (tester) async {
      final initialized = <String, int>{};
      final animation = AnimationController(vsync: tester)
        ..repeat(period: const Duration(seconds: 1));
      addTearDown(animation.dispose);
      final searchFocus = FocusNode();
      addTearDown(searchFocus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: LazyTabView(
            index: 0,
            preloadKeys: {const ValueKey('search')},
            children: [
              _Tab(
                key: const ValueKey('home'),
                name: 'home',
                initialized: initialized,
              ),
              _Tab(
                key: const ValueKey('library'),
                name: 'library',
                initialized: initialized,
              ),
              _Tab(
                key: const ValueKey('search'),
                name: 'search',
                initialized: initialized,
                focusNode: searchFocus,
              ),
            ],
          ),
        ),
      );
      tester.binding.handleEventLoopCallback();
      expect(initialized, {'home': 1});
      animation.stop();
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(initialized, {'home': 1, 'search': 1});
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(searchFocus.canRequestFocus, isFalse);
      searchFocus.requestFocus();
      await tester.pump();
      expect(searchFocus.hasFocus, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'visited Search retains text across switches, resize and Repo changes',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final initialized = <String, int>{};
      final selected = ValueNotifier('home');
      final showRepo = ValueNotifier(false);
      addTearDown(selected.dispose);
      addTearDown(showRepo.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: Listenable.merge([selected, showRepo]),
            builder: (context, _) {
              final names = [
                'home',
                'library',
                if (showRepo.value) 'repo',
                'search',
              ];
              return LazyTabView(
                index: names.indexOf(selected.value),
                children: [
                  for (final name in names)
                    _Tab(
                      key: ValueKey(name),
                      name: name,
                      initialized: initialized,
                    ),
                ],
              );
            },
          ),
        ),
      );
      selected.value = 'search';
      await tester.pump();
      await tester.enterText(
        find.byType(TextField).hitTestable(),
        'A retained query',
      );
      selected.value = 'library';
      await tester.pump();
      showRepo.value = true;
      tester.view.physicalSize = const Size(932, 430);
      await tester.pump();
      selected.value = 'search';
      await tester.pump();
      expect(find.text('A retained query'), findsOneWidget);
      showRepo.value = false;
      await tester.pump();
      expect(find.text('A retained query'), findsOneWidget);
      expect(initialized, {'home': 1, 'search': 1, 'library': 1});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an unrelated switch leaves a hidden tab alone until replaced', (
    tester,
  ) async {
    const key = ValueKey('library');
    const tabs = [Text('Home'), Text('Albums', key: key), Text('Search')];
    Future<void> show(int index, {List<Widget> children = tabs}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LazyTabView(
            index: index,
            fade: const AppMotionSpec(
              Duration(milliseconds: 140),
              Curves.linear,
            ),
            children: children,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(1);
    await show(0);
    final library = find.ancestor(
      of: find.text('Albums', skipOffstage: false),
      matching: find.byType(HiddenTabMediaQuery, skipOffstage: false),
    );
    final hidden = tester.widget(library);
    await show(2);
    expect(tester.widget(library), same(hidden));

    await show(
      0,
      children: const [
        Text('Home'),
        Text('Songs', key: key),
      ],
    );
    expect(find.text('Albums', skipOffstage: false), findsNothing);
    expect(find.text('Songs', skipOffstage: false), findsOneWidget);
  });

  testWidgets('hidden tab tickers pause and resume without remounting', (
    tester,
  ) async {
    final initialized = <String, int>{};
    final ticks = <String, int>{};
    final selected = ValueNotifier(0);
    addTearDown(selected.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<int>(
          valueListenable: selected,
          builder: (context, index, _) => LazyTabView(
            index: index,
            children: [
              for (final name in ['home', 'search'])
                _Tab(
                  key: ValueKey(name),
                  name: name,
                  initialized: initialized,
                  ticks: ticks,
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    selected.value = 1;
    await tester.pump();
    final homeTicks = ticks['home'];
    await tester.pump(const Duration(milliseconds: 100));
    expect(ticks['home'], homeTicks);
    expect(ticks['search'], greaterThan(0));
    selected.value = 0;
    await tester.pump();
    final searchTicks = ticks['search'];
    await tester.pump(const Duration(milliseconds: 100));
    expect(ticks['search'], searchTicks);
    expect(ticks['home'], greaterThan(homeTicks!));
    expect(initialized, {'home': 1, 'search': 1});
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden tabs ignore keyboard frames until shown', (tester) async {
    final initialized = <String, int>{};
    final insets = <String, List<double>>{};
    final selected = ValueNotifier(1);
    final keyboard = ValueNotifier(0.0);
    addTearDown(selected.dispose);
    addTearDown(keyboard.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ValueListenableBuilder<double>(
          valueListenable: keyboard,
          builder: (context, bottom, _) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(viewInsets: EdgeInsets.only(bottom: bottom)),
            child: child!,
          ),
        ),
        home: ValueListenableBuilder<int>(
          valueListenable: selected,
          builder: (context, index, _) => LazyTabView(
            index: index,
            children: [
              for (final name in ['home', 'search'])
                _Tab(
                  key: ValueKey(name),
                  name: name,
                  initialized: initialized,
                  insets: insets,
                ),
            ],
          ),
        ),
      ),
    );
    selected.value = 0;
    await tester.pump();
    insets.clear();
    for (final bottom in [100.0, 200.0, 300.0]) {
      keyboard.value = bottom;
      await tester.pump();
    }
    expect(insets, {
      'home': [100.0, 200.0, 300.0],
    });
    selected.value = 1;
    await tester.pump();
    expect(insets['search'], [300.0]);
    expect(initialized, {'home': 1, 'search': 1});
  });

  testWidgets('preloading waits on frames without queueing idle tasks', (
    tester,
  ) async {
    final initialized = <String, int>{};
    final animation = AnimationController(vsync: tester)
      ..repeat(period: const Duration(seconds: 1));
    addTearDown(animation.dispose);
    final oldStrategy = tester.binding.schedulingStrategy;
    var idleTasks = 0;
    tester.binding.schedulingStrategy =
        ({required priority, required scheduler}) {
          idleTasks++;
          return true;
        };
    addTearDown(() => tester.binding.schedulingStrategy = oldStrategy);
    await tester.pumpWidget(
      MaterialApp(
        home: LazyTabView(
          index: 0,
          preloadKeys: {const ValueKey('search')},
          children: [
            for (final name in ['home', 'search'])
              _Tab(key: ValueKey(name), name: name, initialized: initialized),
          ],
        ),
      ),
    );
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(idleTasks, 0);
    expect(initialized, {'home': 1});
    animation.stop();
    await tester.pumpAndSettle();
    expect(initialized, {'home': 1, 'search': 1});
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.handleEventLoopCallback(), isFalse);
  });

  testWidgets('pending preload is harmless after removal and disposal', (
    tester,
  ) async {
    final initialized = <String, int>{};
    final animation = AnimationController(vsync: tester)
      ..repeat(period: const Duration(seconds: 1));
    addTearDown(animation.dispose);
    final preload = ValueNotifier(true);
    addTearDown(preload.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: preload,
          builder: (context, enabled, _) => LazyTabView(
            index: 0,
            preloadKeys: enabled ? {const ValueKey('search')} : {},
            children: [
              for (final name in ['home', 'search'])
                _Tab(key: ValueKey(name), name: name, initialized: initialized),
            ],
          ),
        ),
      ),
    );
    preload.value = false;
    await tester.pump();
    animation.stop();
    await tester.pumpAndSettle();
    expect(initialized, {'home': 1});
    animation.repeat(period: const Duration(seconds: 1));
    preload.value = true;
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    animation.stop();
    await tester.pumpAndSettle();
    expect(initialized, {'home': 1});
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'hidden resize freezes size but retains scroll and accessibility',
    (tester) async {
      final selected = ValueNotifier(1);
      final media = ValueNotifier(const MediaQueryData(size: Size(1000, 800)));
      final scroll = ScrollController();
      addTearDown(selected.dispose);
      addTearDown(media.dispose);
      addTearDown(scroll.dispose);
      final samples = <(Size, double)>[];
      final children = [
        const SizedBox(key: ValueKey('home')),
        Builder(
          key: const ValueKey('search'),
          builder: (context) {
            final size = MediaQuery.sizeOf(context);
            final scale = MediaQuery.textScalerOf(context).scale(14);
            samples.add((size, scale));
            return ListView.builder(
              controller: scroll,
              itemCount: 100,
              itemExtent: 50,
              itemBuilder: (_, index) => Text('Song $index'),
            );
          },
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<MediaQueryData>(
            valueListenable: media,
            builder: (context, data, child) =>
                MediaQuery(data: data, child: child!),
            child: ValueListenableBuilder<int>(
              valueListenable: selected,
              builder: (context, index, _) =>
                  LazyTabView(index: index, children: children),
            ),
          ),
        ),
      );
      scroll.jumpTo(1000);
      await tester.pump();
      selected.value = 0;
      await tester.pump();
      samples.clear();
      for (var frame = 0; frame < 10; frame++) {
        media.value = media.value.copyWith(size: Size(1010 + frame * 10, 800));
        await tester.pump();
      }
      expect(samples, isEmpty);
      expect(scroll.offset, 1000);
      media.value = media.value.copyWith(textScaler: TextScaler.linear(2));
      await tester.pump();
      expect(samples, [(const Size(1000, 800), 28.0)]);
      samples.clear();
      selected.value = 1;
      await tester.pump();
      expect(samples, [(const Size(1100, 800), 28.0)]);
      expect(scroll.offset, 1000);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('only visible tabs lay out during a live resize', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    final selected = ValueNotifier(0);
    addTearDown(selected.dispose);
    final sizes = <Size>[];
    final children = [
      LayoutBuilder(
        builder: (context, constraints) {
          sizes.add(constraints.biggest);
          return const Text('Library');
        },
      ),
      const Text('Search'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<int>(
          valueListenable: selected,
          builder: (context, index, _) => LazyTabView(
            index: index,
            fade: const AppMotionSpec(
              Duration(milliseconds: 150),
              Curves.linear,
            ),
            children: children,
          ),
        ),
      ),
    );
    final library = tester.element(find.text('Library'));
    selected.value = 1;
    await tester.pump();
    // The outgoing page still needs to cover the whole viewport.
    tester.view.physicalSize = const Size(1250, 800);
    await tester.pump(const Duration(milliseconds: 50));
    expect(sizes.last, const Size(1250, 800));
    await tester.pumpAndSettle();
    sizes.clear();
    for (var frame = 1; frame <= 10; frame++) {
      tester.view.physicalSize = Size(1250 - frame * 10, 800 - frame * 5);
      await tester.pump();
    }
    expect(sizes, isEmpty);
    expect(tester.getSize(find.text('Search')), const Size(1150, 750));
    selected.value = 0;
    await tester.pump();
    expect(sizes, [const Size(1150, 750)]);
    expect(tester.element(find.text('Library')), same(library));
    await tester.pumpAndSettle();
  });

  testWidgets('loading a tab leaves its first frame visible at 120 Hz', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    Future<void> show(int index) => tester.pumpWidget(
      MaterialApp(
        home: LazyTabView(
          index: index,
          fade: const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
          children: const [Text('Home'), Text('Search')],
        ),
      ),
    );
    await show(0);
    await show(1);
    await tester.pump(const Duration(milliseconds: 120));
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.text('Search'),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, closeTo(8333 / 150000, 0.001));
    // Recover the missed ticks in small steps, even after the opening.
    const tick = Duration(microseconds: 8333);
    for (var i = 0; i < 7; i++) {
      await tester.pump(tick);
    }
    final before = fade.opacity.value;
    await tester.pump(tick * 4);
    expect(fade.opacity.value - before, inExclusiveRange(0, 2 * 8333 / 150000));
    await tester.pumpAndSettle();
    expect(fade.opacity.value, 1);
    final home = tester.widget<Visibility>(
      find
          .ancestor(of: find.text('Home'), matching: find.byType(Visibility))
          .first,
    );
    expect(home.visible, isFalse);
  });

  testWidgets('a quick return keeps the visible mix and skips a fleeting tab', (
    tester,
  ) async {
    const fade = AppMotionSpec(Duration(milliseconds: 200), Curves.easeInOut);
    Future<void> select(int index, {bool motion = true}) => tester.pumpWidget(
      MaterialApp(
        home: LazyTabView(
          index: index,
          fade: motion ? fade : null,
          children: const [
            Text('Home', key: ValueKey('Home')),
            Text('Library', key: ValueKey('Library')),
            Text('Search', key: ValueKey('Search')),
          ],
        ),
      ),
    );
    double opacity(String name) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(name),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    bool visible(String name) => tester
        .widget<Visibility>(
          find.byWidgetPredicate(
            (w) => w is Visibility && w.key == ValueKey(name),
          ),
        )
        .visible;

    await select(0);
    await select(1);
    await _advance(tester, 60);
    final part = opacity('Library');
    expect(part, inExclusiveRange(0, 0.5));
    await select(0);
    expect(opacity('Home'), closeTo(1 - part, 0.001));
    expect(opacity('Library'), 1);
    await _advance(tester, 60);
    expect(visible('Library'), isFalse);
    expect(opacity('Home'), 1);

    await select(1);
    await tester.pump(const Duration(milliseconds: 20));
    await select(2);
    expect(visible('Home'), isTrue);
    expect(visible('Library'), isFalse);
    expect(opacity('Search'), 0);
    await select(2, motion: false);
    expect(visible('Home'), isFalse);
    expect(opacity('Search'), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('only the inactive tab is cached through a quick return', (
    tester,
  ) async {
    final taps = <String>[];
    final labels = ['Home', 'Library', 'Search'];
    final pages = [
      for (final name in labels)
        GestureDetector(
          key: ValueKey(name),
          behavior: HitTestBehavior.opaque,
          onTap: () => taps.add(name),
          child: Text(name),
        ),
    ];
    Future<void> show(int index, {bool motion = true}) => tester.pumpWidget(
      MaterialApp(
        home: LazyTabView(
          index: index,
          cacheLeaving: true,
          fade: motion
              ? const AppMotionSpec(Duration(milliseconds: 200), Curves.linear)
              : null,
          children: pages,
        ),
      ),
    );
    Finder above(String name, Type type) => find
        .ancestor(
          of: find.text(name, skipOffstage: false),
          matching: find.byType(type, skipOffstage: false),
        )
        .first;
    bool cached(String name) => tester
        .widget<SnapshotWidget>(above(name, SnapshotWidget))
        .controller
        .allowSnapshotting;
    double opacity(String name) => tester
        .widget<FadeTransition>(above(name, FadeTransition))
        .opacity
        .value;

    await show(0);
    final home = tester.element(find.text('Home'));
    expect(cached('Home'), isFalse);
    await show(1);
    await _advance(tester, 50);
    expect(cached('Home'), isTrue);
    expect(cached('Library'), isFalse);
    expect(opacity('Home'), closeTo(0.75, 0.001));
    expect(opacity('Library'), 1);
    await tester.tapAt(tester.getCenter(find.byType(LazyTabView)));
    expect(taps, ['Library']);

    await show(0);
    expect(cached('Home'), isFalse);
    expect(cached('Library'), isTrue);
    expect(opacity('Library'), closeTo(0.25, 0.001));
    expect(tester.element(find.text('Home')), same(home));
    await tester.pumpAndSettle();
    expect(cached('Library'), isFalse);

    await show(1);
    await tester.pump(const Duration(milliseconds: 20));
    await show(2);
    expect(cached('Home'), isTrue);
    expect(cached('Library'), isFalse);
    expect(cached('Search'), isFalse);
    await show(2, motion: false);
    expect(cached('Home'), isFalse);
    expect(opacity('Search'), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a fading tab releases its image for video, a hidden surface '
      'or memory pressure', (tester) async {
    const surface = MethodChannel('com.zarz.mornye/surface');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(surface, (_) async => true);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(() {
      messenger.setMockMethodCallHandler(surface, null);
      MotionHeaderBanner.activeVideoCount.value = 0;
      RasterSnapshots.debugReset();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    await RasterSnapshots.start();
    Future<void> show(int index) => tester.pumpWidget(
      MaterialApp(
        home: LazyTabView(
          index: index,
          cacheLeaving: true,
          fade: const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
          children: const [Text('Home'), Text('Library')],
        ),
      ),
    );

    await show(0);
    await show(1);
    final picture = tester
        .widget<SnapshotWidget>(
          find
              .ancestor(
                of: find.text('Home'),
                matching: find.byType(SnapshotWidget),
              )
              .first,
        )
        .controller;
    expect(picture.allowSnapshotting, isTrue);
    MotionHeaderBanner.activeVideoCount.value = 1;
    expect(picture.allowSnapshotting, isFalse);
    MotionHeaderBanner.activeVideoCount.value = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(picture.allowSnapshotting, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(picture.allowSnapshotting, isTrue);
    tester.binding.handleMemoryPressure();
    expect(picture.allowSnapshotting, isFalse);
    await show(1);
    expect(picture.allowSnapshotting, isFalse);
    await tester.pumpAndSettle();
    expect(picture.allowSnapshotting, isFalse);
    await show(0);
    await tester.pumpAndSettle();
    await show(1);
    expect(picture.allowSnapshotting, isTrue);
    await tester.pumpAndSettle();
    expect(picture.allowSnapshotting, isFalse);
  });

  testWidgets('a tab fade uses one opacity layer in either direction', (
    tester,
  ) async {
    final selected = ValueNotifier(0);
    addTearDown(selected.dispose);
    const fade = AppMotionSpec(Duration(milliseconds: 150), Curves.linear);
    final taps = <String>[];
    Widget tab(String name) => GestureDetector(
      key: ValueKey(name),
      behavior: HitTestBehavior.opaque,
      onTap: () => taps.add(name),
      child: Text(name),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<int>(
          valueListenable: selected,
          builder: (context, index, _) => LazyTabView(
            index: index,
            fade: fade,
            children: [tab('home'), tab('library')],
          ),
        ),
      ),
    );
    double opacity(String name) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(name, skipOffstage: false),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    selected.value = 1;
    await tester.pump();
    await _advance(tester, 75);
    expect(opacity('home'), 1);
    expect(opacity('library'), closeTo(0.5, 0.01));
    // Only the tab shown takes touches while the other fades.
    await tester.tapAt(tester.getCenter(find.byType(LazyTabView)));
    expect(taps, ['library']);
    bool shown(String name) => tester
        .widget<Visibility>(
          find.byWidgetPredicate(
            (widget) => widget is Visibility && widget.key == ValueKey(name),
          ),
        )
        .visible;
    expect((shown('home'), shown('library')), (true, true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect((shown('home'), shown('library')), (false, true));
    expect(opacity('library'), 1);

    selected.value = 0;
    await tester.pump();
    await _advance(tester, 75);
    expect(opacity('home'), closeTo(0.5, 0.01));
    expect(opacity('library'), 1);
    await tester.tapAt(tester.getCenter(find.byType(LazyTabView)));
    expect(taps, ['library', 'home']);
    await tester.pumpAndSettle();

    // Without a fade the tabs swap in one frame.
    await tester.pumpWidget(
      MaterialApp(
        home: LazyTabView(index: 1, children: [tab('home'), tab('library')]),
      ),
    );
    expect((shown('home'), shown('library')), (false, true));
    expect(opacity('library'), 1);
    expect(tester.takeException(), isNull);
  });
}

class _Tab extends StatefulWidget {
  const _Tab({
    super.key,
    required this.name,
    required this.initialized,
    this.focusNode,
    this.ticks,
    this.insets,
  });

  final String name;
  final Map<String, int> initialized;
  final FocusNode? focusNode;
  final Map<String, int>? ticks;

  /// Keyboard insets this tab's content was built with.
  final Map<String, List<double>>? insets;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> with SingleTickerProviderStateMixin {
  final _text = TextEditingController();
  AnimationController? _animation;

  @override
  void initState() {
    super.initState();
    widget.initialized.update(
      widget.name,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
    if (widget.ticks != null) {
      _animation = AnimationController(vsync: this)
        ..addListener(
          () => widget.ticks!.update(
            widget.name,
            (count) => count + 1,
            ifAbsent: () => 1,
          ),
        )
        ..repeat(period: const Duration(seconds: 1));
    }
  }

  @override
  void dispose() {
    _animation?.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Builder(
    builder: (context) {
      final bottom = MediaQuery.viewInsetsOf(context).bottom;
      widget.insets?.putIfAbsent(widget.name, () => []).add(bottom);
      return Scaffold(
        body: TextField(controller: _text, focusNode: widget.focusNode),
      );
    },
  );
}
