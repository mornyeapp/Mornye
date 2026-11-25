import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/media_kinds_wiring.dart';

MediaItem _station(String id) => MediaItem(
  id: id,
  title: 'Station $id',
  isLive: true,
  extras: {'kind': 'radio', 'collectionId': id},
);

const _song = MediaItem(id: 'song', title: 'Song');

void main() {
  test('notes a station reached inside the same queue only', () {
    final noted = <String>[];
    final moves = StationMoves(noted.add);

    // A new queue: whatever started it already noted the station.
    moves.onItem(_station('radio:a'), 1);
    expect(noted, isEmpty);
    // The same station again, for example a title update.
    moves.onItem(_station('radio:a'), 1);
    expect(noted, isEmpty);
    // Next inside the queue.
    moves.onItem(_station('radio:b'), 1);
    expect(noted, ['radio:b']);
    // A song between two stations, then Previous back to a station.
    moves.onItem(_song, 1);
    moves.onItem(_station('radio:a'), 1);
    expect(noted, ['radio:b', 'radio:a']);
    // Another queue started by a play action.
    moves.onItem(_station('radio:c'), 2);
    expect(noted, ['radio:b', 'radio:a']);
    moves.onItem(null, 2);
    expect(noted, hasLength(2));
  });
}
