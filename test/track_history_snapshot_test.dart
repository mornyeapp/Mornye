import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/history_database.dart';

import 'support/counting_list.dart';

List<Track> _tracks(int count) => [
  for (var i = 0; i < count; i++)
    Track(
      id: 'id-$i',
      name: 'Song $i',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 1,
    ),
];

ProviderContainer _history(
  Set<String> Function(HistoryBatchLookupRequest) lookup,
) => ProviderContainer.test(
  overrides: [
    downloadHistoryVisibleBatchExistsProvider.overrideWith(
      (_, request) => lookup(request),
    ),
  ],
);

void main() {
  test('paged history keeps lazy rows in order across a list change', () {
    final tracks = CountingList(_tracks(130));
    final container = _history(
      (request) => {
        for (final song in request.tracks)
          if (song.trackName == 'Song 129') song.lookupKey,
      },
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
    final tracks = _tracks(2);
    final snapshot = TrackHistorySnapshot();
    final both = snapshot.pagedHistoryFor(tracks);
    final saved = historyLookupForTrack(tracks.last).lookupKey;
    final filtered = snapshot.pagedHistoryFor([tracks.last]);
    var batches = 0;
    final container = _history((_) {
      batches++;
      return {saved};
    });
    expect(container.read(filtered(0)), isTrue);
    expect(container.read(both(0)), isFalse);
    expect(container.read(both(1)), isTrue);
    expect(batches, 2);
  });

  test('retains lookups without scanning an unchanged 4000-track snapshot', () {
    final tracks = CountingList(_tracks(4000));
    final data = TrackHistorySnapshot();
    final page = data.pagedHistoryFor(tracks);
    final requests = <HistoryBatchLookupRequest>[];
    final container = _history((request) {
      requests.add(request);
      return {request.lookupKeys.first};
    });
    expect(container.read(page(0)), isTrue);
    final request = requests.single;
    final hash = request.hashCode;
    for (var i = 0; i < 100; i++) {
      expect(data.pagedHistoryFor(tracks), same(page));
      expect(container.read(page(1)), isFalse);
      expect(requests.single, same(request));
      expect(request.hashCode, hash);
    }
    expect(tracks.reads, 64);
    expect(() => request.tracks.clear(), throwsUnsupportedError);
    final plain = HistoryBatchLookupRequest(request.tracks);
    expect(request, plain);
    expect(hash, plain.hashCode);
  });

  test(
    'replacement metadata, sorting, filtering, and empty lists invalidate',
    () {
      final [first, second] = _tracks(2);
      final data = TrackHistorySnapshot();
      final pages = <List<String>>[];
      final container = _history((request) {
        pages.add([for (final song in request.tracks) song.trackName]);
        return {historyLookupForTrack(first).lookupKey};
      });
      expect(container.read(data.pagedHistoryFor([first, second])(0)), isTrue);
      final edited = first.copyWith(name: 'Edited');
      expect(
        container.read(data.pagedHistoryFor([edited, second])(0)),
        isFalse,
      );
      expect(container.read(data.pagedHistoryFor([second, first])(1)), isTrue);
      final filtered = data.pagedHistoryFor([second]);
      expect(container.read(filtered(0)), isFalse);
      expect(data.pagedHistoryFor([]), isNot(same(filtered)));
      expect(pages, [
        ['Song 0', 'Song 1'],
        ['Edited', 'Song 1'],
        ['Song 1', 'Song 0'],
        ['Song 1'],
      ]);
    },
  );
}
