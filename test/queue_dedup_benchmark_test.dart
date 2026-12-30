import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/queue_dedup.dart';

PlayableMedia _entry(String source) =>
    PlayableMedia(id: source, source: source, title: 'Track', artist: 'Artist');

void main() {
  const provider = 'content://com.android.externalstorage.documents';
  const folder = 'primary%3AMusic';
  const tree = '$provider/tree/$folder/document/';
  const direct = '$provider/document/';
  const count = 5000;
  for (final (name, old, add) in [
    ('SAF', '$tree$folder%2FAlbum%20A%2F', '$direct$folder%2FAlbum%20A%2F'),
    ('SAF Unicode', '$tree$folder%2F%C3%9C%2F', '$direct$folder%2F%C3%9C%2F'),
    (
      'file',
      'file:///Music/Album%20A/',
      Uri.parse('file:///Music/Album%20A/').toFilePath(),
    ),
    ('path', '/Music/Album A/', '/Music/Album A/'),
    ('mixed', '$tree$folder%2FAlbum%20A%2F', '/Music/Album A/'),
  ]) {
    test('adding songs to a $count-song $name queue', () {
      final first = <int>[];
      final repeat = <int>[];
      for (var run = 0; run < 6; run++) {
        final queue = [for (var i = 0; i < count; i++) _entry('$old$i.flac')];
        for (var step = 0; step < 6; step++) {
          final index = count - 1 - step * 601;
          final incoming = [_entry('$add$index.flac')];
          final timer = Stopwatch()..start();
          final plan = planQueueWithoutDuplicates(
            queue: queue,
            current: 0,
            incoming: incoming,
          );
          timer.stop();
          (step == 0 ? first : repeat).add(timer.elapsedMicroseconds);
          expect(plan.insert, incoming);
          expect(plan.remove, name == 'mixed' ? isEmpty : [index]);
        }
      }
      first.sort();
      repeat.sort();
      debugPrint('$name us first $first repeat $repeat');
    });
  }
}
