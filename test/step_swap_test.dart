import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/rendering.dart' show ClipRectLayer, OpacityLayer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';

enum _Look { phone, reducedMotion, mornye, tablet, tv }

/// Pumps [build] for [look] and returns the value it is built from.
Future<ValueNotifier<int>> _pump(
  WidgetTester tester,
  Widget Function(int value) build, {
  _Look look = _Look.phone,
  TextDirection direction = TextDirection.ltr,
  bool onScreen = true,
}) async {
  tester.view.devicePixelRatio = 2.75;
  tester.view.physicalSize = look == _Look.tablet || look == _Look.tv
      ? const Size(4000, 2400)
      : const Size(1080, 2340);
  addTearDown(tester.view.reset);
  if (look == _Look.tv) {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
  }
  final value = ValueNotifier(0);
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
          child: Directionality(
            textDirection: direction,
            child: TickerMode(
              enabled: onScreen,
              child: Scaffold(
                body: Center(
                  child: ValueListenableBuilder(
                    valueListenable: value,
                    builder: (context, value, _) => build(value),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 30 && tester.binding.transientCallbackCount > 0; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  return value;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 80 && tester.binding.transientCallbackCount > 0; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

const _words = ['First', 'Second', 'Third'];

Widget _line(int value, {int step = 1, bool clip = false}) => SizedBox(
  width: 200,
  child: StepSwap(
    value: value,
    step: step,
    axis: Axis.horizontal,
    clip: clip,
    child: Text(_words[value]),
  ),
);

List<({double along, double alpha})>? _motion(WidgetTester tester) =>
    StepSwap.debugMotionOf(tester.renderObject(find.byType(StepSwap)));

MediaItem _song(String id) => MediaItem(id: id, title: id);

void main() {
  group('StepSwap', () {
    testWidgets('a phone steps the new line in from the end and rests', (
      tester,
    ) async {
      final value = await _pump(tester, _line);
      final rest = tester.getTopLeft(find.text('First'));
      expect(_motion(tester), isNull);

      value.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      final motion = _motion(tester)!;
      expect(motion.first.along, lessThan(0));
      expect(motion.last.along, greaterThan(0));
      expect(tester.getTopLeft(find.text('Second')).dx, greaterThan(rest.dx));

      await _settle(tester);
      expect(find.text('First'), findsNothing);
      expect(tester.getTopLeft(find.text('Second')), rest);
      expect(_motion(tester), isNull);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a step of -1 and a right-to-left line run the other way', (
      tester,
    ) async {
      for (final (step, direction, fromRight) in [
        (-1, TextDirection.ltr, false),
        (1, TextDirection.rtl, false),
      ]) {
        final value = await _pump(
          tester,
          (value) => _line(value, step: step),
          direction: direction,
        );
        final rest = tester.getTopLeft(find.text('First'));
        value.value = 1;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        final at = tester.getTopLeft(find.text('Second')).dx;
        expect(at > rest.dx, fromRight, reason: '$step $direction');
        await _settle(tester);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the box takes the new size at once and reads it once', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final value = await _pump(
        tester,
        (value) => StepSwap(
          value: value,
          child: SizedBox(
            width: 100,
            height: value == 0 ? 40 : 20,
            child: Text(_words[value]),
          ),
        ),
      );
      value.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(find.text('First'), findsOneWidget);
      expect(tester.getSize(find.byType(StepSwap)), const Size(100, 20));
      expect(find.semantics.byLabel('First'), findsNothing);
      expect(find.semantics.byLabel('Second'), findsOneWidget);
      await _settle(tester);
      semantics.dispose();
    });

    testWidgets('a cold label keeps its first visible step at 120 Hz', (
      tester,
    ) async {
      final value = await _pump(tester, _line);
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      value.value = 1;
      await tester.pump();
      await tester.pump(const Duration(microseconds: 8333));
      final first = _motion(tester)!.first;
      expect(first.alpha, inExclusiveRange(0, 1));
      await _settle(tester);

      value.value = 2;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 72));
      final late = _motion(tester)!.first;
      expect(late.alpha, closeTo(first.alpha, .001));
      expect(late.along, closeTo(first.along, .001));
      await _settle(tester);
      expect(find.text('Third'), findsOneWidget);
      expect(_motion(tester), isNull);
    });

    testWidgets('a transparent replacement cannot take the old button tap', (
      tester,
    ) async {
      final pressed = <int>[];
      final value = await _pump(
        tester,
        (i) => StepSwap(
          value: i,
          step: 0,
          child: TextButton(
            onPressed: () => pressed.add(i),
            child: Text(_words[i]),
          ),
        ),
      );
      final spot = tester.getCenter(find.text('First'));
      value.value = 1;
      await tester.pump();
      expect(_motion(tester)!.last.alpha, 0);
      await tester.tapAt(spot);
      expect(pressed, isEmpty);
      await _settle(tester);
      await tester.tapAt(spot);
      expect(pressed, [1]);
    });

    testWidgets('a held button loses its action when the sheet steps on', (
      tester,
    ) async {
      final pressed = <int>[];
      final value = await _pump(
        tester,
        (i) => StepSwap(
          value: i,
          step: 0,
          child: TextButton(
            onPressed: () => pressed.add(i),
            child: Text(_words[i]),
          ),
        ),
      );
      final tap = await tester.startGesture(
        tester.getCenter(find.text('First')),
      );
      value.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tap.up();
      expect(pressed, isEmpty);
      await _settle(tester);
      await tester.tap(find.text('Second'));
      expect(pressed, [1]);
    });

    testWidgets('an outgoing button stops taking keyboard actions', (
      tester,
    ) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      final value = await _pump(
        tester,
        (i) => StepSwap(
          value: i,
          step: 0,
          child: TextButton(
            focusNode: i == 0 ? node : null,
            onPressed: () {},
            child: Text(_words[i]),
          ),
        ),
      );
      node.requestFocus();
      await tester.pump();
      expect(node.hasFocus, isTrue);
      value.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('First'), findsOneWidget);
      expect(node.canRequestFocus, isFalse);
      expect(node.hasFocus, isFalse);
      await _settle(tester);
    });

    testWidgets(
      'a second tap before the new label arrives keeps the visible line',
      (tester) async {
        final value = await _pump(tester, _line);
        value.value = 1;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        final before = _motion(tester)!;
        expect(before.last.alpha, 0);
        value.value = 2;
        await tester.pump();
        expect(find.text('Second'), findsNothing);
        expect(_motion(tester)!.first, before.first);
        await _settle(tester);
        expect(find.text('Third'), findsOneWidget);
      },
    );

    testWidgets('a change mid-step goes on from where the lines stand', (
      tester,
    ) async {
      final value = await _pump(tester, _line);
      value.value = 1;
      await tester.pump();
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final before = _motion(tester)!.last;
      expect(before.alpha, greaterThan(.02));

      value.value = 2;
      await tester.pump();
      final after = _motion(tester)!;
      // The second line now leaves from its spot, and the third comes in.
      expect(after, hasLength(greaterThanOrEqualTo(2)));
      expect(after[after.length - 2].along, closeTo(before.along, 0.01));
      expect(after[after.length - 2].alpha, closeTo(before.alpha, 0.01));
      expect(after.last.alpha, 0);

      await _settle(tester);
      expect(find.text('Third'), findsOneWidget);
      expect(find.text('Second'), findsNothing);
      expect(find.text('First'), findsNothing);
    });

    for (final step in [-1, 0, 1]) {
      testWidgets('a returning line reverses in place from step $step', (
        tester,
      ) async {
        final value = await _pump(
          tester,
          (i) => _line(i, step: i == 0 ? -step : step, clip: true),
          direction: step < 0 ? TextDirection.rtl : TextDirection.ltr,
        );
        value.value = 1;
        await tester.pump();
        const frame = Duration(microseconds: 8333);
        for (var i = 0; i < 5; i++) {
          await tester.pump(frame);
        }
        final before = _motion(tester)!.first;
        final at = tester.getTopLeft(find.text('First'));
        expect(before.alpha, inExclusiveRange(.02, 1));
        value.value = 0;
        await tester.pump();
        expect(find.text('First'), findsOneWidget);
        expect(tester.getTopLeft(find.text('First')), at);
        expect(_motion(tester)!.last, before);
        await tester.pump(frame);
        final returning = _motion(tester)!.last;
        expect(returning.alpha, greaterThan(before.alpha));
        if (step != 0) {
          expect(returning.along.abs(), lessThan(before.along.abs()));
        }
        await _settle(tester);
        expect(find.text('First'), findsOneWidget);
        expect(find.text('Second'), findsNothing);
        expect(_motion(tester), isNull);
      });
    }

    testWidgets('rapid changes keep the clearest outgoing line', (
      tester,
    ) async {
      final value = await _pump(
        tester,
        (i) => StepSwap(value: i, child: Text('Song $i')),
      );
      for (final i in [1, 2]) {
        value.value = i;
        await tester.pump();
        for (var j = 0; j < 4; j++) {
          await tester.pump(const Duration(microseconds: 8333));
        }
      }
      final before = _motion(tester)!;
      expect(before.length, 3);
      expect(before.first.alpha, greaterThan(before[1].alpha));
      expect(before[1].alpha, greaterThan(.02));
      value.value = 3;
      await tester.pump();
      expect(find.text('Song 0'), findsOneWidget);
      expect(_motion(tester)!.first, before.first);
      expect(_motion(tester)!, hasLength(3));
      await _settle(tester);
      expect(find.text('Song 3'), findsOneWidget);
      expect(find.byType(Text), findsOneWidget);
    });

    for (final step in [0, 1]) {
      testWidgets('short steps keep a label in sight (step $step)', (
        tester,
      ) async {
        final value = await _pump(
          tester,
          (i) => StepSwap(value: i, step: step, child: Text('Song $i')),
        );
        var dimmest = 1.0;
        for (var i = 1; i <= 8; i++) {
          value.value = i;
          await tester.pump();
          for (var frame = 0; frame < 4; frame++) {
            await tester.pump(const Duration(microseconds: 8333));
            final lines = _motion(tester)!;
            final peak = lines
                .map((line) => line.alpha)
                .reduce((a, b) => a > b ? a : b);
            if (peak < dimmest) dimmest = peak;
          }
        }
        expect(dimmest, greaterThan(.05));
        await _settle(tester);
        expect(find.text('Song 8'), findsOneWidget);
      });
    }

    testWidgets('an immediate return updates the original state once', (
      tester,
    ) async {
      final value = await _pump(
        tester,
        (i) => StepSwap(
          value: i.isEven,
          child: _Probe(label: _words[i]),
        ),
      );
      final first = tester.state(find.byType(_Probe));
      value.value = 1;
      await tester.pump();
      value.value = 2;
      await tester.pump();
      expect(find.byType(_Probe), findsOneWidget);
      expect(tester.state(find.byType(_Probe)), same(first));
      expect(find.text('Third'), findsOneWidget);
      expect(_motion(tester), isNull);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a returning button is tappable but drops the old press', (
      tester,
    ) async {
      final pressed = <int>[];
      final value = await _pump(
        tester,
        (i) => StepSwap(
          value: i,
          step: 0,
          child: TextButton(
            onPressed: () => pressed.add(i),
            child: Text(_words[i]),
          ),
        ),
      );
      final spot = tester.getCenter(find.text('First'));
      final held = await tester.startGesture(spot);
      value.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      value.value = 0;
      await tester.pump();
      await held.up();
      expect(pressed, isEmpty);
      await tester.tapAt(spot);
      expect(pressed, [0]);
      await _settle(tester);
    });

    testWidgets('the new line keeps its state from the first frame to rest', (
      tester,
    ) async {
      final value = await _pump(
        tester,
        (value) => StepSwap(
          value: value,
          child: _Probe(label: _words[value]),
        ),
      );
      value.value = 1;
      await tester.pump();
      final probe = find.byWidgetPredicate(
        (widget) => widget is _Probe && widget.label == 'Second',
      );
      final state = tester.state(probe);
      await _settle(tester);
      expect(tester.state(probe), same(state));
    });

    testWidgets('a rebuild with the same value updates in place', (
      tester,
    ) async {
      var label = 'First';
      final value = await _pump(
        tester,
        (value) => StepSwap(value: 0, child: Text(label)),
      );
      label = 'Renamed';
      value.value = 1;
      await tester.pump();
      expect(find.text('Renamed'), findsOneWidget);
      expect(find.text('First'), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a clipped line cuts at its sides only while it steps', (
      tester,
    ) async {
      int clips() => tester.layers.whereType<ClipRectLayer>().length;
      final value = await _pump(tester, (value) => _line(value, clip: true));
      final resting = clips();
      value.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(clips(), resting + 1);
      await _settle(tester);
      expect(clips(), resting);
    });

    testWidgets('removing a moving line releases its opacity layers', (
      tester,
    ) async {
      final value = await _pump(tester, _line);
      final resting = tester.layers.whereType<OpacityLayer>().toSet();
      value.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      final moving = tester.layers
          .whereType<OpacityLayer>()
          .where((layer) => !resting.contains(layer))
          .toList();
      expect(moving, isNotEmpty);
      await tester.pumpWidget(const SizedBox());
      for (final layer in moving) {
        expect(layer.debugDisposed, isTrue);
      }
    });

    testWidgets('a Material tablet steps as a phone does', (tester) async {
      final value = await _pump(tester, _line, look: _Look.tablet);
      value.value = 1;
      await tester.pump();
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      await _settle(tester);
      expect(find.text('First'), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    for (final look in [_Look.reducedMotion, _Look.mornye, _Look.tv]) {
      testWidgets('${look.name} shows the new line at once', (tester) async {
        final value = await _pump(tester, _line, look: look);
        value.value = 1;
        await tester.pump();
        expect(find.text('First'), findsNothing);
        expect(find.text('Second'), findsOneWidget);
        expect(tester.binding.transientCallbackCount, 0);
      });
    }

    testWidgets('a low budget never keeps outgoing track labels alive', (
      tester,
    ) async {
      final value = await _pump(
        tester,
        (n) => MaterialMotionScope(
          tier: MaterialMotionTier.low,
          child: _line(n, clip: true),
        ),
      );
      for (final index in [1, 2, 1, 0]) {
        value.value = index;
        await tester.pump();
        expect(find.byType(Text), findsOneWidget);
        expect(find.text(_words[index]), findsOneWidget);
        expect(_motion(tester), isNull);
        expect(tester.binding.transientCallbackCount, 0);
      }
    });

    for (final stop in ['reduced motion', 'off screen', 'low budget']) {
      testWidgets('a step interrupted by $stop drops the old line at once', (
        tester,
      ) async {
        final interrupted = ValueNotifier(false);
        addTearDown(interrupted.dispose);
        final value = await _pump(
          tester,
          (value) => ValueListenableBuilder(
            valueListenable: interrupted,
            builder: (context, stopped, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: stopped && stop == 'reduced motion',
              ),
              child: TickerMode(
                enabled: !(stopped && stop == 'off screen'),
                child: MaterialMotionScope(
                  tier: stopped && stop == 'low budget'
                      ? MaterialMotionTier.low
                      : MaterialMotionTier.mid,
                  child: child!,
                ),
              ),
            ),
            child: _line(value, clip: true),
          ),
        );
        value.value = 1;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 48));
        expect(_motion(tester), isNotNull);
        interrupted.value = true;
        await tester.pump();
        expect(_motion(tester), isNull);
        expect(find.text('First'), findsNothing);
        expect(find.text('Second'), findsOneWidget);
        interrupted.value = false;
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
      });
    }

    testWidgets('a line off screen changes at once', (tester) async {
      final value = await _pump(tester, _line, onScreen: false);
      value.value = 1;
      await tester.pump();
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
    });
  });

  group('PlayerTrackPlace', () {
    final queue = [_song('a'), _song('b'), _song('c'), _song('d')];
    int step(List<MediaItem> from, int i, List<MediaItem> to, int j) =>
        PlayerTrackPlace.stepBetween(
          PlayerTrackPlace(from, i),
          PlayerTrackPlace(to, j),
        );

    test('reads the order of one queue', () {
      expect(step(queue, 0, queue, 1), 1);
      expect(step(queue, 2, queue, 1), -1);
      expect(step(queue, 0, queue, 2), 1);
      expect(step(queue, 1, queue, 1), 0);
      // Repeat all runs on from the end to the start, and back.
      expect(step(queue, 3, queue, 0), 1);
      expect(step(queue, 0, queue, 3), -1);
      // An equal copy counts as the same queue.
      expect(step(queue, 0, [...queue], 1), 1);
    });

    test('cannot tell a wrap from Previous with two songs', () {
      final two = [_song('a'), _song('b')];
      expect(step(two, 0, two, 1), 1);
      expect(step(two, 1, two, 0), 0);
    });

    test('a changed queue tells only by a neighbour', () {
      // Songs added after the last, as Autoplay does.
      expect(step(queue, 3, [...queue, _song('e')], 4), 1);
      expect(step([_song('x')], 0, [_song('x'), _song('y')], 1), 1);
      expect(step([_song('y')], 0, [_song('x'), _song('y')], 0), -1);
      expect(step(queue, 0, [_song('p'), _song('q')], 0), 0);
    });

    test('no place or no index is no step', () {
      expect(PlayerTrackPlace.stepBetween(null, PlayerTrackPlace(queue, 1)), 0);
      expect(step(queue, -1, queue, 1), 0);
      expect(step(const [], 0, queue, 1), 0);
    });
  });

  group('PlayerTrackCrossfade with a place', () {
    final queue = [_song('a'), _song('b'), _song('c')];
    Widget lines(int index) => SizedBox(
      width: 200,
      child: PlayerTrackCrossfade(
        trackKey: queue[index].id,
        place: PlayerTrackPlace(queue, index),
        child: Text(queue[index].id),
      ),
    );

    testWidgets('a phone steps the next song in from the end', (tester) async {
      final index = await _pump(tester, lines);
      expect(find.byType(StepSwap), findsOneWidget);
      final rest = tester.getTopLeft(find.text('a'));
      index.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(tester.getTopLeft(find.text('b')).dx, greaterThan(rest.dx));
      await _settle(tester);

      index.value = 0;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(tester.getTopLeft(find.text('a')).dx, lessThan(rest.dx));
      await _settle(tester);
    });

    testWidgets('Mornye keeps the fade', (tester) async {
      final index = await _pump(tester, lines, look: _Look.mornye);
      final rest = tester.getTopLeft(find.text('a'));
      index.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(StepSwap), findsNothing);
      expect(tester.getTopLeft(find.text('a')), rest);
      expect(tester.getTopLeft(find.text('b')), rest);
      await _settle(tester);
      expect(find.text('a'), findsNothing);
      expect(find.text('b'), findsOneWidget);
    });

    testWidgets('QueuedTrackCrossfade reads the queue and the index', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playQueueProvider.overrideWith((ref) => Stream.value(queue)),
            currentQueueIndexProvider.overrideWithValue(1),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const QueuedTrackCrossfade(
              trackKey: 'b',
              clip: true,
              child: Text('b'),
            ),
          ),
        ),
      );
      await tester.pump();
      final crossfade = tester.widget<PlayerTrackCrossfade>(
        find.byType(PlayerTrackCrossfade),
      );
      expect(crossfade.place?.index, 1);
      expect(crossfade.place?.queue.map((song) => song.id), ['a', 'b', 'c']);
      expect(crossfade.clip, isTrue);
    });
  });
}

class _Probe extends StatefulWidget {
  const _Probe({required this.label});

  final String label;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  Widget build(BuildContext context) => Text(widget.label);
}
