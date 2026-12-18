import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _songsHiddenColumnsKey = 'desktop_songs_hidden_columns';

/// Columns hidden from the striped desktop Songs table through its
/// header's menu, by `TrackTableColumn` name. They stay on this computer.
final desktopSongsHiddenColumns = ValueNotifier<Set<String>>(const {});

// The striped table and the artwork list need different room for a title.
final desktopSongsWidths = DesktopTableWidths('desktop_songs_widths');
final desktopSongsListWidths = DesktopTableWidths('desktop_songs_list_widths');

void restoreDesktopSongsColumns(SharedPreferences prefs) {
  desktopSongsHiddenColumns.value = {
    ...?prefs.getStringList(_songsHiddenColumnsKey),
  };
  desktopSongsWidths.restore(prefs);
  desktopSongsListWidths.restore(prefs);
}

/// Preferred logical widths, keyed by column name so hidden columns can
/// return to their old size. A drag updates the view and saves on release.
class DesktopTableWidths extends ValueNotifier<Map<String, double>> {
  DesktopTableWidths(this._key) : super(const {});

  final String _key;

  void restore(SharedPreferences prefs) {
    value = const {};
    final raw = prefs.get(_key);
    if (raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      value = {
        for (final entry in decoded.entries)
          if (entry.value case final num width when width.isFinite && width > 0)
            entry.key: width.toDouble(),
      };
    } on FormatException {
      // A damaged preference should not block startup.
    }
  }

  void save() {
    final widths = value;
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => widths.isEmpty
            ? prefs.remove(_key)
            : prefs.setString(_key, jsonEncode(widths)),
      ),
    );
  }

  void reset() {
    value = const {};
    save();
  }
}

/// Hides or shows the Songs column named [column] and remembers it.
void setDesktopSongsColumnHidden(String column, bool hidden) {
  final next = {...desktopSongsHiddenColumns.value}..remove(column);
  if (hidden) next.add(column);
  desktopSongsHiddenColumns.value = next;
  unawaited(
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setStringList(_songsHiddenColumnsKey, [...next]),
    ),
  );
}
