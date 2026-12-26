import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/app_icon_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('com.zarz.mornye/app_icon');

/// A fake platform side: remembers the chosen icon and every call.
class _Platform {
  _Platform({this.icon = 'brand'});

  String icon;
  final calls = <MethodCall>[];

  Map<String, Object?> get state => {
    'supported': true,
    'icon': icon,
    'applied': true,
  };

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      if (call.method == 'choose') icon = call.arguments as String;
      return state;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  List<String> get chosen => [
    for (final call in calls)
      if (call.method == 'choose') call.arguments as String,
  ];
}

Future<ProviderContainer> _container({
  Map<String, Object> prefs = const {},
  DynamicColors? dynamicColors,
  DateTime Function()? today,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final stored = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      initialThemeSettingsProvider.overrideWithValue(
        loadBootstrapThemeSettings(stored),
      ),
      initialDynamicColorsProvider.overrideWithValue(dynamicColors),
      appIconServiceProvider.overrideWithValue(AppIconService()),
      if (today != null) seasonalTodayProvider.overrideWith((ref) => today()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Reads the provider, then lets its load and the platform calls finish.
Future<AppIconSettings> _settle(ProviderContainer container) async {
  container.listen(appIconProvider, (_, _) {});
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  return container.read(appIconProvider);
}

Color _hex(String value) => Color(int.parse('FF$value', radix: 16));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugAndroidTvOverride = null;
    AppIconService.debugReset();
  });

  group('the icon for a colour', () {
    test('each Material preset lands on its own icon', () {
      final expected = {
        0xFF1DB954: AppIconVariant.green,
        0xFF006E1C: AppIconVariant.green,
        0xFF6750A4: AppIconVariant.purple,
        0xFF0061A4: AppIconVariant.blue,
        0xFFBA1A1A: AppIconVariant.red,
        0xFF984061: AppIconVariant.pink,
        0xFF7D5260: AppIconVariant.pink,
        0xFF006874: AppIconVariant.brand,
      };
      for (final MapEntry(:key, :value) in expected.entries) {
        expect(appIconForColor(Color(key)), value, reason: key.toHex());
      }
    });

    test('each Mornye accent has its own icon, teal the brand one', () {
      expect({
        for (final accent in MornyeAccent.values) appIconForAccent(accent),
      }, hasLength(MornyeAccent.values.length));
      expect(appIconForAccent(MornyeAccent.teal), AppIconVariant.brand);
      expect(appIconForAccent(MornyeAccent.pink), AppIconVariant.pink);
      expect(appIconForAccent(MornyeAccent.red), AppIconVariant.red);
    });

    test('a custom colour takes the nearest hue, a grey the Ink icon', () {
      expect(appIconForColor(_hex('FB8C00')), AppIconVariant.orange);
      // A deep orange is nearer the red icon than the orange one.
      expect(appIconForColor(_hex('E65100')), AppIconVariant.red);
      expect(appIconForColor(_hex('1E88E5')), AppIconVariant.blue);
      expect(appIconForColor(_hex('8E24AA')), AppIconVariant.purple);
      expect(appIconForColor(_hex('00897B')), AppIconVariant.brand);
      expect(appIconForColor(_hex('757575')), AppIconVariant.ink);
      expect(appIconForColor(_hex('000000')), AppIconVariant.ink);
    });

    test('each icon is the nearest one to its own colour', () {
      for (final icon in AppIconVariant.values) {
        // The holiday icon wears the brand's colors and is never matched.
        // Neither is the white one: greys take the Ink icon.
        expect(appIconForColor(icon.background), switch (icon) {
          AppIconVariant.holiday => AppIconVariant.brand,
          AppIconVariant.white => AppIconVariant.ink,
          _ => icon,
        }, reason: icon.id);
      }
    });

    test('the style decides which colour the icon follows', () {
      const purple = Color(0xFF6750A4);
      const material = ThemeSettings(
        style: AppThemeStyle.material,
        useDynamicColor: false,
        seedColorValue: 0xFF0061A4,
      );
      expect(matchingAppIcon(material), AppIconVariant.blue);
      expect(
        matchingAppIcon(material, dynamicPrimary: purple),
        AppIconVariant.blue,
      );
      final dynamic = material.copyWith(useDynamicColor: true);
      expect(
        matchingAppIcon(dynamic, dynamicPrimary: purple),
        AppIconVariant.purple,
      );
      // No wallpaper colours (Android 11 and older): the seed, as the theme.
      expect(matchingAppIcon(dynamic), AppIconVariant.blue);
      final mornye = dynamic.copyWith(
        style: AppThemeStyle.mornye,
        mornyeAccent: MornyeAccent.orange,
      );
      expect(
        matchingAppIcon(mornye, dynamicPrimary: purple),
        AppIconVariant.orange,
      );
    });

    test('an unknown or missing id is the brand icon', () {
      expect(AppIconVariant.fromId(null), AppIconVariant.brand);
      expect(AppIconVariant.fromId('neon'), AppIconVariant.brand);
      expect(AppIconVariant.fromId('pink'), AppIconVariant.pink);
    });
  });

  group('the artwork', () {
    test('Android draws each icon in the same two colours', () {
      final xml = File(
        'android/app/src/main/res/values/app_icon_colors.xml',
      ).readAsStringSync();
      String color(String name) => RegExp(
        '<color name="$name">#([0-9A-F]{6})</color>',
      ).firstMatch(xml)!.group(1)!;
      for (final icon in AppIconVariant.values) {
        if (icon == AppIconVariant.brand || icon == AppIconVariant.holiday) {
          continue;
        }
        expect(
          _hex(color('app_icon_${icon.id}_background')),
          icon.background,
          reason: icon.id,
        );
        expect(
          _hex(color('app_icon_${icon.id}_mark')),
          icon.mark,
          reason: icon.id,
        );
      }
      final brand = File(
        'android/app/src/main/res/values/colors.xml',
      ).readAsStringSync();
      expect(
        brand,
        contains(
          '<color name="ic_launcher_background">'
          '#${AppIconVariant.brand.background.toHex()}</color>',
        ),
      );
    });

    testWidgets('iOS has one icon set per colour, drawn in its colours', (
      tester,
    ) async {
      final project = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      final names = AppIconVariant.values
          .where((icon) => icon != AppIconVariant.brand)
          .map((icon) => 'AppIcon${_capitalized(icon.id)}')
          .join(' ');
      expect(
        'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "$names";'.allMatches(
          project,
        ),
        hasLength(3),
      );
      for (final icon in AppIconVariant.values) {
        if (icon == AppIconVariant.brand) continue;
        final name = 'AppIcon${_capitalized(icon.id)}';
        final bytes = File(
          'ios/Runner/Assets.xcassets/$name.appiconset/$name.png',
        ).readAsBytesSync();
        final pixels = await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(bytes);
          final image = (await codec.getNextFrame()).image;
          final data = await image.toByteData();
          final width = image.width;
          image.dispose();
          return (data!, width);
        });
        final (data, width) = pixels!;
        Color at(int x, int y) {
          final i = (y * width + x) * 4;
          return Color.fromARGB(
            255,
            data.getUint8(i),
            data.getUint8(i + 1),
            data.getUint8(i + 2),
          );
        }

        expect(at(8, 8), icon.background, reason: name);
        expect(width, 1024, reason: name);
        // The mark sits in the middle; its centre line crosses it.
        final marked = [
          for (var y = 0; y < width; y += 4) at(width ~/ 2, y),
        ].where((color) => color == icon.mark);
        expect(marked, isNotEmpty, reason: name);
      }
    });
  });

  group('the setting', () {
    test('stays the brand icon without stored values', () async {
      final platform = _Platform()..install();
      final container = await _container();
      final settings = await _settle(container);
      expect(settings, const AppIconSettings());
      expect(platform.chosen, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(kAppIconKey), isFalse);
    });

    test('picking an icon stores it and asks the platform once', () async {
      final platform = _Platform()..install();
      final container = await _container();
      await _settle(container);
      await container
          .read(appIconProvider.notifier)
          .choose(AppIconVariant.purple);
      await container
          .read(appIconProvider.notifier)
          .choose(AppIconVariant.purple);
      expect(platform.chosen, ['purple']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kAppIconKey), 'purple');
      expect(prefs.getBool(kAppIconMatchColorKey), isFalse);
    });

    test('a stored choice the platform lost is asked for again', () async {
      final platform = _Platform()..install();
      final container = await _container(prefs: {kAppIconKey: 'red'});
      final settings = await _settle(container);
      expect(settings.icon, AppIconVariant.red);
      expect(platform.chosen, ['red']);
    });

    test('matching follows the colour and stops on a pick', () async {
      final platform = _Platform()..install();
      final container = await _container(
        prefs: {kUseDynamicColorKey: false, kSeedColorKey: 0xFF0061A4},
      );
      await _settle(container);
      final notifier = container.read(appIconProvider.notifier);
      await notifier.setMatchAppColor(true);
      expect(container.read(appIconProvider).icon, AppIconVariant.blue);
      await container
          .read(themeProvider.notifier)
          .setSeedColor(const Color(0xFFBA1A1A));
      await _settle(container);
      expect(container.read(appIconProvider).icon, AppIconVariant.red);
      await notifier.choose(AppIconVariant.ink);
      expect(container.read(appIconProvider).matchAppColor, isFalse);
      await container
          .read(themeProvider.notifier)
          .setSeedColor(const Color(0xFF6750A4));
      await _settle(container);
      expect(container.read(appIconProvider).icon, AppIconVariant.ink);
      expect(platform.chosen, ['blue', 'red', 'ink']);
    });

    test('matching reads the wallpaper colours when they are on', () async {
      final platform = _Platform()..install();
      final colors = DynamicColors.request();
      await colors.settle(const Duration(milliseconds: 50));
      final container = await _container(
        prefs: {kAppIconMatchColorKey: true, kAppIconKey: 'brand'},
        dynamicColors: colors,
      );
      final settings = await _settle(container);
      // The test host has no wallpaper colours: the seed colour decides.
      expect(settings.icon, appIconForColor(const Color(kDefaultSeedColor)));
      expect(platform.chosen, [settings.icon.id]);
    });

    test('the Mornye style follows its accent', () async {
      final platform = _Platform()..install();
      final container = await _container(
        prefs: {
          kThemeStyleKey: 'mornye',
          kMornyeAccentKey: 'pink',
          kAppIconMatchColorKey: true,
        },
      );
      final settings = await _settle(container);
      expect(settings.icon, AppIconVariant.pink);
      expect(platform.chosen, ['pink']);
    });
  });

  group('the holiday icon', () {
    const christmas = AppIconVariant.holiday;
    final season = DateTime(2026, 12, 23);
    final after = DateTime(2027);

    test('comes and goes with the snow while no icon is chosen', () async {
      final platform = _Platform()..install();
      var today = DateTime(2026, 12, 14);
      final container = await _container(today: () => today);
      expect((await _settle(container)).icon, AppIconVariant.brand);
      today = DateTime(2026, 12, 15);
      container.invalidate(seasonalTodayProvider);
      expect((await _settle(container)).icon, christmas);
      today = after;
      container.invalidate(seasonalTodayProvider);
      expect((await _settle(container)).icon, AppIconVariant.brand);
      expect(platform.chosen, ['holiday', 'brand']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(kAppIconKey), isFalse);
    });

    test('a first start after the season brings the usual one back', () async {
      final platform = _Platform(icon: 'holiday')..install();
      final container = await _container(today: () => after);
      expect((await _settle(container)).icon, AppIconVariant.brand);
      expect(platform.chosen, ['brand']);
    });

    test('goes when the snow is switched off', () async {
      final platform = _Platform()..install();
      final container = await _container(today: () => season);
      expect((await _settle(container)).icon, christmas);
      container.read(settingsProvider.notifier).setSeasonalDecoration(false);
      expect((await _settle(container)).icon, AppIconVariant.brand);
      expect(platform.chosen, ['holiday', 'brand']);
    });

    test('leaves a chosen or matched icon alone', () async {
      final platform = _Platform(icon: 'purple')..install();
      final picked = await _container(
        prefs: {kAppIconKey: 'purple'},
        today: () => season,
      );
      expect((await _settle(picked)).icon, AppIconVariant.purple);
      expect(platform.chosen, isEmpty);
      final matched = await _container(
        prefs: {
          kAppIconMatchColorKey: true,
          kUseDynamicColorKey: false,
          kSeedColorKey: 0xFFBA1A1A,
        },
        today: () => season,
      );
      expect((await _settle(matched)).icon, AppIconVariant.red);
      expect(platform.chosen, ['red']);
    });

    test('the usual icon can be chosen in the season', () async {
      final platform = _Platform()..install();
      final container = await _container(today: () => season);
      await _settle(container);
      await container
          .read(appIconProvider.notifier)
          .choose(AppIconVariant.brand);
      container.invalidate(seasonalTodayProvider);
      expect((await _settle(container)).icon, AppIconVariant.brand);
      expect(platform.chosen, ['holiday', 'brand']);
    });

    test('a pick rests after the season and returns the next one', () async {
      final platform = _Platform()..install();
      var today = season;
      final container = await _container(
        prefs: {kThemeStyleKey: 'mornye'},
        today: () => today,
      );
      // It does not snow in the Mornye style, so nothing changes by itself.
      expect((await _settle(container)).icon, AppIconVariant.brand);
      await container.read(appIconProvider.notifier).choose(christmas);
      today = after;
      container.invalidate(seasonalTodayProvider);
      expect((await _settle(container)).icon, AppIconVariant.brand);
      today = DateTime(2027, 12, 20);
      container.invalidate(seasonalTodayProvider);
      expect((await _settle(container)).icon, christmas);
      expect(platform.chosen, ['holiday', 'brand', 'holiday']);
    });

    test('iOS never changes by itself', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final platform = _Platform()..install();
      final container = await _container(today: () => season);
      expect((await _settle(container)).icon, AppIconVariant.brand);
      expect(platform.chosen, isEmpty);
    });
  });

  group('the channel', () {
    test('reads the platform state', () async {
      _Platform(icon: 'green').install();
      final state = await AppIconService().state();
      expect(state.supported, isTrue);
      expect(state.icon, AppIconVariant.green);
      expect(state.applied, isTrue);
    });

    test('asks nothing on a computer or a TV', () async {
      final platform = _Platform()..install();
      debugDesktopPlatformOverride = true;
      expect(
        (await AppIconService().choose(AppIconVariant.red)).supported,
        isFalse,
      );
      debugDesktopPlatformOverride = false;
      debugAndroidTvOverride = true;
      expect((await AppIconService().state()).supported, isFalse);
      expect(platform.calls, isEmpty);
    });

    test('a missing platform side means no choice', () async {
      expect((await AppIconService().state()).supported, isFalse);
    });

    test('Android tells when its splash screen goes', () async {
      final service = AppIconService();
      var shown = false;
      unawaited(service.openingShown.then((_) => shown = true));
      for (final method in ['taskRemovalAhead', 'openingShown']) {
        await pumpEventQueue();
        expect(shown, isFalse);
        // The second one comes with a new window of the same app.
        for (var i = 0; i < 2; i++) {
          await TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .handlePlatformMessage(
                _channel.name,
                _channel.codec.encodeMethodCall(MethodCall(method)),
                (_) {},
              );
        }
      }
      await pumpEventQueue();
      expect(shown, isTrue);
    });

    test(
      'a task removal right after an icon switch is not the person',
      () async {
        AppIconService();
        var now = DateTime(2026, 12, 20, 9);
        AppIconService.debugNow = () => now;
        expect(AppIconService.taskRemovalFromIconChange(), isFalse);
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              _channel.name,
              _channel.codec.encodeMethodCall(
                const MethodCall('taskRemovalAhead'),
              ),
              (_) {},
            );
        expect(AppIconService.taskRemovalFromIconChange(), isTrue);
        now = now.add(const Duration(seconds: 11));
        expect(AppIconService.taskRemovalFromIconChange(), isFalse);
      },
    );
  });
}

String _capitalized(String id) => id[0].toUpperCase() + id.substring(1);

extension on Color {
  String toHex() =>
      toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
}

extension on int {
  String toHex() => toRadixString(16).toUpperCase();
}
