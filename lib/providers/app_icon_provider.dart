import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kAppIconKey = 'app_icon';
const String kAppIconMatchColorKey = 'app_icon_match_color';

/// The icon in whose colors the system starts the app the next time, for the
/// first frame to go on in.
const String kOpeningIconKey = 'opening_icon';

/// The launcher icon choice. It stays on this device: it is left out of
/// backups and Link settings sync, as the theme color it can follow is.
@immutable
class AppIconSettings {
  const AppIconSettings({
    this.icon = AppIconVariant.brand,
    this.picked,
    this.matchAppColor = false,
  });

  /// The icon to show now.
  final AppIconVariant icon;

  /// The stored choice, null until one is made. A picked holiday icon rests
  /// outside its season and returns the next December.
  final AppIconVariant? picked;

  /// The icon follows the app's color instead of a picked one.
  final bool matchAppColor;

  @override
  bool operator ==(Object other) =>
      other is AppIconSettings &&
      other.icon == icon &&
      other.picked == picked &&
      other.matchAppColor == matchAppColor;

  @override
  int get hashCode => Object.hash(icon, picked, matchAppColor);
}

/// Without stored values (every install before this setting) the brand icon.
AppIconSettings loadAppIconSettings(SharedPreferences prefs) {
  final id = prefs.getString(kAppIconKey);
  return AppIconSettings(
    icon: AppIconVariant.fromId(id),
    picked: id == null ? null : AppIconVariant.fromId(id),
    matchAppColor: prefs.getBool(kAppIconMatchColorKey) ?? false,
  );
}

final appIconServiceProvider = Provider<AppIconService>(
  (ref) => AppIconService.instance,
);

/// Whether this device can change its icon: Android 8+ and iOS phones and
/// tablets, never a computer or a TV.
final appIconSupportedProvider = FutureProvider<bool>(
  (ref) async => (await ref.read(appIconServiceProvider).state()).supported,
);

final appIconProvider = NotifierProvider<AppIconNotifier, AppIconSettings>(
  AppIconNotifier.new,
);

/// Whether the icon joins the holiday snow by itself: on Android, until an
/// icon is chosen. iOS announces every change, so there it is only a choice.
final appIconJoinsSnowProvider = Provider<bool>(
  (ref) =>
      defaultTargetPlatform == TargetPlatform.android &&
      ref.watch(
        appIconProvider.select((s) => s.picked == null && !s.matchAppColor),
      ) &&
      ref.watch(appIconSupportedProvider).asData?.value == true,
);

class AppIconNotifier extends Notifier<AppIconSettings> {
  late Future<void> _loaded;
  bool _hasStored = false;

  @override
  AppIconSettings build() {
    ref.listen(themeProvider, (_, _) => unawaited(_follow()));
    ref.listen(holidaySeasonProvider, (_, _) => unawaited(_follow()));
    ref.listen(holidayDecorationProvider, (_, _) => unawaited(_follow()));
    _loaded = _load();
    return const AppIconSettings();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      final stored = loadAppIconSettings(prefs);
      _hasStored = true;
      state = stored.matchAppColor
          ? stored
          : AppIconSettings(icon: _today(stored.picked), picked: stored.picked);
      if (state.matchAppColor) {
        await ref
            .read(initialDynamicColorsProvider)
            ?.settle(const Duration(seconds: 2));
        await _follow();
      }
      await _restore();
    } catch (e) {
      debugPrint('Error loading the app icon setting: $e');
    }
  }

  /// Asks again for a stored choice the platform lost (a switch cut short).
  Future<void> _restore() async {
    if (!ref.mounted) return;
    final platform = await ref.read(appIconServiceProvider).state();
    if (platform.supported && platform.icon != state.icon && ref.mounted) {
      await _apply(state.icon);
    } else {
      await _keepOpening(platform);
    }
  }

  Future<void> _apply(AppIconVariant icon) async =>
      _keepOpening(await ref.read(appIconServiceProvider).choose(icon));

  Future<void> _keepOpening(AppIconPlatformState platform) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(kOpeningIconKey) != platform.opening.id) {
      await prefs.setString(kOpeningIconKey, platform.opening.id);
    }
  }

  /// The icon a choice leads to today: the holiday one only in its season,
  /// and by itself only where the holiday snow falls.
  AppIconVariant _today(AppIconVariant? picked) {
    if (picked != null && picked != AppIconVariant.holiday) return picked;
    final holiday = picked == null
        ? defaultTargetPlatform == TargetPlatform.android &&
              ref.read(themeProvider).style == AppThemeStyle.material &&
              ref.read(holidayDecorationProvider)
        : ref.read(holidaySeasonProvider);
    return holiday ? AppIconVariant.holiday : AppIconVariant.brand;
  }

  Future<void> _follow() async {
    if (!ref.mounted || !_hasStored) return;
    final matches = state.matchAppColor;
    final icon = matches
        ? matchingAppIcon(
            ref.read(themeProvider),
            dynamicPrimary: ref
                .read(initialDynamicColorsProvider)
                ?.schemes
                ?.light
                .primary,
          )
        : _today(state.picked);
    if (icon == state.icon) return;
    state = AppIconSettings(
      icon: icon,
      picked: matches ? icon : state.picked,
      matchAppColor: matches,
    );
    if (matches) await _save();
    await _apply(icon);
  }

  /// Picks [icon] and stops following the app's color.
  Future<void> choose(AppIconVariant icon) async {
    await _loaded;
    if (!ref.mounted) return;
    final changed = icon != state.icon;
    state = AppIconSettings(icon: icon, picked: icon);
    await _save();
    if (changed) await _apply(icon);
  }

  Future<void> setMatchAppColor(bool value) async {
    await _loaded;
    if (!ref.mounted) return;
    state = AppIconSettings(
      icon: state.icon,
      picked: state.picked,
      matchAppColor: value,
    );
    await _save();
    await _follow();
  }

  Future<void> _save() async {
    final snapshot = state;
    final prefs = await SharedPreferences.getInstance();
    if (snapshot.picked case final picked?) {
      await prefs.setString(kAppIconKey, picked.id);
    }
    await prefs.setBool(kAppIconMatchColorKey, snapshot.matchAppColor);
  }
}
