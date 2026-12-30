import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/automatic_preamp.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sqlite_process_database.dart';

LibraryGain _gain(double highest, {double typical = -8}) => LibraryGain(
  songs: 3,
  highest: highest,
  typical: typical,
  title: 'Quiet',
  artist: 'Artist',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('pre-amp', () {
    test('turns everything down by what the quietest song asks for', () {
      expect(_gain(6.3).preampDb, -6.3);
      // Never less than needed, or that song would have to be turned up.
      expect(_gain(6.31).preampDb, -6.4);
      expect(_gain(0.01).preampDb, -0.1);
    });

    test('stays at 0 dB when no song asks to be turned up', () {
      expect(_gain(0).preampDb, 0);
      expect(_gain(-4).preampDb, 0);
      expect(LibraryGain.none.preampDb, 0);
    });

    test('stops at the lowest value of its slider', () {
      expect(_gain(15).preampDb, -15);
      expect(_gain(15).atLimit, isFalse);
      expect(_gain(19).preampDb, -15);
      expect(_gain(19).atLimit, isTrue);
    });

    test('expects songs without tags to be like most, never quieter', () {
      expect(_gain(6, typical: -8).untaggedGainDb, -8);
      expect(_gain(6, typical: 2).untaggedGainDb, 0);
    });
  });

  group('kept value', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('is there again after a restart, until it is turned off', () async {
      final gains = (track: _gain(6.3), album: _gain(4));
      final first = AutomaticPreamp();
      await first.save(gains);
      final second = AutomaticPreamp();
      await second.load();
      expect(second.value.gains, gains);
      await second.clear();
      expect(second.value.gains, isNull);
      final third = AutomaticPreamp();
      await third.load();
      expect(third.value.gains, isNull);
    });

    test('ignores a damaged one', () async {
      SharedPreferences.setMockInitialValues({
        AutomaticPreamp.preferencesKey: '{"track": 3}',
      });
      final preamp = AutomaticPreamp();
      await preamp.load();
      expect(preamp.value.gains, isNull);
    });
  });

  group('index', () {
    late SqliteProcessDatabase db;
    late Map<String, Map<String, dynamic>> tags;
    late List<String> reads;
    late SongGainIndex index;
    late DateTime now;
    Future<void> Function(String path)? whileReading;

    Future<void> add(
      String table,
      String path, {
      bool tagged = true,
      int? modified,
    }) => db.insert(table, {
      'id': path,
      'track_name': 'Song $path',
      'artist_name': 'Artist',
      if (table == 'library') ...{
        'album_name': 'Album',
        'scanned_at': '2026-01-01',
        'file_mod_time': modified,
      },
      'file_path': path,
      'has_replaygain': tagged ? 1 : 0,
    });

    Future<bool> refresh({
      bool includeLocal = true,
      bool Function()? isCancelled,
      void Function(int, int)? onProgress,
    }) => index.refresh(
      includeLocal: includeLocal,
      isCancelled: isCancelled ?? () => false,
      onProgress: onProgress,
    );

    Map<String, dynamic> gains(String? track, [String? album]) => {
      'format': 'flac',
      'replaygain_track_gain': ?track,
      'replaygain_album_gain': ?album,
    };

    setUp(() async {
      db = await SqliteProcessDatabase.open();
      await LibrarySchema.create(db, LibrarySchema.version);
      await db.execute("ATTACH DATABASE ':memory:' AS history_db");
      await db.execute('''
        CREATE TABLE history_db.history (
          id TEXT PRIMARY KEY, track_name TEXT, artist_name TEXT,
          file_path TEXT, has_replaygain INTEGER
        )
      ''');
      tags = {};
      reads = [];
      whileReading = null;
      now = DateTime(2026, 12, 30);
      index = SongGainIndex(
        openDatabase: () async => db,
        now: () => now,
        readMetadata: (path) async {
          reads.add(path);
          await whileReading?.call(path);
          return tags[path] ?? {'error': 'missing'};
        },
      );
    });
    tearDown(() => db.close());

    test('reads tagged songs once and finds the quietest', () async {
      await add('library', '/a.flac', modified: 1);
      await add('library', '/b.flac', modified: 1);
      await add('library', '/plain.flac', modified: 1, tagged: false);
      await add('library', 'network://nas/c.flac', modified: 1);
      await add('history_db.history', '/d.flac');
      tags = {
        '/a.flac': gains('-9.00 dB', '-8.00 dB'),
        '/b.flac': gains('+6.30 dB', '-7.50 dB'),
        '/d.flac': gains('-5.00 dB'),
      };
      final progress = <(int, int)>[];
      expect(
        await refresh(onProgress: (done, total) => progress.add((done, total))),
        isTrue,
      );
      expect(reads, unorderedEquals(['/a.flac', '/b.flac', '/d.flac']));
      expect(progress, [(0, 3)]);

      final found = await index.gains(includeLocal: true);
      expect(found.track.songs, 3);
      expect(found.track.highest, 6.3);
      expect(found.track.title, 'Song /b.flac');
      expect(found.track.typical, -5);
      // Without an album gain the track gain counts.
      expect(found.album.highest, -5);
      expect(found.album.title, 'Song /d.flac');
      expect(found.album.typical, -7.5);

      reads.clear();
      await refresh();
      expect(reads, isEmpty);
    });

    test('reads a changed, an edited and later an unread file again', () async {
      await add('library', '/a.flac', modified: 1);
      await add('history_db.history', '/d.flac');
      await add('history_db.history', '/broken.flac');
      tags = {'/a.flac': gains('-9 dB'), '/d.flac': gains('+2 dB')};
      await refresh();
      reads.clear();

      await db.update('library', {'file_mod_time': 2});
      await refresh();
      expect(reads, ['/a.flac']);

      reads.clear();
      tags['/d.flac'] = gains('-4 dB');
      await index.forget('/d.flac');
      await refresh();
      expect(reads, ['/d.flac']);
      expect((await index.gains(includeLocal: true)).track.highest, -4);

      reads.clear();
      now = now.add(const Duration(days: 1));
      await refresh();
      expect(reads, ['/broken.flac']);
    });

    test('leaves an edit made while the file is read for later', () async {
      await add('history_db.history', '/d.flac');
      tags = {'/d.flac': gains('+9 dB')};
      whileReading = index.forget;
      await refresh();
      expect((await index.gains(includeLocal: true)).track.songs, 0);
      whileReading = null;
      tags['/d.flac'] = gains('+1 dB');
      await refresh();
      expect((await index.gains(includeLocal: true)).track.highest, 1);
    });

    test('counts neither removed songs nor silent tracks', () async {
      await add('history_db.history', '/a.flac');
      await add('history_db.history', '/gone.flac');
      await add('history_db.history', '/silence.flac');
      tags = {
        '/a.flac': gains('+1 dB'),
        '/gone.flac': gains('+12 dB'),
        '/silence.flac': gains('+52.00 dB'),
      };
      await refresh();
      await db.delete(
        'history_db.history',
        where: 'id = ?',
        whereArgs: ['/gone.flac'],
      );
      final found = (await index.gains(includeLocal: true)).track;
      expect(found.highest, 1);
      expect(found.songs, 1);
    });

    test('leaves the scanned songs out while the Library is off', () async {
      await add('library', '/a.flac', modified: 1);
      await add('history_db.history', '/d.flac');
      tags = {'/a.flac': gains('+9 dB'), '/d.flac': gains('+2 dB')};
      await refresh(includeLocal: false);
      expect(reads, ['/d.flac']);
      expect((await index.gains(includeLocal: false)).track.highest, 2);
    });

    test('stops between batches and goes on from there', () async {
      for (var i = 0; i < 40; i++) {
        final path = '/${'$i'.padLeft(2, '0')}.flac';
        await add('history_db.history', path);
        tags[path] = gains('-1 dB');
      }
      var asked = 0;
      expect(await refresh(isCancelled: () => asked++ > 0), isFalse);
      expect(reads, hasLength(32));
      expect(await refresh(), isTrue);
      expect(reads.toSet(), hasLength(40));
      expect(reads, hasLength(40));
    });
  });
}
