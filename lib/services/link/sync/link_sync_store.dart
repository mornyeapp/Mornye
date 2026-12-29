import 'dart:async';

import 'package:flutter/foundation.dart' show protected;
import 'package:sqflite/sqflite.dart';
import 'package:mornye/services/link/sync/link_sync_protocol.dart';
import 'package:mornye/services/sqlite_helpers.dart'
    show SingleFlightInitializer;

/// Peer changes applied and the receiver's newest sequence afterwards.
typedef LinkSyncApplyResult = ({int applied, int latest});

/// Keep each lookup within one page and older Android SQLite's 999 bindings.
Iterable<List<T>> linkSyncChunks<T>(
  Iterable<T> values, {
  int bindings = 1,
}) sync* {
  final size = (999 ~/ bindings).clamp(1, linkSyncPageSize);
  var chunk = <T>[];
  for (final value in values) {
    chunk.add(value);
    if (chunk.length == size) {
      yield chunk;
      chunk = [];
    }
  }
  if (chunk.isNotEmpty) yield chunk;
}

/// Collections and listening totals have separate origins and cursors.
/// The host and client use the same page format for each database.
abstract class LinkSyncStore<T extends LinkSyncItem> {
  LinkSyncStore(
    this._open, {
    required this.op,
    required this.listName,
    required this.decode,
    required String stateTable,
    required String changesTable,
    required String columns,
  }) : _stateTable = stateTable,
       _changesTable = changesTable,
       _columns = columns;

  final Future<Database> Function() _open;
  final String op;
  final String listName;
  final LinkSyncDecoder<T> decode;
  final String _stateTable;
  final String _changesTable;
  final String _columns;
  final _device = SingleFlightInitializer<String>();

  Future<Database> get database => _open();

  Future<String> deviceId() => _device.getOrCreate(() async {
    final rows = await (await database).rawQuery(
      'SELECT device_id FROM $_stateTable WHERE id = 1',
    );
    return rows.first['device_id']! as String;
  });

  Future<int> latestSeq([DatabaseExecutor? txn]) async {
    final rows = await (txn ?? await database).rawQuery(
      'SELECT seq FROM $_stateTable WHERE id = 1',
    );
    return rows.first['seq']! as int;
  }

  /// Read the cursor, rows and any related records from one snapshot.
  /// A filtered last page advances past changes the peer already knows.
  Future<LinkSyncPage<T>> changesSince(
    int since, {
    String? excludeOrigin,
    bool localOnly = false,
    int limit = linkSyncPageSize,
  }) async {
    final pageSize = limit.clamp(1, linkSyncPageSize);
    return (await database).transaction((txn) async {
      final state = (await txn.rawQuery(
        'SELECT device_id, seq FROM $_stateTable WHERE id = 1',
      )).first;
      final device = state['device_id']! as String;
      final latest = state['seq']! as int;
      // One extra row distinguishes a full last page from a real next page,
      // including when all remaining changes came from this peer.
      final matches = since >= latest
          ? const <Map<String, Object?>>[]
          : await txn.rawQuery(
              'SELECT $_columns FROM $_changesTable WHERE seq > ?'
              "${localOnly ? ' AND origin = ?' : ''}"
              "${excludeOrigin != null ? ' AND origin != ?' : ''}"
              ' ORDER BY seq LIMIT ?',
              [since, if (localOnly) device, ?excludeOrigin, pageSize + 1],
            );
      final more = matches.length > pageSize;
      final rows = more ? matches.sublist(0, pageSize) : matches;
      return LinkSyncPage(
        device: device,
        cursor: more ? rows.last['seq']! as int : latest,
        latest: latest,
        more: more,
        items: rows.isEmpty ? <T>[] : await readItems(txn, rows),
      );
    });
  }

  @protected
  FutureOr<List<T>> readItems(Transaction txn, List<Map<String, Object?>> rows);

  Future<LinkSyncApplyResult> apply(Iterable<T> items);
}
