import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/sync/link_history_artwork.dart';
import 'package:mornye/services/link/sync/link_history_sync_store.dart';
import 'package:mornye/services/listening_cover_store.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_rewind_artwork.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/link_sync_support.dart';

class _Peer implements LinkClientApi {
  _Peer(this.artwork);

  final LinkHistoryArtwork artwork;
  final posts = <Map<String, dynamic>>[];
  int gets = 0;

  @override
  Future<Object?> get(String op, [Map<String, String> query = const {}]) async {
    expect(op, LinkOps.historyArtwork);
    gets++;
    return linkJsonRoundTrip(
      await artwork.handle(_request({...query, '_method': 'GET'})),
    );
  }

  @override
  Future<Object?> post(String op, Map<String, dynamic> body) async {
    expect(op, LinkOps.historyArtwork);
    posts.add(body);
    final args = linkJsonRoundTrip(body)! as Map<String, dynamic>;
    return linkJsonRoundTrip(
      await artwork.handle(_request({...args, '_method': 'POST'})),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LinkRequest _request(Map<String, dynamic> args) => LinkRequest(
  requestId: 'test',
  op: LinkOps.historyArtwork,
  deviceId: 'peer',
  args: args,
);

Future<({Database db, LinkHistoryArtwork artwork, Directory directory})> _side(
  String name,
) async {
  final directory = await linkSyncTempDirectory();
  final db = await openLinkListeningDatabase(directory, name);
  return (
    db: db,
    artwork: LinkHistoryArtwork(
      LinkHistorySyncStore(() async => db),
      directory: () async => Directory('${directory.path}/received'),
    ),
    directory: directory,
  );
}

Future<void> _heard(
  Database db,
  String key,
  String title, {
  String? artwork,
  String album = 'Album',
}) => db
    .insert('listening', {
      'day': '2026-10-20',
      'track_key': key,
      'title': title,
      'artist': 'Artist',
      'album': album,
      'artwork': artwork,
      'milliseconds': 60000,
      'plays': 1,
    })
    .then((_) {});

Future<String> _image(Directory directory, String name, int color) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    const ui.Rect.fromLTWH(0, 0, 512, 512),
    ui.Paint()..color = ui.Color(color),
  );
  final picture = recorder.endRecording();
  final frame = await picture.toImage(512, 512);
  final data = (await frame.toByteData(format: ui.ImageByteFormat.png))!;
  frame.dispose();
  picture.dispose();
  final file = File('${directory.path}/$name.png');
  await file.writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
  return file.path;
}

Future<Map<String, String?>> _covers(Database db) async => {
  for (final row in await db.query('listening'))
    row['track_key']! as String: row['artwork'] as String?,
};

Future<List<Map<String, Object?>>> _counts(Database db) => db.rawQuery(
  'SELECT day, track_key, milliseconds, plays FROM listening ORDER BY track_key',
);

class _LateCovers implements ListeningCoverStore {
  final drawn = Completer<String?>();

  @override
  Future<String?> keep(String? reference, String? displayed) => drawn.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'opening an existing v2 history adds the cover index without replaying songs',
    () async {
      final directory = await linkSyncTempDirectory();
      final path = '${directory.path}/legacy.db';
      sqfliteFfiInit();
      Future<Database> open() =>
          ListeningStatisticsStore.openWithFactory(databaseFactoryFfi, path);
      final legacy = await open();
      await _heard(legacy, 'original', 'Song', artwork: '/gone/cover.jpg');
      final before = await readListeningBackup(legacy);
      final oldLink = LinkHistorySyncStore(() async => legacy);
      final device = await oldLink.deviceId();
      final seq = await oldLink.latestSeq();
      // Recreate the previous v2 layout in the temporary test database.
      await legacy.execute('DROP TABLE listening_thumbnails');
      await legacy.close();

      final reopened = await open();
      addTearDown(reopened.close);
      final link = LinkHistorySyncStore(() async => reopened);
      expect(await reopened.query('listening_thumbnails'), isEmpty);
      expect(await readListeningBackup(reopened), before);
      expect(await link.deviceId(), device);
      expect(await link.latestSeq(), seq);
      expect((await link.changesSince(seq)).items, isEmpty);
    },
  );

  test(
    'Rewind keeps local and Link covers after the sources disappear',
    () async {
      final desk = await _side('desk');
      final directory = Directory('${desk.directory.path}/received');
      final store = ListeningCoverStore(directory: () async => directory);
      final picture = await _image(desk.directory, 'cover', 0xFF4080C0);
      const source = 'network://phone/song.flac';
      const artwork = '$source#cover';
      final day = DateTime(2026, 12, 20);
      var elapsed = Duration.zero;
      final recorder = ListeningRecorder(
        write: (rows) => writeListeningDeltas(desk.db, rows),
        elapsed: () => elapsed,
        now: () => day.add(elapsed),
        covers: store,
      );
      recorder.update(
        const ListeningTrack(
          key: source,
          title: 'One',
          artist: 'Artist',
          album: 'First',
        ),
        playing: true,
      );
      elapsed = const Duration(seconds: 2);
      final linked = ListeningTrack(
        key: source,
        title: 'One',
        artist: 'Artist',
        album: 'First',
        artwork: artwork,
        displayedArtwork: Uri.file(picture),
      );
      recorder.update(linked, playing: true);
      for (final minute in [1, 2]) {
        elapsed = Duration(minutes: minute);
        recorder.update(null, playing: false, ended: true);
        recorder.update(linked, playing: true);
      }
      elapsed = const Duration(minutes: 3);
      recorder.update(
        ListeningTrack(
          key: '/gone.flac',
          title: 'Two',
          artist: 'Other',
          album: 'Second',
          displayedArtwork: Uri.file(picture),
        ),
        playing: true,
      );
      elapsed = const Duration(minutes: 4);
      recorder.update(null, playing: false);
      await recorder.flush();
      final rows = await desk.db.query('listening_thumbnails');
      expect(rows, hasLength(2));
      expect(rows.first['name'], rows.last['name']);
      expect(await directory.list().length, 1);
      expect(await _covers(desk.db), {source: artwork, '/gone.flac': null});
      final backup = await readListeningBackup(desk.db);
      expect(backup.keys, isNot(contains('listening_thumbnails')));
      expect(jsonEncode(backup), isNot(contains(picture)));
      await File(picture).delete();

      // No player, Link connection or in-memory cover cache remains.
      final reopened = ListeningCoverStore(directory: () async => directory);
      final saved = await reopened.lookup(rows.first['name']! as String);
      expect(saved, isNotNull);
      final range = ListeningRewindRange.of(ListeningRewindPeriod.year, day);
      final pictures = RewindArtwork(includeLocal: false, store: reopened);
      final rewind = await readListeningRewind(
        desk.db,
        range,
        yearly: true,
        artwork: pictures,
      );
      expect(rewind.summary.milliseconds, 240000);
      expect(rewind.summary.plays, 4);
      expect(rewind.summary.tracks.map((s) => s.track.artwork), [saved, saved]);
      expect(rewind.summary.artistArtwork, {'Artist': saved, 'Other': saved});
      expect(rewind.year?.firstPlay?.track.artwork, saved);
      expect(rewind.replay?.track.artwork, saved);
      expect(
        await readListeningRewindCovers(desk.db, range, artwork: pictures),
        [saved],
      );
      expect(await reopened.lookup('../cover.png'), isNull);
      final phone = await _side('phone');
      await _heard(phone.db, 'local:one', 'One', album: 'First');
      await phone.db.insert('listening', {
        'day': '2026-10-20',
        'track_key': 'local:two',
        'title': 'Two',
        'artist': 'Other',
        'album': 'Second',
        'milliseconds': 12000,
        'plays': 0,
      });
      final counts = await _counts(phone.db);
      final peer = _Peer(desk.artwork);
      expect(await phone.artwork.sync(peer), 2);
      final sent = (await _covers(phone.db))['local:one'];
      expect(sent, startsWith(phone.directory.path));
      expect(await File(sent!).exists(), isTrue);
      expect(await _counts(phone.db), counts);
      expect((await _covers(phone.db))['local:two'], sent);
      peer.posts.clear();
      expect(await phone.artwork.sync(peer), 0);
      expect(peer.posts, isEmpty);
      // A new container path invalidates the previous absolute filenames.
      final moved = await File(
        sent,
      ).parent.rename('${phone.directory.path}/moved');
      final received = await readListeningRewind(
        phone.db,
        range,
        yearly: true,
        artwork: RewindArtwork(
          includeLocal: false,
          store: ListeningCoverStore(directory: () async => moved),
        ),
      );
      final restored = (await moved.list().single).path;
      expect(received.summary.tracks.map((s) => s.track.artwork), [
        restored,
        restored,
      ]);
      await reopened.clear();
      expect(await File(saved!).exists(), isFalse);
    },
  );

  test('a cover that arrives after the first flush is kept at pause', () async {
    final desk = await _side('desk');
    final directory = Directory('${desk.directory.path}/listening_covers');
    final store = ListeningCoverStore(directory: () async => directory);
    var seconds = 0;
    final recorder = ListeningRecorder(
      write: (rows) => writeListeningDeltas(desk.db, rows),
      elapsed: () => Duration(seconds: seconds),
      now: () => DateTime(2026, 12, 19, 12, 0, seconds),
      covers: store,
    );
    final song = ListeningTrack(
      key: 'local',
      title: 'One',
      artist: 'Band',
      album: 'Album',
      displayedArtwork: Uri.file('${desk.directory.path}/late.png'),
    );
    recorder.update(song, playing: true);
    seconds = 10;
    await recorder.flush();
    expect(await desk.db.query('listening_thumbnails'), isEmpty);
    final picture = await _image(desk.directory, 'late', 0xFF229955);
    seconds = 32;
    recorder.update(song, playing: false);
    await recorder.flush();
    await File(picture).delete();
    final row = (await desk.db.query('listening_thumbnails')).single;
    expect(await store.lookup(row['name']! as String), isNotNull);
    expect((await _counts(desk.db)).single['milliseconds'], 32000);
    expect((await _counts(desk.db)).single['plays'], 1);
  });

  test('time is stored while a cover cannot be drawn yet', () async {
    final desk = await _side('desk');
    final covers = _LateCovers();
    var seconds = 0;
    final recorder = ListeningRecorder(
      write: (rows) => writeListeningDeltas(desk.db, rows),
      elapsed: () => Duration(seconds: seconds),
      now: () => DateTime(2026, 12, 19, 12, 0, seconds),
      covers: covers,
    );
    const song = ListeningTrack(
      key: 'local',
      title: 'One',
      artist: 'Band',
      album: 'Album',
      artwork: 'cover.png',
    );
    recorder.update(song, playing: true);
    seconds = 40;
    // An iPhone draws nothing for an app in the background.
    await recorder.flush().timeout(const Duration(seconds: 10));
    expect((await _counts(desk.db)).single['milliseconds'], 40000);
    expect(await desk.db.query('listening_thumbnails'), isEmpty);
    covers.drawn.complete('late.png');
    await pumpEventQueue();
    for (var i = 0; i < 100; i++) {
      if ((await desk.db.query('listening_thumbnails')).isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(
      (await desk.db.query('listening_thumbnails')).single['name'],
      'late.png',
    );
    expect((await _counts(desk.db)).single['milliseconds'], 40000);
  });

  test(
    'recording off stores nothing and a failed thumbnail never loses time',
    () async {
      final desk = await _side('desk');
      final invalid = File('${desk.directory.path}/bad.jpg');
      await invalid.writeAsString('not an image');
      final directory = Directory('${desk.directory.path}/listening_covers');
      final store = ListeningCoverStore(directory: () async => directory);
      var seconds = 0;
      final recorder = ListeningRecorder(
        write: (rows) => writeListeningDeltas(desk.db, rows),
        elapsed: () => Duration(seconds: seconds),
        now: () => DateTime(2026, 12, 19, 12, 0, seconds),
        covers: store,
      )..setEnabled(false);
      final path = await _image(desk.directory, 'valid', 0xFF00FF00);
      recorder.update(
        ListeningTrack(
          key: 'a',
          title: 'A',
          artist: 'Artist',
          album: 'A',
          displayedArtwork: Uri.file(path),
        ),
        playing: true,
      );
      seconds = 35;
      await recorder.flush();
      recorder.setEnabled(true);
      recorder.update(
        ListeningTrack(
          key: 'b',
          title: 'B',
          artist: 'Artist',
          album: 'B',
          displayedArtwork: invalid.uri,
        ),
        playing: true,
      );
      seconds = 75;
      await recorder.flush();
      expect(await directory.exists(), isFalse);
      expect(await desk.db.query('listening_thumbnails'), isEmpty);
      expect((await _counts(desk.db)).single['milliseconds'], 40000);
    },
  );

  test(
    'old statistics repair local covers both ways, persist offline, and stop sending',
    () async {
      final phone = await _side('phone');
      final desk = await _side('desk');
      final phoneImage = await _image(phone.directory, 'phone', 0xFFCC0000);
      final deskImage = await _image(desk.directory, 'desk', 0xFF0000CC);
      await _heard(phone.db, 'phone:a', 'Phone song', artwork: phoneImage);
      await _heard(
        phone.db,
        'phone:b',
        'Desktop song',
        artwork: '/missing/foreign.jpg',
      );
      await _heard(desk.db, 'desk:a', 'Phone song');
      await _heard(desk.db, 'desk:b', 'Desktop song', artwork: deskImage);
      final phoneCounts = await _counts(phone.db);
      final deskCounts = await _counts(desk.db);
      final peer = _Peer(desk.artwork);

      expect(await phone.artwork.sync(peer), 1);
      final phoneCover = (await _covers(phone.db))['phone:b']!;
      final deskCover = (await _covers(desk.db))['desk:a']!;
      expect(phoneCover, startsWith('${phone.directory.path}/received/'));
      expect(deskCover, startsWith('${desk.directory.path}/received/'));
      expect(await File(phoneCover).exists(), isTrue);
      expect(await File(deskCover).exists(), isTrue);
      expect(await _counts(phone.db), phoneCounts);
      expect(await _counts(desk.db), deskCounts);

      peer.posts.clear();
      expect(await phone.artwork.sync(peer), 0);
      expect(peer.posts, isEmpty);

      // The cache is local and survives a closed link or a removed source image.
      await File(phoneImage).delete();
      await File(deskImage).delete();
      expect(await File(phoneCover).exists(), isTrue);
      expect(await File(deskCover).exists(), isTrue);
      final codec = await ui.instantiateImageCodec(
        await File(phoneCover).readAsBytes(),
      );
      final frame = (await codec.getNextFrame()).image;
      expect((frame.width, frame.height), (256, 256));
      frame.dispose();
      codec.dispose();
    },
  );

  test('an empty history skips the artwork inventory', () async {
    final phone = await _side('phone');
    final desk = await _side('desk');
    await _heard(desk.db, 'desk:a', 'Song');
    final peer = _Peer(desk.artwork);
    expect(await phone.artwork.sync(peer), 0);
    expect(peer.gets, 0);
  });

  test('a full last artwork page needs no empty follow-up request', () async {
    final desk = await _side('desk');
    for (var i = 0; i < 200; i++) {
      await _heard(desk.db, 'row:${100 + i}', 'Song $i');
    }
    final peer = _Peer(desk.artwork);
    final first =
        await peer.get(LinkOps.historyArtwork) as Map<String, dynamic>;
    expect(first['cursor'], 'row:199');
    expect(first['more'], isTrue);
    // An earlier cursor may no longer exist in the refreshed inventory.
    final last =
        await peer.get(LinkOps.historyArtwork, {'after': 'row:199a'})
            as Map<String, dynamic>;
    expect(last['tracks'], hasLength(100));
    expect(last['cursor'], 'row:299');
    expect(last['more'], isFalse);
  });

  test('pagination does not skip songs as earlier pages gain covers', () async {
    final phone = await _side('phone');
    final desk = await _side('desk');
    for (var i = 0; i < 105; i++) {
      await _heard(
        phone.db,
        'phone:$i',
        'Song $i',
        artwork: 'https://example.test/$i.png',
      );
      final key = i < 99
          ? 'desk:$i'
          : i == 99
          ? 'desk:\uE000'
          : i == 100
          ? 'desk:\u{1F600}'
          : 'desk:\uE001-$i';
      await _heard(desk.db, key, 'Song $i');
    }
    final peer = _Peer(desk.artwork);
    await phone.artwork.sync(peer);
    expect((await _covers(desk.db)).values.whereType<String>(), hasLength(105));
    expect(peer.gets, 2);
    for (final post in peer.posts) {
      expect(
        (post['covers'] as List).length,
        lessThanOrEqualTo(LinkHistoryArtwork.batchSize),
      );
    }
    peer.posts.clear();
    await phone.artwork.sync(peer);
    expect(peer.posts, isEmpty);
  });

  test('a long history gets every cover and lets other work in', () async {
    final phone = await _side('phone');
    final desk = await _side('desk');
    for (var i = 0; i < 120; i++) {
      await _heard(phone.db, 'phone:$i', 'Song $i');
      await _heard(
        desk.db,
        'desk:$i',
        'Song $i',
        artwork: 'https://example.test/$i.png',
      );
    }
    final counts = await _counts(phone.db);
    final peer = _Peer(desk.artwork);
    expect(await phone.artwork.sync(peer), 120);
    final covers = await _covers(phone.db);
    for (var i = 0; i < 120; i++) {
      expect(covers['phone:$i'], 'https://example.test/$i.png');
    }
    expect(await _counts(phone.db), counts);
  });

  test('a sync can be stopped while it compares a long history', () async {
    final phone = await _side('phone');
    final desk = await _side('desk');
    await _heard(desk.db, 'desk', 'Other', artwork: 'https://example.test/a');
    for (var i = 0; i < 60; i++) {
      await _heard(phone.db, 'phone:$i', 'Song $i');
    }
    var checks = 0;
    await expectLater(
      phone.artwork.sync(
        _Peer(desk.artwork),
        checkActive: () {
          // One page of the peer takes two checks.
          if (++checks > 2) throw StateError('stopped');
        },
      ),
      throwsStateError,
    );
  });

  test('a song with new tags is compared by its new names', () async {
    final phone = await _side('phone');
    final desk = await _side('desk');
    await _heard(phone.db, 'phone', 'Old title');
    await _heard(desk.db, 'desk', 'New', artwork: 'https://example.test/n.png');
    final peer = _Peer(desk.artwork);
    expect(await phone.artwork.sync(peer), 0);
    await phone.db.update('listening', {'title': 'New'});
    expect(await phone.artwork.sync(peer), 1);
    // A cover lost later is found missing again with the kept hashes.
    await phone.db.update('listening', {'artwork': '/missing/cover.jpg'});
    expect(await phone.artwork.sync(peer), 1);
    expect((await _covers(phone.db))['phone'], 'https://example.test/n.png');
  });

  test(
    'missing album tags cannot borrow another release ambiguously',
    () async {
      final phone = await _side('phone');
      final desk = await _side('desk');
      await _heard(
        phone.db,
        'a',
        'Same song',
        album: 'Release A',
        artwork: 'https://example.test/a.png',
      );
      await _heard(
        phone.db,
        'b',
        'Same song',
        album: 'Release B',
        artwork: 'https://example.test/b.png',
      );
      await _heard(desk.db, 'x', 'Same song', album: '');
      await phone.artwork.sync(_Peer(desk.artwork));
      expect((await _covers(desk.db))['x'], isNull);
    },
  );

  test(
    'peer keys never read files and malformed images never fill covers',
    () async {
      final side = await _side('desk');
      await _heard(side.db, 'local', 'Song');
      final track = {
        'key': '/private/secret.png',
        'title': 'Song',
        'artist': 'Artist',
        'album': 'Album',
      };
      final counts = await _counts(side.db);
      final result = await side.artwork.handle(
        _request({
          '_method': 'POST',
          'covers': [
            {'track': track, 'url': 'file:///private/secret.png'},
            {
              'track': track,
              'data': base64Encode(utf8.encode('<html>not an image</html>')),
            },
            {'track': track, 'url': 'http://127.0.0.1:1234/cover'},
            {
              'track': track,
              'data': 'a' * (LinkHistoryArtwork.maxCoverBytes * 2),
            },
          ],
        }),
      );
      expect(result['applied'], 0);
      expect((await _covers(side.db))['local'], isNull);
      expect(await _counts(side.db), counts);
      expect(
        (await side.artwork.handle(
          _request({
            '_method': 'POST',
            'want': [
              {...track, 'title': 'Not in listening history'},
            ],
          }),
        ))['covers'],
        isEmpty,
      );
    },
  );
}
