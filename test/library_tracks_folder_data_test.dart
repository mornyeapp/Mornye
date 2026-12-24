import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/library_tracks_folder_data.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';

import 'support/counting_list.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('unchanged collection snapshot does no additional full-list reads', () {
    final entries = CountingList(
      List.generate(
        4000,
        (index) => CollectionTrackEntry(
          key: '$index',
          addedAt: DateTime.utc(2026),
          track: Track(
            id: '$index',
            name: 'Song $index',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 1,
          ),
        ),
      ),
    );
    final data = LibraryTracksFolderData()..update(entries);
    final history = data.historyForRows;
    final coverRequest = data.coverRequest;
    final ids = data.ids;
    expect(data.firstCover, isNull);
    expect(data.needsDesktopCoverLookup, isTrue);
    final newestFirst = data.newestFirstTracks;
    final reads = entries.reads;
    for (var i = 0; i < 100; i++) {
      data.update(entries);
      expect(identical(data.coverRequest, coverRequest), isTrue);
      expect(identical(data.ids, ids), isTrue);
      expect(data.historyForRows, same(history));
      expect(identical(data.newestFirstTracks, newestFirst), isTrue);
    }
    expect(entries.reads, reads);
    expect(data.ids.length, 4000);
    expect(() => data.ids.clear(), throwsUnsupportedError);
    expect(data.indexOf('3999'), 3999);
    expect(data.indexOf(null), isNull);
    expect(data.indexOf('gone'), isNull);
    final selected = data.selectedTracks({'3999', '2', 'gone'});
    expect(selected.map((track) => track.id), ['2', '3999']);
    expect(entries.reads - reads, 2);
    expect(() => data.tracks.clear(), throwsUnsupportedError);
    expect(() => coverRequest.tracks.clear(), throwsUnsupportedError);
    final copiedTracks = coverRequest.tracks.toList();
    final copiedRequest = LocalLibraryCoverBatchRequest(copiedTracks);
    copiedTracks.clear();
    expect(copiedRequest, coverRequest);
    expect(copiedRequest.hashCode, coverRequest.hashCode);
    data.update(entries.take(2).toList());
    expect(data.ids, ['0', '1']);
    expect(data.indexOf('3999'), isNull);
    expect(data.selectedTracks({'3999', '1'}).single.id, '1');
    expect(data.tracks.length, 2);
    expect(data.historyForRows, isNot(same(history)));
    final portable = entries[1].track.copyWith(
      coverUrl: 'https://example.com/cover',
    );
    data.update([
      CollectionTrackEntry(
        key: '1',
        addedAt: entries[1].addedAt,
        track: portable,
      ),
    ]);
    expect(data.ids, ['1']);
    expect(data.firstCover, portable.coverUrl);
    expect(data.needsDesktopCoverLookup, isFalse);
    expect(data.coverRequest.tracks.single.cover, portable.coverUrl);
  });

  test('desktop covers keep song order while a new batch loads', () {
    CollectionTrackEntry entry(String id) => CollectionTrackEntry(
      key: id,
      addedAt: DateTime.utc(2026),
      track: Track(
        id: id,
        name: id,
        artistName: 'Artist',
        albumName: 'Album',
        duration: 1,
        coverUrl: 'https://example.com/$id',
      ),
    );
    final first = entry('first');
    final second = entry('second');
    final added = entry('added');
    final data = LibraryTracksFolderData()..update([first, second]);
    expect(data.desktopCovers(null), isNull);
    final resolved = ['local-cover', null];
    expect(identical(data.desktopCovers(resolved), resolved), isTrue);
    data.update([second, added, first]);
    final pending = data.desktopCovers(null);
    expect(pending, [null, added.track.coverUrl, 'local-cover']);
    expect(identical(data.desktopCovers(null), pending), isTrue);
    final refreshed = ['second-cover', 'added-cover', null];
    expect(identical(data.desktopCovers(refreshed), refreshed), isTrue);
    expect(identical(data.desktopCovers(null), refreshed), isTrue);
  });

  test('newest-first seeds track additions, edits, order and empty lists', () {
    CollectionTrackEntry entry(String id, int day) => CollectionTrackEntry(
      key: id,
      track: Track(
        id: id,
        name: 'Song $id',
        artistName: 'Artist',
        albumName: 'Album',
        duration: 1,
      ),
      addedAt: DateTime.utc(2026, 1, day),
    );
    final first = entry('first', 1);
    final second = entry('second', 3);
    final third = entry('third', 2);
    final entries = [first, second];
    final data = LibraryTracksFolderData()..update(entries);
    final original = data.newestFirstTracks;
    expect(original, [second.track, first.track]);
    expect(entries, [first, second]);

    data.update([first, second, third]);
    expect(data.newestFirstTracks, [second.track, third.track, first.track]);
    final edited = CollectionTrackEntry(
      key: first.key,
      track: first.track.copyWith(name: 'Edited', albumName: 'Edited album'),
      addedAt: DateTime.utc(2026, 1, 4),
    );
    data.update([edited, second, third]);
    expect(data.newestFirstTracks, [edited.track, second.track, third.track]);

    final tied = entry('tied', 3);
    data.update([tied, second]);
    final reference = [tied, second]
      ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    expect(data.newestFirstTracks, reference.map((entry) => entry.track));
    data.update([second, tied]);
    final reorderedReference = [second, tied]
      ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    expect(
      data.newestFirstTracks,
      reorderedReference.map((entry) => entry.track),
    );

    data.update([third]);
    expect(data.newestFirstTracks, [third.track]);
    data.update([]);
    expect(data.newestFirstTracks, isEmpty);
  });

  test('history flags follow membership and changed lookup metadata', () {
    const track = Track(
      id: 'one',
      name: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 1,
    );
    CollectionTrackEntry entry(Track value) => CollectionTrackEntry(
      key: value.id,
      track: value,
      addedAt: DateTime.utc(2026),
    );
    final data = LibraryTracksFolderData()..update([entry(track)]);
    final keys = {historyLookupForTrack(track).lookupKey};
    final container = ProviderContainer.test(
      overrides: [
        downloadHistoryVisibleBatchExistsProvider.overrideWith(
          (_, _) => {...keys},
        ),
      ],
    );
    bool downloaded() {
      container.invalidate(downloadHistoryVisibleBatchExistsProvider);
      return container.read(data.historyForRows(0));
    }

    expect(downloaded(), isTrue);
    keys.clear();
    expect(downloaded(), isFalse);
    keys.add(historyLookupForTrack(track).lookupKey);
    expect(downloaded(), isTrue);
    final edited = track.copyWith(name: 'Edited');
    data.update([entry(edited)]);
    expect(downloaded(), isFalse);
    keys.add(historyLookupForTrack(edited).lookupKey);
    expect(downloaded(), isTrue);
    final previous = data.historyForRows;
    data.update([]);
    expect(data.historyForRows, isNot(same(previous)));
    expect(data.tracks, isEmpty);
  });
}
