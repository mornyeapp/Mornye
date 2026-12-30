import 'package:sqflite/sqflite.dart';

const _table = 'library_added_dates';

/// Settles when each file of a scan came into the Library: a known file keeps
/// its date, and new ones get [now], a millisecond apart so that the newest
/// file still comes first. Call it before the scan deletes any row.
///
/// The first scan of the source [firstScanOf] stored some songs in steps, each
/// with the time of its step. All of that source's songs count as new.
Future<void> stampLibraryAddedDates(
  DatabaseExecutor db,
  String stage, {
  String? firstScanOf,
  DateTime? now,
}) async {
  await dropLibraryAddedDates(db);
  await db.execute(
    'CREATE TEMP TABLE $_table'
    '(place INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE, added INTEGER)',
  );
  // A staged row still holds its file's date here, or the scan's without one.
  await db.execute(
    '''
    INSERT INTO temp.$_table(id, added)
    SELECT s.id, NULLIF(l.sort_added, 0)
    FROM $stage s LEFT JOIN main.library l ON l.file_path = s.file_path
      ${firstScanOf == null ? '' : 'AND l.source_id <> ?'}
    ORDER BY NULLIF(l.sort_added, 0) IS NOT NULL,
      s.sort_added DESC, s.track_name_norm, s.id
  ''',
    [?firstScanOf],
  );
  await db.rawUpdate(
    'UPDATE temp.$_table SET added = ? - place WHERE added IS NULL',
    [(now ?? DateTime.now()).millisecondsSinceEpoch],
  );
}

/// [value], or for `sort_added` the date [stampLibraryAddedDates] settled for
/// the staged row `s`.
String libraryStageColumn(String column, String value) => column == 'sort_added'
    ? '(SELECT dates.added FROM temp.$_table dates WHERE dates.id = s.id)'
    : value;

Future<void> dropLibraryAddedDates(DatabaseExecutor db) =>
    db.execute('DROP TABLE IF EXISTS temp.$_table');
