import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/app.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/opening/app_opening.dart';

import 'support/fixed_settings.dart';

class _Player implements MusicPlayerController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PlayerUi extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool enabled) => state = enabled;
}

final _playerUi = NotifierProvider<_PlayerUi, bool>(_PlayerUi.new);

const _window = MethodChannel('com.zarz.mornye/window');

final _macOS = TargetPlatformVariant.only(TargetPlatform.macOS);

/// Every label in a `Menu.setMenus` payload, in menu order.
List<String> _labels(MethodCall call) {
  final labels = <String>[];
  void visit(Object? node) {
    if (node is List) {
      node.forEach(visit);
    } else if (node is Map) {
      if (node['label'] case final String label) labels.add(label);
      visit(node['children']);
    }
  }

  visit((call.arguments as Map)['0']);
  return labels;
}

int _idOf(MethodCall call, String label) {
  int? found;
  void visit(Object? node) {
    if (node is List) {
      node.forEach(visit);
    } else if (node is Map) {
      if (node['label'] == label) found = node['id'] as int;
      visit(node['children']);
    }
  }

  visit((call.arguments as Map)['0']);
  return found!;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  final en = lookupAppLocalizations(const Locale('en'));
  final id = lookupAppLocalizations(const Locale('id'));
  late List<MethodCall> sent;

  setUp(() {
    debugDesktopPlatformOverride = true;
    debugDesktopTitleBarInContentOverride = false;
    desktopWindowMode.value = DesktopWindowMode.windowed;
    desktopWindowFullScreen.value = false;
    desktopMiniPlayerOpen.value = false;
    sent = [];
    messenger.setMockMethodCallHandler(SystemChannels.menu, (call) async {
      if (call.method == 'Menu.setMenus') sent.add(call);
      return null;
    });
    messenger.setMockMethodCallHandler(_window, (_) async => null);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.menu, null);
    messenger.setMockMethodCallHandler(_window, null);
    desktopWindowMode.value = DesktopWindowMode.windowed;
    desktopWindowFullScreen.value = false;
    desktopMiniPlayerOpen.value = false;
    debugDesktopPlatformOverride = null;
    debugDesktopTitleBarInContentOverride = null;
  });

  final overrides = [
    settingsProvider.overrideWith(FixedSettingsNotifier.new),
    playerUiEnabledProvider.overrideWith((ref) => ref.watch(_playerUi)),
    musicPlayerControllerProvider.overrideWithValue(_Player()),
    playbackStateProvider.overrideWith((_) => Stream.value(PlaybackState())),
    systemVolumeProvider.overrideWith((_) => Stream.value(0.5)),
  ];

  Widget app({
    ThemeMode themeMode = ThemeMode.light,
    Locale? locale,
    MaterialMotionTier? motion,
    bool mornye = false,
  }) => ProviderScope(
    overrides: [
      ...overrides,
      if (motion != null) materialMotionTierProvider.overrideWithValue(motion),
    ],
    child: MaterialApp(
      navigatorKey: AppNavigationService.rootNavigatorKey,
      theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      themeAnimationDuration: const Duration(milliseconds: 300),
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) =>
          buildAppContent(context, child, heroAnimationsEnabled: true),
      home: const Scaffold(body: Text('content')),
    ),
  );

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }

  /// Ten frames of a live resize, then ten of the mini player shrinking the
  /// window.
  Future<void> resize(WidgetTester tester) async {
    for (var step = 1; step <= 10; step++) {
      tester.view.physicalSize = Size(1200 - step * 30, 800 - step * 10);
      await tester.pump();
    }
    desktopMiniPlayerOpen.value = true;
    for (var step = 1; step <= 10; step++) {
      tester.view.physicalSize = Size(900 - step * 50, 700 - step * 50);
      await tester.pump();
    }
  }

  Shortcuts shortcutLayer(WidgetTester tester) => tester.widget<Shortcuts>(
    find
        .descendant(
          of: find.byType(DesktopShortcuts),
          matching: find.byType(Shortcuts),
        )
        .first,
  );

  List<PlatformMenuItem> menuItems(WidgetTester tester) =>
      tester.widget<PlatformMenuBar>(find.byType(PlatformMenuBar)).menus;

  Future<void> select(WidgetTester tester, String label) async {
    await messenger.handlePlatformMessage(
      SystemChannels.menu.name,
      SystemChannels.menu.codec.encodeMethodCall(
        MethodCall('Menu.selectedCallback', _idOf(sent.last, label)),
      ),
      (_) {},
    );
    await tester.pump();
  }

  testWidgets('every page in the View menu shows its key', (tester) async {
    await pumpApp(tester);
    final view = menuItems(tester).whereType<PlatformMenu>().singleWhere(
      (menu) => menu.label == en.desktopMenuView,
    );
    final pages = (view.menus.first as PlatformMenuItemGroup).members;
    expect(pages, hasLength(6));
    expect(pages.map((page) => page.shortcut), everyElement(isNotNull));
  }, variant: _macOS);

  testWidgets('the macOS Controls menu shows shuffle and repeat keys', (
    tester,
  ) async {
    await pumpApp(tester);
    final controls = menuItems(tester).whereType<PlatformMenu>().singleWhere(
      (menu) => menu.label == en.desktopMenuControls,
    );
    final items = controls.menus.whereType<PlatformMenuItemGroup>().expand(
      (group) => group.members,
    );
    void check(String label, SingleActivator expected) {
      final key = items.singleWhere((item) => item.label == label).shortcut;
      expect(
        key?.serializeForMenu().toChannelRepresentation(),
        expected.serializeForMenu().toChannelRepresentation(),
      );
    }

    check(
      en.actionShuffle,
      const SingleActivator(LogicalKeyboardKey.keyS, meta: true),
    );
    check(
      en.desktopRepeat,
      const SingleActivator(LogicalKeyboardKey.keyR, meta: true, shift: true),
    );
  }, variant: _macOS);

  testWidgets(
    'a Material motion ceiling follows the style with the same menu and navigator',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> show(MaterialMotionTier tier, {bool mornye = false}) async {
        await tester.pumpWidget(app(motion: tier, mornye: mornye));
        await tester.pumpAndSettle();
        final context = tester.element(find.text('content'));
        final active = mornye ? MaterialMotionTier.flagship : tier;
        expect(MaterialMotionScope.of(context), active);
        expect(
          PageScalePolicy.filterFor(context),
          active == MaterialMotionTier.low ? null : FilterQuality.low,
        );
      }

      await show(MaterialMotionTier.low);
      final navigator = AppNavigationService.rootNavigatorKey.currentState!;
      final menu = tester.element(find.byType(PlatformMenuBar));
      await show(MaterialMotionTier.high);
      await show(MaterialMotionTier.low, mornye: true);
      await show(MaterialMotionTier.low);
      expect(
        AppNavigationService.rootNavigatorKey.currentState,
        same(navigator),
      );
      expect(tester.element(find.byType(PlatformMenuBar)), same(menu));
    },
    variant: _macOS,
  );

  testWidgets(
    'Reduce Motion alone reaches the opening and page without replacing either',
    (tester) async {
      await pumpApp(tester);
      final navigator = AppNavigationService.rootNavigatorKey.currentState!;
      final page = tester.element(find.text('content'));
      final opening = tester.element(find.byType(AppOpening));
      final menu = tester.element(find.byType(PlatformMenuBar));
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      for (final reduced in [true, false]) {
        dispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
          reduceMotion: reduced,
        );
        await tester.pumpAndSettle();
        expect(tester.element(find.byType(AppOpening)), same(opening));
        expect(tester.element(find.text('content')), same(page));
        expect(tester.element(find.byType(PlatformMenuBar)), same(menu));
        expect(
          AppNavigationService.rootNavigatorKey.currentState,
          same(navigator),
        );
        for (final context in [opening, page]) {
          expect(MediaQuery.reduceMotionOf(context), reduced);
          expect(MediaQuery.disableAnimationsOf(context), reduced);
        }
      }
    },
    variant: _macOS,
  );

  testWidgets(
    'a late Linux renderer report updates motion without replacing the page',
    (tester) async {
      await pumpApp(tester);
      final navigator = AppNavigationService.rootNavigatorKey.currentState!;
      final page = tester.element(find.text('content'));
      expect(MaterialMotionScope.of(page), MaterialMotionTier.flagship);

      Future<void> report(bool software) async {
        messenger.setMockMethodCallHandler(
          _window,
          (call) async => call.method == 'getWindowFrame'
              ? {'softwareRendering': software}
              : null,
        );
        await loadDesktopWindowFrame();
        await tester.pumpAndSettle();
      }

      await report(true);
      final software = MaterialMotionScope.of(page);
      final filter = PageScalePolicy.filterFor(page);
      await report(false);
      expect(software, MaterialMotionTier.low);
      expect(filter, isNull);
      expect(MaterialMotionScope.of(page), MaterialMotionTier.flagship);
      expect(tester.element(find.text('content')), same(page));
      expect(
        AppNavigationService.rootNavigatorKey.currentState,
        same(navigator),
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('window resizes and the mini player keep the macOS menu bar', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(sent, isNotEmpty);
    final mounted = sent.length;
    // Escape reads the window width to decide whether a layer can close.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    final layer = shortcutLayer(tester);

    await resize(tester);

    expect(sent, hasLength(mounted));
    expect(shortcutLayer(tester), same(layer));
    expect(tester.takeException(), isNull);
  }, variant: _macOS);

  testWidgets('a theme change keeps the menu items and key bindings', (
    tester,
  ) async {
    await pumpApp(tester);
    final items = menuItems(tester);
    final bindings = shortcutLayer(tester).shortcuts;
    final mounted = sent.length;

    await tester.pumpWidget(app(themeMode: ThemeMode.dark));
    await tester.pumpAndSettle();
    // PlatformMenuBar sends once more on its first update after mounting,
    // even when nothing changed, because it never records what it mounted.
    expect(sent.length, lessThanOrEqualTo(mounted + 1));
    final afterFirst = sent.length;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(sent, hasLength(afterFirst));
    expect(menuItems(tester), same(items));
    expect(shortcutLayer(tester).shortcuts, same(bindings));

    // A hot reload still rebuilds the items, so edited menus show up.
    tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
    await tester.pump();
    expect(sent, hasLength(afterFirst + 1));
    expect(menuItems(tester), isNot(same(items)));
  }, variant: _macOS);

  testWidgets(
    'locale, window mode and player changes resend the menu bar once',
    (tester) async {
      final requested = <ShellTab>[];
      final owner = Object();
      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: requested.add,
      );
      addTearDown(
        () => ShellNavigationService.unregisterTabSelectionHandler(owner),
      );
      await pumpApp(tester);
      expect(
        _labels(sent.last),
        containsAll([
          en.desktopMenuFile,
          en.desktopWindowBorderless,
          en.desktopMenuControls,
        ]),
      );

      var before = sent.length;
      await tester.pumpWidget(app(locale: const Locale('id')));
      await tester.pumpAndSettle();
      expect(sent, hasLength(before + 1));
      expect(_labels(sent.last), contains(id.desktopMenuFile));
      expect(_labels(sent.last), isNot(contains(en.desktopMenuFile)));

      before = sent.length;
      desktopWindowMode.value = DesktopWindowMode.borderless;
      await tester.pump();
      expect(sent, hasLength(before + 1));
      expect(_labels(sent.last), contains(id.desktopWindowed));
      expect(_labels(sent.last), isNot(contains(id.desktopWindowBorderless)));

      before = sent.length;
      ProviderScope.containerOf(
        tester.element(find.byType(DesktopShortcuts)),
      ).read(_playerUi.notifier).set(false);
      await tester.pump();
      expect(sent, hasLength(before + 1));
      expect(_labels(sent.last), isNot(contains(id.desktopMenuControls)));
      expect(_labels(sent.last), isNot(contains(id.nowPlayingTabLyrics)));

      await resize(tester);
      await select(tester, id.desktopMenuSettings);
      expect(requested, [ShellTab.settings]);
      expect(tester.takeException(), isNull);
    },
    variant: _macOS,
  );

  Finder appFade() => find.ancestor(
    of: find.byType(AppScaffoldMessenger),
    matching: find.byType(FadeTransition),
  );

  testWidgets('phone resizes reuse the app fade and fade on rotation', (
    tester,
  ) async {
    debugDesktopPlatformOverride = false;
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    Animation<double> fade() =>
        tester.widget<FadeTransition>(appFade().first).opacity;
    final opacity = fade();

    for (var step = 1; step <= 5; step++) {
      tester.view.physicalSize = Size(800 - step * 10, 400);
      await tester.pump();
    }
    expect(fade(), same(opacity));
    expect(opacity.value, 1);

    tester.view.physicalSize = const Size(400, 800);
    await tester.pump();
    expect(fade(), same(opacity));
    expect(opacity.value, lessThan(1));
    await tester.pumpAndSettle();
    expect(opacity.value, 1);
  });

  testWidgets('desktop maximize, Snap and portrait windows never fade', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(appFade(), findsNothing);

    // Maximize across the rail breakpoint, then a portrait Snap.
    for (final size in const [Size(1920, 1080), Size(800, 900)]) {
      tester.view.physicalSize = size;
      await tester.pump();
      expect(appFade(), findsNothing);
      expect(find.text('content'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Windows and Linux keep their key bindings across resizes',
    (tester) async {
      final requested = <ShellTab>[];
      final owner = Object();
      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: requested.add,
      );
      addTearDown(
        () => ShellNavigationService.unregisterTabSelectionHandler(owner),
      );
      await pumpApp(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      final layer = shortcutLayer(tester);

      await resize(tester);

      expect(shortcutLayer(tester), same(layer));
      expect(find.byType(PlatformMenuBar), findsNothing);
      expect(sent, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pump();
      expect(requested, [ShellTab.settings]);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );
}
