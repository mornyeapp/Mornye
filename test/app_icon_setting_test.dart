import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/app_icon_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_setting.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('com.zarz.mornye/app_icon');

late AppLocalizations _l10n;

/// The platform side: [supported] says whether the device offers icons.
List<String> _platform({bool supported = true}) {
  final chosen = <String>[];
  var icon = 'brand';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_channel, (call) async {
    if (call.method == 'choose') {
      icon = call.arguments as String;
      chosen.add(icon);
    }
    return {'supported': supported, 'icon': icon, 'applied': true};
  });
  addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  return chosen;
}

Future<ProviderContainer> _open(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  Locale? locale,
  DateTime? today,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final stored = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(393, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      // A new container each time, so the platform is asked again.
      key: UniqueKey(),
      overrides: [
        initialThemeSettingsProvider.overrideWithValue(
          loadBootstrapThemeSettings(stored),
        ),
        appIconServiceProvider.overrideWithValue(AppIconService()),
        if (today != null) seasonalTodayProvider.overrideWithValue(today),
      ],
      child: DynamicColorWrapper(
        builder: (light, dark, mode) => MaterialApp(
          theme: light,
          darkTheme: dark,
          themeMode: mode,
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MornyeSettingsTheme(
            child: Scaffold(
              body: SingleChildScrollView(child: AppIconSetting()),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  _l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
  return ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
}

Finder _tile(AppIconVariant icon) =>
    find.byKey(ValueKey('app-icon-${icon.id}'));

String _name(AppIconVariant icon) => switch (icon) {
  AppIconVariant.brand => _l10n.appIconTeal,
  AppIconVariant.green => _l10n.appIconGreen,
  AppIconVariant.purple => _l10n.appIconPurple,
  AppIconVariant.blue => _l10n.appIconBlue,
  AppIconVariant.red => _l10n.appIconRed,
  AppIconVariant.orange => _l10n.appIconOrange,
  AppIconVariant.pink => _l10n.appIconPink,
  AppIconVariant.ink => _l10n.appIconBlack,
  AppIconVariant.white => _l10n.appIconWhite,
  AppIconVariant.holiday => _l10n.appIconHoliday,
};

final _usual = AppIconVariant.offered(season: false);

void _expectChosen(WidgetTester tester, AppIconVariant chosen) {
  for (final icon in _usual) {
    expect(
      tester.getSemantics(_tile(icon)),
      // Tiles scrolled out of the row are hidden, so not every flag is set.
      isSemantics(
        label: _name(icon),
        isButton: true,
        hasSelectedState: true,
        isSelected: icon == chosen,
        hasTapAction: true,
      ),
      reason: icon.id,
    );
  }
}

void main() {
  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugAndroidTvOverride = null;
  });

  for (final style in AppThemeStyle.values) {
    testWidgets('${style.name}: names every icon and marks the chosen one', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final chosen = _platform();
      await _open(tester, prefs: {kThemeStyleKey: style.name});
      expect(find.text(_l10n.appIconTitle), findsOneWidget);
      _expectChosen(tester, AppIconVariant.brand);
      for (final icon in _usual) {
        expect(find.byTooltip(_name(icon)), findsOneWidget, reason: icon.id);
      }
      // Red and Pink are apart in the row, as on the color swatches.
      final order = AppIconVariant.values;
      expect(
        (order.indexOf(AppIconVariant.red) - order.indexOf(AppIconVariant.pink))
            .abs(),
        greaterThan(1),
      );
      await tester.ensureVisible(_tile(AppIconVariant.pink));
      await tester.tap(_tile(AppIconVariant.pink));
      await tester.pumpAndSettle();
      _expectChosen(tester, AppIconVariant.pink);
      expect(chosen, ['pink']);
      expect(
        (await SharedPreferences.getInstance()).getString(kAppIconKey),
        'pink',
      );
      handle.dispose();
    });
  }

  group('in the app font', () {
    setUpAll(
      () => (FontLoader(
        'Google Sans Flex',
      )..addFont(rootBundle.load('assets/fonts/GoogleSansFlex.ttf'))).load(),
    );

    testWidgets('the match switch title takes one line in Indonesian at 393', (
      tester,
    ) async {
      _platform();
      await _open(tester, locale: const Locale('id'));
      final title = tester.renderObject<RenderParagraph>(
        find.text(_l10n.appIconMatchColor),
      );
      final lines = {
        for (final box in title.getBoxesForSelection(
          TextSelection(
            baseOffset: 0,
            extentOffset: _l10n.appIconMatchColor.length,
          ),
        ))
          box.top,
      };
      expect(lines, hasLength(1), reason: _l10n.appIconMatchColor);
    });
  });

  testWidgets('a display change retains the icon during a new decode', (
    tester,
  ) async {
    _platform();
    final cache = PaintingBinding.instance.imageCache;
    final frame = (await tester.runAsync(() => createTestImage()))!;
    addTearDown(() {
      frame.dispose();
      cache.clear();
      cache.clearLiveImages();
    });
    final pending = Completer<ImageInfo>();
    for (final height in [50, 125]) {
      final key = await ResizeImage(
        const ExactAssetImage('assets/images/logo-transparent.png'),
        height: height,
      ).obtainKey(ImageConfiguration.empty);
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          height == 50
              ? SynchronousFuture(ImageInfo(image: frame.clone()))
              : pending.future,
        ),
      );
    }
    await _open(tester, prefs: {kThemeStyleKey: AppThemeStyle.material.name});
    final raw = find.descendant(
      of: _tile(AppIconVariant.brand),
      matching: find.byType(RawImage),
    );
    expect(tester.widget<RawImage>(raw).image, isNotNull);
    tester.view.physicalSize = const Size(393, 900) * 3;
    tester.view.devicePixelRatio = 3;
    await tester.pump();
    expect(tester.widget<RawImage>(raw).image, isNotNull);
    pending.complete(ImageInfo(image: frame.clone()));
    await tester.pumpAndSettle();
  });

  testWidgets('icon previews share a decode sized for the display', (
    tester,
  ) async {
    _platform();
    await _open(tester, today: DateTime(2026, 12, 23));
    Image imageFor(AppIconVariant icon) => tester.widget<Image>(
      find.descendant(of: _tile(icon), matching: find.byType(Image)).first,
    );
    for (final scale in [1.0, 2.625, 4.0]) {
      tester.view.physicalSize = const Size(393, 900) * scale;
      tester.view.devicePixelRatio = scale;
      await tester.pumpAndSettle();
      final brand = imageFor(AppIconVariant.brand);
      final first = brand.image;
      expect(first, isA<ResizeImage>());
      final height = (first as ResizeImage).height!;
      expect(height, greaterThanOrEqualTo((brand.height! * scale).ceil()));
      expect(height, lessThan(256));
      expect(height % 25, 0);
      expect(imageFor(AppIconVariant.white).image, first);
      final holiday = imageFor(AppIconVariant.holiday).image as ResizeImage;
      final edge = tester.getSize(_tile(AppIconVariant.holiday)).height;
      expect(holiday.height, (edge * scale).ceil().clamp(1, 256));
    }
  });

  testWidgets('matching the app color marks the icon it lands on', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final chosen = _platform();
    final container = await _open(
      tester,
      prefs: {kUseDynamicColorKey: false, kSeedColorKey: 0xFF6750A4},
    );
    await tester.tap(find.text(_l10n.appIconMatchColor));
    await tester.pumpAndSettle();
    _expectChosen(tester, AppIconVariant.purple);
    await container
        .read(themeProvider.notifier)
        .setSeedColor(const Color(0xFF006874));
    await tester.pumpAndSettle();
    _expectChosen(tester, AppIconVariant.brand);
    // A pick ends the matching.
    await tester.ensureVisible(_tile(AppIconVariant.orange));
    await tester.tap(_tile(AppIconVariant.orange));
    await tester.pumpAndSettle();
    expect(container.read(appIconProvider).matchAppColor, isFalse);
    _expectChosen(tester, AppIconVariant.orange);
    expect(chosen, ['purple', 'brand', 'orange']);
    handle.dispose();
  });

  testWidgets('the check reads on every icon, the white one included', (
    tester,
  ) async {
    _platform();
    await _open(tester);
    for (final icon in _usual) {
      await tester.ensureVisible(_tile(icon));
      await tester.tap(_tile(icon));
      await tester.pumpAndSettle();
      final check = find.descendant(
        of: _tile(icon),
        matching: find.byWidgetPredicate(
          (widget) => widget is AppIcon && widget.icon == Icons.check,
        ),
      );
      final disc = tester.widget<Container>(
        find.ancestor(of: check, matching: find.byType(Container)).first,
      );
      final under = (disc.decoration! as BoxDecoration).color!;
      final over = tester.widget<AppIcon>(check).color!;
      final light = [under, over].map((c) => c.computeLuminance());
      final contrast =
          (light.reduce(math.max) + 0.05) / (light.reduce(math.min) + 0.05);
      expect(contrast, greaterThan(4.5), reason: icon.id);
      expect(under, isNot(icon.background), reason: icon.id);
    }
  });

  testWidgets('Android says when the icon changes, iOS does not', (
    tester,
  ) async {
    _platform();
    await _open(tester);
    expect(find.text(_l10n.appIconLeaveNote), findsOneWidget);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _open(tester);
    expect(find.text(_l10n.appIconTitle), findsOneWidget);
    expect(find.text(_l10n.appIconLeaveNote), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  for (final style in AppThemeStyle.values) {
    testWidgets('${style.name}: the holiday icon leads in its season', (
      tester,
    ) async {
      _platform();
      await _open(tester, prefs: {kThemeStyleKey: style.name});
      expect(_tile(AppIconVariant.holiday), findsNothing);
      final container = await _open(
        tester,
        prefs: {kThemeStyleKey: style.name, kAppIconKey: 'blue'},
        today: DateTime(2026, 12, 23),
      );
      expect(find.text(_l10n.appIconHolidayNote), findsNothing);
      final holiday = tester.getRect(_tile(AppIconVariant.holiday));
      final teal = tester.getRect(_tile(AppIconVariant.brand));
      expect(holiday.top, teal.top);
      expect(holiday.right, lessThan(teal.left));
      expect(holiday.width, closeTo(teal.width, 0.01));
      expect(holiday.height, closeTo(teal.height, 0.01));
      await tester.tap(_tile(AppIconVariant.holiday));
      await tester.pumpAndSettle();
      expect(container.read(appIconProvider).icon, AppIconVariant.holiday);
      expect(find.text(_l10n.appIconHolidayNote), findsOneWidget);
    });
  }

  testWidgets('hidden on computers, TVs and devices without the choice', (
    tester,
  ) async {
    _platform(supported: false);
    await _open(tester);
    expect(find.byType(AppIconChoices), findsNothing);

    _platform();
    debugDesktopPlatformOverride = true;
    await _open(tester);
    expect(find.byType(AppIconChoices), findsNothing);

    debugDesktopPlatformOverride = false;
    debugAndroidTvOverride = true;
    await _open(tester);
    expect(find.byType(AppIconChoices), findsNothing);

    debugAndroidTvOverride = false;
    await _open(tester);
    expect(find.byType(AppIconChoices), findsOneWidget);
  });
}
