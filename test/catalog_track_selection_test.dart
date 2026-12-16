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
    final selection = CatalogTrackSelection((track, index) {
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
}
