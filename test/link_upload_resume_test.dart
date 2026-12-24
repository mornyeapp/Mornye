import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_client_http.dart'
    show linkRequestTimeout;
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/features/link_phone_files.dart';
import 'package:mornye/services/link/features/link_phone_library_sync.dart';
import 'package:mornye/services/link/features/link_upload_transcode.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/utils/file_access.dart';

import 'support/async_utils.dart' show until;
import 'support/link_fakes.dart';

const _kib = 1024;

const _device = LinkDeviceIdentity(
  deviceId: 'phone-1',
  name: 'Test phone',
  platform: 'android',
  appVersion: '5.5.6',
);

/// The desktop's side of contract 13.10: keeps what a resumable PUT sent
/// before it broke off, by name, version and size, and counts the body
/// bytes of every PUT. A plain PUT is stored whole.
class _Desktop {
  _Desktop._(this._server) {
    _server.listen((request) => unawaited(_handle(request)));
  }

  static Future<_Desktop> start() async =>
      _Desktop._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final held = <String, List<int>>{};
  final whole = <String, List<int>>{};
  final bodies = <int>[];
  final asked = <Uri>[];

  /// Body bytes the next PUT keeps before the connection drops.
  int? cutAfter;

  /// The next GET says 0 although bytes are held.
  bool forgetOnce = false;

  /// Every PUT answers 507.
  bool full = false;

  /// The `Repr-Digest` of every resumable PUT, null for none.
  final digests = <String?>[];

  /// GET answers for this name instead of the one asked.
  String? answerAs;

  /// How long proving a joined file takes, as on a slow disk.
  Duration proofDelay = Duration.zero;

  int get port => _server.port;

  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request, int status, Object body) async {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await request.response.close();
  }

  Future<void> _handle(HttpRequest request) async {
    asked.add(request.uri);
    final name = request.uri.pathSegments.last;
    final query = request.uri.queryParameters;
    final key = '$name|${query['version']}|${query['size']}';
    if (request.method == 'GET') {
      await request.drain<void>();
      held.removeWhere((other, _) => other != key && other.startsWith(name));
      final offset = forgetOnce ? 0 : held[key]?.length ?? 0;
      forgetOnce = false;
      return _answer(request, 200, {
        'name': answerAs ?? name,
        'offset': offset,
      });
    }
    if (full) {
      await request.drain<void>();
      return _answer(request, 507, {'error': 'no_space'});
    }
    if (!query.containsKey('version')) {
      final bytes = <int>[];
      await request.forEach(bytes.addAll);
      bodies.add(bytes.length);
      whole[name] = bytes;
      return _answer(request, 200, {'name': name, 'size': bytes.length});
    }
    final digest = request.headers.value('repr-digest');
    digests.add(digest);
    final have = held[key] ?? <int>[];
    final offset = int.parse(query['offset']!);
    if (offset != have.length) {
      await request.drain<void>();
      return _answer(request, 409, {
        'error': 'conflict',
        'offset': have.length,
      });
    }
    if (offset > 0 && digest == null) {
      await request.drain<void>();
      return _answer(request, 400, {'error': 'invalid'});
    }
    final cut = cutAfter;
    cutAfter = null;
    var got = 0;
    await for (final chunk in request) {
      if (cut != null && got + chunk.length >= cut) {
        have.addAll(chunk.sublist(0, cut - got));
        held[key] = have;
        bodies.add(cut);
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      have.addAll(chunk);
      got += chunk.length;
    }
    bodies.add(got);
    held.remove(key);
    // A file joined to bytes held is proven whole (contract 13.10).
    if (offset > 0) await Future<void>.delayed(proofDelay);
    if (offset > 0 &&
        digest != 'sha-256=:${base64.encode(sha256.convert(have).bytes)}:') {
      return _answer(request, 422, {'error': 'mismatch'});
    }
    whole[name] = have;
    await _answer(request, 200, {'name': name, 'size': have.length});
  }
}

/// A client whose desktop keeps broken-off uploads, recording the calls.
class _ResumingClient extends FakeLinkClient implements LinkResumableUploads {
  _ResumingClient() : super(server: _resuming);

  int holds = 0;
  final heldAsks = <({String name, String version, int size})>[];
  final sentFrom =
      <({String name, String version, int offset, String? sha256})>[];

  /// What each held ask and upload said it is for.
  final resumedFor = <String?>[];
  Object? failure;

  /// Answers `conflict` to the first [uploadFrom], holding [conflictAt].
  int? conflictAt;

  /// Answers `mismatch` to the next [uploadFrom]s from an offset.
  int mismatches = 0;

  /// How long [heldBytes] takes to answer.
  Duration heldDelay = Duration.zero;

  @override
  Future<int> heldBytes(
    String name, {
    required String version,
    required int size,
    String? purpose,
  }) async {
    heldAsks.add((name: name, version: version, size: size));
    resumedFor.add(purpose);
    await Future<void>.delayed(heldDelay);
    return holds;
  }

  @override
  Future<void> uploadFrom(
    String name,
    File file, {
    required String version,
    required int offset,
    String? sha256,
    void Function(int sent)? onProgress,
    String? purpose,
  }) async {
    resumedFor.add(purpose);
    sentFrom.add((
      name: name,
      version: version,
      offset: offset,
      sha256: sha256,
    ));
    if (failure case final failure?) throw failure;
    if (conflictAt case final held?) {
      conflictAt = null;
      holds = held;
      throw const LinkException('conflict', 'another offset');
    }
    if (offset > 0 && mismatches > 0) {
      mismatches--;
      throw const LinkException('mismatch', 'another file');
    }
  }
}

const _resuming = LinkServerRecord(
  serverId: 'server-1',
  name: 'Studio PC',
  connectionId: 'conn-1',
  address: 'https://192.0.2.10:8443',
  fingerprint: 'ab:cd',
  features: LinkTransferFeatures.all,
);

List<int> _bytes(int length, int seed) =>
    List.generate(length, (i) => (i * 31 + seed) % 251);

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('link_upload_resume_');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<LinkPhoneFile> song(List<int> bytes, [String name = 'song']) async {
    final path = '${dir.path}/$name.flac';
    await File(path).writeAsBytes(bytes);
    return LinkPhoneFile(
      fileId: linkFileIdFor(path, bytes.length),
      source: path,
      extension: 'flac',
    );
  }

  group('over HTTP', () {
    late _Desktop desktop;
    late LinkClientSession session;

    /// A session with the desktop, which announces [features].
    LinkClientSession open({
      List<String>? features = LinkTransferFeatures.all,
      Duration requestTimeout = linkRequestTimeout,
    }) => LinkClientSession(
      server: LinkServerRecord(
        serverId: 'server-1',
        name: 'Studio PC',
        connectionId: 'connection-1',
        address: 'http://127.0.0.1:${desktop.port}',
        fingerprint: 'f' * 64,
        features: features,
      ),
      apiKey: 'key-1',
      device: _device,
      httpClient: (_) => HttpClient(),
      ensureAccess: (_) async {},
      requestTimeout: requestTimeout,
    );

    setUp(() async {
      desktop = await _Desktop.start();
      session = open();
    });

    tearDown(() async {
      await session.dispose();
      await desktop.close();
    });

    Future<void> send(LinkPhoneFiles files, LinkPhoneFile file) =>
        files.upload(session, file, compress: false, resumable: true);

    test(
      'a 150 KiB upload cut at 120 KiB sends only the last 30 KiB',
      () async {
        final source = _bytes(150 * _kib, 1);
        final file = await song(source);
        final files = LinkPhoneFiles();
        desktop.cutAfter = 120 * _kib;
        await expectLater(send(files, file), throwsA(isA<LinkException>()));
        final progress = <int>[];
        await files.upload(
          session,
          file,
          compress: false,
          resumable: true,
          onProgress: (sent, total) => progress.add(sent),
        );
        expect(desktop.bodies, [120 * _kib, 30 * _kib]);
        final name = '${file.fileId}.flac';
        expect(desktop.whole[name], source);
        // Counted from the start of the file.
        expect(progress.first, greaterThan(120 * _kib));
        expect(progress.last, 150 * _kib);
        final put = desktop.asked.last;
        expect(put.queryParameters['offset'], '${120 * _kib}');
        expect(put.queryParameters['size'], '${150 * _kib}');
        expect(put.queryParameters['version'], isNotEmpty);
      },
    );

    test(
      'a joined file the computer takes long to prove still lands',
      () async {
        await session.dispose();
        session = open(requestTimeout: const Duration(milliseconds: 300));
        final source = _bytes(150 * _kib, 1);
        final file = await song(source);
        final files = LinkPhoneFiles();
        desktop.cutAfter = 120 * _kib;
        await expectLater(send(files, file), throwsA(isA<LinkException>()));
        // Longer than a request may take, as hashing a large song can be.
        desktop.proofDelay = const Duration(milliseconds: 900);
        await send(files, file);
        expect(desktop.whole['${file.fileId}.flac'], source);
      },
    );

    test('a song that changed since starts over', () async {
      final source = _bytes(150 * _kib, 1);
      final file = await song(source);
      final files = LinkPhoneFiles();
      desktop.cutAfter = 120 * _kib;
      await expectLater(send(files, file), throwsA(isA<LinkException>()));
      // Same size, new tags: a new modification time.
      final edited = _bytes(150 * _kib, 9);
      await File(file.source).writeAsBytes(edited);
      await File(
        file.source,
      ).setLastModified(DateTime.now().add(const Duration(minutes: 1)));
      await send(files, file);
      expect(desktop.bodies, [120 * _kib, 150 * _kib]);
      expect(desktop.whole['${file.fileId}.flac'], edited);
      expect(desktop.held, isEmpty);
    });

    test('bytes that came in between are asked for once more', () async {
      final source = _bytes(150 * _kib, 1);
      final file = await song(source);
      final files = LinkPhoneFiles();
      desktop.cutAfter = 120 * _kib;
      await expectLater(send(files, file), throwsA(isA<LinkException>()));
      desktop.forgetOnce = true;
      await send(files, file);
      expect(desktop.bodies, [120 * _kib, 30 * _kib]);
      expect(desktop.whole['${file.fileId}.flac'], source);
    });

    test('without upload.resume the song goes whole as today', () async {
      await session.dispose();
      session = open(features: null);
      final source = _bytes(150 * _kib, 1);
      final file = await song(source);
      final files = LinkPhoneFiles();
      await send(files, file);
      expect(desktop.bodies, [150 * _kib]);
      expect(desktop.asked.single.query, isEmpty);
    });

    test('a full computer says no_space, resumable or not', () async {
      desktop.full = true;
      final file = await song(_bytes(10 * _kib, 1));
      final noSpace = throwsA(
        isA<LinkException>().having((e) => e.code, 'code', 'no_space'),
      );
      await expectLater(send(LinkPhoneFiles(), file), noSpace);
      await expectLater(
        LinkPhoneFiles().upload(session, file, compress: false),
        noSpace,
      );
    });

    test('a joined file proves itself, and one that is not the phone\'s '
        'goes again whole once', () async {
      final source = _bytes(150 * _kib, 1);
      final file = await song(source);
      final files = LinkPhoneFiles();
      desktop.cutAfter = 120 * _kib;
      await expectLater(send(files, file), throwsA(isA<LinkException>()));
      // What the desktop held is not the head of this file.
      final key = desktop.held.keys.single;
      desktop.held[key] = [source.first ^ 1, ...desktop.held[key]!.skip(1)];
      await send(files, file);
      expect(desktop.bodies, [120 * _kib, 30 * _kib, 150 * _kib]);
      expect(desktop.whole['${file.fileId}.flac'], source);
      final whole = 'sha-256=:${base64.encode(sha256.convert(source).bytes)}:';
      // None for a file sent from its start.
      expect(desktop.digests, [null, whole, null]);
    });

    test('an answer for another file is refused', () async {
      final name = '${linkFileIdFor('/music/a.flac', 9)}.flac';
      expect(await session.heldBytes(name, version: 'v1', size: 9), 0);
      expect(desktop.asked.single.path, '$linkFilesPath/$name');
      expect(desktop.asked.single.queryParameters, {
        'version': 'v1',
        'size': '9',
      });
      desktop.answerAs = '${linkFileIdFor('/music/b.flac', 9)}.flac';
      await expectLater(
        session.heldBytes(name, version: 'v1', size: 9),
        throwsA(isA<LinkException>().having((e) => e.code, 'code', 'invalid')),
      );
    });
  });

  group('choosing to resume', () {
    late _ResumingClient client;

    setUp(() => client = _ResumingClient());

    test('asks what the desktop holds before it hears of the song', () async {
      client.holds = 3;
      final file = await song([1, 2, 3, 4, 5]);
      final events = <String>[];
      await LinkPhoneFiles().upload(
        client,
        file,
        compress: false,
        resumable: true,
        onStart: (start) => events.add('start ${client.heldAsks.length}'),
      );
      expect(events, ['start 1']);
      final name = '${file.fileId}.flac';
      expect(client.heldAsks.single.name, name);
      expect(client.heldAsks.single.size, 5);
      expect(client.sentFrom.single.offset, 3);
      expect(client.sentFrom.single.version, client.heldAsks.single.version);
      expect(client.uploads, isEmpty);
    });

    test('a continued upload is hashed before the desktop hears of it, which '
        'hears meanwhile that it is getting ready', () async {
      client
        ..holds = 3
        ..heldDelay = const Duration(milliseconds: 80);
      final file = await song([1, 2, 3, 4, 5]);
      final events = <String>[];
      await LinkPhoneFiles(
        preparingInterval: const Duration(milliseconds: 20),
      ).upload(
        client,
        file,
        compress: false,
        resumable: true,
        onPreparing: () => events.add('preparing'),
        onStart: (start) {
          events.add('start');
          // Bytes changed after this no longer count: the digest is taken.
          File(file.source).writeAsBytesSync([9, 9, 9, 9, 9]);
        },
      );
      expect(events.where((event) => event == 'preparing'), isNotEmpty);
      expect(events.last, 'start');
      final digest = base64.encode(sha256.convert([1, 2, 3, 4, 5]).bytes);
      expect(client.sentFrom.single.sha256, digest);

      // Nothing to get ready for a desktop without upload.resume.
      final older = FakeLinkClient();
      events.clear();
      await LinkPhoneFiles(
        preparingInterval: const Duration(milliseconds: 1),
      ).upload(
        older,
        file,
        compress: false,
        resumable: true,
        onPreparing: () => events.add('preparing'),
      );
      expect(events, isEmpty);
    });

    test('a song stops saying it is getting ready once the computer would '
        'have given it up', () async {
      final file = await song([1, 2, 3, 4, 5]);
      client.heldDelay = const Duration(milliseconds: 300);
      final watch = Stopwatch()..start();
      final said = <Duration>[];
      Duration? started;
      await LinkPhoneFiles(
        preparingInterval: const Duration(milliseconds: 10),
        preparingLimit: const Duration(milliseconds: 60),
      ).upload(
        client,
        file,
        compress: false,
        resumable: true,
        onPreparing: () => said.add(watch.elapsed),
        onStart: (_) => started = watch.elapsed,
      );
      expect(started, greaterThan(const Duration(milliseconds: 300)));
      expect(said, isNotEmpty);
      expect(said.last, lessThan(const Duration(milliseconds: 150)));
    });

    test('a song asked for to keep tells the computer it is getting '
        'ready', () async {
      final path = '${dir.path}/kept.flac';
      await File(path).writeAsBytes([1, 2, 3, 4, 5]);
      final rows = FakeLibraryRows([linkLocalRow(path)]);
      final name = (await rows.library().catalog()).songs.single.name;
      client
        ..holds = 3
        ..heldDelay = const Duration(milliseconds: 80);
      final handler = LinkPhoneFileRequests(
        client: client,
        library: rows.library(),
        files: LinkPhoneFiles(
          preparingInterval: const Duration(milliseconds: 20),
        ),
      )..start();
      addTearDown(handler.dispose);
      client.push({
        'type': LinkMessageTypes.filesRequest,
        'name': name,
        'keep': true,
      });
      await until(() => client.sentFrom.isNotEmpty);
      final types = [for (final message in client.sent) message['type']];
      expect(types.first, linkFilesPreparing);
      expect(types.last, LinkMessageTypes.filesSending);
      expect(client.sent.first['name'], name);
    });

    test('the version follows the file', () async {
      final file = await song([1, 2, 3, 4, 5]);
      final files = LinkPhoneFiles();
      await files.upload(client, file, compress: false, resumable: true);
      await File(
        file.source,
      ).setLastModified(DateTime.now().add(const Duration(minutes: 1)));
      await files.upload(client, file, compress: false, resumable: true);
      final [first, second] = client.heldAsks;
      expect(second.version, isNot(first.version));
    });

    test('a play, a compressed copy, an unknown version or an older desktop '
        'sends the song whole', () async {
      final file = await song([1, 2, 3, 4, 5]);
      // A play.
      await LinkPhoneFiles().upload(client, file, compress: false);
      // A fresh encode.
      final copy = File('${dir.path}/copy.m4a');
      await LinkPhoneFiles(
        transcoder: _Transcoder(copy),
        compress: () => true,
      ).upload(client, file, resumable: true);
      // No modification time, or 0 as some document providers say.
      await LinkPhoneFiles(
        stat: (_) async => const FileAccessStat(size: 5),
      ).upload(client, file, compress: false, resumable: true);
      await LinkPhoneFiles(
        stat: (_) async => FileAccessStat(
          size: 5,
          modified: DateTime.fromMicrosecondsSinceEpoch(0),
        ),
      ).upload(client, file, compress: false, resumable: true);
      // A desktop without the feature.
      final older = FakeLinkClient();
      await LinkPhoneFiles().upload(
        older,
        file,
        compress: false,
        resumable: true,
      );
      expect(client.heldAsks, isEmpty);
      expect(client.uploads.map((upload) => upload.name), [
        '${file.fileId}.flac',
        '${file.fileId}.m4a',
        '${file.fileId}.flac',
        '${file.fileId}.flac',
      ]);
      expect(older.uploads.single.bytes, [1, 2, 3, 4, 5]);
    });

    test('a content URI resumes only when it did not change while '
        'copied', () async {
      const uri = 'content://media/external/audio/media/7';
      var modified = DateTime(2026, 12, 20);
      var copies = 0;
      LinkPhoneFiles files({bool changes = false}) => LinkPhoneFiles(
        copyContentUri: (_) async {
          final copy = File('${dir.path}/copy_${copies++}.flac');
          await copy.writeAsBytes([1, 2, 3]);
          if (changes) modified = modified.add(const Duration(seconds: 1));
          return copy.path;
        },
        stat: (_) async => FileAccessStat(size: 3, modified: modified),
      );
      final file = LinkPhoneFile(fileId: linkFileIdFor(uri, 0), source: uri);
      await files().upload(client, file, compress: false, resumable: true);
      expect(client.sentFrom, hasLength(1));
      await files(
        changes: true,
      ).upload(client, file, compress: false, resumable: true);
      expect(client.sentFrom, hasLength(1));
      expect(client.uploads, hasLength(1));
    });

    test('a conflict asks once more, then fails', () async {
      final file = await song([1, 2, 3, 4, 5]);
      client.conflictAt = 4;
      await LinkPhoneFiles().upload(
        client,
        file,
        compress: false,
        resumable: true,
      );
      expect(client.heldAsks, hasLength(2));
      expect(client.sentFrom.map((sent) => sent.offset), [0, 4]);

      client.failure = const LinkException('conflict', 'again');
      await expectLater(
        LinkPhoneFiles().upload(client, file, compress: false, resumable: true),
        throwsA(isA<LinkException>().having((e) => e.code, 'code', 'conflict')),
      );
    });

    test('a continued upload names the file\'s digest; a mismatch sends it '
        'whole once, then fails', () async {
      final file = await song([1, 2, 3, 4, 5]);
      final digest = base64.encode(sha256.convert([1, 2, 3, 4, 5]).bytes);
      client
        ..holds = 3
        ..mismatches = 1;
      await LinkPhoneFiles().upload(
        client,
        file,
        compress: false,
        resumable: true,
      );
      expect(client.sentFrom.map((sent) => (sent.offset, sent.sha256)), [
        (3, digest),
        (0, null),
      ]);

      client.sentFrom.clear();
      // A mismatch for the file sent whole too: it fails, no loop.
      client.failure = const LinkException('mismatch', 'again');
      await expectLater(
        LinkPhoneFiles().upload(client, file, compress: false, resumable: true),
        throwsA(isA<LinkException>().having((e) => e.code, 'code', 'mismatch')),
      );
      expect(client.sentFrom, hasLength(2));
    });

    test('a song the computer asks for to keep goes as it is and resumes '
        'like an offered one', () async {
      final path = '${dir.path}/kept.flac';
      await File(path).writeAsBytes([1, 2, 3, 4, 5]);
      final rows = FakeLibraryRows([linkLocalRow(path)]);
      final name = (await rows.library().catalog()).songs.single.name;
      final copy = File('${dir.path}/copy.m4a');
      final handler = LinkPhoneFileRequests(
        client: client,
        library: rows.library(),
        files: LinkPhoneFiles(
          transcoder: _Transcoder(copy),
          compress: () => true,
        ),
      )..start();
      addTearDown(handler.dispose);
      List<Map<String, dynamic>> sending() => [
        for (final message in client.sent)
          if (message['type'] == LinkMessageTypes.filesSending) message,
      ];

      client.push({
        'type': LinkMessageTypes.filesRequest,
        'name': name,
        'keep': true,
      });
      await until(() => client.sentFrom.isNotEmpty);
      expect(client.uploads, isEmpty);
      expect(sending().single['file'], name);
      expect(sending().single['resumable'], isTrue);
      await pumpEventQueue();

      // For a play: a smaller copy, plain.
      client.push({'type': LinkMessageTypes.filesRequest, 'name': name});
      await until(() => client.uploads.isNotEmpty);
      expect(client.uploads.single.name, endsWith('.m4a'));
      expect(sending().last.containsKey('resumable'), isFalse);
      expect(client.sentFrom, hasLength(1));
      // Its held ask and the rest go under the computer's transfers.
      expect(client.resumedFor, [
        LinkPermission.transfers.wire,
        LinkPermission.transfers.wire,
      ]);
    });

    test('a computer this phone narrowed is refused a song to keep as one to '
        'play, before anything of it is asked or resumed', () async {
      final path = '${dir.path}/kept.flac';
      await File(path).writeAsBytes([1, 2, 3, 4, 5]);
      final rows = FakeLibraryRows([linkLocalRow(path)]);
      final name = (await rows.library().catalog()).songs.single.name;
      client.holds = 3;
      final handler = LinkPhoneFileRequests(
        client: client,
        library: rows.library(),
        files: LinkPhoneFiles(),
        // Everything but playing this phone's songs.
        allows: (_, permission) => permission != LinkPermission.stream,
      )..start();
      addTearDown(handler.dispose);
      client.push({
        'type': LinkMessageTypes.filesRequest,
        'name': name,
        'keep': true,
      });
      await until(
        () => client.sent.any(
          (message) => message['type'] == LinkMessageTypes.filesFailed,
        ),
      );
      expect(client.sent.single, {
        'type': LinkMessageTypes.filesFailed,
        'name': name,
        'reason': linkForbiddenCode,
        'permission': LinkPermission.stream.wire,
      });
      expect(client.heldAsks, isEmpty);
      expect(client.sentFrom, isEmpty);
      expect(client.uploads, isEmpty);
    });

    test('a transfer resumes and a full computer reaches the desktop as '
        'no_space', () async {
      final file = await song([1, 2, 3, 4, 5]);
      final name = '${file.fileId}.flac';
      final handler = LinkPhoneFileRequests(
        client: client,
        library: FakeLibraryRows().library(),
        files: LinkPhoneFiles(),
        offered: (asked) => asked == name ? file : null,
      )..start();
      addTearDown(handler.dispose);
      client.push({'type': LinkMessageTypes.filesRequest, 'name': name});
      await until(() => client.sentFrom.isNotEmpty);
      expect(client.uploads, isEmpty);
      // The first request lets go of the name.
      await pumpEventQueue();

      client.failure = const LinkException(linkTransferNoSpace, 'full');
      client.push({'type': LinkMessageTypes.filesRequest, 'name': name});
      await until(
        () => client.sent.any(
          (message) => message['type'] == LinkMessageTypes.filesFailed,
        ),
      );
      expect(client.sent.last, containsPair('reason', linkTransferNoSpace));
    });
  });
}

/// Makes [copy] the smaller copy of every song.
class _Transcoder implements LinkUploadTranscoder {
  _Transcoder(this.copy);

  final File copy;

  @override
  Future<LinkUploadCopy?> convert(File source, String extension) async {
    await copy.writeAsBytes([7, 7]);
    return (file: copy, extension: 'm4a');
  }
}
