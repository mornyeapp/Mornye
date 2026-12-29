import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small choices made on a page itself, and how a page last stood, kept on
/// this device. [restore] runs before the first frame, so a page opens with
/// them; without it the pages use their defaults and keep nothing.
abstract final class PageChoices {
  static const _homeSectionsKey = 'home_sections_shown';
  static const _gridExtentKey = 'library_grid_extent';
  static const _columnsKey = 'library_columns_';
  static const _radioCountryKey = 'radio_popular_country';
  static const _radioCountryNameKey = 'radio_country_name';
  static const _audiobookSortKey = 'audiobook_sort';
  static const _miniPlayerLyricsKey = 'desktop_mini_player_lyrics';
  static const _playerTimeLeftKey = 'player_time_left';

  static SharedPreferences? _prefs;

  static void restore(SharedPreferences prefs) => _prefs = prefs;

  @visibleForTesting
  static void debugReset() => _prefs = null;

  /// The sections Home had once everything was read, and how many songs or
  /// covers each of them held; 0 for one that is not counted.
  static Map<String, int>? get homeSections {
    final kept = _prefs?.getStringList(_homeSectionsKey);
    if (kept == null) return null;
    return {
      for (final [name, ...count] in kept.map((entry) => entry.split(':')))
        name: int.tryParse(count.firstOrNull ?? '') ?? 0,
    };
  }

  static set homeSections(Map<String, int> sections) => _save(
    (prefs) => prefs.setStringList(_homeSectionsKey, [
      for (final MapEntry(key: name, value: count) in sections.entries)
        '$name:$count',
    ]),
  );

  /// The widest a cover of the Library's grids gets, in dp.
  static double? get libraryGridExtent => _prefs?.getDouble(_gridExtentKey);
  static set libraryGridExtent(double? extent) => _save(
    (prefs) => extent == null
        ? prefs.remove(_gridExtentKey)
        : prefs.setDouble(_gridExtentKey, extent),
  );

  /// How many covers a phone's Library sets side by side on [page].
  static int? libraryColumns(String page) =>
      _prefs?.getInt('$_columnsKey$page');
  static void setLibraryColumns(String page, int columns) =>
      _save((prefs) => prefs.setInt('$_columnsKey$page', columns));

  /// The country of Radio's popular stations: null follows the listener's,
  /// empty is worldwide.
  static String? get radioCountry => _prefs?.getString(_radioCountryKey);
  static set radioCountry(String? code) => _save(
    (prefs) => code == null
        ? prefs.remove(_radioCountryKey)
        : prefs.setString(_radioCountryKey, code),
  );

  /// What the directory last called the country [code], or null.
  static String? radioCountryName(String code) {
    final kept = _prefs?.getString(_radioCountryNameKey);
    return kept != null && kept.startsWith('$code:')
        ? kept.substring(code.length + 1)
        : null;
  }

  static void setRadioCountryName(String code, String name) =>
      _save((prefs) => prefs.setString(_radioCountryNameKey, '$code:$name'));

  /// The name of the audiobook grid's order.
  static String? get audiobookSort => _prefs?.getString(_audiobookSortKey);
  static set audiobookSort(String? name) => _save(
    (prefs) => name == null
        ? prefs.remove(_audiobookSortKey)
        : prefs.setString(_audiobookSortKey, name),
  );

  /// Whether the computer's mini player shows lyrics.
  static bool get miniPlayerLyrics =>
      _prefs?.getBool(_miniPlayerLyricsKey) ?? false;
  static set miniPlayerLyrics(bool shown) =>
      _save((prefs) => prefs.setBool(_miniPlayerLyricsKey, shown));

  /// Whether the player counts down what is left in place of the length.
  static bool get playerTimeLeft =>
      _prefs?.getBool(_playerTimeLeftKey) ?? false;
  static set playerTimeLeft(bool left) =>
      _save((prefs) => prefs.setBool(_playerTimeLeftKey, left));

  static void _save(Future<bool> Function(SharedPreferences prefs) write) {
    if (_prefs case final prefs?) unawaited(write(prefs));
  }
}
