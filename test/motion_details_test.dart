import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show queueAddedByHand;
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/animation_utils.dart' show SelectionCheckSwap;
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/motion/arriving_row.dart';
import 'package:mornye/widgets/motion/fold_away.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/leaving_rows.dart';
import 'package:mornye/widgets/motion/queue_added_nudge.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/motion/turn_on_change.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

import 'support/painted_objects.dart';

enum _Look { phone, reducedMotion, mornye, tablet, tv }

class _RowKey {
  static int hashes = 0;
  static int comparisons = 0;

  @override
  int get hashCode {
    hashes++;
    return identityHashCode(this);
  }

  @override
  bool operator ==(Object other) {
    comparisons++;
    return identical(this, other);
  }
}

/// Pumps [build] for [look], then flips its flag and returns the flag.
Future<ValueNotifier<bool>> _pump(
  WidgetTester tester,
  Widget Function(bool on) build, {
  _Look look = _Look.phone,
  bool from = false,
}) async {
  tester.view.devicePixelRatio = 2.75;
  // 1455 by 873 points for a tablet or a TV; a phone is 393 by 851.
  tester.view.physicalSize = look == _Look.tablet || look == _Look.tv
      ? const Size(4000, 2400)
      : const Size(1080, 2340);
  addTearDown(tester.view.reset);
  if (look == _Look.tv) {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
  }
  final flag = ValueNotifier(from);
  await tester.pumpWidget(
    MaterialApp(
      theme: look == _Look.mornye
          ? MornyeTheme.build(Brightness.dark)
          : AppTheme.dark(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: look == _Look.reducedMotion),
          child: Scaffold(
            body: Center(
              child: ValueListenableBuilder(
                valueListenable: flag,
                builder: (context, on, _) => build(on),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  // Lets the theme settle, so only the detail is left to tick.
  for (var i = 0; i < 30 && tester.binding.transientCallbackCount > 0; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  return flag;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 80 && tester.binding.transientCallbackCount > 0; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Widget _playGlyph(bool on) =>
    GlyphSwap(value: on, child: Icon(on ? Icons.pause : Icons.play_arrow));

void main() {
  group('GlyphSwap', () {
    testWidgets('a phone shows both glyphs while one swaps for the other', (
      tester,
    ) async {
      final flag = await _pump(tester, _playGlyph);
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.byType(Icon), findsOneWidget);

      flag.value = true;
      await tester.pump();
      // The old glyph is still whole on the first frame.
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
      expect(find.byIcon(Icons.pause), findsOneWidget);
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      await _settle(tester);
      expect(find.byIcon(Icons.play_arrow), findsNothing);
      expect(find.byIcon(Icons.pause), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(GlyphSwap),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a rebuild with the same value does not swap', (tester) async {
      final flag = await _pump(tester, _playGlyph);
      flag.value = false;
      flag.notifyListeners();
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} swaps at once', (tester) async {
        final flag = await _pump(tester, _playGlyph, look: look);
        flag.value = true;
        await tester.pump();
        expect(find.byIcon(Icons.play_arrow), findsNothing);
        expect(find.byIcon(Icons.pause), findsOneWidget);
        expect(tester.binding.transientCallbackCount, 0);
      });
    }
  });

  group('RollingCountText', () {
    test('rolls only the characters that changed', () {
      final step = RollingCountText.changes('26 songs', '27 songs')!;
      expect(step, hasLength(1));
      expect(step.single.from, const TextRange(start: 1, end: 2));
      expect(step.single.to, const TextRange(start: 1, end: 2));

      // A number that gains or loses a digit changes the line whole.
      expect(RollingCountText.changes('99 songs', '100 songs'), isNull);
      expect(RollingCountText.changes('10 selected', '9 selected'), isNull);
      expect(RollingCountText.changes('999 songs', '1,000 songs'), isNull);
      // Every number keeps its digits, or none rolls.
      expect(RollingCountText.changes('3 of 9', '4 of 10'), isNull);

      final grouped = RollingCountText.changes('1,210 songs', '1,209 songs')!;
      expect(grouped.single.to, const TextRange(start: 3, end: 5));

      expect(RollingCountText.changes('26 songs', '26 songs'), isNull);
      expect(RollingCountText.changes('Songs', 'Albums'), isNull);
      expect(RollingCountText.changes('2 of 3', '4'), isNull);
    });

    Widget count(bool on) => RollingCountText(on ? '27 songs' : '26 songs');

    testWidgets('a phone rolls a new count and rests as plain text', (
      tester,
    ) async {
      final flag = await _pump(tester, count);
      final rest = tester.getRect(find.text('26 songs'));
      flag.value = true;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      // The line takes its new text at once; only paint moves.
      expect(tester.getRect(find.text('27 songs')).topLeft, rest.topLeft);
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(
        tester.renderObject(find.text('27 songs')).parent.runtimeType,
        isNot(
          predicate<Type>((type) => type.toString() == '_RenderRollingDigits'),
        ),
      );
    });

    testWidgets('the rolling columns keep their clip until layout changes', (
      tester,
    ) async {
      final flag = await _pump(
        tester,
        (on) => RollingCountText(on ? '12 of 37' : '11 of 38'),
      );
      Path clip() {
        late Path path;
        expect(
          tester.renderObject(find.byType(RollingCountText)),
          paints..everything((method, arguments) {
            if (method == #clipPath) path = arguments.first as Path;
            return true;
          }),
        );
        return path;
      }

      flag.value = true;
      await tester.pump();
      final first = clip();
      await tester.pump(const Duration(milliseconds: 16));
      expect(clip(), same(first));
      // A new count while rolling lays out its own changed columns.
      flag.value = false;
      await tester.pump();
      expect(clip(), isNot(same(first)));
      await _settle(tester);
      expect(find.text('11 of 38'), findsOneWidget);
    });

    testWidgets('the rolling digits leave what is around them painted', (
      tester,
    ) async {
      final flag = await _pump(
        tester,
        (on) => Row(children: [const Text('Beside'), count(on)]),
      );
      flag.value = true;
      await tester.pump();
      final painted = await paintedObjects(
        () => tester.pump(const Duration(milliseconds: 32)),
      );
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      expect(
        painted,
        isNot(contains(tester.renderObject(find.text('Beside')))),
      );
      await _settle(tester);
    });

    testWidgets('a count changed off screen is current on return', (
      tester,
    ) async {
      final shown = ValueNotifier(false);
      addTearDown(shown.dispose);
      final flag = await _pump(
        tester,
        (on) => ValueListenableBuilder(
          valueListenable: shown,
          builder: (_, enabled, child) =>
              TickerMode(enabled: enabled, child: child!),
          child: count(on),
        ),
      );
      flag.value = true;
      await tester.pump();
      shown.value = true;
      await tester.pump();
      expect(find.text('27 songs'), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a count that gains a digit changes in place, never drawn '
        'twice', (tester) async {
      final flag = await _pump(
        tester,
        (on) => RollingCountText(on ? '10 selected' : '9 selected'),
      );
      flag.value = true;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.text('10 selected'), findsOneWidget);
      expect(
        tester.renderObject(find.text('10 selected')).parent.runtimeType,
        isNot(
          predicate<Type>((type) => type.toString() == '_RenderRollingDigits'),
        ),
      );
      flag.value = false;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.text('9 selected'), findsOneWidget);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} changes the count in place', (tester) async {
        final flag = await _pump(tester, count, look: look);
        flag.value = true;
        await tester.pump();
        expect(find.text('27 songs'), findsOneWidget);
        expect(tester.binding.transientCallbackCount, 0);
      });
    }

    testWidgets('a centred label, as under a selection action, rolls and '
        'stays centred', (tester) async {
      final flag = await _pump(
        tester,
        (on) => SizedBox(
          width: 120,
          child: RollingCountText(
            on ? 'Delete 4' : 'Delete 3',
            textAlign: TextAlign.center,
          ),
        ),
      );
      flag.value = true;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      final line = tester.renderObject<RenderParagraph>(find.text('Delete 4'));
      expect(line.textAlign, TextAlign.center);
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('TurnOnChange', () {
    Widget mode(bool on) => TurnOnChange(
      value: on,
      when: (_, to) => to == true,
      child: const Icon(Icons.repeat),
    );

    testWidgets('a phone turns the glyph when the mode turns on only', (
      tester,
    ) async {
      final flag = await _pump(tester, mode);
      flag.value = true;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      flag.value = false;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} does not turn', (tester) async {
        final flag = await _pump(tester, mode, look: look);
        flag.value = true;
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
      });
    }
  });

  group('ArrivingRow', () {
    const row = ValueKey('row');
    Widget list(bool on) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(key: ValueKey('before'), height: 64, width: 100),
        if (on)
          const ArrivingRow(
            arrived: true,
            child: SizedBox(key: row, height: 64, width: 100),
          ),
        const SizedBox(key: ValueKey('after'), height: 64, width: 100),
      ],
    );

    /// The room between the rows around the new one.
    double room(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(const ValueKey('after'))).dy -
        tester.getBottomLeft(find.byKey(const ValueKey('before'))).dy;

    testWidgets('a phone opens the new row from nothing, so the row after '
        'it slides down, and rests as the row', (tester) async {
      final flag = await _pump(tester, list);
      expect(room(tester), 0);
      flag.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      expect(room(tester), inExclusiveRange(1, 63));
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
      expect(room(tester), 64);
      expect(find.byType(SizeTransition), findsNothing);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} shows the row at once', (tester) async {
        final flag = await _pump(tester, list, look: look);
        flag.value = true;
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        expect(room(tester), 64);
      });
    }
  });

  group('LeavingRows', () {
    Widget list(bool removed) => _LeavingList(removed: removed);
    double room(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(const ValueKey('row c'))).dy -
        tester.getBottomLeft(find.byKey(const ValueKey('row a'))).dy;

    test('a selection rebuild reuses the playlist snapshot', () {
      final rows = LeavingRows<_RowKey>();
      final keys = List<_RowKey>.unmodifiable(
        List.generate(1000, (_) => _RowKey()),
      );
      List<_RowKey> update() =>
          rows.slots(keys, animate: true, immutable: true);
      update();
      LeavingRow.live(rows, keys.last, const SizedBox(), slot: 999);
      _RowKey.hashes = 0;
      final result = update();
      expect(_RowKey.hashes, 0);
      expect(result, same(keys));
    });

    testWidgets('snapshot changes keep only rows still closing in place', (
      tester,
    ) async {
      final rows = LeavingRows<String>();
      List<String> update(List<String> keys, {bool animate = true}) =>
          rows.slots(keys, animate: animate, immutable: true);
      const original = ['a', 'b', 'c'];
      const reordered = ['c', 'b', 'a'];
      const removed = ['c', 'a'];
      const added = ['c', 'a', 'd'];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              for (final key in update(original))
                LeavingRow.live(rows, key, const SizedBox(height: 48)),
            ],
          ),
        ),
      );
      expect(update(reordered), same(reordered));
      expect(update(removed), reordered);
      expect(update(removed), reordered);
      expect(rows.isLeaving('b'), isTrue);
      // The next removal starts before the first animation has finished.
      const last = ['a'];
      expect(update(last), reordered);
      expect(rows.liveIndex(2), 0);
      rows.gone('c');
      final closing = update(last);
      expect(closing, ['b', 'a']);
      expect(rows.liveIndex(0), isNull);
      expect(rows.liveIndex(1), 0);
      expect(rows.slotOf(closing, const ValueKey('a')), 1);
      expect(update(last, animate: false), same(last));
      expect(rows.isLeaving('b'), isFalse);
      expect(update(added), same(added));
      expect(update(added), same(added));
    });

    testWidgets('one pass closes a group near the end of a long playlist', (
      tester,
    ) async {
      final rows = LeavingRows<_RowKey>();
      final keys = List.generate(3000, (_) => _RowKey());
      rows.slots(keys, animate: true);
      final visible = keys.sublist(2986);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              for (var i = 2986; i < keys.length; i++)
                LeavingRow.live(
                  rows,
                  keys[i],
                  const SizedBox(height: 20),
                  slot: i,
                ),
            ],
          ),
        ),
      );
      // Offscreen removals vanish at once. The twelve rows on screen
      // stay between their neighbours until their animations finish.
      final remaining = [...keys.getRange(100, 2987), keys.last];
      _RowKey.comparisons = 0;
      final closing = rows.slots(remaining, animate: true);
      final before = _RowKey.comparisons;
      for (final (i, key) in visible.indexed) {
        expect(rows.slotOf(closing, ValueKey(key)), 2886 + i);
      }
      final moved = _RowKey.comparisons - before;
      expect(rows.liveIndex(2886), 2886);
      expect(rows.liveIndex(2899), 2887);
      expect(rows.liveIndex(2890), isNull);
      for (final key in visible.getRange(1, 13)) {
        expect(rows.isLeaving(key), isTrue);
        rows.gone(key);
      }
      final settled = rows.slots(remaining, animate: true);
      expect(rows.liveIndex(2887), 2887);
      expect(moved, lessThan(keys.length));
      expect(_RowKey.comparisons, lessThan(keys.length * 2));
      expect(closing, keys.skip(100));
      expect(settled, same(remaining));
    });

    test('a mutable list still discards removed rows', () {
      final rows = LeavingRows<String>();
      final keys = ['a', 'b'];
      rows.slots(keys, animate: false);
      LeavingRow.live(rows, 'b', const SizedBox());
      expect(rows.leavingRow('b'), isNotNull);
      keys.removeLast();
      rows.slots(keys, animate: false);
      expect(rows.leavingRow('b'), isNull);
    });

    testWidgets('scrolling a long playlist releases offscreen row content', (
      tester,
    ) async {
      final rows = LeavingRows<int>();
      final keys = rows.slots(List.generate(1000, (i) => i), animate: true);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ListView.builder(
            controller: controller,
            itemExtent: 60,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            itemCount: keys.length,
            itemBuilder: (_, i) =>
                LeavingRow.live(rows, keys[i], Text('Track $i')),
          ),
        ),
      );
      int retained() =>
          keys.where((key) => rows.leavingRow(key) != null).length;
      final visible = retained();
      expect(visible, inInclusiveRange(1, 11));
      for (var i = 1; i <= 10; i++) {
        controller.jumpTo(60.0 * 50 * i);
        await tester.pump();
      }
      expect(find.text('Track 500'), findsOneWidget);
      expect(retained(), visible);
      expect(rows.leavingRow(0), isNull);
      expect(rows.leavingRow(500), isNotNull);
    });

    test('a deep selection reuses each visible row position', () {
      final rows = LeavingRows<_RowKey>();
      final keys = List.generate(1000, (_) => _RowKey());
      final slots = rows.slots(keys, animate: true);
      for (var i = 990; i < keys.length; i++) {
        LeavingRow.live(rows, keys[i], const SizedBox(), slot: i);
      }
      _RowKey.comparisons = 0;
      for (var i = 990; i < keys.length; i++) {
        expect(rows.slotOf(slots, ValueKey(keys[i])), i);
      }
      expect(_RowKey.comparisons, lessThan(50));
      final reordered = rows.slots(keys.reversed.toList(), animate: true);
      _RowKey.hashes = 0;
      expect(rows.slotOf(reordered, ValueKey(keys.last)), 0);
      expect(_RowKey.hashes, lessThan(50));
      expect(rows.slotOf(reordered, ValueKey(_RowKey())), isNull);
    });

    testWidgets('a restored row stops closing and can leave again', (
      tester,
    ) async {
      final flag = await _pump(tester, list);
      flag.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      expect(room(tester), inExclusiveRange(1, 63));
      flag.value = false;
      await tester.pump();
      await _settle(tester);
      expect(room(tester), 64);
      flag.value = true;
      await tester.pump();
      await _settle(tester);
      expect(room(tester), 0);
      expect(find.byKey(const ValueKey('row b')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a phone closes a removed row where it stood, so the row '
        'after it slides up, then drops it', (tester) async {
      final flag = await _pump(tester, list, from: false);
      expect(room(tester), 64);
      flag.value = true;
      await tester.pump();
      // The gone row still stands, fading, and takes no touch.
      expect(find.byKey(const ValueKey('row b')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 48));
      expect(room(tester), inExclusiveRange(1, 63));
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.byKey(const ValueKey('row b')), findsNothing);
      expect(room(tester), 0);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} drops the row at once', (tester) async {
        final flag = await _pump(tester, list, look: look);
        flag.value = true;
        await tester.pump();
        expect(find.byKey(const ValueKey('row b')), findsNothing);
        expect(room(tester), 0);
        expect(tester.binding.transientCallbackCount, 0);
      });
    }
  });

  group('SelectionCheckSwap', () {
    Widget cell(bool selecting) => SizedBox.square(
      dimension: 120,
      child: Stack(
        children: [
          PositionedDirectional(
            top: 4,
            end: 4,
            child: SelectionCheckSwap(
              shown: selecting,
              size: 24,
              check: const SizedBox.square(
                key: ValueKey('check'),
                dimension: 24,
              ),
            ),
          ),
        ],
      ),
    );

    testWidgets('a phone pops a grid cell\'s check in with the mode and '
        'out again', (tester) async {
      final flag = await _pump(tester, cell);
      expect(find.byKey(const ValueKey('check')), findsNothing);
      flag.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      // As painted, through the pop's scale.
      final growing = tester.getRect(find.byKey(const ValueKey('check')));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await _settle(tester);
      expect(
        tester.getRect(find.byKey(const ValueKey('check'))).width,
        greaterThan(growing.width),
      );
      flag.value = false;
      await tester.pump();
      // Still shrinking away, not cut.
      expect(find.byKey(const ValueKey('check')), findsOneWidget);
      await _settle(tester);
      expect(find.byKey(const ValueKey('check')), findsNothing);
    });

    testWidgets('the pop is long enough to read as every cell gets its '
        'check, about 180 ms', (tester) async {
      final flag = await _pump(tester, cell);
      flag.value = true;
      await tester.pump();
      double width() =>
          tester.getRect(find.byKey(const ValueKey('check'))).width;
      await tester.pump(const Duration(milliseconds: 100));
      // A play glyph's pop is all but done by now; the check still grows.
      expect(width(), lessThan(24 * 0.97));
      await tester.pump(const Duration(milliseconds: 100));
      expect(width(), greaterThan(24 * 0.98));
      await _settle(tester);
      expect(width(), 24);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} shows the check at once', (tester) async {
        final flag = await _pump(tester, cell, look: look);
        flag.value = true;
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        expect(find.byKey(const ValueKey('check')), findsOneWidget);
      });
    }
  });

  group('FoldAway', () {
    var taps = 0;
    // A part over a row, as the Library's banner over its songs.
    Widget column(bool away) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FoldAway(
          shown: !away,
          child: away
              ? const SizedBox.shrink()
              : GestureDetector(
                  key: const ValueKey('part'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: const SizedBox(width: 300, height: 120),
                ),
        ),
        const SizedBox(key: ValueKey('row'), width: 300, height: 60),
      ],
    );

    double rowTop(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(const ValueKey('row'))).dy;

    testWidgets('a phone closes the room on the row clock and opens it '
        'again', (tester) async {
      taps = 0;
      final flag = await _pump(tester, column);
      final shown = rowTop(tester);
      expect(tester.getSize(find.byKey(const ValueKey('part'))).width, 300);
      flag.value = true;
      await tester.pump();
      // The part it showed stays while it goes, and takes no touches.
      expect(find.byKey(const ValueKey('part')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('part')), warnIfMissed: false);
      expect(taps, 0);
      final tops = <double>[];
      for (var t = 0; t < 350; t += 16) {
        await tester.pump(const Duration(milliseconds: 16));
        tops.add(rowTop(tester));
      }
      await _settle(tester);
      final away = rowTop(tester);
      // The column is centered: the row rises by half the part's height.
      expect(away, closeTo(shown - 60, 0.01));
      // It moves one way, already in the first frame but not all the way.
      expect(tops.first, lessThan(shown));
      expect(tops.first, greaterThan(away + 1));
      for (var i = 1; i < tops.length; i++) {
        expect(tops[i], lessThanOrEqualTo(tops[i - 1]));
      }
      expect(tester.binding.transientCallbackCount, 0);
      flag.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(rowTop(tester), inExclusiveRange(away, shown));
      await _settle(tester);
      expect(rowTop(tester), shown);
      await tester.tap(find.byKey(const ValueKey('part')));
      expect(taps, 1);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} closes it at once', (tester) async {
        final flag = await _pump(tester, column, look: look);
        final shown = rowTop(tester);
        flag.value = true;
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        expect(rowTop(tester), closeTo(shown - 60, 0.01));
        if (look != _Look.reducedMotion) {
          // Elsewhere the part is gone from the tree as before.
          expect(find.byKey(const ValueKey('part')), findsNothing);
        }
      });
    }
  });

  group('QueueAddedNudge', () {
    Widget cover(bool on) => const QueueAddedNudge(
      child: SizedBox(key: ValueKey('cover'), width: 48, height: 48),
    );

    testWidgets('a phone bumps the cover once for songs queued by hand', (
      tester,
    ) async {
      await _pump(tester, cover);
      final rest = tester.getRect(find.byKey(const ValueKey('cover')));
      queueAddedByHand.value++;
      await tester.pump();
      var largest = 0.0;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        largest = math.max(
          largest,
          tester.getRect(find.byKey(const ValueKey('cover'))).width,
        );
      }
      // The bar's badge bump: 15 percent at its height.
      expect(largest, greaterThan(rest.width * 1.1));
      expect(largest, lessThan(rest.width * 1.2));
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.getRect(find.byKey(const ValueKey('cover'))), rest);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} keeps the cover still', (tester) async {
        await _pump(tester, cover, look: look);
        queueAddedByHand.value++;
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
      });
    }
  });

  group('NowPlayingIndicator', () {
    tearDown(DecorativePhase.debugResetClock);

    Widget bars(bool on) => NowPlayingIndicator(playing: on);

    testWidgets('a phone settles the bars when paused and stops', (
      tester,
    ) async {
      final flag = await _pump(tester, bars, from: true);
      flag.value = false;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
      expect(DecorativePhase.debugClockRunning, isFalse);

      flag.value = true;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
      flag.value = false;
      await _settle(tester);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} holds the bars where they are', (tester) async {
        final flag = await _pump(tester, bars, look: look, from: true);
        flag.value = false;
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        expect(DecorativePhase.debugClockRunning, isFalse);
      });
    }
  });

  group('AppSearchField placeholder', () {
    // Long enough to wrap if the placeholder took more than one line.
    const long = 'Search every song, album and artist on this server';

    for (final compact in [false, true]) {
      testWidgets('a Material ${compact ? 'compact' : 'full'} field keeps the '
          'placeholder a TV field draws', (tester) async {
        Future<String> drawnOn(_Look look) async {
          await _pump(
            tester,
            (_) => SizedBox(
              width: 220,
              child: AppSearchField(
                controller: TextEditingController(),
                hintText: long,
                clearTooltip: 'Clear',
                onClear: () {},
                compact: compact,
              ),
            ),
            look: look,
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.text(long).last,
          );
          final style = paragraph.text.style!;
          return [
            style.fontFamily,
            style.fontSize,
            style.fontWeight,
            style.letterSpacing,
            style.height,
            style.color,
            paragraph.maxLines,
            paragraph.overflow,
            paragraph.size,
            tester.getSize(find.byType(AppSearchField)),
          ].join(' ');
        }

        final tv = await drawnOn(_Look.tv);
        debugAndroidTvOverride = null;
        expect(await drawnOn(_Look.phone), tv);
      });
    }

    for (final look in [_Look.phone, _Look.mornye, _Look.reducedMotion]) {
      final fades = look == _Look.phone;
      testWidgets(
        '${look.name} ${fades ? 'fades' : 'swaps'} a new placeholder',
        (tester) async {
          final flag = await _pump(
            tester,
            (on) => ProviderScope(
              child: SizedBox(
                width: 320,
                child: AppSearchField(
                  controller: TextEditingController(),
                  hintText: on ? 'Search library' : 'Search songs',
                  clearTooltip: 'Clear',
                  onClear: () {},
                ),
              ),
            ),
            look: look,
          );
          expect(tester.takeException(), isNull);
          flag.value = true;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 32));
          expect(
            find.text('Search songs'),
            fades ? findsOneWidget : findsNothing,
          );
          expect(find.text('Search library'), findsOneWidget);
          await _settle(tester);
          expect(find.text('Search songs'), findsNothing);
          expect(find.text('Search library'), findsOneWidget);
        },
      );
    }
  });

  group('a Material tablet or window', () {
    // The same details play at every Material size, each at its own scale.
    for (final (name, build) in <(String, Widget Function(bool))>[
      ('GlyphSwap', _playGlyph),
      ('RollingCountText', (on) => RollingCountText(on ? '27' : '26')),
      (
        'TurnOnChange',
        (on) => TurnOnChange(value: on, child: const Icon(Icons.repeat)),
      ),
    ]) {
      testWidgets('plays $name and rests', (tester) async {
        final flag = await _pump(tester, build, look: _Look.tablet);
        flag.value = true;
        await tester.pump();
        expect(tester.binding.transientCallbackCount, greaterThan(0));
        await _settle(tester);
        expect(tester.binding.transientCallbackCount, 0);
        expect(tester.binding.hasScheduledFrame, isFalse);
      });
    }

    testWidgets('settles the now playing bars', (tester) async {
      addTearDown(DecorativePhase.debugResetClock);
      final flag = await _pump(
        tester,
        (on) => NowPlayingIndicator(playing: on),
        look: _Look.tablet,
        from: true,
      );
      flag.value = false;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await _settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });
}

/// Three rows, the middle one [removed] on a flip, as a song taken out of a
/// playlist.
class _LeavingList extends StatefulWidget {
  const _LeavingList({required this.removed});

  final bool removed;

  @override
  State<_LeavingList> createState() => _LeavingListState();
}

class _LeavingListState extends State<_LeavingList> {
  final _rows = LeavingRows<String>();

  @override
  Widget build(BuildContext context) {
    final keys = ['a', if (!widget.removed) 'b', 'c'];
    final slots = _rows.slots(
      keys,
      animate:
          materialRefreshedLayout(context) &&
          !MediaQuery.disableAnimationsOf(context),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final key in slots)
          keys.contains(key)
              ? LeavingRow.live(
                  _rows,
                  key,
                  SizedBox(key: ValueKey('row $key'), height: 64, width: 100),
                )
              : LeavingRow.gone(
                  _rows,
                  key,
                  onGone: () => setState(() => _rows.gone(key)),
                ),
      ],
    );
  }
}
