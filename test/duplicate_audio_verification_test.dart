import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/duplicate_audio_verification.dart';
import 'package:mornye/services/library_duplicates.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:mornye/utils/duplicate_cleanup_policy.dart';
import 'package:mornye/utils/file_access.dart';

import 'support/sqlite_process_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  const tree =
      'content://com.android.externalstorage.documents/tree/primary%3AMusic';
  const original = '$tree/document/primary%3AMusic%2FTrack.flac';
  const moved = '$tree%2FMornye/document/primary%3AMusic%2FMornye%2FTrack.flac';
  const isrc = 'XXABC2600001';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late SqliteProcessDatabase db;

  setUp(() async {
    db = await SqliteProcessDatabase.open();
    await LibrarySchema.create(db, LibrarySchema.version);
    await db.execute("ATTACH DATABASE ':memory:' AS history_db");
    await db.execute('''CREATE TABLE history_db.history (
      id TEXT PRIMARY KEY, track_name TEXT, artist_name TEXT, album_name TEXT,
      file_path TEXT, isrc TEXT, bit_depth INTEGER, sample_rate INTEGER,
      bitrate INTEGER, format TEXT
    )''');
    for (final history in [true, false]) {
      await db.insert(history ? 'history_db.history' : 'library', {
        'id': history ? 'download' : 'scan',
        'track_name': 'Track',
        'artist_name': 'Artist',
        'album_name': 'Album',
        'file_path': history ? original : moved,
        'isrc': isrc,
        'bit_depth': 16,
        'sample_rate': 44100,
        'format': 'FLAC',
        if (!history) ...{
          'scanned_at': '2026-12-12',
          'source_id': LocalLibraryItem.legacySourceId,
        },
      });
    }
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await db.close();
  });

  for (final reason in [
    'missing',
    'permission denied',
    'empty',
    'truncated',
    'unknown backend',
    'replaced survivor',
    'replaced target',
    'duration mismatch',
    'case-only change',
    'changed while decoding',
    'delete refused',
    'valid',
  ]) {
    test('Keep best after moving the download folder: $reason', () async {
      final candidate = reason == 'case-only change'
          ? original.replaceFirst('Track.flac', 'track.flac')
          : moved;
      if (candidate != moved) {
        await db.update('library', {'file_path': candidate});
      }
      final groups = await readIsrcDuplicateGroups(db, supportsDocuments: true);
      final plan = buildKeepBestAllDuplicatePlan(groups);
      expect(plan.retainedEntries.single.filePath, original);
      expect(plan.entriesToDelete.single.filePath, candidate);
      final calls = <String>[];
      final deletes = <String>[];
      var decoded = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        final args = call.arguments as Map;
        final kept = (args['uri'] ?? args['file_path']) == original;
        switch (call.method) {
          case 'safStat':
            if (kept && reason == 'permission denied') {
              throw PlatformException(code: 'access_denied');
            }
            return {
              'exists': !kept || reason != 'missing',
              'size': kept && reason == 'empty' ? 0 : 1000,
              'modified': kept && decoded && reason == 'changed while decoding'
                  ? 2
                  : 1,
            };
          case 'readFileMetadata':
            final changed = kept ? 'replaced survivor' : 'replaced target';
            return {
              'format': 'flac',
              'isrc': reason == changed ? 'OTHER' : isrc.toLowerCase(),
              'duration': kept && reason == 'duration mismatch' ? 5 : 180,
            };
          case 'checkHiResAuthenticity':
            expect(kept, isTrue);
            expect(jsonDecode(args['options_json'] as String), {
              'verify_flac_audio': true,
            });
            decoded = true;
            if (reason == 'unknown backend') return {'supported': true};
            return {'flac_audio_valid': reason != 'truncated'};
          case 'safDelete':
            deletes.add(args['uri'] as String);
            return reason != 'delete refused';
          case 'safExists':
            return false;
          default:
            throw StateError(call.method);
        }
      });
      final result = await deleteReviewedDuplicateCopies(
        plan: plan,
        deleteFile: (path, verify) => deleteFile(path, beforeDelete: verify),
        removePhysicalFile: (path) async {
          await db.execute('DELETE FROM library WHERE file_path = ?', [path]);
        },
        removeIndexEntry: (_) async => fail('distinct paths'),
      );
      final valid = reason == 'valid';
      final attempted = valid || reason == 'delete refused';
      expect(result, (deleted: valid ? 1 : 0, skipped: attempted ? 0 : 1));
      expect(deletes, [if (attempted) moved]);
      expect(calls, isNot(contains('safExists')));
      expect(await db.query('history_db.history'), hasLength(1));
      expect(await db.query('library'), hasLength(valid ? 0 : 1));
    });
  }

  test('a retained symlink cannot protect the file it points to', () async {
    final folder = await Directory.systemTemp.createTemp('duplicate-link-');
    addTearDown(() => folder.delete(recursive: true));
    final song = await File(
      '${folder.path}/original.flac',
    ).writeAsString('audio');
    final link = await Link('${folder.path}/alias.flac').create(song.path);
    IsrcDuplicateEntry entry(String path) => IsrcDuplicateEntry(
      id: path,
      source: 'local',
      trackName: 'Track',
      artistName: 'Artist',
      filePath: path,
    );
    expect(
      await verifyDuplicatePair(isrc, entry(link.path), entry(song.path)),
      isFalse,
    );
    expect(await song.exists(), isTrue);
  }, skip: Platform.isWindows);
}
