import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/system_search_index.dart';

SystemSearchEntry _entry(String id, {String? title, String? cover}) => (
  id: id,
  song: true,
  title: title ?? 'Song $id',
  subtitle: 'Artist · Album',
  artist: 'Artist',
  album: 'Album',
  seconds: 180,
  cover: cover,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/spotlight');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory folder;
  late SystemSearchIndex index;
  late List<MethodCall> calls;

  /// What the system would list, by id.
  late Map<String, Map<Object?, Object?>> listed;
  int? failAfter;
  var reindex = false;

  SystemSearchIndex open({int batchSize = 200}) => SystemSearchIndex(
    directory: () async => folder,
    storedCover: (url) async => url.endsWith('kept.jpg') ? '/kept.jpg' : null,
    batchSize: batchSize,
    pause: Duration.zero,
  );

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('system_search');
    calls = [];
    listed = {};
    failAfter = null;
    reindex = false;
    index = open();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'start':
          return {'supported': true, 'reindex': reindex};
        case 'clear':
          listed.clear();
        case 'remove':
          (call.arguments as List).forEach(listed.remove);
        case 'index':
          if (failAfter case final left?) {
            if (left == 0) throw PlatformException(code: 'full');
            failAfter = left - 1;
          }
          for (final entry
              in (call.arguments as List).cast<Map<Object?, Object?>>()) {
            listed[entry['id'] as String] = entry;
          }
      }
      return null;
    });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await folder.delete(recursive: true);
  });

  Future<bool> update(
    List<SystemSearchEntry> entries, {
    String stamp = 'a',
    SystemSearchIndex? on,
  }) => (on ?? index).update(
    stamp: stamp,
    read: () async* {
      for (var i = 0; i < entries.length; i += 250) {
        yield entries.sublist(i, (i + 250).clamp(0, entries.length));
      }
    },
  );
  List<String> methods() => [for (final call in calls) call.method];
  int sent() => [
    for (final call in calls)
      if (call.method == 'index') (call.arguments as List).length,
  ].fold(0, (sum, count) => sum + count);

  test('20,000 songs go in batches, then only what changed', () async {
    final songs = [for (var i = 0; i < 20000; i++) _entry('$i')];
    expect(await update(songs), isTrue);
    expect(listed, hasLength(20000));
    expect(methods().first, 'clear');
    expect(
      calls.skip(1).every((call) => (call.arguments as List).length <= 200),
      isTrue,
    );

    calls.clear();
    songs[7] = _entry('7', title: 'New name');
    songs.removeRange(100, 103);
    songs.add(_entry('new'));
    final watch = Stopwatch()..start();
    expect(await update(songs, stamp: 'b'), isTrue);
    printOnFailure('second pass: ${watch.elapsedMilliseconds} ms');
    expect(methods(), ['index', 'remove']);
    expect(sent(), 2);
    expect(calls.last.arguments, ['100', '101', '102']);
    expect(listed['7']!['title'], 'New name');
    expect(listed, hasLength(19998));
  });

  test('an unchanged Library is not even read, a changed one is', () async {
    await update([_entry('1')]);
    var reads = 0;
    Future<bool> look(SystemSearchIndex on) => on.update(
      stamp: 'a',
      read: () {
        reads++;
        return Stream.value([_entry('1')]);
      },
    );
    calls.clear();
    // A new run of the app.
    expect(await look(open()), isTrue);
    expect(reads, 0);
    expect(calls, isEmpty);

    // An edit keeps the stamp; it counts in the next run of the app too.
    await index.markChanged();
    await look(open());
    expect(reads, 1);
    await look(open());
    expect(reads, 1);
    expect(calls, isEmpty);
  });

  test('a change during a pass leads to another one', () async {
    var reads = 0;
    Future<bool> look() => index.update(
      stamp: 'a',
      read: () async* {
        if (reads++ == 0) await index.markChanged();
        yield [_entry('1')];
      },
    );
    await look();
    await look();
    await look();
    expect(reads, 2);
  });

  test('a pass that failed goes on later and leaves nothing behind', () async {
    index = open(batchSize: 2);
    final songs = [for (var i = 0; i < 6; i++) _entry('$i')];
    failAfter = 2;
    expect(await update(songs), isFalse);
    expect(listed, hasLength(4));

    failAfter = null;
    calls.clear();
    // Song 0 was sent and is gone before the next pass.
    expect(await update(songs.skip(1).toList(), on: open()), isTrue);
    expect(methods(), isNot(contains('clear')));
    expect(listed.keys, unorderedEquals(['1', '2', '3', '4', '5']));
  });

  test('a Library that cannot be read takes nothing out', () async {
    await update([_entry('1'), _entry('2')]);
    calls.clear();
    await expectLater(
      index.update(
        stamp: 'b',
        read: () async* {
          yield [_entry('1')];
          throw StateError('database closed');
        },
      ),
      throwsStateError,
    );
    expect(calls, isEmpty);
    expect(listed, hasLength(2));
  });

  test('a cleared Library leaves the search empty', () async {
    await update([_entry('1'), _entry('2')]);
    await update([], stamp: 'b');
    expect(listed, isEmpty);
  });

  test('an index the system lost is sent again', () async {
    await update([_entry('1')]);
    listed.clear();
    reindex = true;
    index = open();
    var asked = 0;
    expect(await index.start(onReindex: () => asked++), isTrue);
    await update([_entry('1')]);
    expect(listed, hasLength(1));

    listed.clear();
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('reindex')),
      (_) {},
    );
    expect(asked, 1);
    await update([_entry('1')]);
    expect(listed, hasLength(1));
  });

  test('a web cover is sent only when it is already on the device', () async {
    await update([
      _entry('1', cover: 'https://covers.example/kept.jpg'),
      _entry('2', cover: 'https://covers.example/other.jpg'),
      _entry('3', cover: '/covers/3.jpg'),
    ]);
    expect(
      [for (final entry in listed.values) entry['cover']],
      ['/kept.jpg', null, '/covers/3.jpg'],
    );
  });

  test('a device without such a search is left alone', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(await index.start(onReindex: () {}), isFalse);
    expect(await update([_entry('1')]), isFalse);
  });
}
