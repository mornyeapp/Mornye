import 'dart:async';
import 'dart:convert';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/services/lyrics_output.dart';

final initialThemeSettingsProvider = Provider<ThemeSettings>(
  (ref) => ThemeSettings(style: defaultAppThemeStyle()),
);

/// The launch request for the system's colors. Without one the theme asks
/// when it first builds.
final initialDynamicColorsProvider = Provider<DynamicColors?>((ref) => null);

typedef DynamicColorSchemes = ({ColorScheme light, ColorScheme dark});

/// The system's colors: the Android 12+ wallpaper palette, else the desktop
/// accent color. Asked once, in the same order as `DynamicColorBuilder`.
class DynamicColors {
  DynamicColors.request() : future = _read() {
    future.then<void>((schemes) {
      _schemes = schemes;
      _settled = true;
    });
  }

  /// Null when the platform has no dynamic colors.
  final Future<DynamicColorSchemes?> future;
  DynamicColorSchemes? _schemes;
  bool _settled = false;

  bool get isSettled => _settled;
  DynamicColorSchemes? get schemes => _schemes;

  /// Waits at most [timeout] for the answer; never throws.
  Future<void> settle(Duration timeout) => future
      .timeout(timeout, onTimeout: () => null)
      .then<void>((_) {}, onError: (Object _) {});

  static Future<DynamicColorSchemes?> _read() async {
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette != null) {
        return (
          light: palette.toColorScheme(),
          dark: palette.toColorScheme(brightness: Brightness.dark),
        );
      }
    } on PlatformException {
      // Falls back to the accent color.
    }
    try {
      final accent = await DynamicColorPlugin.getAccentColor();
      if (accent != null) {
        return (
          light: ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.light,
          ),
          dark: ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.dark,
          ),
        );
      }
    } on PlatformException {
      // No dynamic colors on this platform.
    }
    return null;
  }
}

/// The accent to load, moving an install off the old default once. Every
/// theme save wrote the accent, so a stored red usually only means red was
/// the default. Red picked after this stays.
MornyeAccent _loadMornyeAccent(SharedPreferences prefs) {
  final stored = prefs.getString(kMornyeAccentKey);
  if (prefs.getBool(kMornyeAccentMovedToBlueKey) ?? false) {
    return mornyeAccentFromString(stored);
  }
  unawaited(prefs.setBool(kMornyeAccentMovedToBlueKey, true));
  if (stored == MornyeAccent.red.name) {
    unawaited(prefs.setString(kMornyeAccentKey, MornyeAccent.blue.name));
    return MornyeAccent.blue;
  }
  return mornyeAccentFromString(stored);
}

ThemeSettings loadBootstrapThemeSettings(SharedPreferences prefs) {
  return ThemeSettings(
    themeMode: themeModeFromString(prefs.getString(kThemeModeKey)),
    useDynamicColor: prefs.getBool(kUseDynamicColorKey) ?? true,
    seedColorValue: prefs.getInt(kSeedColorKey) ?? kDefaultSeedColor,
    customSeedColorValue: prefs.getInt(kCustomSeedColorKey) ?? 0,
    accentPalette: accentPaletteFromString(prefs.getString(kAccentPaletteKey)),
    useAmoled: prefs.getBool(kUseAmoledKey) ?? false,
    softLightBackground: prefs.getBool(kSoftLightBackgroundKey) ?? false,
    style: themeStyleFromString(prefs.getString(kThemeStyleKey)),
    mornyeAccent: _loadMornyeAccent(prefs),
    useSystemFont: prefs.getBool(kUseSystemFontKey) ?? false,
    customFontId: prefs.getString(kCustomFontIdKey) ?? '',
    customFontName: prefs.getString(kCustomFontNameKey) ?? '',
    lyricsTextScale: normalizeLyricsTextScale(
      prefs.getDouble(kLyricsTextScaleKey),
    ),
    lyricsBlur: normalizeLyricsBlur(prefs.getDouble(kLyricsBlurKey)),
    lyricsOffsetMs: normalizeLyricsOffsetMs(prefs.getInt(kLyricsOffsetKey)),
    mornyeGlassClarity: normalizeMornyeGlassClarity(
      prefs.getDouble(kMornyeGlassClarityKey),
    ),
    mornyeGlassOutlines: prefs.getBool(kMornyeGlassOutlinesKey) ?? true,
    mornyeFullLiquidGlass: prefs.getBool(kMornyeFullLiquidGlassKey) ?? false,
  );
}

final themeProvider = NotifierProvider<ThemeNotifier, ThemeSettings>(() {
  return ThemeNotifier();
});

class ThemeNotifier extends Notifier<ThemeSettings> {
  ThemeNotifier({Future<SharedPreferences>? preferences})
    : _prefs = preferences ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefs;
  late Future<void> _loadFuture;
  Future<void> _saveChain = Future<void>.value();
  final _loadingEdits = <ThemeSettings Function(ThemeSettings)>[];
  ThemeSettings? _persistedSnapshot;
  ThemeSettings? _underAccent;
  bool _loaded = false;

  @override
  ThemeSettings build() {
    _loadFuture = _loadFromStorage();
    return ref.read(initialThemeSettingsProvider);
  }

  Future<void> _loadFromStorage() async {
    try {
      final prefs = await _prefs;
      final stored = loadBootstrapThemeSettings(prefs);
      _persistedSnapshot = stored;
      var loaded = stored;
      for (final edit in _loadingEdits) {
        loaded = edit(loaded);
      }
      if (ref.mounted && _confirmed != loaded) _publish(loaded);
    } catch (e) {
      debugPrint('Error loading theme settings: $e');
    } finally {
      _loaded = true;
      _loadingEdits.clear();
    }
  }

  // A drag previews the whole app. Loading or saving a different setting
  // during the gesture must still use the last confirmed color.
  ThemeSettings get _confirmed => _underAccent ?? state;

  void _publish(ThemeSettings next, {bool finishAccent = false}) {
    if (finishAccent) _underAccent = null;
    if (_underAccent != null) {
      _underAccent = next;
      final preview = state.seedColorValue;
      next = next.copyWith(
        seedColorValue: preview,
        customSeedColorValue: preview,
      );
    }
    state = next;
  }

  void _editState(
    ThemeSettings Function(ThemeSettings) edit, {
    bool finishAccent = false,
  }) {
    if (!_loaded) _loadingEdits.add(edit);
    _publish(edit(_confirmed), finishAccent: finishAccent);
  }

  Future<void> _saveToStorage() => _saveChain = _saveChain.then((_) async {
    try {
      await _loadFuture;
      final prefs = await _prefs;
      if (!ref.mounted) return;
      final snapshot = _confirmed;
      final previous = _persistedSnapshot;
      final writes = <Future<bool>>[];
      if (previous == null || previous.themeMode != snapshot.themeMode) {
        writes.add(prefs.setString(kThemeModeKey, snapshot.themeMode.name));
      }
      if (previous == null ||
          previous.useDynamicColor != snapshot.useDynamicColor) {
        writes.add(
          prefs.setBool(kUseDynamicColorKey, snapshot.useDynamicColor),
        );
      }
      if (previous == null ||
          previous.seedColorValue != snapshot.seedColorValue) {
        writes.add(prefs.setInt(kSeedColorKey, snapshot.seedColorValue));
      }
      if (previous == null ||
          previous.customSeedColorValue != snapshot.customSeedColorValue) {
        writes.add(
          prefs.setInt(kCustomSeedColorKey, snapshot.customSeedColorValue),
        );
      }
      if (previous == null ||
          previous.accentPalette != snapshot.accentPalette) {
        writes.add(
          prefs.setString(kAccentPaletteKey, snapshot.accentPalette.name),
        );
      }
      if (previous == null || previous.useAmoled != snapshot.useAmoled) {
        writes.add(prefs.setBool(kUseAmoledKey, snapshot.useAmoled));
      }
      if (previous == null ||
          previous.softLightBackground != snapshot.softLightBackground) {
        writes.add(
          prefs.setBool(kSoftLightBackgroundKey, snapshot.softLightBackground),
        );
      }
      if (previous == null || previous.style != snapshot.style) {
        writes.add(prefs.setString(kThemeStyleKey, snapshot.style.name));
      }
      if (previous == null || previous.mornyeAccent != snapshot.mornyeAccent) {
        writes.add(
          prefs.setString(kMornyeAccentKey, snapshot.mornyeAccent.name),
        );
      }
      if (previous == null ||
          previous.useSystemFont != snapshot.useSystemFont) {
        writes.add(prefs.setBool(kUseSystemFontKey, snapshot.useSystemFont));
      }
      if (previous == null || previous.customFontId != snapshot.customFontId) {
        writes.add(prefs.setString(kCustomFontIdKey, snapshot.customFontId));
      }
      if (previous == null ||
          previous.customFontName != snapshot.customFontName) {
        writes.add(
          prefs.setString(kCustomFontNameKey, snapshot.customFontName),
        );
      }
      if (previous == null ||
          previous.lyricsTextScale != snapshot.lyricsTextScale) {
        writes.add(
          prefs.setDouble(kLyricsTextScaleKey, snapshot.lyricsTextScale),
        );
      }
      if (previous == null || previous.lyricsBlur != snapshot.lyricsBlur) {
        writes.add(prefs.setDouble(kLyricsBlurKey, snapshot.lyricsBlur));
      }
      if (previous == null ||
          previous.lyricsOffsetMs != snapshot.lyricsOffsetMs) {
        writes.add(prefs.setInt(kLyricsOffsetKey, snapshot.lyricsOffsetMs));
      }
      if (previous == null ||
          previous.mornyeGlassClarity != snapshot.mornyeGlassClarity) {
        writes.add(
          prefs.setDouble(kMornyeGlassClarityKey, snapshot.mornyeGlassClarity),
        );
      }
      if (previous == null ||
          previous.mornyeGlassOutlines != snapshot.mornyeGlassOutlines) {
        writes.add(
          prefs.setBool(kMornyeGlassOutlinesKey, snapshot.mornyeGlassOutlines),
        );
      }
      if (previous == null ||
          previous.mornyeFullLiquidGlass != snapshot.mornyeFullLiquidGlass) {
        writes.add(
          prefs.setBool(
            kMornyeFullLiquidGlassKey,
            snapshot.mornyeFullLiquidGlass,
          ),
        );
      }
      if (writes.isNotEmpty) {
        await Future.wait(writes);
        _persistedSnapshot = snapshot;
        if (previous?.lyricsOffsetMs != snapshot.lyricsOffsetMs) {
          lyricsTimingSaves.value++;
        }
      }
    } catch (e) {
      debugPrint('Error saving theme settings: $e');
    }
  });

  /// The stored theme choices for the app's backup, or null when nothing was
  /// chosen. The font file is not in a backup, so its name stays out too.
  static String? exportStored(SharedPreferences prefs) {
    final chosen = {
      for (final key in const ThemeSettings().toJson().keys)
        if (key != kCustomFontIdKey && key != kCustomFontNameKey)
          key: ?prefs.get(key),
    };
    return chosen.isEmpty ? null : jsonEncode(chosen);
  }

  /// Puts back what [exportStored] saved. A choice the backup lacks, or one
  /// that is damaged, stays as it is here.
  Future<void> restoreFromBackup(String saved) async {
    await _loadFuture;
    final Object? decoded;
    try {
      decoded = jsonDecode(saved);
    } on FormatException {
      return;
    }
    if (decoded is! Map || !ref.mounted) return;
    final Map<Object?, Object?> json = decoded;
    final current = _confirmed.toJson();
    bool fits(String key) => switch (current[key]) {
      int() => json[key] is int,
      num() => json[key] is num,
      bool() => json[key] is bool,
      _ => json[key] is String,
    };
    _editState(
      (theme) => ThemeSettings.fromJson({
        ...current,
        for (final key in current.keys)
          if (key != kCustomFontIdKey && key != kCustomFontNameKey && fits(key))
            key: json[key],
      }),
      finishAccent: true,
    );
    await _saveToStorage();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _editState((current) => current.copyWith(themeMode: mode));
    await _saveToStorage();
  }

  Future<void> setStyle(AppThemeStyle style) async {
    _editState((current) => current.copyWith(style: style));
    await _saveToStorage();
  }

  Future<void> setUseDynamicColor(bool value) async {
    _editState((current) => current.copyWith(useDynamicColor: value));
    await _saveToStorage();
  }

  Future<void> setSeedColor(Color color, {bool rememberCurrent = false}) async {
    _editState(
      (current) => current.copyWith(
        seedColorValue: color.toARGB32(),
        customSeedColorValue: rememberCurrent ? current.seedColorValue : null,
      ),
      finishAccent: true,
    );
    await _saveToStorage();
  }

  void cancelAccentPreview() {
    final confirmed = _underAccent;
    if (confirmed != null && ref.mounted) {
      _publish(confirmed, finishAccent: true);
    }
  }

  /// The person's own accent color. A drag passes [save] false until it ends.
  Future<void> setCustomSeedColor(Color color, {bool save = true}) async {
    final value = color.toARGB32();
    if (!save) {
      _underAccent ??= state;
      state = state.copyWith(
        seedColorValue: value,
        customSeedColorValue: value,
      );
      return;
    }
    _editState(
      (current) =>
          current.copyWith(seedColorValue: value, customSeedColorValue: value),
      finishAccent: true,
    );
    await _saveToStorage();
  }

  Future<void> setAccentPalette(AccentPalette palette) async {
    _editState((current) => current.copyWith(accentPalette: palette));
    await _saveToStorage();
  }

  Future<void> setUseAmoled(bool value) async {
    _editState((current) => current.copyWith(useAmoled: value));
    await _saveToStorage();
  }

  Future<void> setSoftLightBackground(bool value) async {
    _editState((current) => current.copyWith(softLightBackground: value));
    await _saveToStorage();
  }

  Future<void> setMornyeAccent(MornyeAccent accent) async {
    _editState((current) => current.copyWith(mornyeAccent: accent));
    await _saveToStorage();
  }

  Future<void> setUseSystemFont(bool value) async {
    _editState((current) => current.copyWith(useSystemFont: value));
    await _saveToStorage();
  }

  Future<void> setCustomFont(String id, String name) async {
    _editState(
      (current) => current.copyWith(customFontId: id, customFontName: name),
    );
    await _saveToStorage();
  }

  Future<void> setLyricsTextScale(double value, {bool persist = true}) async {
    _editState((current) => current.copyWith(lyricsTextScale: value));
    if (persist) await _saveToStorage();
  }

  Future<void> setLyricsBlur(double value, {bool persist = true}) async {
    _editState((current) => current.copyWith(lyricsBlur: value));
    if (persist) await _saveToStorage();
  }

  Future<void> setLyricsOffsetMs(int value, {bool persist = true}) async {
    _editState((current) => current.copyWith(lyricsOffsetMs: value));
    if (persist) await _saveToStorage();
  }

  Future<void> setMornyeGlassClarity(
    double value, {
    bool persist = true,
  }) async {
    _editState((current) => current.copyWith(mornyeGlassClarity: value));
    if (persist) await _saveToStorage();
  }

  Future<void> setMornyeGlassOutlines(bool value) async {
    _editState((current) => current.copyWith(mornyeGlassOutlines: value));
    await _saveToStorage();
  }

  Future<void> setMornyeFullLiquidGlass(bool value) async {
    _editState((current) => current.copyWith(mornyeFullLiquidGlass: value));
    await _saveToStorage();
  }
}
