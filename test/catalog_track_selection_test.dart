import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/models/track.dart';

void main() {
  test('selection IDs are reused until the track list changes', () {
    const track = Track(
      id: 'repeat',
      name: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 1,
    );
    var calls = 0;
    final selection = CatalogTrackSelection<Track>((track, index) {
      calls++;
      return '${track.id}#$index';
    });
    final tracks = [track, track];
    selection.update(tracks);
    final ids = selection.ids;
    final valid = selection.validIds;
    selection.update(tracks);
    expect(calls, 2);
    expect(identical(selection.ids, ids), isTrue);
    expect(identical(selection.validIds, valid), isTrue);
    expect(ids, ['repeat#0', 'repeat#1']);
    selection.update([track]);
    expect(selection.validIds, {'repeat#0'});
    selection.update([]);
    expect(selection.ids, isEmpty);
    expect(selection.validIds, isEmpty);
  });

  test(
    'library positions follow the album order without rereading its rows',
    () {
      var reads = 0;
      final rows = CatalogTrackSelection<int>((track, _) {
        reads++;
        return 'row-$track';
      });
      final album = List.generate(1000, (i) => i);
      rows.update(album);
      final positions = rows.positionsFor(album);
      for (var i = 0; i < 10; i++) {
        rows.update(album);
        expect(rows.positionsFor(album), same(positions));
      }
      expect(reads, 1000);
      expect(positions['row-777'], 777);
      expect(rows.positionsFor([777, 4]), {'row-777': 0, 'row-4': 1});
      expect(rows.ids, ['row-777', 'row-4']);
      expect(rows.positionsFor([]), isEmpty);
    },
  );
}
