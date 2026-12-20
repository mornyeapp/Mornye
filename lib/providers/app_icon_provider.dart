import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kAppIconKey = 'app_icon';
const String kAppIconMatchColorKey = 'app_icon_match_color';

/// The launcher icon choice. It stays on this device: it is left out of
/// backups and Link settings sync, as the theme color it can follow is.
@immutable
class AppIconSettings {
  const AppIconSettings({
    this.icon = AppIconVariant.brand,
    this.matchAppColor = false,
  });

  final AppIconVariant icon;

  /// The icon follows the app's color instead of a picked one.
  final bool matchAppColor;

  @override
  bool operator ==(Object other) =>
      other is AppIconSettings &&
      other.icon == icon &&
      other.matchAppColor == matchAppColor;

  @override
  int get hashCode => Object.hash(icon, matchAppColor);
}

/// Without stored values (every install before this setting) the brand icon.
AppIconSettings loadAppIconSettings(SharedPreferences prefs) => AppIconSettings(
  icon: AppIconVariant.fromId(prefs.getString(kAppIconKey)),
  matchAppColor: prefs.getBool(kAppIconMatchColorKey) ?? false,
);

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

class AppIconNotifier extends Notifier<AppIconSettings> {
  late Future<void> _loaded;

  @override
  AppIconSettings build() {
    ref.listen(themeProvider, (_, _) => unawaited(_follow()));
    _loaded = _load();
    return const AppIconSettings();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      state = loadAppIconSettings(prefs);
      if (state.matchAppColor) {
        await ref
            .read(initialDynamicColorsProvider)
            ?.settle(const Duration(seconds: 2));
        await _follow();
      } else {
        await _restore();
      }
    } catch (e) {
      debugPrint('Error loading the app icon setting: $e');
    }
  }

  /// Asks again for a stored choice the platform lost (a switch cut short).
  Future<void> _restore() async {
    final service = ref.read(appIconServiceProvider);
    final platform = await service.state();
    if (platform.supported && platform.icon != state.icon && ref.mounted) {
      await service.choose(state.icon);
    }
  }

  Future<void> _follow() async {
    if (!ref.mounted || !state.matchAppColor) return;
    final icon = matchingAppIcon(
      ref.read(themeProvider),
      dynamicPrimary: ref
          .read(initialDynamicColorsProvider)
          ?.schemes
          ?.light
          .primary,
    );
    if (icon == state.icon) return;
    state = AppIconSettings(icon: icon, matchAppColor: true);
    await _save();
    await ref.read(appIconServiceProvider).choose(icon);
  }

  /// Picks [icon] and stops following the app's color.
  Future<void> choose(AppIconVariant icon) async {
    await _loaded;
    if (!ref.mounted) return;
    final changed = icon != state.icon;
    state = AppIconSettings(icon: icon);
    await _save();
    if (changed) await ref.read(appIconServiceProvider).choose(icon);
  }

  Future<void> setMatchAppColor(bool value) async {
    await _loaded;
    if (!ref.mounted) return;
    state = AppIconSettings(icon: state.icon, matchAppColor: value);
    await _save();
    await _follow();
  }

  Future<void> _save() async {
    final snapshot = state;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kAppIconKey, snapshot.icon.id);
    await prefs.setBool(kAppIconMatchColorKey, snapshot.matchAppColor);
  }
}
