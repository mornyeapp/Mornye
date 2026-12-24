import 'dart:collection';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';

class _CountingTracks extends ListBase<Track> {
  final List<Track> values;
  int reads = 0;
  _CountingTracks(this.values);
  @override
  int get length => values.length;
  @override
  set length(int value) => throw UnsupportedError('immutable');
  @override
  Track operator [](int index) {
    reads++;
    return values[index];
  }

  @override
  void operator []=(int index, Track value) =>
      throw UnsupportedError('immutable');
}

void main() {
  test('paged history keeps lazy rows in order across a list change', () {
    final tracks = _CountingTracks([
      for (var i = 0; i < 130; i++)
        Track(
          id: 'id-$i',
          name: 'Song $i',
          artistName: 'Artist',
          albumName: 'Album',
          duration: 1,
        ),
    ]);
    final container = ProviderContainer.test(
      overrides: [
        downloadHistoryVisibleBatchExistsProvider.overrideWith((_, request) {
          return {
            for (final (i, song) in request.tracks.indexed)
              if (song.spotifyId == 'id-129') request.lookupKeys[i],
          };
        }),
      ],
    );
    final snapshot = TrackHistorySnapshot();
    final original = snapshot.pagedHistoryFor(tracks);
    expect(tracks.reads, 0);
    expect(container.read(original(129)), isTrue);
    expect(tracks.reads, 2);
    expect(container.read(snapshot.pagedHistoryFor(tracks)(128)), isFalse);
    expect(tracks.reads, 2);

    final reordered = snapshot.pagedHistoryFor(tracks.reversed.toList());
    expect(container.read(reordered(0)), isTrue);
    expect(container.read(original(0)), isFalse);
    expect(container.read(original(129)), isTrue);
    expect(container.read(reordered(129)), isFalse);
  });

  test('lazy rows keep their batch and order after filtering', () {
    final tracks = [
      for (final id in ['a', 'b'])
        Track(
          id: id,
          name: id,
          artistName: 'Artist',
          albumName: 'Album',
          duration: 1,
        ),
    ];
    final snapshot = TrackHistorySnapshot();
    final both = snapshot.historyFor(tracks);
    final saved = snapshot.lookupKeys.last;
    final filtered = snapshot.historyFor([tracks.last]);
    var batches = 0;
    final container = ProviderContainer.test(
      overrides: [
        downloadHistoryVisibleBatchExistsProvider.overrideWith((ref, request) {
          batches++;
          return {saved};
        }),
      ],
    );
    expect(container.read(filtered(0)), isTrue);
    expect(container.read(both(0)), isFalse);
    expect(container.read(both(1)), isTrue);
    expect(batches, 2);
  });

  test('retains lookups without scanning an unchanged 4000-track snapshot', () {
    final tracks = _CountingTracks(
      List.generate(
        4000,
        (index) => Track(
          id: '$index',
          name: 'Song $index',
          artistName: 'Artist',
          albumName: 'Album',
          duration: 1,
        ),
      ),
    );
    final data = TrackHistorySnapshot()..update(tracks);
    final request = data.request;
    final hash = request.hashCode;
    final reads = tracks.reads;
    for (var i = 0; i < 100; i++) {
      data.update(tracks);
      expect(identical(data.request, request), isTrue);
      expect(data.request.hashCode, hash);
    }
    expect(tracks.reads, reads);
    expect(() => data.lookups.clear(), throwsUnsupportedError);
  });

  test(
    'replacement metadata, sorting, filtering, and empty lists invalidate',
    () {
      const first = Track(
        id: '1',
        name: 'First',
        artistName: 'A',
        albumName: 'Album',
        duration: 1,
      );
      const second = Track(
        id: '2',
        name: 'Second',
        artistName: 'A',
        albumName: 'Album',
        duration: 1,
      );
      final data = TrackHistorySnapshot()..update([first, second]);
      final original = data.request;
      data.update([first.copyWith(name: 'Edited'), second]);
      expect(data.request, isNot(original));
      expect(data.lookups.first.trackName, 'Edited');
      data.update([second, first]);
      expect(data.lookups.map((item) => item.spotifyId), ['2', '1']);
      data.update([second]);
      expect(data.lookups.single.spotifyId, '2');
      data.update([]);
      expect(data.lookups, isEmpty);
    },
  );
}
