import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/radio/radio_station.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:sqflite/sqflite.dart';

/// The listener's favorite stations, in its own order, and the stations it
/// played last. Rows hold the whole station as JSON, so both lists show
/// without a network.
class RadioDatabase {
  RadioDatabase._() : _given = null;

  @visibleForTesting
  RadioDatabase.withDatabase(Database database) : _given = database;

  static final instance = RadioDatabase._();

  static const _version = 1;

  /// How many played stations [recents] keeps.
  static const recentLimit = 30;

  final Database? _given;
  final _database = sqlite.SingleFlightInitializer<Database>();

  Future<Database> _open() async =>
      _given ??
      await _database.getOrCreate(
        () => sqlite.openAppDatabase(
          'radio.db',
          version: _version,
          onCreate: _create,
          onUpgrade: _upgrade,
        ),
      );

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS favorites (
        station_id TEXT PRIMARY KEY,
        station_json TEXT NOT NULL,
        position INTEGER NOT NULL,
        added_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_favorites_position '
      'ON favorites(position)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS recents (
        station_id TEXT PRIMARY KEY,
        station_json TEXT NOT NULL,
        played_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recents_played '
      'ON recents(played_at DESC)',
    );
  }

  static Future<void> _upgrade(Database db, int oldVersion, int _) =>
      _create(db, _version);

  /// Opens [path] with this schema through [factory], for host tests.
  @visibleForTesting
  static Future<Database> openWithFactory(
    DatabaseFactory factory,
    String path,
  ) => factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: _version,
      onCreate: _create,
      onUpgrade: _upgrade,
    ),
  );

  Future<List<RadioStation>> favorites() async {
    final db = await _open();
    final rows = await db.query(
      'favorites',
      columns: ['station_json'],
      orderBy: 'position ASC, added_at ASC',
    );
    return _stations(rows);
  }

  /// Newest first.
  Future<List<RadioStation>> recents() async {
    final db = await _open();
    final rows = await db.query(
      'recents',
      columns: ['station_json'],
      orderBy: 'played_at DESC, rowid DESC',
      limit: recentLimit,
    );
    return _stations(rows);
  }

  /// Adds [station] after the last favorite; a station already saved keeps
  /// its place and takes the new details.
  Future<void> addFavorite(RadioStation station, {DateTime? now}) =>
      addFavorites([station], now: now);

  Future<void> addFavorites(
    Iterable<RadioStation> stations, {
    DateTime? now,
  }) async {
    final db = await _open();
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final last = await txn.rawQuery(
        'SELECT MAX(position) AS last FROM favorites',
      );
      var next = ((last.first['last'] as num?)?.toInt() ?? -1) + 1;
      for (final station in stations) {
        final json = jsonEncode(station.toJson());
        final updated = await txn.update(
          'favorites',
          {'station_json': json},
          where: 'station_id = ?',
          whereArgs: [station.id],
        );
        if (updated > 0) continue;
        await txn.insert('favorites', {
          'station_id': station.id,
          'station_json': json,
          'position': next++,
          'added_at': at,
        });
      }
    });
  }

  Future<void> removeFavorite(String stationId) async {
    final db = await _open();
    await db.delete(
      'favorites',
      where: 'station_id = ?',
      whereArgs: [stationId],
    );
  }

  /// Stores [stationIds] as the favorites' order; ids not saved are skipped
  /// and saved ones left out keep their place after the given ones.
  Future<void> setFavoriteOrder(List<String> stationIds) async {
    final db = await _open();
    await db.transaction((txn) async {
      final batch = txn.batch();
      batch.rawUpdate('UPDATE favorites SET position = position + ?', [
        stationIds.length,
      ]);
      for (var i = 0; i < stationIds.length; i++) {
        batch.update(
          'favorites',
          {'position': i},
          where: 'station_id = ?',
          whereArgs: [stationIds[i]],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  /// Writes the new details of [stations] into whichever list holds them,
  /// for a rename or a stream that moved. Stations in neither are skipped.
  Future<void> updateStations(Iterable<RadioStation> stations) async {
    final db = await _open();
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final station in stations) {
        final json = jsonEncode(station.toJson());
        for (final table in const ['favorites', 'recents']) {
          batch.update(
            table,
            {'station_json': json},
            where: 'station_id = ?',
            whereArgs: [station.id],
          );
        }
      }
      await batch.commit(noResult: true);
    });
  }

  /// Puts [station] first in [recents] and drops the oldest beyond
  /// [recentLimit].
  Future<void> recordRecent(RadioStation station, {DateTime? now}) async {
    final db = await _open();
    await db.transaction((txn) async {
      await txn.insert('recents', {
        'station_id': station.id,
        'station_json': jsonEncode(station.toJson()),
        'played_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.rawDelete(
        'DELETE FROM recents WHERE station_id NOT IN ('
        'SELECT station_id FROM recents '
        'ORDER BY played_at DESC, rowid DESC LIMIT ?)',
        [recentLimit],
      );
    });
  }

  Future<void> removeRecent(String stationId) async {
    final db = await _open();
    await db.delete('recents', where: 'station_id = ?', whereArgs: [stationId]);
  }

  Future<void> clearRecents() async {
    final db = await _open();
    await db.delete('recents');
  }

  /// Replaces both lists, for a restore. [recents] is newest first.
  Future<void> replaceAll({
    required List<RadioStation> favorites,
    required List<RadioStation> recents,
    DateTime? now,
  }) async {
    final db = await _open();
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    await db.transaction((txn) async {
      await txn.delete('favorites');
      await txn.delete('recents');
      final batch = txn.batch();
      final seen = <String>{};
      var position = 0;
      for (final station in favorites) {
        if (!seen.add(station.id)) continue;
        batch.insert('favorites', {
          'station_id': station.id,
          'station_json': jsonEncode(station.toJson()),
          'position': position++,
          'added_at': at,
        });
      }
      seen.clear();
      final kept = [
        for (final station in recents)
          if (seen.add(station.id)) station,
      ].take(recentLimit).toList();
      for (var i = 0; i < kept.length; i++) {
        // One millisecond apart keeps the given order newest first.
        batch.insert('recents', {
          'station_id': kept[i].id,
          'station_json': jsonEncode(kept[i].toJson()),
          'played_at': at - i,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  static List<RadioStation> _stations(List<Map<String, Object?>> rows) {
    final stations = <RadioStation>[];
    for (final row in rows) {
      final RadioStation? station;
      try {
        station = RadioStation.fromJson(
          jsonDecode(row['station_json']! as String),
        );
      } on FormatException {
        continue;
      }
      if (station != null) stations.add(station);
    }
    return stations;
  }
}
