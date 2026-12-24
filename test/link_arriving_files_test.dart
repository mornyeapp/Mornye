import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/desktop/link_arriving_files.dart';

import 'support/async_utils.dart' show until;

const _name = '0123456789abcdef0123456789abcdef.flac';

void main() {
  late Directory dir;
  late LinkArrivingFiles arriving;
  late HttpClient http;
  final registered = <String, String>{};

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('link_arriving_');
    registered.clear();
    arriving = LinkArrivingFiles(
      register: (path, {required url, required done}) => registered[path] = url,
      poll: const Duration(milliseconds: 5),
      patience: const Duration(milliseconds: 300),
    );
    http = HttpClient();
  });

  tearDown(() async {
    http.close(force: true);
    await arriving.close();
    await dir.delete(recursive: true);
  });

  /// The part file the Link server writes the upload into.
  File part() => File('${dir.path}/.$_name.1a2b3c.part');

  Future<HttpClientResponse> get(String url, {String? range}) async {
    final request = await http.getUrl(Uri.parse(url));
    if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
    return request.close();
  }

  Future<List<int>> body(HttpClientResponse response) async => [
    for (final chunk in await response.toList()) ...chunk,
  ];

  test('streams a file while it arrives and after it is whole', () async {
    final bytes = List<int>.generate(1000, (i) => i % 251);
    await part().writeAsBytes(bytes.sublist(0, 300));
    final arrival = (await arriving.expect(dir.path, _name, bytes.length))!;
    expect(arrival.path, '${dir.path}${Platform.pathSeparator}$_name');
    expect(registered[arrival.path], arrival.url);
    expect(arrival.url, startsWith('http://127.0.0.1:'));

    final response = await get(arrival.url);
    expect(response.statusCode, HttpStatus.ok);
    expect(response.contentLength, 1000);
    final received = body(response);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await part().writeAsBytes(bytes.sublist(300, 700), mode: FileMode.append);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await part().writeAsBytes(bytes.sublist(700), mode: FileMode.append);
    await part().rename(arrival.path);
    expect(await received, bytes);
    await arrival.done;

    // The player seeks through the same URL once the file is whole.
    final slice = await get(arrival.url, range: 'bytes=900-');
    expect(slice.statusCode, HttpStatus.partialContent);
    expect(
      slice.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 900-999/1000',
    );
    expect(await body(slice), bytes.sublist(900));
  });

  test('a broken-off upload fails and cuts the stream short', () async {
    await part().writeAsBytes(List.filled(100, 7));
    final arrival = (await arriving.expect(dir.path, _name, 1000))!;
    final response = await get(arrival.url);
    final received = body(response);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await part().delete();
    await expectLater(arrival.done, throwsA(anything));
    await expectLater(
      received.then((bytes) => bytes.length),
      anyOf(throwsA(anything), completion(lessThan(1000))),
    );
  });

  test('an upload that never starts fails after a while', () async {
    final arrival = (await arriving.expect(dir.path, _name, 1000))!;
    await expectLater(arrival.done, throwsA(anything));
  });

  test('takes only upload names and sizes', () async {
    expect(await arriving.expect(dir.path, 'song.flac', 10), isNull);
    expect(
      await arriving.expect(dir.path, _name.replaceAll('.flac', '.txt'), 10),
      isNull,
    );
    expect(await arriving.expect(dir.path, _name, 0), isNull);
    expect(await arriving.expect('', _name, 10), isNull);
    expect(registered, isEmpty);
  });

  test('a plain upload never reads a resumable part, nor the other way '
      'round', () async {
    // Left by an older version's upload that broke off.
    final kept = File('${dir.path}/.$_name.r${'a' * 32}.part');
    await kept.writeAsBytes(List.filled(100, 9));
    final plain = (await arriving.expect(dir.path, _name, 200))!;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(arriving.written(_name), 0);
    await part().writeAsBytes(List.filled(50, 1));
    await until(() => arriving.written(_name) == 50);
    final response = await get(plain.url, range: 'bytes=0-9');
    expect(await body(response), List.filled(10, 1));
    await part().delete();
    await expectLater(plain.done, throwsA(anything));

    final resumed = (await arriving.expect(
      dir.path,
      _name,
      200,
      resumable: true,
    ))!;
    await part().writeAsBytes(List.filled(150, 1));
    await kept.writeAsBytes(List.filled(20, 9), mode: FileMode.append);
    await until(() => arriving.written(_name) == 120);
    expect(arriving.written(_name), 120);
    await kept.rename(resumed.path);
    await resumed.done;
  });

  test('a part that is gone waits a moment for the phone to say why', () async {
    final slow = LinkArrivingFiles(
      register: (path, {required url, required done}) {},
      poll: const Duration(milliseconds: 20),
    );
    addTearDown(slow.close);
    await part().writeAsBytes(List.filled(100, 7));
    final arrival = (await slow.expect(dir.path, _name, 1000))!;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // The server removed it on a full disk; the phone's word comes next,
    // after a few looks.
    await part().delete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    slow.fail(_name, code: 'no_space', reason: 'full');
    await expectLater(
      arrival.done,
      throwsA(
        isA<LinkUploadBrokeOff>().having((e) => e.code, 'code', 'no_space'),
      ),
    );
  });

  test('a resumable part that did not prove whole waits for the song sent '
      'whole', () async {
    final kept = File('${dir.path}/.$_name.r${'a' * 32}.part');
    await kept.writeAsBytes(List.filled(100, 9));
    final arrival = (await arriving.expect(
      dir.path,
      _name,
      200,
      resumable: true,
    ))!;
    await until(() => arriving.written(_name) == 100);
    // A 422 removed it; the whole upload starts later than a moment.
    await kept.delete();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await kept.writeAsBytes(List.filled(30, 1));
    await until(() => arriving.written(_name) == 30);
    await kept.writeAsBytes(List.filled(170, 1), mode: FileMode.append);
    await kept.rename(arrival.path);
    await arrival.done;

    // One that never comes back fails in the usual time, and says it was
    // resumable, so the transfer asks for it again.
    await File(arrival.path).delete();
    await kept.writeAsBytes(List.filled(100, 9));
    final again = LinkArrivingFiles(
      register: (path, {required url, required done}) {},
      poll: const Duration(milliseconds: 5),
      patience: const Duration(milliseconds: 100),
    );
    addTearDown(again.close);
    final broken = (await again.expect(dir.path, _name, 200, resumable: true))!;
    await until(() => again.written(_name) == 100);
    await kept.delete();
    await expectLater(
      broken.done,
      throwsA(isA<LinkUploadBrokeOff>().having((e) => e.resumable, 'r', true)),
    );
  });

  test('a whole resumable part is given time to be proven', () async {
    final kept = File('${dir.path}/.$_name.r${'a' * 32}.part');
    await kept.writeAsBytes(List.filled(200, 9));
    final arrival = (await arriving.expect(
      dir.path,
      _name,
      200,
      resumable: true,
    ))!;
    // Longer than an upload may stall: the computer reads it all first.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await kept.rename(arrival.path);
    await arrival.done;
  });

  test('answers nothing without the token', () async {
    await part().writeAsBytes([1, 2, 3]);
    final arrival = (await arriving.expect(dir.path, _name, 3))!;
    final port = Uri.parse(arrival.url).port;
    final response = await get('http://127.0.0.1:$port/wrong/$_name');
    expect(response.statusCode, HttpStatus.notFound);
    await response.drain<void>();
  });
}
