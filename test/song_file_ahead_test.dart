import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/file_access_check.dart';
import 'package:mornye/services/song_file_ahead.dart';

const _song = 'content://library/document/song.flac';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> asked;
  late Map<String, Object> tags;
  Completer<void>? slow;

  setUp(() {
    asked = [];
    tags = {'title': 'Song', 'explicit': true};
    slow = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.method);
      switch (call.method) {
        case 'safStat':
          return jsonEncode({'exists': true, 'size': 4096});
        case 'readAudioMetadata':
          await slow?.future;
          return jsonEncode(tags);
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('hands the file over once', () async {
    await SongFileAhead.read('EXISTS:$_song');
    final ahead = SongFileAhead.take(_song)!;
    expect(ahead.found, isA<FileAccessFound>());
    expect(ahead.said!['explicit'], isTrue);
    expect(SongFileAhead.take(_song), isNull);
  });

  test('is not taken for another song', () async {
    await SongFileAhead.read(_song);
    expect(SongFileAhead.take('content://library/document/other.flac'), isNull);
  });

  test('says the file is there before its tags are read', () async {
    slow = Completer();
    unawaited(SongFileAhead.read(_song));
    await pumpEventQueue();
    final ahead = SongFileAhead.take(_song)!;
    expect(ahead.found, isA<FileAccessFound>());
    expect(ahead.said, isNull);
    slow!.complete();
    await ahead.done;
    expect(ahead.said, isNotNull);
  });

  test('leaves tags guessed from the file name to the full reader', () async {
    tags = {'title': 'song', 'metadataFromFilename': true};
    await SongFileAhead.read(_song);
    expect(SongFileAhead.take(_song)!.said, isNull);
  });

  test('looks for a CUE sheet but reads no tags for its track', () async {
    const sheet = 'content://library/document/album.cue';
    await SongFileAhead.read('$sheet#track02');
    expect(asked, ['safStat']);
    expect(SongFileAhead.take(sheet)!.said, isNull);
  });

  test('leaves a song on a server to its page', () async {
    await SongFileAhead.read('network://server/song.flac');
    expect(asked, isEmpty);
    expect(SongFileAhead.take('network://server/song.flac'), isNull);
  });
}
