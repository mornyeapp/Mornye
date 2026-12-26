import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/place_tile.dart';
import 'package:mornye/screens/settings/places/settings_places_root.dart';
import 'package:mornye/services/cache_overview.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/widgets/holiday_snow.dart';
import 'package:mornye/widgets/home_stage/playing_tile.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_face.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_stack.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fixed_motion_profile.dart';
import '../test/support/fixed_settings.dart';
import 'performance_probe.dart';

/// Keep the Storage tile from starting a disk scan during the scroll.
class _FixedCache extends CacheOverviewNotifier {
  @override
  Future<void> ensure() async {}
}

/// A portrait phone, real engine frames, fixed local content. Repeat the
/// same workload with a different ceiling without changing the device.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  const requested = String.fromEnvironment(
    'MORNYE_MOTION_TIERS',
    defaultValue: 'flagship',
  );
  for (final name in requested.split(',')) {
    final tier = MaterialMotionTier.values.byName(name);
    testWidgets('Material motion on a phone ($name)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final probe = PerformanceProbe(
        binding,
        tester,
        suite: 'material_motion_$name',
      );
      final page = ValueNotifier<Widget>(const SizedBox.shrink());
      addTearDown(page.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fixedMotionProfile,
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            settingsLinkInUseProvider.overrideWithValue(false),
            pictureFactsProvider.overrideWithValue(const PictureFacts()),
            cacheOverviewProvider.overrideWith(_FixedCache.new),
            holidayDecorationProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) =>
                MaterialMotionScope(tier: tier, child: child!),
            home: Scaffold(
              body: SafeArea(
                child: ValueListenableBuilder<Widget>(
                  valueListenable: page,
                  builder: (_, value, _) => value,
                ),
              ),
            ),
          ),
        ),
      );
      await probe.measure('settings_entrance', () async {
        page.value = SettingsPlacesRoot(key: UniqueKey());
        await probe.wait(const Duration(milliseconds: 1200));
      });
      final tiles = find.byType(PlaceTileBox);
      expect(tiles, findsWidgets);
      final list = Scrollable.of(tester.element(tiles.first)).position;
      expect(list.maxScrollExtent, greaterThan(0));
      await probe.measure('settings_scroll', () async {
        for (final target in [list.maxScrollExtent, 0.0]) {
          await list.animateTo(
            target,
            duration: const Duration(milliseconds: 800),
            curve: Curves.linear,
          );
        }
      });

      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      page.value = SleeveStack(
        ids: List.generate(2000, (i) => i),
        controller: scroll,
        open: 0,
        closed: 76,
        opened: 330,
        itemBuilder: (_, index, view) => SleeveFace(
          view: view,
          title: 'Result $index',
          subtitle: 'Artist $index',
          cover: null,
          second: index.isOdd,
          onTap: () {},
        ),
      );
      await tester.pump();
      await probe.wait(const Duration(milliseconds: 1100));
      await probe.measure('sleeves_deep_scroll', () async {
        scroll.jumpTo(330 + 999 * 76);
        await probe.scroll(scroll, distance: 40 * 76);
        expect(scroll.offset, closeTo(330 + 1039 * 76, 1));
      });

      page.value = Center(
        child: Wrap(
          children: [
            for (var index = 0; index < 6; index++)
              SizedBox.square(
                dimension: 56,
                child: PlayingTileCover(
                  on: index == 0 ? 1 : 0,
                  playing: index == 0,
                  loading: false,
                  side: 48,
                  corner: 14,
                  child: ColoredBox(
                    color: index.isEven ? Colors.teal : Colors.deepOrange,
                    child: const Icon(Icons.music_note),
                  ),
                ),
              ),
          ],
        ),
      );
      await tester.pump();
      Future<void> hold() => probe.wait(const Duration(milliseconds: 1200));
      await probe.measure('quick_play_single_active', hold, allowIdle: true);
      expect(find.byType(PlayingTileCover), findsNWidgets(6));

      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      page.value = HolidaySnow(
        child: ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (_, visible, child) => TickerMode(
            enabled: visible,
            child: Offstage(offstage: !visible, child: child),
          ),
          child: const SnowPage(child: SnowBackdrop(child: SizedBox.expand())),
        ),
      );
      await tester.pump();
      await probe.measure('snow_visible', hold, allowIdle: true);
      shown.value = false;
      await tester.pump();
      await probe.measure('snow_covered', hold, allowIdle: true);
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish(
        metadata: {
          'tier': name,
          'scope': 'Material phone controls with local fixtures, no audio.',
        },
      );
    });
  }
}
