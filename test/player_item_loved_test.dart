import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/player_collection_actions.dart';

Track _track(String id) => Track(
  id: id,
  name: 'Song $id',
  artistName: 'Example Artist',
  albumName: 'Example Album',
  duration: 180,
);

class _Loved extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    loved: [
      for (final id in ['first', 'second'])
        CollectionTrackEntry(
          key: trackCollectionKey(_track(id)),
          track: _track(id),
          addedAt: DateTime(2026),
        ),
    ],
  );
}

void main() {
  testWidgets('the star waits for the next song before it changes', (
    tester,
  ) async {
    final lookups = <String, Completer<Track>>{};
    final playing = ValueNotifier('first');
    addTearDown(playing.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryCollectionsProvider.overrideWith(_Loved.new),
          playerCollectionTrackProvider.overrideWith(
            (_, item) => (lookups[item.id] = Completer<Track>()).future,
          ),
        ],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder(
            valueListenable: playing,
            builder: (_, id, _) => PlayerItemLoved(
              item: MediaItem(id: id, title: 'Song $id'),
              builder: (_, loved) => Text('$loved'),
            ),
          ),
        ),
      ),
    );

    Future<void> found(String id) async {
      lookups[id]!.complete(_track(id));
      await tester.pump();
      await tester.pump();
    }

    expect(find.text('false'), findsOneWidget);
    await found('first');
    expect(find.text('true'), findsOneWidget);

    // Two loved songs in a row: it stays through the look-up.
    playing.value = 'second';
    await tester.pump();
    expect(find.text('true'), findsOneWidget);
    await found('second');
    expect(find.text('true'), findsOneWidget);

    playing.value = 'third';
    await tester.pump();
    expect(find.text('true'), findsOneWidget);
    await found('third');
    expect(find.text('false'), findsOneWidget);
  });
}
