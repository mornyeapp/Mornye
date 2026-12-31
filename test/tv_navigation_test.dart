import 'package:audio_service/audio_service.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EButtonGroup, M3ESlider;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/mornye_level_slider.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:mornye/widgets/tv_shell.dart';

class _Controller implements MusicPlayerController {
  final calls = <String>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingScope extends FocusScopeNode {
  int walks = 0;

  @override
  Iterable<FocusNode> get traversalDescendants {
    walks++;
    return super.traversalDescendants;
  }
}

void main() {
  late _Controller controller;

  setUp(() {
    debugAndroidTvOverride = true;
    controller = _Controller();
  });
  tearDown(() => debugAndroidTvOverride = null);

  Future<void> pumpTv(
    WidgetTester tester,
    Widget child, {
    bool mornye = false,
    bool productionMetrics = false,
  }) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicPlayerControllerProvider.overrideWithValue(controller),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(null),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState()),
          ),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(navigationMode: NavigationMode.directional),
            child: productionMetrics
                ? AdaptiveUiScaler(
                    child: SafeArea(
                      minimum: const EdgeInsets.symmetric(
                        horizontal: 40,
                        vertical: 24,
                      ),
                      child: TvNavigation(child: child!),
                    ),
                  )
                : TvNavigation(child: child!),
          ),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  testWidgets('empty TV pages back off and still focus late content', (
    tester,
  ) async {
    final scope = _CountingScope();
    final ready = ValueNotifier(false);
    final target = FocusNode();
    addTearDown(scope.dispose);
    addTearDown(ready.dispose);
    addTearDown(target.dispose);
    await pumpTv(
      tester,
      FocusScope(
        node: scope,
        child: ValueListenableBuilder(
          valueListenable: ready,
          builder: (context, available, _) => available
              ? TextButton(
                  focusNode: target,
                  onPressed: () {},
                  child: const Text('Ready'),
                )
              : const Text('Loading'),
        ),
      ),
    );
    scope.requestFocus();
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final initial = scope.walks;
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(scope.walks - initial, inInclusiveRange(9, 11));
    ready.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(target.hasPrimaryFocus, isTrue);
    final focused = scope.walks;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(scope.walks, focused);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('remote enters a touch tile, presses it or opens its menu', (
    tester,
  ) async {
    var taps = 0;
    var menus = 0;
    await pumpTv(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: TvTapTarget(
          onTap: () => taps++,
          onLongPress: () => menus++,
          child: const SizedBox(width: 160, height: 160, child: Text('Album')),
        ),
      ),
    );
    await key(tester, LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    expect(taps, 0);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect((taps, menus), (1, 0));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    expect((taps, menus), (1, 1));
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect((taps, menus), (1, 1));
    await key(tester, LogicalKeyboardKey.contextMenu);
    expect((taps, menus), (1, 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a held OK does what a long press does on rows and regions', (
    tester,
  ) async {
    final calls = <String>[];
    await pumpTv(
      tester,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => calls.add('row'),
            onLongPress: () => calls.add('row menu'),
            child: const SizedBox(height: 60, child: Text('Row')),
          ),
          DesktopContextMenuRegion(
            onContextMenu: (_) => calls.add('region menu'),
            child: InkWell(
              onTap: () => calls.add('region'),
              child: const SizedBox(height: 60, child: Text('Region')),
            ),
          ),
          TextButton(
            onPressed: () => calls.add('button'),
            child: const Text('Button'),
          ),
        ],
      ),
    );
    Future<void> hold() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pump();
    }

    for (var i = 0; i < 3; i++) {
      if (i != 0) await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      await hold();
      await key(tester, LogicalKeyboardKey.contextMenu);
    }
    expect(calls, [
      'row', 'row menu', 'row menu', //
      'region', 'region menu', 'region menu', //
      // A button has no menu: holding presses it once, not repeatedly.
      'button', 'button',
    ]);
    expect(tester.takeException(), isNull);
  });

  for (final press in [
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.gameButtonA,
  ]) {
    testWidgets('a held ${press.keyLabel} leaves the opened menu open', (
      tester,
    ) async {
      var chosen = 0;
      await pumpTv(
        tester,
        Builder(
          builder: (context) => InkWell(
            onTap: () {},
            onLongPress: () => showContextMenu(
              context,
              position: const Offset(200, 100),
              groups: [
                [
                  ContextMenuAction(
                    icon: Icons.album,
                    label: 'First',
                    onSelected: () => chosen++,
                  ),
                ],
              ],
            ),
            child: const SizedBox(width: 160, height: 60, child: Text('Row')),
          ),
        ),
      );
      await key(tester, LogicalKeyboardKey.arrowDown);
      await tester.sendKeyDownEvent(press);
      for (var i = 0; i < 10; i++) {
        await tester.sendKeyRepeatEvent(press);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.sendKeyUpEvent(press);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('First'), findsOneWidget);
      expect(chosen, 0);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, press);
      await tester.pump(const Duration(milliseconds: 400));
      expect(chosen, 1);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    for (final text in ['', 'abc']) {
      testWidgets('arrows leave a text field, Mornye: $mornye "$text"', (
        tester,
      ) async {
        final controller = TextEditingController(text: text);
        final nodes = {
          for (final name in ['up', 'left', 'field', 'right', 'down'])
            name: FocusNode(debugLabel: name),
        };
        addTearDown(controller.dispose);
        for (final node in nodes.values) {
          addTearDown(node.dispose);
        }
        Widget button(String name) => TextButton(
          focusNode: nodes[name],
          onPressed: () {},
          child: Text(name),
        );
        await pumpTv(
          tester,
          Column(
            children: [
              button('up'),
              Row(
                children: [
                  button('left'),
                  Expanded(
                    child: TextField(
                      focusNode: nodes['field'],
                      controller: controller,
                    ),
                  ),
                  button('right'),
                ],
              ),
              button('down'),
            ],
          ),
          mornye: mornye,
        );
        String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
        for (final (arrow, name, caret) in [
          (LogicalKeyboardKey.arrowUp, 'up', 1),
          (LogicalKeyboardKey.arrowDown, 'down', 1),
          (LogicalKeyboardKey.arrowLeft, 'left', 0),
          (LogicalKeyboardKey.arrowRight, 'right', text.length),
        ]) {
          nodes['field']!.requestFocus();
          await tester.pump();
          controller.selection = TextSelection.collapsed(
            offset: caret.clamp(0, text.length),
          );
          await tester.pump();
          await key(tester, arrow);
          expect(focused(), name, reason: arrow.keyLabel);
        }
        if (text.isEmpty) return;
        // Inside the text the arrows move the caret, and a held one stops
        // at its end.
        nodes['field']!.requestFocus();
        await tester.pump();
        controller.selection = const TextSelection.collapsed(offset: 1);
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(controller.selection.extentOffset, 2);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
        for (var i = 0; i < 5; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(focused(), 'field');
        expect(controller.selection.extentOffset, 3);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a long text is walked line by line before it is left', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'one\ntwo\nthree');
    final field = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(field.dispose);
    await pumpTv(
      tester,
      Column(
        children: [
          TextField(focusNode: field, controller: controller, maxLines: null),
          TextButton(onPressed: () {}, child: const Text('Save')),
        ],
      ),
    );
    field.requestFocus();
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(field.hasPrimaryFocus, isTrue);
    expect(controller.selection.extentOffset, 8);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(field.hasPrimaryFocus, isFalse);
  });

  testWidgets('the keyboard opens on OK, not while passing a field', (
    tester,
  ) async {
    final field = FocusNode();
    addTearDown(field.dispose);
    await pumpTv(
      tester,
      Column(
        children: [
          TextButton(onPressed: () {}, child: const Text('Above')),
          TextField(focusNode: field),
        ],
      ),
    );
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(field.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
    await key(tester, LogicalKeyboardKey.select);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('focus leaves a page for the menu and skips a covered page', (
    tester,
  ) async {
    final pages = GlobalKey<NavigatorState>();
    final nodes = <String, FocusNode>{};
    Widget button(String name) => TextButton(
      focusNode: nodes[name] ??= FocusNode(debugLabel: name),
      onPressed: () {},
      child: Text(name),
    );
    addTearDown(() {
      for (final node in nodes.values) {
        node.dispose();
      }
    });
    Route<void> page(Alignment alignment, String name) => PageRouteBuilder(
      pageBuilder: (_, _, _) =>
          Align(alignment: alignment, child: button(name)),
    );
    await pumpTv(
      tester,
      Row(
        children: [
          SizedBox(width: 160, child: button('menu')),
          Expanded(
            child: Navigator(
              key: pages,
              routeDirectionalTraversalEdgeBehavior:
                  TraversalEdgeBehavior.parentScope,
              onGenerateInitialRoutes: (_, _) => [
                page(Alignment.center, 'covered'),
              ],
            ),
          ),
        ],
      ),
    );
    pages.currentState!.push(page(Alignment.topRight, 'top'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
    nodes['top']!.requestFocus();
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'menu');
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 'top');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an artist is a stop of its own only outside a row', (
    tester,
  ) async {
    const artist = ClickableArtistName(artistName: 'Artist');
    await pumpTv(
      tester,
      Column(
        children: [
          artist,
          InkWell(onTap: () {}, child: artist),
        ],
      ),
    );
    expect(find.byType(TvFocusable), findsOneWidget);
  });

  testWidgets('nested button keeps its action instead of activating its tile', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var tileTaps = 0;
    var playTaps = 0;
    await pumpTv(
      tester,
      TvTapTarget(
        onTap: () => tileTaps++,
        child: IconButton(
          focusNode: focus,
          onPressed: () => playTaps++,
          icon: const Icon(Icons.play_arrow),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    await key(tester, LogicalKeyboardKey.select);
    expect(playTaps, 1);
    expect(tileTaps, 0);
  });

  testWidgets('remote scrolls a lazy list beyond its initial viewport', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    int? selected;
    await pumpTv(
      tester,
      ListView.builder(
        controller: scroll,
        itemCount: 50,
        itemBuilder: (context, index) =>
            ListTile(title: Text('Song $index'), onTap: () => selected = index),
      ),
    );
    for (var i = 0; i < 24; i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 200));
    }
    await key(tester, LogicalKeyboardKey.select);
    expect(selected, greaterThan(15));
    expect(scroll.offset, greaterThan(500));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the focus ring follows a control that moves without a scroll', (
    tester,
  ) async {
    final above = ValueNotifier<double>(0);
    addTearDown(above.dispose);
    await pumpTv(
      tester,
      Column(
        children: [
          ValueListenableBuilder(
            valueListenable: above,
            builder: (_, height, _) => SizedBox(height: height),
          ),
          TextButton(
            autofocus: true,
            onPressed: () {},
            child: const Text('Shuffle'),
          ),
        ],
      ),
    );
    final ring = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(TvNavigation),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((paint) => paint.painter)
        .singleWhere(
          (painter) => '${painter.runtimeType}' == '_TvFocusPainter',
        )!;
    var repaints = 0;
    void count() => repaints++;
    ring.addListener(count);
    addTearDown(() => ring.removeListener(count));
    above.value = 120;
    await tester.pump();
    expect(repaints, 1);
    await tester.pump();
    await tester.pump();
    expect(repaints, 1);
  });

  testWidgets('media keys work without activating the selected control', (
    tester,
  ) async {
    var activated = 0;
    await pumpTv(
      tester,
      TextButton(onPressed: () => activated++, child: const Text('Settings')),
    );
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.mediaPlayPause);
    await key(tester, LogicalKeyboardKey.mediaTrackNext);
    await key(tester, LogicalKeyboardKey.mediaTrackPrevious);
    expect(controller.calls, ['play', 'next', 'previous']);
    expect(activated, 0);
  });

  testWidgets('Back closes a dialog and restores remote activation', (
    tester,
  ) async {
    await pumpTv(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Options'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Options'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Options'), findsNothing);
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Options'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('TV shell keeps destinations reachable, Mornye: $mornye', (
      tester,
    ) async {
      int? selected;
      await pumpTv(
        tester,
        TvShell(
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(
              icon: Icon(Icons.library_music),
              label: 'Library',
            ),
            NavigationDestination(icon: Icon(Icons.extension), label: 'Repo'),
            NavigationDestination(
              icon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
          selectedIndex: 0,
          onSelected: (value) => selected = value,
          child: const Center(child: Text('Content')),
        ),
        mornye: mornye,
        productionMetrics: true,
      );
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      expect(selected, 1);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the TV shell shows the place Back leads to, Mornye: $mornye', (
      tester,
    ) async {
      final selected = ValueNotifier(8);
      addTearDown(selected.dispose);
      await pumpTv(
        tester,
        ValueListenableBuilder(
          valueListenable: selected,
          builder: (context, index, _) => TvShell(
            destinations: [
              for (var place = 0; place < 9; place++)
                NavigationDestination(
                  icon: const Icon(Icons.home),
                  label: 'Place $place',
                ),
            ],
            selectedIndex: index,
            onSelected: (_) {},
            child: const Center(child: Text('Content')),
          ),
        ),
        mornye: mornye,
        productionMetrics: true,
      );
      await tester.pumpAndSettle();
      final rail = tester.getRect(find.byType(SingleChildScrollView));
      Rect rectOf(int place) => tester.getRect(find.text('Place $place'));
      void expectShown(int place) {
        expect(rail.intersect(rectOf(place)), rectOf(place));
        final focus = FocusManager.instance.primaryFocus!.rect;
        expect(focus.contains(rectOf(place).center), isTrue);
      }

      expectShown(8);
      expect(rectOf(0).top, lessThan(rail.top));
      selected.value = 0;
      await tester.pumpAndSettle();
      expectShown(0);
    });

    testWidgets(
      'shared cards, settings and actions accept OK, Mornye: $mornye',
      (tester) async {
        final calls = <String>[];
        await pumpTv(
          tester,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppContentCard(
                onTap: () => calls.add('song'),
                child: const SizedBox(height: 64, child: Text('Song')),
              ),
              SettingsItem(
                title: 'Library',
                onTap: () => calls.add('settings'),
              ),
              ExpressiveButton(
                onPressed: () => calls.add('action'),
                child: const Text('Open'),
              ),
            ],
          ),
          mornye: mornye,
        );
        for (var i = 0; i < 3; i++) {
          if (i != 0) await key(tester, LogicalKeyboardKey.arrowDown);
          await key(tester, LogicalKeyboardKey.select);
        }
        expect(calls, ['song', 'settings', 'action']);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets('seek can be adjusted and left with Down, Mornye: $mornye', (
      tester,
    ) async {
      Duration? seek;
      var below = 0;
      await pumpTv(
        tester,
        Column(
          children: [
            PlaybackSeekSlider(
              position: const Duration(seconds: 10),
              duration: const Duration(minutes: 3),
              onSeek: (value) async => seek = value,
            ),
            TextButton(onPressed: () => below++, child: const Text('Next')),
          ],
        ),
        mornye: mornye,
      );
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(seek, greaterThan(const Duration(seconds: 10)));
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      expect(below, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('arrows walk connected buttons and leave them', (tester) async {
    final pressed = <String>[];
    Widget button(String name) =>
        TextButton(onPressed: () => pressed.add(name), child: Text(name));
    await pumpTv(
      tester,
      Column(
        children: [
          button('Above'),
          SettingsSegmentedChoice<String>(
            options: const [
              SettingsSegmentOption(value: 'one', label: 'One'),
              SettingsSegmentOption(value: 'two', label: 'Two'),
              SettingsSegmentOption(value: 'three', label: 'Three'),
            ],
            selected: 'one',
            onChanged: pressed.add,
          ),
          // The group's unseen copy of itself reaches in here.
          const SizedBox(height: 40),
          button('Below'),
        ],
      ),
    );
    expect(find.byType(M3EButtonGroup), findsOneWidget);
    // Down from the button in the middle lands on the segment in the middle.
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.select);
    expect(pressed, ['three']);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(pressed, ['three', 'Below']);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(pressed, ['three', 'Below', 'Below']);
    pressed.removeLast();
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.select);
    expect(pressed, ['three', 'Below', 'Above']);
  });

  testWidgets('the expressive slider keeps only the arrows along it', (
    tester,
  ) async {
    var value = 0.5;
    var saved = 0.0;
    final pressed = <String>[];
    Widget button(String name) =>
        TextButton(onPressed: () => pressed.add(name), child: Text(name));
    await pumpTv(
      tester,
      StatefulBuilder(
        builder: (context, setState) => Column(
          children: [
            button('Above'),
            AppSlider(
              value: value,
              divisions: 10,
              onChanged: (next) => setState(() => value = next),
              onChangeEnd: (next) => saved = next,
            ),
            button('Below'),
          ],
        ),
      ),
    );
    expect(find.byType(M3ESlider), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(value, closeTo(0.6, 1e-6));
    expect(saved, closeTo(0.6, 1e-6));
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(value, closeTo(0.6, 1e-6));
    expect(pressed, ['Below']);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.select);
    expect(pressed, ['Below', 'Above']);
  });

  testWidgets('a page starts at its first full control, not at an icon', (
    tester,
  ) async {
    final nodes = {
      for (final name in ['back', 'below', 'first', 'second'])
        name: FocusNode(debugLabel: name),
    };
    for (final node in nodes.values) {
      addTearDown(node.dispose);
    }
    Widget button(String name) => SizedBox(
      width: 200,
      height: 48,
      child: TextButton(
        focusNode: nodes[name],
        onPressed: () {},
        child: Text(name),
      ),
    );
    await pumpTv(
      tester,
      Stack(
        children: [
          IconButton(
            focusNode: nodes['back'],
            onPressed: () {},
            icon: const Icon(Icons.arrow_back),
          ),
          // Laid out before the row over it.
          Positioned(left: 40, top: 200, child: button('below')),
          Positioned(left: 300, top: 100, child: button('second')),
          Positioned(left: 40, top: 100, child: button('first')),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'first');
  });

  testWidgets('Mornye level slider adjusts by remote and releases focus', (
    tester,
  ) async {
    var value = 0.5;
    var below = 0;
    await pumpTv(
      tester,
      Column(
        children: [
          MornyeLevelSlider(value: value, onChanged: (next) => value = next),
          TextButton(onPressed: () => below++, child: const Text('Next')),
        ],
      ),
      mornye: true,
    );
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(value, 0.51);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(below, 1);
  });
}
