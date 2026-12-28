import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/outside_wiring.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/outside_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/notification_permission.dart';
import 'package:mornye/utils/settings_search_catalog.dart';

import 'support/settings_part_page.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  bool mornye = false,
  bool computer = false,
  AppSettings settings = const AppSettings(),
  bool permission = true,
  List<String>? asked,
}) async {
  debugDesktopPlatformOverride = computer;
  addTearDown(() => debugDesktopPlatformOverride = null);
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(400, 1700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      notificationPermissionRequestProvider.overrideWithValue(() async {
        asked?.add('notification');
        return permission;
      }),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: mornye
            ? const MornyeSettingsTheme(child: OutsideSettingsPage())
            : const SettingsPartPage(SettingsPart.outside),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, String text) async {
  // The connected buttons draw a label twice, only the first takes the tap.
  final label = find.text(text).first;
  await tester.ensureVisible(label);
  await tester.pumpAndSettle();
  await tester.tap(label);
  await tester.pumpAndSettle();
}

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('every choice is kept ($style)', (tester) async {
      final container = await _pump(tester, mornye: mornye);
      OutsideLook look() => container.read(settingsProvider).outsideLook;
      expect(look(), const OutsideLook());
      expect(look().cut, OutsideShape.shapes);

      await _tap(tester, 'Circle');
      expect(look().shape, OutsideShape.circle);
      await _tap(tester, 'Percent');
      expect(look().count, OutsideCount.percent);
      await _tap(tester, 'Colors of the covers');
      await _tap(tester, 'Covers in notifications');
      await _tap(tester, 'Finished downloads');
      await _tap(tester, 'New songs in the Library');
      await _tap(tester, 'New versions of Mornye');
      expect(look().widgets, OutsideStyle.app);
      await _tap(tester, 'Material');
      expect(look().widgets, OutsideStyle.material);
      await _tap(tester, 'Cupertino');
      expect(
        look(),
        const OutsideLook(
          shape: OutsideShape.circle,
          count: OutsideCount.percent,
          coverColors: false,
          pictures: false,
          downloads: false,
          library: false,
          versions: false,
          widgets: OutsideStyle.mornye,
        ),
      );
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('new episodes ask for the permission first ($style)', (
      tester,
    ) async {
      final asked = <String>[];
      final container = await _pump(
        tester,
        mornye: mornye,
        permission: false,
        asked: asked,
      );
      await _tap(tester, 'New episodes');
      expect(asked, ['notification']);
      expect(container.read(settingsProvider).podcastNewEpisodeNotice, isFalse);
      expect(find.textContaining('Notifications are off'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the widgets open their own editors ($style)', (tester) async {
      const backend = MethodChannel('com.zarz.mornye/backend');
      final messenger = tester.binding.defaultBinaryMessenger;
      final opened = <Object?>[];
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method != 'openPlayerWidgetSettings') return null;
        opened.add((call.arguments as Map)['downloads']);
        return opened.length < 3;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
      await _pump(tester, mornye: mornye);
      await _tap(tester, 'Customize player widget');
      await _tap(tester, 'Customize downloads widget');
      expect(opened, [false, true]);
      const failed = 'Couldn’t open the player widget editor.';
      expect(find.text(failed), findsNothing);
      await _tap(tester, 'Customize player widget');
      expect(find.text(failed), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('new episodes turn on once allowed, and off without asking', (
    tester,
  ) async {
    final asked = <String>[];
    final container = await _pump(tester, asked: asked);
    await _tap(tester, 'New episodes');
    expect(container.read(settingsProvider).podcastNewEpisodeNotice, isTrue);
    await _tap(tester, 'New episodes');
    expect(container.read(settingsProvider).podcastNewEpisodeNotice, isFalse);
    expect(asked, ['notification']);
  });

  testWidgets('new versions wait for the check for updates', (tester) async {
    final container = await _pump(
      tester,
      settings: const AppSettings(checkForUpdates: false),
    );
    expect(find.text('Turn on “Check for Updates” first'), findsOneWidget);
    await _tap(tester, 'New versions of Mornye');
    expect(container.read(settingsProvider).outsideLook.versions, isTrue);
  });

  testWidgets('an iPhone has no notice of versions and edits its widgets '
      'where they stand', (tester) async {
    await _pump(tester);
    expect(find.text('New versions of Mornye'), findsNothing);
    expect(find.text('Widget style'), findsOneWidget);
    expect(find.text('Customize player widget'), findsNothing);
    expect(find.text('Customize downloads widget'), findsNothing);
    expect(find.text('In the Dynamic Island'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a computer leaves out the count and the widgets', (
    tester,
  ) async {
    await _pump(tester, computer: true);
    expect(find.text('Count while downloading'), findsNothing);
    expect(find.text('Widgets'), findsNothing);
    expect(find.text('New versions of Mornye'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('without the own player its rows are gone', (tester) async {
    await _pump(tester, settings: const AppSettings(playerMode: 'external'));
    expect(find.text('New episodes'), findsNothing);
    expect(find.text('Customize player widget'), findsNothing);
    expect(find.text('Customize downloads widget'), findsOneWidget);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(OutsideSettingsPage)),
    );
    final titles = [
      for (final entry in SettingsSearchCatalog(
        l10n,
        builtInPlayer: false,
      ).outside)
        entry.title,
    ];
    expect(titles, isNot(contains('New episodes')));
    for (final title in titles) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('a look survives its trip through the settings file', () {
    const look = OutsideLook(
      shape: OutsideShape.rounded,
      count: OutsideCount.off,
      pictures: false,
      widgets: OutsideStyle.mornye,
    );
    expect(OutsideLook.fromJson(look.toJson()), look);
    // Without a choice the shape follows the platform.
    expect(const OutsideLook().toJson(), isNot(contains('shape')));
    // A file of another version of the app.
    expect(
      OutsideLook.fromJson(const {
        'shape': 'star',
        'count': 4,
        'widgets': 'neon',
      }),
      const OutsideLook(),
    );
    final native = look.toNative((
      style: AppThemeStyle.mornye,
      accent: 0xff112233,
    ));
    expect(native['shape'], 'rounded');
    expect(native['style'], 'mornye');
    expect(native['accent'], 0xff112233);
  });

  test('the widgets follow the app until they are given a style', () {
    for (final own in [AppThemeStyle.material, AppThemeStyle.mornye]) {
      expect(OutsideStyle.app.within(own), own);
      expect(OutsideStyle.material.within(own), AppThemeStyle.material);
      expect(OutsideStyle.mornye.within(own), AppThemeStyle.mornye);
    }
    // Also before a page of the app is there to ask.
    const theme = ThemeSettings(
      style: AppThemeStyle.mornye,
      mornyeAccent: MornyeAccent.red,
    );
    final dress = widgetDressOf(const OutsideLook(), theme);
    expect(dress.style, AppThemeStyle.mornye);
    expect(
      dress.accent,
      isNot(
        widgetDressOf(
          const OutsideLook(),
          theme.copyWith(mornyeAccent: MornyeAccent.blue),
        ).accent,
      ),
    );
    expect(
      widgetDressOf(
        const OutsideLook(widgets: OutsideStyle.material),
        theme,
      ).style,
      AppThemeStyle.material,
    );
  });
}
