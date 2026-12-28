import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/appearance_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/settings_part_page.dart';

const _low = MaterialMotionTier.low;
const _full = MaterialMotionTier.flagship;

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  test('the choice follows the device until changed and is restored', () {
    final empty = AppSettings.fromJson({});
    expect(empty.animationChoice, AnimationChoice.automatic);
    expect(empty.animationsOff, isEmpty);

    final saved = const AppSettings()
        .copyWith(
          animationChoice: AnimationChoice.custom,
          animationsOff: {MotionArea.lyrics, MotionArea.pages},
        )
        .toJson();
    final restored = AppSettings.fromJson(saved);
    expect(restored.animationChoice, AnimationChoice.custom);
    expect(restored.animationsOff, {MotionArea.lyrics, MotionArea.pages});

    final newer = AppSettings.fromJson({
      'animationChoice': 'later',
      'animationsOff': ['later', 'player', 3],
    });
    expect(newer.animationChoice, AnimationChoice.automatic);
    expect(newer.animationsOff, {MotionArea.player});
  });

  testWidgets('a scope gives each area its budget', (tester) async {
    late BuildContext outside, inside;
    var reduced = false;
    Future<void> show(
      AnimationChoice choice, [
      Set<MotionArea> off = const {},
    ]) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: MaterialMotionScope(
          tier: _low,
          choice: choice,
          off: off,
          child: Builder(
            builder: (context) {
              outside = context;
              return MotionRegion(
                area: MotionArea.player,
                child: Builder(
                  builder: (context) {
                    inside = context;
                    return const SizedBox();
                  },
                ),
              );
            },
          ),
        ),
      ),
    );

    await show(AnimationChoice.automatic, {MotionArea.pages});
    for (final area in MotionArea.values) {
      expect(MaterialMotionScope.of(outside, area), _low);
    }

    await show(AnimationChoice.all, {MotionArea.pages});
    for (final area in MotionArea.values) {
      expect(MaterialMotionScope.of(outside, area), _full);
    }
    // Pictures taken for a transition stay as small as the device needs.
    expect(MaterialMotionScope.deviceOf(outside), _low);

    await show(AnimationChoice.custom, {MotionArea.player});
    expect(MaterialMotionScope.of(outside), _full);
    expect(MaterialMotionScope.of(inside), _low);
    expect(MaterialMotionScope.of(inside, MotionArea.lyrics), _full);

    reduced = true;
    await show(AnimationChoice.all);
    expect(MaterialMotionScope.allows(outside, _low), isFalse);
  });

  test('a slow device keeps its plain surfaces with every animation', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        lowEndDeviceProvider.overrideWithValue(true),
        deviceSupportsLiquidGlassProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    final settings = container.read(settingsProvider.notifier);
    bool calm(MotionArea area) => container.read(calmAnimationsProvider(area));

    expect(MotionArea.values.every(calm), isTrue);
    settings.setAnimationChoice(AnimationChoice.all);
    expect(MotionArea.values.any(calm), isFalse);
    expect(container.read(mornyeGlassLevelProvider), MornyeGlassLevel.flat);

    settings.setAnimationChoice(AnimationChoice.custom);
    settings.setAnimationsIn(MotionArea.lyrics, false);
    expect(MotionArea.values.where(calm), [MotionArea.lyrics]);
    settings.setAnimationsIn(MotionArea.lyrics, true);
    expect(MotionArea.values.any(calm), isFalse);
  });

  for (final style in ['material', 'mornye']) {
    testWidgets('the parts show under Custom, in $style', (tester) async {
      final mornye = style == 'mornye';
      SharedPreferences.setMockInitialValues({kThemeStyleKey: style});
      final stored = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(390, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialThemeSettingsProvider.overrideWithValue(
              loadBootstrapThemeSettings(stored),
            ),
          ],
          child: DynamicColorWrapper(
            builder: (light, dark, mode) => MaterialApp(
              theme: light,
              darkTheme: dark,
              themeMode: mode,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: mornye
                  ? const MornyeSettingsTheme(child: AppearanceSettingsPage())
                  : const SettingsPartPage(SettingsPart.text),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppearanceSettingsPage)),
      );
      AppSettings settings() => container.read(settingsProvider);

      final lyrics = find.text(l10n.appearanceAnimationsLyrics);
      expect(find.text(l10n.appearanceAnimationsAutomaticHint), findsOneWidget);
      expect(lyrics, findsNothing);

      await tester.tap(find.text(l10n.appearanceAnimationsAll).first);
      await tester.pumpAndSettle();
      expect(settings().animationChoice, AnimationChoice.all);
      expect(lyrics, findsNothing);

      await tester.tap(find.text(l10n.appearanceAnimationsCustom).first);
      await tester.pumpAndSettle();
      expect(settings().animationChoice, AnimationChoice.custom);
      expect(
        find.text(l10n.appearanceAnimationsPages),
        mornye ? findsNothing : findsOneWidget,
      );
      await tester.tap(lyrics);
      await tester.pumpAndSettle();
      expect(settings().animationsOff, {MotionArea.lyrics});
      await tester.tap(lyrics);
      await tester.pumpAndSettle();
      expect(settings().animationsOff, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  test('search finds the choice', () {
    expect(
      appearanceSectionFor(l10n, l10n.appearanceAnimations),
      AppearanceSettingsSection.textAndMotion,
    );
    expect(
      SettingsSearchCatalog(l10n).appearance.map((entry) => entry.title),
      contains(l10n.appearanceAnimations),
    );
  });
}
