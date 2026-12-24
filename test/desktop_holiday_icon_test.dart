import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/desktop_holiday_icon.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDefaultTargetPlatformOverride = null;
  });

  test('the icon follows the season and its switch', () async {
    const channel = MethodChannel('com.zarz.mornye/window');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final shown = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setHolidayIcon') shown.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    var today = DateTime(2026, 12, 14);
    final container = ProviderContainer(
      overrides: [seasonalTodayProvider.overrideWith((ref) => today)],
    );
    addTearDown(container.dispose);
    container.listen(desktopHolidayIconProvider, (_, _) {});
    Future<void> turn(DateTime day) async {
      today = day;
      container.invalidate(seasonalTodayProvider);
      await container.pump();
    }

    // Outside the season the runner is not asked at all.
    await container.pump();
    expect(shown, isEmpty);
    await turn(DateTime(2026, 12, 15));
    expect(shown, [true]);
    final settings = container.read(settingsProvider.notifier);
    settings.setSeasonalDecoration(false);
    await container.pump();
    expect(shown, [true, false]);
    settings.setSeasonalDecoration(true);
    await container.pump();
    await turn(DateTime(2027));
    expect(shown, [true, false, true, false]);
  });

  test('Settings search lists its switch in season, not on Linux', () {
    final l10n = AppLocalizationsEn();
    bool listed({bool season = true}) => SettingsSearchCatalog(
      l10n,
      holidaySeason: season,
    ).appearance.any((entry) => entry.title == l10n.appearanceHolidayIcon);
    expect(listed(), isTrue);
    expect(listed(season: false), isFalse);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(listed(), isFalse);
    debugDefaultTargetPlatformOverride = null;
    debugDesktopPlatformOverride = false;
    expect(listed(), isFalse);
  });
}
