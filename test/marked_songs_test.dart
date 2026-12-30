import 'dart:async';

// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_track_files_provider.dart';
import 'package:mornye/services/playable_media.dart';

Track _song(int i) => Track(
  id: '$i',
  name: 'Song $i',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
);

void main() {
  final songs = [for (var i = 0; i < 6; i++) _song(i)];
  late List<List<String>> asked;
  late Completer<void>? held;
  late bool fails;
  late int found;

  MarkedSongs marked() {
    asked = [];
    held = null;
    fails = false;
    found = 0;
    return MarkedSongs(
      find: (tracks, _) async {
        asked.add([for (final track in tracks) track.id]);
        await held?.future;
        if (fails) throw StateError('No library');
        return [
          for (final track in tracks)
            (
              media: track.id == '3'
                  ? null
                  : playableFromTrack(track, '/music/${track.id}.flac'),
              flac: null,
            ),
        ];
      },
      onFound: () => found++,
    );
  }

  test('each marked song is looked up once and stays known', () {
    fakeAsync((async) {
      final files = marked();
      files.want(songs.sublist(0, 1));
      files.want(songs.sublist(0, 2));
      expect(asked, isEmpty);
      async.elapse(MarkedSongs.pause);
      expect(asked, [
        ['0', '1'],
      ]);
      expect(found, 1);
      expect(files.mediaOf(songs.sublist(0, 2)), hasLength(2));

      files.want(songs.sublist(0, 4));
      // The others stay on show while the new ones are looked up.
      expect(files.mediaOf(songs.sublist(0, 4)), hasLength(2));
      async.elapse(MarkedSongs.pause);
      expect(asked.last, ['2', '3']);
      expect(files.mediaOf(songs.sublist(0, 4)), hasLength(3));

      files.want(songs.sublist(0, 1));
      async.elapse(MarkedSongs.pause);
      expect(asked, hasLength(2));
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('an action waits for the songs marked last', () {
    fakeAsync((async) {
      final files = marked();
      held = Completer();
      files.want(songs.sublist(0, 1));
      async.elapse(MarkedSongs.pause);
      files.want(songs);
      bool? ready;
      unawaited(files.settle(songs).then((value) => ready = value));
      async.elapse(const Duration(seconds: 1));
      expect(ready, isNull);
      held!.complete();
      async.flushMicrotasks();
      expect(ready, isTrue);
      expect(files.mediaOf(songs), hasLength(5));
      expect(asked, hasLength(2));
    });
  });

  test('the end of the selection ends the wait and forgets the files', () {
    fakeAsync((async) {
      final files = marked();
      held = Completer();
      files.want(songs);
      bool? ready;
      unawaited(files.settle(songs).then((value) => ready = value));
      async.flushMicrotasks();
      files.clear();
      held!.complete();
      async.flushMicrotasks();
      expect(ready, isFalse);
      expect(files.mediaOf(songs), isEmpty);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('a changed Library is read again behind the present answers', () {
    fakeAsync((async) {
      final files = marked();
      files.want(songs);
      async.elapse(MarkedSongs.pause);
      files
        ..refresh()
        ..want(songs);
      expect(files.mediaOf(songs), hasLength(5));
      async.elapse(MarkedSongs.pause);
      expect(asked, hasLength(2));
    });
  });

  test('a failed lookup ends and offers no files', () {
    fakeAsync((async) {
      final files = marked();
      fails = true;
      bool? ready;
      unawaited(files.settle(songs).then((value) => ready = value));
      async.elapse(const Duration(seconds: 1));
      expect(ready, isTrue);
      expect(files.mediaOf(songs), isEmpty);
    });
  });
}
