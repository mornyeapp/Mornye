import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _songsHiddenColumnsKey = 'desktop_songs_hidden_columns';

/// Columns hidden from the striped desktop Songs table through its
/// header's menu, by `TrackTableColumn` name. They stay on this computer.
final desktopSongsHiddenColumns = ValueNotifier<Set<String>>(const {});

/// Restores the columns [setDesktopSongsColumnHidden] last saved.
void restoreDesktopSongsColumns(SharedPreferences prefs) =>
    desktopSongsHiddenColumns.value = {
      ...?prefs.getStringList(_songsHiddenColumnsKey),
    };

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
