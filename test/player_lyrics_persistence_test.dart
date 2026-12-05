import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/player_lyrics_persistence.dart';
import 'package:mornye/services/saf_lyrics_writes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<Map<String, dynamic>> edits;
  late Map<String, dynamic> response;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    edits = [];
    response = {'success': true, 'method': 'native'};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'editFileMetadata') {
        edits.add(Map<String, dynamic>.from(call.arguments as Map));
        return response;
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'pending SAF lyrics survive restart and wait for the last reader',
    () async {
      const direct = 'content://music/document/album%2Fsong.mp3';
      const tree = 'content://music/tree/album/document/album%2Fsong.mp3';
      final first = SafLyricsWrites((_, _) async => fail('Still playing'));
      await first.hold(Object(), direct);
      await first.save(tree, 'First edit');
      await first.save(tree, 'Latest edit');
      expect(first.pendingLyrics(direct), 'Latest edit');

      final written = <(String, String)>[];
      final restarted = SafLyricsWrites((source, lyrics) async {
        written.add((source, lyrics));
      });
      final playing = Object(), queued = Object();
      await restarted.hold(playing, direct);
      await restarted.hold(queued, tree);
      await restarted.restore();
      restarted.transfer(queued, playing);
      expect(restarted.pendingLyrics(direct), 'Latest edit');
      expect(written, isEmpty);
      restarted.release(playing);
      await Future<void>.delayed(Duration.zero);
      expect(written, [(tree, 'Latest edit')]);
      expect(restarted.pendingLyrics(direct), isNull);
      final restoredAgain = SafLyricsWrites((source, lyrics) async {
        written.add((source, lyrics));
      });
      await restoredAgain.restore();
      expect(written, hasLength(1));
    },
  );

  test('a new reader waits for an edit and a failed edit can retry', () async {
    const source = 'content://music/document/song.mp3';
    final writing = Completer<void>();
    final finish = Completer<void>();
    var attempts = 0;
    final access = SafLyricsWrites((_, _) async {
      if (++attempts == 1) {
        writing.complete();
        await finish.future;
        throw StateError('Write failed');
      }
    });
    final save = expectLater(access.save(source, 'Lyrics'), throwsStateError);
    await writing.future;
    final reader = Object();
    var playing = false;
    final play = access.hold(reader, source).then((_) => playing = true);
    // A write to one song never stalls a different song.
    await access.hold(Object(), 'content://music/document/other.mp3');
    expect(playing, isFalse);
    finish.complete();
    await save;
    await play;
    expect(access.pendingLyrics(source), 'Lyrics');
    access.release(reader);
    await Future<void>.delayed(Duration.zero);
    expect(attempts, 2);
    expect(access.pendingLyrics(source), isNull);
  });

  for (final source in [
    '/music/song.flac',
    '/music/song.mp3',
    '/music/song.m4a',
    '/music/song.opus',
    '/music/song.ogg',
    r'C:\Music\song.flac',
    r'\\nas\Music\song.mp3',
    'content://example.documents/document/song.mp3',
  ]) {
    test(
      'embeds only lyrics through the native file editor: $source',
      () async {
        const lyrics = '[ar:Artist]\n[00:01.00]Found';
        await persistPlayerLyrics(source, lyrics);
        expect(edits.single['file_path'], source);
        expect(jsonDecode(edits.single['metadata_json'] as String), {
          'lyrics': lyrics,
          'artist_tag_mode': 'joined',
          'cover_path': '',
        });
      },
    );
  }

  test('file URIs are written as local paths', () async {
    await persistPlayerLyrics('file:///music/Song%20One.flac', 'Lyrics');
    expect(edits.single['file_path'], '/music/Song One.flac');
  });

  for (final source in [
    'https://audio.example/song.mp3',
    'http://audio.example/song.mp3',
    'link-phone:example/song.flac',
    'relative/song.mp3',
    '',
  ]) {
    test('read-only or unresolved source never writes tags: $source', () async {
      await expectLater(
        persistPlayerLyrics(source, 'Lyrics'),
        throwsUnsupportedError,
      );
      expect(edits, isEmpty);
    });
  }

  for (final failure in [
    {'error': 'File is read only'},
    {'success': false},
  ]) {
    test(
      'native write rejection is not reported as a save: $failure',
      () async {
        response = failure;
        await expectLater(
          persistPlayerLyrics('/music/song.flac', 'Lyrics'),
          throwsA(anything),
        );
      },
    );
  }
}
