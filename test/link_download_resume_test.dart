import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/link/features/link_download_partials.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/link_fakes.dart';

const _kib = 1024;

/// A desktop's Subsonic `download` as contract 13.9 has it: a strong ETag,
/// `Range` honoured only when `If-Range` names it. Counts the body bytes it
/// sends, and can drop the connection part way through a body.
class _Desktop {
  _Desktop._(this._server, this.file) {
    _server.listen(_handle);
  }

  static Future<_Desktop> start(List<int> file) async =>
      _Desktop._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0), file);

  final HttpServer _server;
  List<int> file;
  String? etag = '"v1"';

  /// The status of every answer instead of the file, when set.
  int? status;

  /// Body bytes of the next answer before the connection drops.
  int? cutAfter;

  /// Off for a server that serves a range whatever `If-Range` says.
  bool honoursIfRange = true;

  /// Off for a server that sends no `Repr-Digest` with a range.
  bool digests = true;

  /// This many ranged requests to come, or requests for a digest, get no
  /// answer at all, as from a computer still reading a slow disk.
  int silentRanges = 0;
  int silentProofs = 0;
  final sent = <int>[];
  final asked = <({String? range, String? ifRange, String? want})>[];

  int get port => _server.port;

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final range = request.headers.value('range');
    final ifRange = request.headers.value('if-range');
    final want = request.headers.value('want-repr-digest');
    asked.add((range: range, ifRange: ifRange, want: want));
    if (range != null && silentRanges > 0) {
      silentRanges--;
      return;
    }
    if (want != null && silentProofs > 0) {
      silentProofs--;
      return;
    }
    var start = 0;
    var code = status ?? 200;
    final match = RegExp(r'^bytes=(\d+)-$').firstMatch(range ?? '');
    if (status == null &&
        match != null &&
        (ifRange == null || ifRange == etag || !honoursIfRange)) {
      start = int.parse(match.group(1)!);
      code = start >= file.length ? 416 : 206;
    }
    final body = code == 200 || code == 206
        ? file.sublist(start)
        : const <int>[];
    final cut = cutAfter;
    cutAfter = null;
    final head = StringBuffer('HTTP/1.1 $code Answer\r\n')
      ..write('content-type: audio/flac\r\n')
      ..write('content-length: ${body.length}\r\n')
      ..write('connection: close\r\n');
    if (etag case final etag?) head.write('etag: $etag\r\n');
    if (code == 206) {
      head.write('content-range: bytes $start-${file.length - 1}/');
      head.write('${file.length}\r\n');
      if (digests && (want ?? '').contains('sha-256=1')) {
        final digest = base64.encode(sha256.convert(file).bytes);
        head.write('repr-digest: sha-256=:$digest:\r\n');
      }
    }
    head.write('\r\n');
    final socket = await request.response.detachSocket(writeHeaders: false);
    final out = cut == null ? body : body.sublist(0, min(cut, body.length));
    socket
      ..add(utf8.encode(head.toString()))
      ..add(out);
    sent.add(out.length);
    await socket.flush();
    if (cut != null) {
      socket.destroy();
    } else {
      await socket.close();
    }
  }
}

class _Destination implements LinkOfflineDestination {
  _Destination(this.root);

  final Directory root;
  File? last;

  @override
  Future<LinkOfflineStored> store(
    File file, {
    required String relativeDir,
    required String fileName,
    required String mimeType,
  }) async {
    final target = File(p.join(root.path, fileName));
    await file.copy(target.path);
    last = target;
    return LinkOfflineStored(filePath: target.path, storageMode: 'app');
  }
}

List<LinkOfflineSong> _song() => linkOfflineSongs([
  LocalLibraryItem(
    id: 'network_1',
    trackName: 'Song',
    artistName: 'Artist',
    albumName: 'Album',
    filePath: linkDesktopSongSource(linkTestServer, '1', format: 'flac'),
    scannedAt: DateTime(2026),
    format: 'flac',
  ),
], linkTestServer);

List<int> _bytes(int length, int seed) =>
    List.generate(length, (i) => (i * 31 + seed) % 251);

void main() {
  HttpOverrides.global = null;
  late _Desktop desktop;
  late NetworkStorageService storage;
  late Directory temp;
  late Directory parts;
  late _Destination destination;
  late List<DownloadHistoryItem> records;
  late List<int> source;
  late FakeLinkClient session;
  late LinkSessionUptime uptime;

  setUp(() async {
    session = FakeLinkClient();
    uptime = LinkSessionUptime(session);
    source = _bytes(150 * _kib, 1);
    desktop = await _Desktop.start(source);
    temp = await Directory.systemTemp.createTemp('link_resume_temp');
    parts = Directory(p.join(temp.path, 'parts'));
    destination = _Destination(
      await Directory.systemTemp.createTemp('link_resume_root'),
    );
    records = [];
    String? saved;
    storage = NetworkStorageService(
      read: () async => saved,
      write: (value) async => saved = value,
      ensureAccess: (_) async {},
    );
    await storage.save(
      NetworkConnection(
        id: 'desktop',
        name: 'Studio PC',
        protocol: NetworkProtocol.subsonic,
        address: 'http://127.0.0.1:${desktop.port}/',
        subsonicAuth: SubsonicAuth.saltedToken,
        username: 'phone',
        password: 'secret',
      ),
    );
  });

  tearDown(() async {
    uptime.dispose();
    await storage.dispose();
    await desktop.close();
    await temp.delete(recursive: true);
    await destination.root.delete(recursive: true);
  });

  /// A saver over the desktop; with [resume] the desktop announced
  /// `download.resume`. [retry] decides about each failed download.
  LinkOfflineSaver saver({bool resume = true, String serverId = 'server-1'}) =>
      LinkOfflineSaver(
        serverId: linkTestServer.serverId,
        openTransport: () => LinkSubsonicTransport(
          connectionId: 'desktop',
          storage: storage,
          serverId: serverId,
          partials: resume ? LinkDownloadPartials(() async => parts) : null,
          session: uptime,
        ),
        destination: destination,
        record: (item) async => records.add(item),
        temporaryDirectory: () async => temp,
      );

  Future<LinkOfflineResult> save(
    LinkOfflineSaver saver, {
    required Future<bool> Function(Object error) retry,
    LinkOfflineCancel? cancel,
  }) => saver.save(_song(), retry: retry, cancel: cancel);

  /// Retries the first failure only.
  Future<bool> Function(Object) once() {
    var left = 1;
    return (error) async => left-- > 0;
  }

  List<String> kept() => parts.existsSync()
      ? [for (final file in parts.listSync()) p.extension(file.path)]
      : const [];

  test(
    'a 150 KiB download cut at 120 KiB fetches only the last 30 KiB',
    () async {
      desktop.cutAfter = 120 * _kib;
      final result = await save(saver(), retry: once());
      expect(result.saved, 1);
      // The rest, then its last byte with the digest of the whole file:
      // the rest never waits for the computer to read all of it.
      expect(desktop.sent, [120 * _kib, 30 * _kib, 1]);
      expect(desktop.asked.skip(1), [
        (range: 'bytes=${120 * _kib}-', ifRange: '"v1"', want: null),
        (range: 'bytes=${150 * _kib - 1}-', ifRange: '"v1"', want: 'sha-256=1'),
      ]);
      expect(await destination.last!.readAsBytes(), source);
      // A whole song leaves nothing behind.
      expect(kept(), isEmpty);
    },
  );

  test('two tries in a row that get no answer to a range fetch the song '
      'whole', () async {
    NetworkStorageService.debugTimeoutOverride = const Duration(
      milliseconds: 300,
    );
    addTearDown(() => NetworkStorageService.debugTimeoutOverride = null);
    desktop
      ..cutAfter = 120 * _kib
      ..silentRanges = 2;
    var left = 3;
    final result = await save(saver(), retry: (error) async => left-- > 0);
    expect(result.saved, 1);
    expect(desktop.asked.map((asked) => asked.range), [
      null,
      'bytes=${120 * _kib}-',
      'bytes=${120 * _kib}-',
      null,
    ]);
    expect(await destination.last!.readAsBytes(), source);
    expect(kept(), isEmpty);
  });

  test('a range that got no answer while the session was away is no '
      'miss', () async {
    NetworkStorageService.debugTimeoutOverride = const Duration(
      milliseconds: 300,
    );
    addTearDown(() => NetworkStorageService.debugTimeoutOverride = null);
    // The outage the session has seen: the ranges time out, the part stays.
    session.setConnection(LinkConnectionState.disconnected);
    desktop
      ..cutAfter = 120 * _kib
      ..silentRanges = 2;
    var left = 3;
    final result = await save(saver(), retry: (error) async => left-- > 0);
    expect(result.saved, 1);
    final rest = 'bytes=${120 * _kib}-';
    expect(desktop.asked.map((asked) => asked.range), [
      null,
      rest,
      rest,
      rest,
      'bytes=${150 * _kib - 1}-',
    ]);
    expect(desktop.sent, [120 * _kib, 30 * _kib, 1]);
  });

  test('connections that fail outright keep the bytes, a whole file waiting '
      'for its proof too', () async {
    NetworkStorageService.debugTimeoutOverride = const Duration(
      milliseconds: 300,
    );
    addTearDown(() => NetworkStorageService.debugTimeoutOverride = null);
    // Every byte came; the proof got no answer once (one miss).
    desktop
      ..cutAfter = 120 * _kib
      ..silentProofs = 1;
    var left = 1;
    var result = await save(saver(), retry: (error) async => left-- > 0);
    expect(result.failed, 1);
    final part = File(
      parts.listSync().firstWhere((file) => file.path.endsWith('.part')).path,
    );
    expect(await part.length(), 150 * _kib);

    // Then the network goes: refused, again and again.
    await desktop.close();
    left = 3;
    result = await save(saver(), retry: (error) async => left-- > 0);
    expect(result.failed, 1);
    expect(await part.length(), 150 * _kib);
    expect(kept(), unorderedEquals(['.part', '.json']));
  });

  test('a joined file whose proof got no answer is only proven next '
      'time', () async {
    NetworkStorageService.debugTimeoutOverride = const Duration(
      milliseconds: 300,
    );
    addTearDown(() => NetworkStorageService.debugTimeoutOverride = null);
    desktop
      ..cutAfter = 120 * _kib
      ..silentProofs = 1;
    var left = 2;
    final result = await save(saver(), retry: (error) async => left-- > 0);
    expect(result.saved, 1);
    final proof = 'bytes=${150 * _kib - 1}-';
    expect(desktop.asked.map((asked) => asked.range), [
      null,
      'bytes=${120 * _kib}-',
      proof,
      proof,
    ]);
    expect(desktop.sent, [120 * _kib, 30 * _kib, 1]);
    expect(await destination.last!.readAsBytes(), source);
    expect(kept(), isEmpty);
  });

  test('a file that changed on the desktop starts over', () async {
    desktop.cutAfter = 120 * _kib;
    final changed = _bytes(150 * _kib, 7);
    final result = await save(
      saver(),
      retry: (error) async {
        if (desktop.etag == '"v2"') return false;
        desktop
          ..file = changed
          ..etag = '"v2"';
        return true;
      },
    );
    expect(result.saved, 1);
    expect(desktop.sent, [120 * _kib, 150 * _kib]);
    expect(desktop.asked.last.ifRange, '"v1"');
    // Never the old bytes joined to the new.
    expect(await destination.last!.readAsBytes(), changed);
  });

  test('a server that ignores If-Range never joins two versions', () async {
    desktop
      ..honoursIfRange = false
      ..cutAfter = 120 * _kib;
    // Another version under a new tag: the range it sends is refused.
    final changed = _bytes(150 * _kib, 7);
    var result = await save(
      saver(),
      retry: (error) async {
        if (desktop.etag == '"v2"') return false;
        desktop
          ..file = changed
          ..etag = '"v2"';
        return true;
      },
    );
    expect(result.saved, 1);
    expect(await destination.last!.readAsBytes(), changed);
    expect(desktop.asked.last.range, isNull);

    // A shorter file under the same tag: the range is past its end.
    desktop
      ..file = source
      ..etag = '"v1"'
      ..cutAfter = 120 * _kib
      ..asked.clear();
    final shorter = _bytes(100 * _kib, 9);
    result = await save(
      saver(),
      retry: (error) async {
        if (desktop.file == shorter) return false;
        desktop.file = shorter;
        return true;
      },
    );
    expect(result.saved, 1);
    expect(await destination.last!.readAsBytes(), shorter);
    expect(desktop.asked.map((asked) => asked.range), [
      null,
      'bytes=${120 * _kib}-',
      null,
    ]);
  });

  test('without download.resume nothing is kept or asked by range', () async {
    desktop.cutAfter = 120 * _kib;
    final result = await save(saver(resume: false), retry: once());
    expect(result.saved, 1);
    expect(desktop.sent, [120 * _kib, 150 * _kib]);
    expect(desktop.asked.map((asked) => asked.range), [null, null]);
    expect(kept(), isEmpty);
  });

  test('a desktop without a validator gets no range', () async {
    desktop
      ..etag = null
      ..cutAfter = 120 * _kib;
    final result = await save(saver(), retry: once());
    expect(result.saved, 1);
    expect(desktop.asked.map((asked) => asked.range), [null, null]);
    expect(kept(), isEmpty);
  });

  test(
    'cancel forgets the bytes; a stopped run keeps them for later',
    () async {
      desktop.cutAfter = 120 * _kib;
      final cancel = LinkOfflineCancel();
      var result = await save(
        saver(),
        cancel: cancel,
        retry: (error) async {
          cancel.cancel();
          return false;
        },
      );
      expect(result.cancelled, isTrue);
      expect(kept(), isEmpty);

      desktop.cutAfter = 120 * _kib;
      final stop = LinkOfflineCancel();
      result = await save(
        saver(),
        cancel: stop,
        retry: (error) async {
          stop.stop();
          return false;
        },
      );
      expect(result.failed, 1);
      expect(kept(), unorderedEquals(['.part', '.json']));

      // A later run, a Retry say, goes on from there.
      desktop.sent.clear();
      result = await save(saver(), retry: (error) async => false);
      expect(result.saved, 1);
      expect(desktop.sent, [30 * _kib, 1]);
      expect(await destination.last!.readAsBytes(), source);
    },
  );

  test('the bytes of one computer are not joined to another', () async {
    desktop.cutAfter = 120 * _kib;
    final stop = LinkOfflineCancel();
    await save(
      saver(),
      cancel: stop,
      retry: (error) async {
        stop.stop();
        return false;
      },
    );
    expect(kept(), isNotEmpty);
    desktop.sent.clear();
    final result = await save(
      saver(serverId: 'server-2'),
      retry: (error) async => false,
    );
    expect(result.saved, 1);
    expect(desktop.sent, [150 * _kib]);
    expect(desktop.asked.last.range, isNull);
  });

  /// Saves until the connection drops at 120 KiB and keeps the part.
  Future<void> keepPart() async {
    desktop.cutAfter = 120 * _kib;
    final stop = LinkOfflineCancel();
    await save(
      saver(),
      cancel: stop,
      retry: (error) async {
        stop.stop();
        return false;
      },
    );
    expect(kept(), isNotEmpty);
    desktop.sent.clear();
  }

  test('a joined file whose digest is not the desktop\'s comes again '
      'whole', () async {
    await keepPart();
    // Bytes held that are not this version's, under the same validator.
    final part = File(
      parts.listSync().firstWhere((file) => file.path.endsWith('.part')).path,
    );
    final held = await part.readAsBytes();
    await part.writeAsBytes([held.first ^ 1, ...held.skip(1)]);
    final result = await save(saver(), retry: (error) async => false);
    expect(result.saved, 1);
    expect(desktop.sent, [30 * _kib, 1, 150 * _kib]);
    expect(await destination.last!.readAsBytes(), source);
    expect(kept(), isEmpty);
  });

  test('a range without a digest is not trusted', () async {
    await keepPart();
    desktop.digests = false;
    final result = await save(saver(), retry: (error) async => false);
    expect(result.saved, 1);
    expect(desktop.sent, [30 * _kib, 1, 150 * _kib]);
    expect(await destination.last!.readAsBytes(), source);
  });

  test('the bytes of another version are gone before its record names the '
      'new one', () async {
    final output = File(p.join(temp.path, 'held'));
    await output.writeAsBytes(source.sublist(0, 120 * _kib));
    desktop
      ..file = _bytes(150 * _kib, 7)
      ..etag = '"v2"';
    final client = storage.openSubsonic(await storage.connection('desktop'));
    addTearDown(client.close);
    int? heldAtStart;
    await expectLater(
      client.downloadResuming(
        '1',
        output,
        validator: '"v1"',
        onStart: (validator, total) async {
          heldAtStart = await output.length();
          // As if the app were killed right after the record was written.
          throw const FileSystemException('killed');
        },
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(heldAtStart, 0);
  });

  test('an answer of the server drops the kept bytes', () async {
    desktop.cutAfter = 120 * _kib;
    final result = await save(
      saver(),
      retry: (error) async {
        if (desktop.status != null) return false;
        desktop.status = 404;
        return true;
      },
    );
    expect(result.failed, 1);
    expect(kept(), isEmpty);
    expect(destination.last, isNull);
  });

  test('closing during connection lookup never starts a download', () async {
    final transport = LinkSubsonicTransport(
      connectionId: 'desktop',
      storage: storage,
      serverId: 'server-1',
      partials: LinkDownloadPartials(() async => parts),
    );
    addTearDown(transport.close);
    final pending = transport.download(
      '1',
      File(p.join(temp.path, 'closed')),
      checkpoint: () {},
      progress: (_, _) {},
    );
    transport.close();
    await expectLater(pending, throwsStateError);
    expect(desktop.asked, isEmpty);
    expect(kept(), isEmpty);
  });

  group('cleanup', () {
    late DateTime now;
    late LinkDownloadPartials partials;

    setUp(() {
      now = DateTime(2026, 12, 20);
      partials = LinkDownloadPartials(
        () async => parts,
        maxAge: const Duration(days: 7),
        maxBytes: 10,
        now: () => now,
      );
    });

    Future<void> part(String song, int size, DateTime modified) async {
      final partial = await partials.open('server-1', song);
      await partial.file.writeAsBytes(List.filled(size, 1));
      await partial.begin('"v1"', size + 10);
      await partial.file.setLastModified(modified);
    }

    test(
      'removes old parts, the oldest beyond the cap and lone records',
      () async {
        await part('old', 2, now.subtract(const Duration(days: 8)));
        await part('a', 6, now.subtract(const Duration(hours: 1)));
        await part('b', 6, now.subtract(const Duration(hours: 2)));
        await part('c', 3, now.subtract(const Duration(hours: 3)));
        File(p.join(parts.path, 'lone.json')).writeAsStringSync('{}');
        await partials.prune();
        Future<bool> holds(String song) async =>
            (await partials.open('server-1', song)).validator != null;
        expect(await holds('a'), isTrue);
        // 6 + 6 is over 10 bytes: b goes, c still fits after it.
        expect(await holds('b'), isFalse);
        expect(await holds('c'), isTrue);
        expect(await holds('old'), isFalse);
        expect(File(p.join(parts.path, 'lone.json')).existsSync(), isFalse);
      },
    );

    test('an orphan cannot evict a resumable song from the cache', () async {
      await part('good', 6, now.subtract(const Duration(hours: 1)));
      final orphan = await partials.open('server-1', 'orphan');
      await orphan.file.writeAsBytes(List.filled(8, 1));
      await orphan.file.setLastModified(now);
      await partials.prune();
      expect((await partials.open('server-1', 'good')).validator, '"v1"');
      expect(await orphan.file.exists(), isFalse);
    });

    test('another run cannot remove or rewrite an active part', () async {
      await partials.withPartial('server-1', 'active', (partial) async {
        await partial.file.writeAsBytes(List.filled(12, 1));
        await partials.prune();
        await partials.forget('server-1', 'active');
        await expectLater(
          partials.withPartial('server-1', 'active', (_) async {}),
          throwsStateError,
        );
        expect(await partial.file.length(), 12);
        await partial.begin('"v1"', 20);
        await partials.prune();
        expect(kept(), unorderedEquals(['.part', '.json']));
      });
      await partials.prune();
      expect(kept(), isEmpty);
    });

    test(
      'new runs share cleanup and a failed write releases the song',
      () async {
        await part('old', 2, now.subtract(const Duration(days: 8)));
        final cleanup = partials.prune();
        expect(partials.prune(), same(cleanup));
        await expectLater(
          partials.withPartial('server-1', 'old', (partial) async {
            expect(partial.validator, isNull);
            throw const FileSystemException('write failed');
          }),
          throwsA(isA<FileSystemException>()),
        );
        await cleanup;
        await partials.withPartial('server-1', 'old', (partial) async {
          expect(await partial.file.exists(), isFalse);
        });
      },
    );

    test('a record that does not match its part is not used', () async {
      await part('x', 4, now);
      final partial = await partials.open('server-1', 'x');
      expect(partial.validator, '"v1"');
      // Longer than the file it claims to be part of.
      await partial.file.writeAsBytes(List.filled(20, 1));
      expect((await partials.open('server-1', 'x')).validator, isNull);
      expect(kept(), isEmpty);
    });
  });
}
