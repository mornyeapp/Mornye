import 'dart:convert';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Song extends Track {
  _Song(String id, {super.isrc, String? title, int? number})
    : super(
        id: id,
        name: title ?? 'Song $id',
        artistName: 'Artist',
        albumName: 'Album',
        duration: 180,
        trackNumber: number,
      );

  static int reads = 0;

  @override
  String get name {
    reads++;
    return super.name;
  }
}

CollectionTrackEntry _entry(Track track) => CollectionTrackEntry(
  key: trackCollectionKey(track),
  track: track,
  addedAt: DateTime.utc(2026),
);

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    loved: List.generate(1000, (i) => _entry(_Song('$i'))),
  );

  void wishlist() => state = state.copyWith(wishlist: [_entry(_Song('next'))]);

  void keys() => state = state.copyWith(lovedKeys: {'other'});

  void replace() => state = state.copyWith(
    loved: [_entry(_Song('7', isrc: 'xx-aaa-12-34567'))],
  );
}

void main() {
  test('a worker snapshot keeps the index until its songs change', () async {
    final loaded = await Isolate.run(
      () => LibraryCollectionsState(
        loved: List.generate(100, (i) => _entry(_Song('$i'))),
      )..prepareLovedMatches(),
    );
    _Song.reads = 0;
    final moved = _Song('moved', title: 'Song 18');
    final next = loaded.copyWith(isLoaded: true);
    expect(next.lovedKeysOf(moved), {'builtin:18'});
    expect(next.lovedSortKeys, contains('untagged:song 18|artist|album'));
    expect(_Song.reads, 1);

    final renamed = next.copyWith(
      loved: [_entry(_Song('18', title: 'New title'))],
    );
    expect(renamed.lovedKeysOf(moved), isEmpty);
    expect(renamed.isLoved(_Song('moved', title: 'New title')), isTrue);
    expect(next.lovedKeysOf(moved), {'builtin:18'});
  });

  test('ordering by star does no work on unrelated collections', () {
    SharedPreferences.setMockInitialValues({});
    final collections = _Collections();
    final container = ProviderContainer(
      overrides: [libraryCollectionsProvider.overrideWith(() => collections)],
    );
    addTearDown(container.dispose);
    final sorted = container.listen(libraryFavoriteSortKeysProvider, (_, _) {});
    final before = sorted.read();
    expect(jsonDecode(before), contains('builtin:0'));
    _Song.reads = 0;
    for (var i = 0; i < 6; i++) {
      collections.wishlist();
      expect(sorted.read(), same(before));
    }
    expect(_Song.reads, 0);
    collections.keys();
    expect(jsonDecode(sorted.read()), contains('other'));
    collections.replace();
    expect(jsonDecode(sorted.read()), [
      'isrc:XX-AAA-12-34567',
      'isrc:XXAAA1234567',
      'untagged:song 7|artist|album',
    ]);
  });

  test('a single added star only normalizes the new entry', () {
    final base = LibraryCollectionsState(
      loved: List.generate(1000, (i) => _entry(_Song('$i'))),
    );
    final moved = _Song('moved', title: 'Song 18');
    expect(base.isLoved(moved), isTrue);
    final next = base.copyWith(loved: [_entry(_Song('extra')), ...base.loved]);
    _Song.reads = 0;
    expect(next.lovedKeysOf(moved), {'builtin:18'});
    expect(next.lovedSortKeys, contains('tagged:song extra|artist|album'));
    expect(_Song.reads, lessThanOrEqualTo(2));
    expect(base.isLoved(_Song('extra')), isFalse);
    expect(next.isLoved(_Song('extra')), isTrue);
    expect(() => next.lovedKeysView.clear(), throwsUnsupportedError);
  });

  test('overlapping names and codes keep every matching key in list order', () {
    final first = _entry(_Song('1', title: 'A', isrc: 'xx-aaa-12-34567'));
    final tagged = _entry(_Song('2', title: 'a', isrc: 'XXAAA1234567'));
    final other = _entry(_Song('3', title: 'A', isrc: 'XXAAA7654321'));
    final file = _entry(_Song('4', title: 'a', number: 1));
    final live = _entry(_Song('5', title: 'a', number: 2));
    final all = LibraryCollectionsState(
      loved: [first, tagged, other, file, live],
    );
    final candidate = _Song(
      'moved',
      title: ' A ',
      number: 1,
      isrc: 'xxaaa1234567',
    );
    expect(all.lovedKeysOf(candidate).toList(), [
      tagged.key,
      first.key,
      file.key,
    ]);
    final removed = all.copyWith(loved: [other, live]);
    expect(removed.isLoved(candidate), isFalse);
    expect(removed.lovedKeysOf(candidate), isEmpty);
    final untagged = _Song('moved', title: 'A', number: 1);
    expect(removed.lovedKeysOf(untagged), {other.key});
    final replaced = removed.copyWith(
      loved: [
        _entry(_Song('4', title: 'Elsewhere')),
        ...removed.loved,
      ],
    );
    expect(replaced.lovedKeysOf(candidate), isEmpty);
    expect(all.lovedKeysOf(candidate), {first.key, tagged.key, file.key});
  });
}
