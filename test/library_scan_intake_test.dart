import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/library_scan_intake.dart';

void main() {
  late Directory directory;
  late File output;
  late List<List<String>> stored;
  late int refreshes;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('library-intake-');
    output = File('${directory.path}/scan.ndjson');
    await output.writeAsString('');
    stored = [];
    refreshes = 0;
  });
  tearDown(() => directory.delete(recursive: true));

  Future<void> write(Iterable<String> ids) => output.writeAsString(
    [
      for (final id in ids) '${jsonEncode({'id': id})}\n',
    ].join(),
    mode: FileMode.append,
  );

  LibraryScanIntake intake({
    Future<void> Function(List<Map<String, dynamic>> rows)? store,
    Duration headStart = Duration.zero,
  }) => LibraryScanIntake(
    firstStep: 2,
    headStart: headStart,
    store:
        store ??
        (rows) async {
          stored.add([for (final row in rows) row['id'] as String]);
        },
    onStored: () async => refreshes++,
  );

  /// Lets the step under way finish its reads.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 40));

  test('songs are stored in steps that grow with the folder', () async {
    final subject = intake();
    await write(['a']);
    subject.follow(output.path, 1);
    await settle();
    expect(stored, isEmpty, reason: 'the first step waits for two songs');

    await write(['b']);
    subject.follow(output.path, 2);
    await settle();
    expect(stored, [
      ['a', 'b'],
    ]);

    await write(['c']);
    subject.follow(output.path, 3);
    await settle();
    expect(stored, hasLength(1), reason: 'the next step waits for four');

    await write(['d']);
    subject.follow(output.path, 4);
    await settle();
    expect(stored, [
      ['a', 'b'],
      ['c', 'd'],
    ]);
    expect(refreshes, 2);
    await subject.close();
  });

  test('a half written row waits for the next step', () async {
    final subject = intake();
    await write(['a', 'b']);
    await output.writeAsString('{"id":"to', mode: FileMode.append);
    subject.follow(output.path, 2);
    await settle();
    await output.writeAsString('rn"}\n', mode: FileMode.append);
    subject.follow(output.path, 4);
    await settle();
    expect(stored, [
      ['a', 'b'],
      ['torn'],
    ]);
    await subject.close();
  });

  test('rows still in the buffer of the scan are looked for again', () async {
    final subject = intake();
    subject.follow(output.path, 2);
    await settle();
    expect(refreshes, 0);
    await write(['a', 'b']);
    subject.follow(output.path, 3);
    await settle();
    expect(stored, [
      ['a', 'b'],
    ]);
    await subject.close();
  });

  test('closing waits for the running step and starts no other', () async {
    final release = Completer<void>();
    final subject = intake(
      store: (rows) async {
        await release.future;
        stored.add([for (final row in rows) row['id'] as String]);
      },
    );
    await write(['a', 'b']);
    subject.follow(output.path, 2);
    await settle();
    var closed = false;
    final closing = subject.close().then((_) => closed = true);
    await settle();
    expect(closed, isFalse);
    release.complete();
    await closing;
    expect(stored, hasLength(1));

    await write(['c', 'd', 'e', 'f']);
    subject.follow(output.path, 60);
    await settle();
    expect(stored, hasLength(1));
  });

  test('a failed step ends the head start without an error', () async {
    var calls = 0;
    final subject = intake(
      store: (rows) async {
        calls++;
        throw const FileSystemException('disk full');
      },
    );
    await write(['a', 'b']);
    subject.follow(output.path, 2);
    await settle();
    await write(['c', 'd', 'e', 'f']);
    subject.follow(output.path, 60);
    await settle();
    expect(calls, 1);
    expect(refreshes, 0);
    await subject.close();
  });

  test('a scan that ends quickly stores nothing early', () async {
    final subject = intake(headStart: const Duration(minutes: 1));
    await write(['a', 'b', 'c']);
    subject.follow(output.path, 3);
    await settle();
    await subject.close();
    expect(stored, isEmpty);
  });
}
