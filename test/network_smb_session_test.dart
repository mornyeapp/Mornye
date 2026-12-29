import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/network_audio_analysis_input.dart';
import 'package:mornye/services/network_library_scanner.dart';
import 'package:mornye/services/network_playback_cache.dart';
import 'package:mornye/services/network_smb_client.dart';
import 'package:mornye/services/network_storage_service.dart';

final _date = DateTime.utc(2026);

Smb2Stat _stat(Smb2FileType type, int size) => Smb2Stat(
  type: type,
  size: size,
  modified: _date,
  created: _date,
  accessed: _date,
  changed: _date,
);

class _Handle {
  _Handle(this.path);

  final String path;
}

/// A share of generated files. It counts logons, the calls made and the
/// handles left open, logs every call in order, and records how many native
/// calls were ever in flight at once.
class _FakeServer {
  _FakeServer(this.files);

  final Map<String, List<int>> files;
  final logins = <NetworkSmbLogin>[];
  final shares = <_FakeShare>[];
  final log = <String>[];
  int active = 0;
  int maxActive = 0;
  Object? refuse;
  Smb2Exception? failNext;
  bool disconnectAfterFirstChunk = false;

  int get opened => logins.length;
  int get closed => shares.where((share) => share.disconnected).length;
  int get openHandles =>
      shares.fold(0, (count, share) => count + share.handles.length);
  int count(String call) => log.where((entry) => entry == call).length;

  Future<T> run<T>(String call, T Function() body) async {
    active++;
    if (active > maxActive) maxActive = active;
    try {
      log.add(call);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      return body();
    } finally {
      active--;
    }
  }

  Future<NetworkSmbShare> open(NetworkSmbLogin login) => run('logon', () {
    logins.add(login);
    if (refuse case final refused?) throw refused;
    final share = _FakeShare(this);
    shares.add(share);
    return share;
  });
}

class _FakeShare implements NetworkSmbShare {
  _FakeShare(this.server);

  final _FakeServer server;
  final handles = <_Handle>{};
  final readLengths = <int>[];
  Completer<void>? gate;
  bool disconnected = false;

  Future<T> _run<T>(String call, T Function() body) => server.run(call, () {
    if (disconnected) {
      throw const Smb2Exception(
        'The pool is closed',
        type: Smb2ErrorType.state,
      );
    }
    if (server.failNext case final failure?) {
      server.failNext = null;
      throw failure;
    }
    return body();
  });

  List<int> _file(String path) =>
      server.files[path] ??
      (throw Smb2Exception(
        'No such file',
        type: Smb2ErrorType.notFound,
        path: path,
      ));

  @override
  Future<List<Smb2DirEntry>> listDirectory(String path) => _run('list', () {
    final prefix = path.isEmpty ? '' : '$path/';
    final children = <String, Smb2DirEntry>{};
    for (final MapEntry(key: file, value: bytes) in server.files.entries) {
      if (!file.startsWith(prefix)) continue;
      final parts = file.substring(prefix.length).split('/');
      children[parts.first] = Smb2DirEntry(
        name: parts.first,
        stat: parts.length > 1
            ? _stat(Smb2FileType.directory, 0)
            : _stat(Smb2FileType.file, bytes.length),
      );
    }
    if (children.isEmpty) {
      throw Smb2Exception(
        'No such folder',
        type: Smb2ErrorType.notFound,
        path: path,
      );
    }
    return children.values.toList();
  });

  @override
  Future<Smb2Stat> stat(String path) =>
      _run('stat', () => _stat(Smb2FileType.file, _file(path).length));

  @override
  Future<Object> openFile(String path) => _run('open', () {
    _file(path);
    final handle = _Handle(path);
    handles.add(handle);
    return handle;
  });

  @override
  Future<Uint8List> readFromHandle(
    Object handle, {
    required int offset,
    required int length,
  }) async {
    readLengths.add(length);
    final bytes = await _run('read', () {
      if (offset > 0 && server.disconnectAfterFirstChunk) {
        server.disconnectAfterFirstChunk = false;
        throw const Smb2Exception(
          'Disconnected',
          type: Smb2ErrorType.connection,
        );
      }
      final file = _file((handle as _Handle).path);
      return Uint8List.fromList(
        file.sublist(offset, (offset + length).clamp(0, file.length)),
      );
    });
    await gate?.future;
    return bytes;
  }

  @override
  Future<void> closeHandle(Object handle) =>
      _run('close', () => handles.remove(handle));

  @override
  Future<void> disconnect() => server.run('logoff', () {
    disconnected = true;
    handles.clear();
  });

  @override
  Future<void> mkdir(String path) => throw UnimplementedError();

  @override
  Future<bool> exists(String path) => throw UnimplementedError();

  @override
  Future<void> deleteFile(String path) => throw UnimplementedError();

  @override
  Future<void> rename(String from, String to) => throw UnimplementedError();

  @override
  Future<(Object, int)> openFileWithSize(String path) async =>
      (await openFile(path), _file(path).length);

  @override
  Future<Object> openFileWrite(String path) => throw UnimplementedError();

  @override
  Future<void> writeToHandle(
    Object handle,
    Uint8List data, {
    required int offset,
  }) => throw UnimplementedError();

  @override
  Future<void> fsyncHandle(Object handle) => throw UnimplementedError();
}

List<int> _bytes(int length) => List.generate(length, (i) => i % 251);

NetworkConnection _connection({String password = 'first'}) => NetworkConnection(
  id: 'nas',
  name: 'NAS',
  protocol: NetworkProtocol.smb,
  address: 'smb://192.0.2.1/Music/',
  username: 'user',
  password: password,
);

/// Gives unawaited closes time to run before checking nothing closed.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

/// Waits for [done] for up to five seconds; the caller then checks it.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 500 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late _FakeServer server;
  late NetworkSmbSessions sessions;
  late NetworkStorageService storage;
  late HttpClient http;

  void setUpStorage({Duration idle = const Duration(seconds: 20)}) {
    sessions = NetworkSmbSessions(open: server.open, idle: idle);
    storage = NetworkStorageService(
      read: () async => null,
      write: (_) async {},
      ensureAccess: (_) async {},
      smbSessions: sessions,
    );
    addTearDown(storage.dispose);
  }

  setUp(() {
    server = _FakeServer({
      'A/01.flac': _bytes(4000),
      'A/02.flac': _bytes(4000),
      'B/01.flac': _bytes(4000),
      'B/C/01.flac': _bytes(4000),
      'B/C/cover.jpg': _bytes(600),
    });
    http = HttpClient();
    addTearDown(() => http.close(force: true));
  });

  Future<List<int>> get(
    String path,
    String range, {
    bool playback = false,
  }) async {
    final url = await storage.resolve(
      NetworkStorageService.source('nas', path),
      playback: playback,
    );
    final request = await http.getUrl(Uri.parse(url));
    request.headers.set(HttpHeaders.rangeHeader, range);
    final response = await request.close();
    expect(response.statusCode, HttpStatus.partialContent);
    return response.fold<List<int>>([], (bytes, chunk) => bytes..addAll(chunk));
  }

  test(
    'SMB playback can seek and fetch a USB copy while analysis stalls',
    () async {
      setUpStorage();
      await storage.save(_connection());
      const path = 'A/01.flac';
      final directory = await Directory.systemTemp.createTemp('smb-analysis-');
      addTearDown(() => directory.delete(recursive: true));
      final input = NetworkAudioAnalysisInput(
        storage: storage,
        temporaryDirectory: () async => directory,
      );
      final source = NetworkStorageService.source('nas', path);
      expect(await input.length(source), 4000);
      final background = server.shares.single;
      final gate = background.gate = Completer<void>();
      final analysis = input.withFile(
        source,
        (file) => File(file).readAsBytes(),
      );
      try {
        await _until(() => server.count('read') > 0);
        expect(background.handles, hasLength(1));
        for (final start in [0, 1500]) {
          final bytes = await get(
            path,
            'bytes=$start-${start + 3}',
            playback: true,
          ).timeout(const Duration(seconds: 3));
          expect(bytes, server.files[path]!.sublist(start, start + 4));
        }
        var now = _date;
        final cache = NetworkPlaybackCache(
          storage: storage,
          directory: () async => Directory('${directory.path}/usb'),
          now: () => now,
        )..want([source], forPlayback: true);
        addTearDown(cache.flush);
        expect(await cache.ready(source, const Duration(seconds: 3)), isTrue);
        cache.finishPlaybackWait(source);
        now = now.add(cache.verifiedFor + const Duration(seconds: 1));
        final output = await cache
            .lookup(source, forPlayback: true)
            .timeout(const Duration(seconds: 2));
        expect(await File(output!).readAsBytes(), server.files[path]);
        expect(server.opened, 2);
        expect(server.logins.first, server.logins.last);
        expect(background.handles, hasLength(1));
        expect(server.openHandles, 1);
        await storage.save(_connection(password: 'changed'));
        await _until(() => server.closed == 1);
        expect(server.closed, 1);
        expect(background.disconnected, isFalse);
      } finally {
        gate.complete();
        expect(await analysis, server.files[path]);
      }
      await _until(() => server.closed == 2);
      expect(server.closed, 2);
      expect(server.openHandles, 0);
    },
  );

  test(
    'SMB playback replaces a broken session and discards the partial copy',
    () async {
      setUpStorage();
      await storage.save(_connection());
      const path = 'A/01.flac';
      server.files[path] = _bytes(300 * 1024);
      server.disconnectAfterFirstChunk = true;
      final directory = await Directory.systemTemp.createTemp('smb-playback-');
      addTearDown(() => directory.delete(recursive: true));
      final source = NetworkStorageService.source('nas', path);
      final cache = NetworkPlaybackCache(
        storage: storage,
        directory: () async => directory,
      )..want([source], forPlayback: true);
      addTearDown(cache.flush);

      expect(await cache.ready(source, const Duration(seconds: 3)), isTrue);
      cache.finishPlaybackWait(source);
      final copy = File((await cache.lookup(source))!);
      expect(await copy.readAsBytes(), server.files[path]);
      expect(
        await directory.list().any((f) => f.path.endsWith('.part')),
        isFalse,
      );
      expect(server.opened, 2);
      expect(server.count('open'), 2);
      expect(server.closed, 1);
      expect(server.openHandles, 0);
    },
  );

  test('a busy NAS can limit both readers to one SMB logon', () async {
    setUpStorage();
    await storage.save(_connection());
    const path = 'A/01.flac';
    expect(await get(path, 'bytes=0-3', playback: true), [0, 1, 2, 3]);
    server.refuse = const Smb2Exception('Busy', type: Smb2ErrorType.inUse);
    expect(await get(path, 'bytes=4-7'), [4, 5, 6, 7]);
    expect(await storage.list(_connection(), 'A/'), hasLength(2));
    expect(server.opened, 2);
    expect(server.shares, hasLength(1));
    await storage.remove('nas');
    await _until(() => server.closed == 1);
    expect(server.closed, 1);
  });

  test('SMB closes unused handles and HEAD does not open one', () async {
    setUpStorage();
    await storage.save(_connection());
    server.files['empty.flac'] = [];
    final url = Uri.parse(
      await storage.resolve(
        NetworkStorageService.source('nas', 'empty.flac'),
        playback: true,
      ),
    );
    final head = await (await http.headUrl(url)).close();
    expect(head.contentLength, 0);
    await head.drain<void>();
    expect(server.count('stat'), 1);
    expect(server.count('open'), 0);
    final request = await http.getUrl(url);
    request.headers.set('Range', 'bytes=0-3');
    final invalid = await request.close();
    expect(invalid.statusCode, 416);
    expect(invalid.headers.value('content-range'), 'bytes */0');
    await invalid.drain<void>();
    final empty = await (await http.getUrl(url)).close();
    expect(empty.statusCode, 200);
    await empty.drain<void>();
    await _until(() => server.openHandles == 0);
    expect(server.count('open'), 2);
    expect(server.count('close'), 2);
    expect(server.count('read'), 0);
  });

  test(
    'a large scan keeps the playback URL until the NAS is removed',
    () async {
      setUpStorage();
      await storage.save(_connection());
      final url = Uri.parse(
        await storage.resolve(
          NetworkStorageService.source('nas', 'A/01.flac'),
          playback: true,
        ),
      );
      for (var i = 0; i < 256; i++) {
        await storage.resolve(
          NetworkStorageService.source('nas', 'Scan/$i.flac'),
        );
      }
      final request = await http.getUrl(url);
      request.headers.set('Range', 'bytes=4-7');
      final response = await request.close();
      expect(response.statusCode, 206);
      expect(await response.expand((chunk) => chunk).toList(), [4, 5, 6, 7]);
      await storage.remove('nas');
      final removed = await (await http.getUrl(url)).close();
      expect(removed.statusCode, 404);
      await removed.drain<void>();
    },
  );

  test(
    'offline copies reuse read sessions and leave playback ranges available',
    () async {
      setUpStorage();
      await storage.save(_connection());
      final directory = await Directory.systemTemp.createTemp('smb-offline-');
      addTearDown(() => directory.delete(recursive: true));
      final download = NetworkFileDownload(storage);
      addTearDown(download.close);
      for (final path in ['A/01.flac', 'A/02.flac']) {
        final output = File('${directory.path}/${path.split('/').last}');
        await download.download(
          NetworkStorageService.source('nas', path),
          output,
          checkpoint: () {},
          progress: (_, _) {},
        );
        expect(await output.readAsBytes(), _bytes(4000));
      }
      download.close();
      expect(server.opened, 1);
      expect(await get('B/01.flac', 'bytes=0-3', playback: true), [0, 1, 2, 3]);
      expect(server.opened, 2);
      expect(server.closed, 0);
      expect(server.openHandles, 0);
    },
  );

  test(
    'a scan, its tag reads, covers and parallel reads share one SMB logon',
    () async {
      setUpStorage();
      await storage.save(_connection());
      final directory = await Directory.systemTemp.createTemp('smb-session-');
      addTearDown(() => directory.delete(recursive: true));
      final scanner = NetworkLibraryScanner(
        storage: storage,
        supportDirectory: () async => directory,
        temporaryDirectory: () async => directory,
        readMetadata: (source) async {
          final path = Uri.parse(source).pathSegments.join('/');
          expect(await get(path, 'bytes=0-31'), _bytes(32));
          expect(await get(path, 'bytes=-16'), _bytes(4000).sublist(3984));
          return {'title': path};
        },
      );
      final result = await scanner.scan(
        NetworkStorageService.source('nas', ''),
        checkpoint: () async {},
        onProgress: (_, _, _) {},
      );
      addTearDown(result.delete);
      expect(result.expectedCount, 4);
      expect(result.errorCount, 0);

      final cover = File('${directory.path}/cover.image');
      await Future.wait([
        for (var i = 0; i < 8; i++)
          get('A/0${i % 2 + 1}.flac', 'bytes=${i * 100}-${i * 100 + 99}').then(
            (bytes) =>
                expect(bytes, _bytes(4000).sublist(i * 100, i * 100 + 100)),
          ),
        for (final path in ['', 'A/', 'B/C/'])
          storage.list(_connection(), path),
        storage.downloadCover(
          NetworkStorageService.source('nas', 'B/C/cover.jpg'),
          cover,
        ),
      ]);
      expect(await cover.readAsBytes(), _bytes(600));

      // The code before shared sessions logged on once per listing and once
      // per byte range: here 4 + 8 scan calls, 8 reads, 3 listings, a cover.
      expect(server.count('list') + server.count('open'), 24);
      expect(server.count('stat'), 0);
      expect(server.opened, 1);
      expect(server.closed, 0);
      expect(server.openHandles, 0);
      // No lock spans the session: its connections take calls side by side.
      expect(server.maxActive, greaterThan(1));
    },
  );

  test(
    'playback reuses its own SMB logon and grows reads during a scan',
    () async {
      setUpStorage();
      await storage.save(_connection());
      final long = server.files['Long.flac'] = _bytes(2 * 1024 * 1024);
      for (var i = 0; i < 12; i++) {
        server.files['Scan/${i.toString().padLeft(2, '0')}.flac'] = _bytes(
          4000,
        );
      }
      final directory = await Directory.systemTemp.createTemp('smb-session-');
      addTearDown(() => directory.delete(recursive: true));
      final scanner = NetworkLibraryScanner(
        storage: storage,
        supportDirectory: () async => directory,
        temporaryDirectory: () async => directory,
        readMetadata: (source) async {
          final path = Uri.parse(source).pathSegments.join('/');
          await get(path, 'bytes=0-31');
          await get(path, 'bytes=-16');
          return {'title': path};
        },
      );
      await storage.list(_connection());
      expect(await get('Long.flac', 'bytes=0-3', playback: true), [0, 1, 2, 3]);
      final scan = scanner.scan(
        NetworkStorageService.source('nas', 'Scan/'),
        checkpoint: () async {},
        onProgress: (_, _, _) {},
      );
      await _until(() => server.shares.first.readLengths.isNotEmpty);
      expect(server.shares.first.readLengths, isNotEmpty);
      final start = server.log.length;
      final playback = await get('Long.flac', 'bytes=0-', playback: true);
      final calls = server.log.sublist(start);
      await (await scan).delete();
      expect(playback, long);
      expect(calls, contains('read'));
      expect(calls, isNot(contains('stat')));
      expect(calls, isNot(contains('logon')));
      expect(calls, isNot(contains('logoff')));
      expect(server.opened, 2);
      final chunks = server.shares.last.readLengths;
      expect(chunks.first, 4);
      expect(chunks[1], 64 * 1024);
      expect(chunks, everyElement(lessThanOrEqualTo(1024 * 1024)));
      expect(chunks.skip(1).length, lessThan(8));
      expect(chunks.skip(1).reduce((a, b) => a + b), long.length);
    },
  );

  test('the SMB3 encryption choice is saved and reaches the logon', () async {
    setUpStorage(idle: const Duration(seconds: 5));
    final plain = _connection();
    expect(plain.toJson().containsKey('smbEncrypt'), isFalse);
    await storage.save(plain);
    await storage.list(plain);
    expect(server.logins.single.encrypt, isFalse);

    final encrypted = NetworkConnection.fromJson({
      ...plain.toJson(),
      'smbEncrypt': true,
    });
    expect(encrypted.toJson()['smbEncrypt'], isTrue);
    await storage.save(encrypted);
    await storage.list(encrypted);
    // The choice is part of the logon, so it opens its own session.
    expect(server.logins.last.encrypt, isTrue);
  });

  test('an idle session closes and the next call logs on again', () async {
    const idle = Duration(milliseconds: 200);
    setUpStorage(idle: idle);
    await storage.save(_connection());
    await storage.list(_connection());
    await storage.list(_connection(), 'A/');
    final waited = Stopwatch()..start();
    expect(server.opened, 1);
    expect(server.closed, 0);
    await _until(() => server.closed == 1);
    expect(server.closed, 1);
    expect(waited.elapsed, greaterThan(idle ~/ 2));
    expect(await storage.list(_connection(), 'A/'), hasLength(2));
    expect(server.opened, 2);
    expect(server.closed, 1);
  });

  test('a held lease outlives the idle period and closes after it', () async {
    sessions = NetworkSmbSessions(
      open: server.open,
      idle: const Duration(milliseconds: 50),
    );
    addTearDown(sessions.close);
    final target = Uri.parse('smb://192.0.2.1/Music/A/01.flac');
    Future<NetworkSmbClient> lease() => sessions.lease(
      'nas',
      target,
      username: 'user',
      password: 'first',
      domain: '',
      timeout: const Duration(seconds: 20),
    );
    final first = await lease();
    final second = await lease();
    expect(server.opened, 1);
    expect(server.logins.single.share, 'Music');
    expect(first.path, 'A/01.flac');
    await first.close();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(server.closed, 0);
    expect(await second.read(0, 4).expand((bytes) => bytes).toList(), [
      0,
      1,
      2,
      3,
    ]);
    await second.close();
    await second.close();
    expect(server.closed, 0);
    await _until(() => server.closed == 1);
    expect(server.closed, 1);
    expect(server.openHandles, 0);
  });

  test(
    'edits, new credentials and removal close the session once reads end',
    () async {
      setUpStorage();
      server.files['Long.flac'] = _bytes(2 * 1024 * 1024);
      await storage.save(_connection());
      await storage.list(_connection());
      expect(server.logins.last.password, 'first');

      final gate = server.shares.single.gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      final reading = get('Long.flac', 'bytes=0-');
      while (server.count('read') == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await storage.save(_connection(password: 'second'));
      await _settle();
      expect(server.closed, 0);
      gate.complete();
      server.shares.single.gate = null;
      expect(await reading, server.files['Long.flac']);
      await _until(() => server.closed == 1);
      expect(server.closed, 1);

      expect(await storage.list(_connection(password: 'second')), hasLength(3));
      expect(server.opened, 2);
      expect(server.logins.last.password, 'second');
      await storage.save(_connection(password: 'second'));
      await _until(() => server.closed == 2);
      expect(server.closed, 2);

      await storage.list(_connection(password: 'second'));
      await storage.remove('nas');
      await _until(() => server.closed == 3);
      expect(server.opened, 3);
      expect(server.closed, 3);
      expect(server.openHandles, 0);
    },
  );

  // Answers about a path carry it ('' for the share root). A reconnect the
  // pool keeps refusing carries none, whatever its type.
  for (final (type, path, retires) in [
    (Smb2ErrorType.connection, '', true),
    (Smb2ErrorType.timeout, '', true),
    (Smb2ErrorType.auth, '', true),
    (Smb2ErrorType.state, '', true),
    (Smb2ErrorType.io, '', true),
    (Smb2ErrorType.unknown, '', true),
    (Smb2ErrorType.notFound, '', false),
    (Smb2ErrorType.accessDenied, '', false),
    (Smb2ErrorType.isADirectory, '', false),
    (Smb2ErrorType.inUse, '', false),
    (Smb2ErrorType.notFound, null, true),
    (Smb2ErrorType.accessDenied, null, true),
    (Smb2ErrorType.inUse, null, true),
  ]) {
    test('a ${type.name} failure ${path == null ? 'without a path ' : ''}'
        'reaches the caller as it is and '
        '${retires ? 'replaces' : 'keeps'} the session', () async {
      setUpStorage();
      await storage.save(_connection());
      await storage.list(_connection());
      final failure = Smb2Exception('Injected', type: type, path: path);
      server.failNext = failure;
      await expectLater(storage.list(_connection()), throwsA(same(failure)));
      if (retires) {
        await _until(() => server.closed == 1);
      } else {
        await _settle();
      }
      expect(server.closed, retires ? 1 : 0);
      expect(await storage.list(_connection(), 'A/'), hasLength(2));
      expect(server.opened, retires ? 2 : 1);
    });
  }

  test(
    'a byte range that fails for the session answers 502 and is replaced',
    () async {
      setUpStorage();
      await storage.save(_connection());
      expect(await get('A/01.flac', 'bytes=0-3'), [0, 1, 2, 3]);
      server.failNext = const Smb2Exception(
        'Session expired',
        type: Smb2ErrorType.connection,
      );
      final url = await storage.resolve(
        NetworkStorageService.source('nas', 'A/01.flac'),
      );
      final request = await http.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-3');
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, HttpStatus.badGateway);
      expect(await get('A/01.flac', 'bytes=4-7'), [4, 5, 6, 7]);
      await _until(() => server.closed == 1);
      expect(server.opened, 2);
      expect(server.closed, 1);
      expect(server.openHandles, 0);
    },
  );

  test('verify logs on again instead of reusing a live session', () async {
    setUpStorage();
    await storage.save(_connection());
    await storage.list(_connection());
    expect(server.opened, 1);
    const refusal = Smb2Exception('Logon failure', type: Smb2ErrorType.auth);
    server.refuse = refusal;
    await expectLater(storage.verify(_connection()), throwsA(same(refusal)));
    expect(server.opened, 2);
    await _until(() => server.closed == 1);
    expect(server.closed, 1);
    server.refuse = null;
    expect(await storage.verify(_connection()), hasLength(2));
    expect(server.opened, 3);
  });

  test(
    'concurrent first calls share one logon and a refusal is not kept',
    () async {
      setUpStorage();
      await storage.save(_connection());
      const refusal = Smb2Exception('Logon failure', type: Smb2ErrorType.auth);
      server.refuse = refusal;
      await Future.wait([
        for (var i = 0; i < 3; i++)
          expectLater(storage.list(_connection()), throwsA(same(refusal))),
      ]);
      expect(server.opened, 1);
      server.refuse = null;
      expect(await storage.list(_connection()), hasLength(2));
      expect(server.opened, 2);
      expect(server.closed, 0);
    },
  );

  test('closing the sessions ends leased and idle ones at once', () async {
    sessions = NetworkSmbSessions(open: server.open);
    addTearDown(sessions.close);
    Future<NetworkSmbClient> lease(String id) => sessions.lease(
      id,
      Uri.parse('smb://192.0.2.1/Music/A'),
      username: 'user',
      password: 'first',
      domain: '',
      timeout: const Duration(seconds: 20),
    );
    final held = await lease('one');
    await (await lease('two')).close();
    expect(server.opened, 2);
    await sessions.close();
    expect(server.closed, 2);
    await expectLater(
      held.list(),
      throwsA(
        isA<Smb2Exception>().having((e) => e.type, 'type', Smb2ErrorType.state),
      ),
    );
    await held.close();
    await _settle();
    expect(server.count('logoff'), 2);
    expect(await (await lease('one')).list(), hasLength(2));
    expect(server.opened, 3);
    await sessions.close();
    expect(server.closed, 3);
  });
}
