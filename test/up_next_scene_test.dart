import 'dart:collection';
import 'dart:ui' show PictureRecorder;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/up_next/song_face.dart' show songShapeOf;
import 'package:mornye/widgets/up_next/up_next_page.dart' show UpNextRows;
import 'package:mornye/widgets/up_next/up_next_scene.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

import 'support/queue_player.dart';

/// Counts row accesses after initial placement, independently of frame time.
class _Rows<T> extends ListBase<T> {
  _Rows(this.rows);

  final List<T> rows;
  int reads = 0;
  final seen = <int>{};

  @override
  int get length => rows.length;

  @override
  set length(int length) => rows.length = length;

  @override
  T operator [](int index) {
    reads++;
    seen.add(index);
    return rows[index];
  }

  @override
  void operator []=(int index, T value) => rows[index] = value;
}

UpNextView _queue(
  int count, {
  List<MediaItem>? items,
  int current = 10,
  DateTime? sleepAt,
  int? unknown,
  int? similarFrom,
  double speed = 1,
}) => UpNextView(
  queue:
      items ??
      List.generate(
        count,
        (index) => queueSong(
          'Song $index',
          seconds: index == unknown ? 0 : 200,
          suggested: similarFrom != null && index >= similarFrom,
        ),
      ),
  current: current,
  songs: true,
  playing: true,
  loading: false,
  fixed: false,
  end: similarFrom == null ? UpNextEnd.stops : UpNextEnd.autoplay,
  autoplay: similarFrom != null,
  speed: speed,
  sleepAt: sleepAt,
  sleepAfterSong: false,
  artistOf: (item) => item.artist!,
  timeOf: (time) => '${time.hour} ${time.minute}',
  words: UpNextWords(
    title: 'Up next',
    count: (count) => '$count',
    endsAt: (count, at) => '$count songs until $at',
    stopsAt: (count, at) => '$count songs stop at $at',
    repeats: (count) => 'Repeat $count',
    similar: (count) => 'Similar to $count',
    last: 'Last',
    lastEndsAt: (at) => at,
    ends: (at) => at,
    musicStops: (at) => at,
    playsAt: (at) => at,
    startsIn: (time) => time,
    played: 'Played',
    hide: 'Hide',
    emptyTitle: 'Empty',
    emptyBody: 'No songs',
    playNext: 'Play next',
    remove: 'Remove',
  ),
);

Future<UpNextScene> _scene(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: SizedBox()));
  final stage = UpNextStage(tester)
    ..still = true
    ..open();
  addTearDown(stage.dispose);
  await tester.pumpAndSettle();
  const metrics = UpNextMetrics(size: Size(412, 900), inset: 40, scale: 1);
  final scene = UpNextScene(stage);
  addTearDown(scene.dispose);
  scene.dress(tester.element(find.byType(Navigator)), metrics);
  return scene;
}

Widget _targets(UpNextScene scene, ScrollController scroll) => Directionality(
  textDirection: TextDirection.ltr,
  child: CustomScrollView(
    controller: scroll,
    slivers: [
      UpNextRows(
        scene: scene,
        builder: (_, slot) => SizedBox.expand(
          key: ValueKey(slot.song?.item.title ?? slot.kind.name),
        ),
      ),
    ],
  ),
);

void main() {
  testWidgets('a held row stays highlighted after its spring comes to rest', (
    tester,
  ) async {
    final scene = await _scene(tester);
    scene.show(_queue(15), snap: true);
    final row = scene.waiting.first;
    scene.press(row, down: true);
    await tester.pumpAndSettle();
    expect(row.press, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    scene.press(row, down: false);
    await tester.pumpAndSettle();
    expect(row.press, 0);
    expect(row.motion, isNull);
  });

  testWidgets('sleep marker follows playback speed and a seek', (tester) async {
    final scene = await _scene(tester);
    final stop = DateTime.now().add(const Duration(seconds: 240));
    scene.show(_queue(15, sleepAt: stop, speed: 2), snap: true);
    expect(scene.summary, startsWith('4 songs stop at'));
    expect(scene.waiting.map((song) => song.after), [false, false, true, true]);
    scene.moveTo(const Duration(seconds: 160));
    await tester.pumpAndSettle();
    expect(scene.waiting.map((song) => song.after), [
      false,
      false,
      false,
      true,
    ]);
    expect(scene.songs[13].dim, 1);
    expect(scene.songs[14].dim, lessThan(1));
  });

  testWidgets('queue totals follow unknown durations and Autoplay', (
    tester,
  ) async {
    final scene = await _scene(tester);
    scene.show(_queue(15, unknown: 12), snap: true);
    expect(scene.summary, '4');
    scene.show(_queue(15, similarFrom: 13), snap: true);
    expect(scene.summary, 'Similar to 2');
    scene.show(_queue(14), snap: true);
    expect(scene.summary, startsWith('3 songs until'));
  });

  testWidgets('two copies of one media item keep distinct targets', (
    tester,
  ) async {
    final scene = await _scene(tester);
    final view = _queue(16);
    view.queue[14] = view.queue[12];
    scene.show(view, snap: true);
    final first = scene.songs[12];
    final second = scene.songs[14];
    scene.show(view);
    await tester.pumpAndSettle();
    expect(scene.songs[12], same(first));
    expect(scene.songs[14], same(second));
    expect(scene.slotOf(first), 1);
    expect(scene.slotOf(second), 3);
  });

  testWidgets('rapid skips keep the rows of an unchanged queue', (
    tester,
  ) async {
    final scene = await _scene(tester);
    final items = _Rows(_queue(4000).queue);
    items[14] = items[12];
    UpNextView at(int index) =>
        _queue(items.length, current: index, items: items);
    scene.show(at(10), snap: true);
    final rows = scene.songs;
    final original = rows[12];
    final duplicate = rows[14];
    final middle = scene.slots[1500];
    expect(duplicate, isNot(same(original)));
    var scrollReads = 0;
    scene.scrolled = () {
      scrollReads++;
      return 0;
    };
    for (final index in [11, 12, 14, 13, 12, 10]) {
      items.reads = 0;
      scrollReads = 0;
      scene.show(at(index));
      expect(items.reads, lessThan(items.length + 10));
      expect(scrollReads, lessThan(30));
      expect(scene.songs, same(rows));
      expect(scene.playing, same(rows[index]));
      expect(scene.slots[1500], same(middle));
      expect(middle.song, same(rows[index + 1501]));
      expect(scene.slotOf(middle.song), 1500);
      expect(scene.songs[12], same(original));
      expect(scene.songs[14], same(duplicate));
      expect(scene.upcoming.first, same(items[index + 1]));
      expect(scene.summary, startsWith('${items.length - index - 1} songs'));
      await tester.pump(const Duration(microseconds: 8333));
    }
    await tester.pumpAndSettle();
    expect(scene.slotOf(original), 1);
    expect(scene.slotOf(duplicate), 3);
  });

  testWidgets('skipping still picks up new metadata and a changed order', (
    tester,
  ) async {
    final scene = await _scene(tester);
    final items = _queue(30).queue;
    scene.show(_queue(30, items: items), snap: true);
    final a = scene.songs[11];
    final b = scene.songs[12];
    final c = scene.songs[13];
    final originalShape = c.shape;
    items[13] = items[13].copyWith(artist: 'Updated');
    scene.show(_queue(30, items: items, current: 11));
    expect(scene.songs[13], same(c));
    expect(scene.songs[13].artist, 'Updated');
    expect(songShapeOf('Updated'), isNot(originalShape));
    expect(c.shape, songShapeOf('Updated'));
    items[11] = b.item;
    items[12] = a.item;
    scene.show(_queue(30, items: items, current: 12));
    expect(scene.playing, same(a));
    expect(scene.songs[11], same(b));
    await tester.pumpAndSettle();
    expect(scene.slotOf(c), 0);
  });

  testWidgets('a departing row that replaces the queue has no old spring', (
    tester,
  ) async {
    final scene = await _scene(tester);
    final view = _queue(15);
    scene.show(view, snap: true);
    final returning = scene.songs[11];
    final shorter = [...view.queue]..removeAt(11);
    scene.show(_queue(shorter.length, items: shorter));
    expect(returning.gone, isTrue);
    expect(returning.motion, isNotNull);
    scene.show(_queue(1, current: 0, items: [returning.item]));
    expect(scene.playing, same(returning));
    expect(returning.gone, isFalse);
    expect(returning.motion, isNull);
    expect(returning.now, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a resize cancels the old grip without committing a move', (
    tester,
  ) async {
    final scene = await _scene(tester);
    scene.show(_queue(20), snap: true);
    final song = scene.songs[12];
    final moves = <int>[];
    scene.onMoved = (_, _, to) => moves.add(to);
    expect(scene.lift(song, 540), isTrue);
    scene.carry(720);
    await tester.pump(const Duration(milliseconds: 16));
    expect(song.index, greaterThan(12));
    scene.dress(
      tester.element(find.byType(Navigator)),
      const UpNextMetrics(size: Size(386, 820), inset: 30, scale: 1.1),
    );
    scene.rearrange();
    await tester.pumpAndSettle();
    expect(scene.holds, isFalse);
    expect(song.index, 12);
    scene.letGo();
    expect(moves, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('crossing a group in either direction keeps each row aligned', (
    tester,
  ) async {
    final scene = await _scene(tester);
    scene.show(_queue(17, similarFrom: 15), snap: true);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_targets(scene, scroll));
    final song = scene.songs[14];
    final target = find.byKey(ValueKey(song.item.title));
    final original = tester.element(target);
    final grip = scene.metrics.listTop + 28;
    expect(scene.lift(song, grip + song.top), isTrue);
    for (final index in [11, 14, 12]) {
      scene.carry(grip + scene.songs[index].top);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpWidget(_targets(scene, scroll));
      expect(song.index, index);
      expect(tester.element(target), same(original));
      expect(tester.getTopLeft(target).dy, song.top);
      for (final row in scene.waiting) {
        final slot = scene.slots[scene.slotOf(row)!];
        expect(slot.song, same(row));
        expect(slot.top, row.top);
        expect(row.first, row.index == 11 || row.index == 15);
        expect(row.last, row.index == 14 || row.index == 16);
      }
    }
    scene.letGo();
    await tester.pumpAndSettle();
    expect(song.y, song.top);
    expect(song.motion, isNull);
  });

  testWidgets('moving a long song shifts the sleep marker with it', (
    tester,
  ) async {
    final scene = await _scene(tester);
    final stop = DateTime.now().add(const Duration(seconds: 450));
    final view = _queue(16, sleepAt: stop);
    view.queue[11] = queueSong('Long', seconds: 350);
    view.queue[12] = queueSong('Short', seconds: 40);
    scene.show(view, snap: true);
    expect(scene.slotOf(UpNextSlotKind.timer), 1);
    final song = scene.songs[11];
    expect(scene.lift(song, 340), isTrue);
    scene.carry(440);
    await tester.pump(const Duration(milliseconds: 16));
    expect(song.index, 12);
    expect(scene.slotOf(UpNextSlotKind.timer), 2);
    expect(scene.songs[12].after, isFalse);
    expect(scene.songs[13].after, isTrue);
    scene.letGo();
    scene.moveTo(const Duration(seconds: 170));
    await tester.pumpAndSettle();
    expect(scene.slotOf(UpNextSlotKind.timer), 3);
    expect(scene.songs[13].after, isFalse);
    expect(scene.songs[14].after, isTrue);
  });

  testWidgets('late in a long queue frames visit nearby and moving rows', (
    tester,
  ) async {
    final scene = await _scene(tester);
    scene.show(_queue(4000), snap: true);
    final menu = scene.upcoming;
    final rows = _Rows(scene.songs);
    final row = rows.rows[3000];
    final scroll = row.top;
    scene
      ..songs = rows
      ..scrolled = () => scroll;

    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    scene
      ..flowOn(.034)
      ..paintBack(canvas)
      ..paintFront(canvas);
    recorder.endRecording().dispose();
    expect(rows.seen, containsAll([3000, 3001]));
    final paintReads = rows.reads;

    rows.reads = 0;
    scene.press(row, down: true);
    await tester.pump(const Duration(milliseconds: 16));
    expect(row.press, greaterThan(0));
    final motionReads = rows.reads;
    scene.press(row, down: false);
    await tester.pumpAndSettle();
    expect(row.motion, isNull);
    rows.reads = 0;
    scene.moveTo(const Duration(seconds: 1));
    expect(scene.upcoming, same(menu));
    expect([paintReads, motionReads, rows.reads], everyElement(lessThan(100)));
    expect(scene.summary, startsWith('3989 songs'));
    expect(scene.lift(row, 540), isTrue);
    rows.reads = 0;
    scene.carry(545);
    await tester.pump(const Duration(milliseconds: 16));
    expect(rows.reads, lessThan(100));
    rows.reads = 0;
    scene.carry(615);
    await tester.pump(const Duration(milliseconds: 16));
    expect(row.index, 3001);
    expect(scene.slotOf(row), 2990);
    expect(scene.upcoming[2990].title, 'Song 3000');
    expect(menu[2990].title, 'Song 3001');
    expect(rows.reads, lessThan(100));
    scene.letGo();
    await tester.pumpAndSettle();
  });

  testWidgets('crossing rows keeps earlier menus without copying the queue', (
    tester,
  ) async {
    final scene = await _scene(tester);
    final items = _Rows(_queue(4000).queue);
    scene.show(_queue(items.length, items: items), snap: true);
    final rows = _Rows(scene.songs);
    scene.songs = rows;
    items.reads = 0;
    final before = scene.upcoming;
    expect(before, hasLength(3989));
    expect(rows.reads + items.reads, 0);
    final song = rows[3000];
    final top = song.top;
    scene.scrolled = () => top;
    expect(scene.lift(song, 540), isTrue);
    rows.reads = items.reads = 0;
    scene.carry(615);
    await tester.pump(const Duration(milliseconds: 16));
    final down = scene.upcoming;
    expect(song.index, 3001);
    scene.carry(465);
    await tester.pump(const Duration(milliseconds: 16));
    final up = scene.upcoming;
    expect(song.index, 2999);
    expect(rows.reads, lessThan(200));
    expect(items.reads, 0);
    List<String> near(List<MediaItem> menu) => [
      for (var i = 2988; i <= 2990; i++) menu[i].title,
    ];
    expect(near(before), ['Song 2999', 'Song 3000', 'Song 3001']);
    expect(near(down), ['Song 2999', 'Song 3001', 'Song 3000']);
    expect(near(up), ['Song 3000', 'Song 2999', 'Song 3001']);
    expect(items.reads, 9);
    scene.letGo();
    await tester.pumpAndSettle();
  });

  testWidgets('scrolling and rebuilding deep in a queue visit nearby targets', (
    tester,
  ) async {
    final scene = await _scene(tester);
    scene.show(_queue(4000), snap: true);
    final total = scene.slots.fold<double>(0, (sum, slot) => sum + slot.extent);
    final slots = _Rows(scene.slots);
    scene.slots = slots;
    final top = scene.songs[3000].top;
    final scroll = ScrollController(initialScrollOffset: top);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_targets(scene, scroll));
    final target = find.byKey(const ValueKey('Song 3000'));
    expect(tester.getTopLeft(target).dy, closeTo(0, .01));
    final first = slots.reads;

    slots.reads = 0;
    scroll.jumpTo(top + 8);
    await tester.pump();
    expect(tester.getTopLeft(target).dy, closeTo(-8, .01));
    final moved = slots.reads;
    slots.reads = 0;
    await tester.pumpWidget(_targets(scene, scroll));
    expect([first, moved, slots.reads], everyElement(lessThan(140)));
    expect(
      scroll.position.maxScrollExtent + scroll.position.viewportDimension,
      closeTo(total, .01),
    );
  });

  for (final start in [0.0, 144.0, -600.0]) {
    testWidgets('played songs reverse smoothly from $start', (tester) async {
      final scene = await _scene(tester);
      scene.show(_queue(30), snap: true);
      final opening = start >= 0;
      if (!opening) {
        scene.spread(true);
        await tester.pumpAndSettle();
      }
      // The listener can have scrolled into either the queue or its history.
      var pixels = start;
      scene.scrolled = () => pixels;
      scene.scrollTo = (value) => pixels = value;
      final step = scene.stage.mover!;
      scene.spread(opening);
      step(.05);
      step(.049);
      final previous = pixels;
      step(.001);
      final before = pixels;
      final lastMove = before - previous;
      expect(lastMove.abs(), greaterThan(.2));

      scene.spread(!opening);
      step(0);
      expect(pixels, closeTo(before, .001));
      step(.001);
      expect(pixels - before, closeTo(lastMove, lastMove.abs() * .1));
      await tester.pumpAndSettle();
      final shownAt = -4 * (scene.metrics.playedRow + UpNextMetrics.gap) - 8;
      expect(pixels, closeTo(opening ? 0 : shownAt, .01));
      expect(scene.showsPlayed, !opening);
      expect(scene.holdsPlayed, !opening);
    });
  }

  testWidgets('scrolling back through played songs draws only nearby rows', (
    tester,
  ) async {
    final scene = await _scene(tester);
    scene.show(_queue(4000, current: 3500), snap: true);
    scene.spread(true);
    await tester.pumpAndSettle();
    final rows = _Rows(scene.songs);
    final step = scene.metrics.playedRow + UpNextMetrics.gap;
    scene
      ..songs = rows
      ..scrolled = () => -(3000 * step + 8);
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    scene
      ..paintBack(canvas)
      ..paintFront(canvas);
    recorder.endRecording().dispose();
    expect(rows.seen, containsAll([500, 501]));
    expect(rows.reads, lessThan(100));
  });

  testWidgets('targets follow the timer and Autoplay without losing identity', (
    tester,
  ) async {
    final scene = await _scene(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final timed = DateTime.now().add(const Duration(seconds: 450));
    Future<void> show(UpNextView view) async {
      scene.show(view, snap: true);
      await tester.pumpWidget(_targets(scene, scroll));
      var y = 0.0;
      for (final slot in scene.slots) {
        final name = slot.song?.item.title ?? slot.kind.name;
        final box = tester.getRect(find.byKey(ValueKey(name)));
        expect(box.top, closeTo(y, .01));
        expect(box.height, closeTo(slot.extent, .01));
        y += slot.extent;
      }
    }

    await show(_queue(16, similarFrom: 14));
    final before = scene.upcoming;
    final song = find.byKey(const ValueKey('Song 13'));
    final autoplay = find.byKey(const ValueKey('autoplay'));
    final timer = find.byKey(const ValueKey('timer'));
    final row = tester.element(song);
    final control = tester.element(autoplay);
    await show(_queue(16, sleepAt: timed, similarFrom: 13));
    expect(tester.element(song), same(row));
    expect(tester.element(autoplay), same(control));
    expect(timer, findsOne);
    expect(scene.hasSuggestions, isTrue);
    await show(_queue(14));
    expect(tester.element(song), same(row));
    expect(tester.element(autoplay), same(control));
    expect(timer, findsNothing);
    expect(scene.hasSuggestions, isFalse);
    expect(before, hasLength(5));
    expect(scene.upcoming, hasLength(3));
    await show(_queue(11));
    expect(song, findsNothing);
    expect(find.byKey(const ValueKey('empty')), findsOne);
  });
}
