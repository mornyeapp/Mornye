import 'dart:convert';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/library_collections_hydration.dart';
import 'package:mornye/widgets/player_collection_actions.dart';

import 'performance_probe.dart';

const _songs = 5000;

Track _song(int i, {bool moved = false}) => Track(
  id: '${moved ? 'new' : 'old'}-$i',
  name: 'Track $i',
  artistName: 'Artist ${i % 200}',
  albumName: 'Album ${i ~/ 10}',
  duration: 180 + i % 40,
  isrc: i.isEven ? 'XXAAA${i.toString().padLeft(7, '0')}' : null,
);

CollectionTrackEntry _entry(int i) {
  final track = _song(i);
  return CollectionTrackEntry(
    key: trackCollectionKey(track),
    track: track,
    addedAt: DateTime.utc(2026),
  );
}

// Model the publication of a completed write, with no disk or network.
class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    loved: List.generate(_songs, _entry),
  );

  void publish(bool loved, bool add) {
    final before = loved ? state.loved : state.wishlist;
    final next = add ? [_entry(_songs), ...before] : before.sublist(1);
    state = loved
        ? state.copyWith(loved: next)
        : state.copyWith(wishlist: next);
  }
}

void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  testWidgets('a moved song stays starred while the library changes', (
    tester,
  ) async {
    final probe = PerformanceProbe(binding, tester, suite: 'loved_motion');
    final collections = _Collections();
    final container = ProviderContainer(
      overrides: [
        libraryCollectionsProvider.overrideWith(() => collections),
        playerCollectionTrackProvider.overrideWith(
          (_, _) async => _song(_songs - 1, moved: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: PlayerItemLoved(
              item: const MediaItem(id: 'fixture', title: 'Fixture'),
              builder: (_, loved) => Text(loved ? 'Loved' : 'Other'),
            ),
          ),
        ),
      ),
    );
    Future<void> frame() async {
      binding.scheduleFrame();
      await binding.endOfFrame.timeout(const Duration(seconds: 10));
    }

    await tester.runAsync(() async {
      await frame();
      await frame();
    });
    expect(find.text('Loved'), findsOneWidget);
    final samples = <String, List<int>>{};
    for (final kind in ['love', 'wishlist_sorted', 'love_sorted']) {
      final sorted = kind.endsWith('_sorted');
      final subscription = sorted
          ? container.listen(libraryFavoriteSortKeysProvider, (_, _) {})
          : null;
      final times = samples[kind] = [];
      try {
        await probe.measure(
          kind,
          () async {
            for (var i = 0; i < 10; i++) {
              await frame();
              final watch = Stopwatch()..start();
              collections.publish(kind.startsWith('love'), i.isEven);
              if (sorted) container.read(libraryFavoriteSortKeysProvider);
              times.add(watch.elapsedMicroseconds);
              await frame();
              await frame();
            }
            expect(find.text('Loved'), findsOneWidget);
          },
          continuous: true,
          warmup: () async {
            await frame();
          },
        );
      } finally {
        subscription?.close();
      }
    }
    // Time the first fallback match separately from loading the library.
    final source = LibraryCollectionsSnapshot(
      lovedRows: [
        for (final entry in List.generate(_songs, _entry))
          {
            'track_key': entry.key,
            'track_json': jsonEncode(entry.track.toJson()),
            'added_at': entry.addedAt.toIso8601String(),
          },
      ],
      wishlistRows: const [],
      playlistRows: const [],
      playlistTrackRows: const [],
      favoriteArtistRows: const [],
    );
    final load = <int>[];
    final lookup = <int>[];
    final moved = _song(_songs - 1, moved: true);
    await tester.runAsync(() async {
      for (var i = 0; i < 9; i++) {
        final watch = Stopwatch()..start();
        final state = await hydrateLibraryCollectionsSnapshot(source);
        load.add(watch.elapsedMicroseconds);
        watch.reset();
        final found = state.isLoved(moved);
        lookup.add(watch.elapsedMicroseconds);
        expect(found, isTrue);
      }
    });
    expect(lookup, hasLength(9));
    await probe.finish(
      metadata: {
        'songs': _songs,
        'publish_us': samples,
        'load_us': load,
        'lookup_us': lookup,
      },
    );
  });
}
