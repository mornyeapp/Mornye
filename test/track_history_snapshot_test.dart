import 'package:flutter/widgets.dart';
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

  testWidgets('a page keeps the blocks it opened and starts the next early', (
    tester,
  ) async {
    final tracks = _tracks(300);
    final lookups = <String>[];
    final revision = NotifierProvider<_Revision, int>(_Revision.new);
    final shown = ValueNotifier(tracks);
    addTearDown(shown.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadHistoryVisibleBatchExistsProvider.overrideWith((ref, batch) {
            ref.watch(revision);
            lookups.add(batch.tracks.first.trackName);
            return {batch.lookupKeys.first};
          }),
        ],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: _Page(shown: shown, controller: controller),
        ),
      ),
    );
    // 12 rows of 50 show.
    expect(lookups, ['Song 0']);
    expect(find.text('0 true'), findsOneWidget);
    controller.jumpTo(40 * 50);
    await tester.pump();
    expect(lookups, ['Song 0', 'Song 64']);
    controller.jumpTo(140 * 50);
    await tester.pump();
    expect(find.text('0 true'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    lookups.clear();

    controller.jumpTo(0);
    await tester.pump();
    expect(find.text('0 true'), findsOneWidget);
    expect(lookups, isEmpty);

    // A download asks again for the rows in view only.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(_Page)),
    );
    container.read(revision.notifier).bump();
    await tester.pump();
    expect(lookups, ['Song 0']);
    controller.jumpTo(66 * 50);
    await tester.pump();
    expect(lookups, ['Song 0', 'Song 64']);

    // Another list lets go of the last one's blocks.
    lookups.clear();
    shown.value = tracks.sublist(1);
    await tester.pump();
    controller.jumpTo(0);
    await tester.pump(const Duration(seconds: 1));
    expect(lookups.toSet(), {'Song 1', 'Song 65'});
    expect(find.text('0 true'), findsOneWidget);
    shown.value = tracks;
    lookups.clear();
    await tester.pump(const Duration(seconds: 1));
    expect(lookups, ['Song 0']);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}

class _Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

class _Page extends ConsumerStatefulWidget {
  const _Page({required this.shown, required this.controller});

  final ValueNotifier<List<Track>> shown;
  final ScrollController controller;

  @override
  ConsumerState<_Page> createState() => _PageState();
}

class _PageState extends ConsumerState<_Page> {
  late final _snapshot = TrackHistorySnapshot(ref);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.shown,
    builder: (context, tracks, _) {
      final history = _snapshot.pagedHistoryFor(tracks);
      return ListView.builder(
        controller: widget.controller,
        itemExtent: 50,
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        itemCount: tracks.length,
        itemBuilder: (_, index) => Consumer(
          builder: (_, ref, _) => Text('$index ${ref.watch(history(index))}'),
        ),
      );
    },
  );
}
