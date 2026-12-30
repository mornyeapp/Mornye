import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/look_curve.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_look/look_art.dart';
import 'package:mornye/widgets/player_look/look_clock.dart';
import 'package:mornye/widgets/player_look/look_clock_painters.dart';
import 'package:mornye/widgets/player_look/look_curve_painter.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';
import 'package:mornye/widgets/progress_wave.dart';

const _song = MediaItem(
  id: 'one',
  title: 'Song one',
  duration: Duration(minutes: 3),
);
const _line = LookTimeline(line: LookLine.straight, size: Size(300, 40));

class _Remote extends Fake implements LookRemote {
  final seeks = <Duration>[];
  int toggles = 0;
  Future<void> Function()? onSeek;

  @override
  void toggle() => toggles++;

  @override
  Future<void> seek(Duration to) async {
    seeks.add(to);
    await onSeek?.call();
  }
}

class _Player {
  final remote = _Remote();
  final preview = PlaybackSeekPreview();
  final songs = StreamController<MediaItem>.broadcast(sync: true);
  final metadata = PlayerMetadataController();
  final view = ValueNotifier<Widget>(_line);
  late LookPlayback playback;

  Future<void> open(
    WidgetTester tester, {
    bool shared = true,
    bool playing = false,
  }) async {
    addTearDown(() async {
      await songs.close();
      view.dispose();
      preview.dispose();
      metadata.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => songs.stream,
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playbackPlayingProvider.overrideWith((ref) => playing),
          calmAnimationsProvider(
            MotionArea.player,
          ).overrideWith((ref) => false),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: LookPlaybackScope(
                metadata: metadata,
                seekPreview: shared ? preview : null,
                remote: remote,
                next: const [],
                child: Builder(
                  builder: (context) {
                    playback = LookPlayback.of(context);
                    return ValueListenableBuilder(
                      valueListenable: view,
                      builder: (_, child, _) => child,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    songs.add(_song);
    await tester.pump();
    await tester.pump();
    expect(playback.item?.id, _song.id);
  }

  Future<TestGesture> hold(WidgetTester tester) async {
    final at = tester.getCenter(find.byType(LookTimeline));
    final finger = await tester.startGesture(at);
    await finger.moveBy(const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      playback.seekPreview.value,
      greaterThan(const Duration(seconds: 90)),
    );
    return finger;
  }

  void showDisc() {
    view.value = SizedBox.square(
      dimension: 240,
      child: LookArtView(
        look: readyPlayerLooks.first,
        art: LookArt.disc,
        cover: AppTheme.dark().colorScheme,
      ),
    );
  }
}

void main() {
  Widget clockFace({LookFill fill = LookFill.song}) => SizedBox(
    width: 300,
    height: 82,
    child: LookClockView(
      clock: LookClock(fill: fill),
      size: const Size(300, 82),
      dye: const LookDye(200, .12),
      cover: (_) => const SizedBox.shrink(),
    ),
  );

  List<LookDigitsPainter> clocks(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<LookDigitsPainter>()
      .toList();

  testWidgets('only the live clock follows a moving song and its wave', (
    tester,
  ) async {
    final player = _Player();
    final clock = clockFace();
    player.view.value = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LookStill(child: clock),
        clock,
        TickerMode(enabled: false, child: clock),
      ],
    );
    await player.open(tester, playing: true);
    final drag = player.preview.begin(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
    final faces = clocks(tester);
    expect(faces, hasLength(3));
    final counts = [0, 0, 0];
    for (var i = 0; i < faces.length; i++) {
      void mark() => counts[i]++;
      faces[i].addListener(mark);
      addTearDown(() => faces[i].removeListener(mark));
    }
    final angle = faces.first.phase!.value;
    for (var i = 0; i < 12; i++) {
      player.preview.update(drag, Duration(seconds: 7 + i));
      await tester.pump(const Duration(milliseconds: 34));
    }
    expect(faces[1].place!.value, closeTo(.1, .0001));
    expect(counts[1], greaterThanOrEqualTo(23));
    expect(counts, [0, counts[1], 0]);
    expect(faces.first.phase!.value, angle);
    player.preview.end(drag);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a song clock rejoins the wave from where it rested', (
    tester,
  ) async {
    final player = _Player();
    final clock = clockFace();
    Widget pair(bool still) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LookStill(still: still, child: clock),
        clock,
      ],
    );
    player.view.value = pair(false);
    await player.open(tester, playing: true);
    await tester.pump(const Duration(milliseconds: 120));
    final before = clocks(tester).first.phase!.value;
    player.view.value = pair(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 285));
    final drag = player.preview.begin(const Duration(seconds: 45));
    player.view.value = pair(false);
    await tester.pump();
    final face = clocks(tester).first;
    expect(face.phase!.value, closeTo(before, .000001));
    expect(face.place!.value, closeTo(.25, .000001));
    await tester.pump(const Duration(milliseconds: 40));
    expect(face.phase!.value, isNot(closeTo(before, .000001)));
    player.preview.end(drag);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a rolling clock settles when its card becomes a picture', (
    tester,
  ) async {
    final player = _Player();
    final clock = clockFace(fill: LookFill.color);
    final read = LookNow.read;
    var now = DateTime(2025, 3, 1, 18, 59, 59, 900);
    LookNow.read = () => now;
    addTearDown(() => LookNow.read = read);
    player.view.value = LookStill(still: false, child: clock);
    await player.open(tester);
    now = DateTime(2025, 3, 1, 19);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 90));
    final face = clocks(tester).single;
    expect(face.change.value, inExclusiveRange(0, 1));
    player.view.value = LookStill(child: clock);
    await tester.pump();
    expect(face.change.value, 1);
    expect(face.digits.last.now, '0');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the wave rises without rebuilding the clock digits', (
    tester,
  ) async {
    final player = _Player();
    player.view.value = clockFace(fill: LookFill.plain);
    await player.open(tester, playing: true);
    player.view.value = clockFace();
    await tester.pump();
    final face = clocks(tester).single;
    var last = face.swell.value;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(microseconds: 8333));
      expect(clocks(tester).single, same(face));
      expect(face.swell.value, greaterThan(last));
      last = face.swell.value;
    }
    await tester.pump(const Duration(milliseconds: 330));
    expect(face.swell.value, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only the selected timeline listens to the moving wave', (
    tester,
  ) async {
    final player = _Player();
    const wave = LookTimeline(line: LookLine.wave, size: Size(300, 40));
    player.view.value = const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LookStill(child: wave),
        wave,
        LookTimeline(line: LookLine.sound, size: Size(300, 40), sample: true),
      ],
    );
    await player.open(tester, playing: true);
    const tick = Duration(milliseconds: 34);
    await tester.pump(const Duration(seconds: 1));
    final painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<LookLinePainter>()
        .toList();
    expect(painters, hasLength(3));
    final paints = [0, 0, 0];
    for (var i = 0; i < 3; i++) {
      void mark() => paints[i]++;
      painters[i].addListener(mark);
      addTearDown(() => painters[i].removeListener(mark));
    }
    for (var i = 0; i < 12; i++) {
      await tester.pump(tick);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(paints[1], greaterThanOrEqualTo(11));
    expect(paints, [0, paints[1], 0]);
  });

  testWidgets('only the selected disc rotates in the gallery', (tester) async {
    final player = _Player()..showDisc();
    final disc = player.view.value;
    Widget gallery(bool first) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LookStill(still: !first, child: disc),
        LookStill(still: first, child: disc),
      ],
    );
    player.view.value = gallery(false);
    await player.open(tester, playing: true);
    await tester.pump(const Duration(seconds: 1));
    Offset corner(int index) =>
        tester.getTopLeft(find.byType(PlayerArtwork).at(index));
    Future<List<double>> travel() async {
      final start = [corner(0), corner(1)];
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      return [for (var i = 0; i < 2; i++) (corner(i) - start[i]).distance];
    }

    final before = await travel();
    final resting = corner(0);
    player.view.value = gallery(true);
    await tester.pump();
    final jump = (corner(0) - resting).distance;
    final after = await travel();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(before[1], greaterThan(1));
    expect(after[0], greaterThan(1));
    expect(before[0], lessThan(.01));
    expect(after[1], lessThan(.01));
    expect(jump, lessThan(.01));
  });

  testWidgets('a curved line can stop and rejoin without a jump', (
    tester,
  ) async {
    const size = Size(288, 80);
    final curve = LookCurve.straight(size);
    final player = _Player();
    Widget row({bool show = true, bool sample = false}) => TickerMode(
      enabled: show,
      child: LookTimeline(
        line: LookLine.sound,
        size: size,
        curve: curve,
        sample: sample,
      ),
    );
    player.view.value = row();
    await player.open(tester, playing: true);
    await tester.pump(const Duration(seconds: 1));
    LookCurvePainter current() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<LookCurvePainter>()
        .single;
    expect(PlayingPhase.wave.isRunning, isTrue);
    player.view.value = row(show: false);
    await tester.pump();
    expect(PlayingPhase.wave.isRunning, isFalse);
    final stopped = current().phase.value;
    PlayingPhase.retain(turn: false);
    try {
      final before = PlayingPhase.wave.value;
      await tester.pump(const Duration(milliseconds: 204));
      expect(PlayingPhase.wave.value, isNot(before));
      expect(current().phase.value, stopped);
      player.view.value = row();
      await tester.pump();
      expect(current().phase.value, closeTo(stopped, .00001));
    } finally {
      PlayingPhase.release(turn: false);
    }
    expect(PlayingPhase.wave.isRunning, isTrue);
    player.view.value = row(sample: true);
    await tester.pump();
    expect(PlayingPhase.wave.isRunning, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (shape, view) in [
    ('line', _line),
    ('bar', const LookTimeline(line: LookLine.bar, size: Size(300, 80))),
    (
      'vertical line',
      const LookTimeline(line: LookLine.wave, size: Size(32, 300)),
    ),
  ]) {
    testWidgets('a moving $shape rebuilds the labels only on whole seconds', (
      tester,
    ) async {
      final player = _Player();
      player.view.value = view;
      await player.open(tester);
      final token = player.preview.begin(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      final label = tester.element(find.text('0:03'));
      var widget = label.widget;
      var builds = 0;
      var idleBuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      final controls = tester
          .elementList(
            find.descendant(
              of: find.byType(LookTimeline),
              matching: find.byType(AnimatedBuilder),
            ),
          )
          .toSet();
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (controls.contains(element)) idleBuilds++;
        previous?.call(element, builtOnce);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      final positions = <double>[];
      for (var i = 1; i <= 12; i++) {
        player.preview.update(token, Duration(milliseconds: 3000 + i * 50));
        await tester.pump(const Duration(milliseconds: 8));
        positions.add(player.playback.place.value);
        if (!identical(widget, label.widget)) builds++;
        widget = label.widget;
      }
      expect(positions.toSet(), hasLength(12));
      expect(builds, 0);
      expect(idleBuilds, 0);
      expect(find.text('0:03'), findsOneWidget);
      player.preview.update(token, const Duration(seconds: 4));
      await tester.pump();
      expect(find.text('0:04'), findsOneWidget);
      expect(label.widget, isNot(same(widget)));
      player.preview.end(token);
      await tester.pump();
    });
  }

  testWidgets('the vertical time follows the grip until it is released', (
    tester,
  ) async {
    final player = _Player();
    player.view.value = const LookTimeline(
      line: LookLine.straight,
      size: Size(36, 300),
      times: false,
    );
    await player.open(tester);
    final clock = find.descendant(
      of: find.byType(LookTimeline),
      matching: find.byType(Text),
    );
    expect(clock, findsNothing);
    final middle = tester.getCenter(find.byType(LookTimeline));
    final finger = await tester.startGesture(middle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getCenter(clock).dy, closeTo(middle.dy, 1));
    expect(find.text('1:30'), findsOneWidget);
    await finger.moveBy(const Offset(0, 54));
    await tester.pump();
    expect(tester.getCenter(clock).dy, closeTo(middle.dy + 54, 1));
    expect(find.text('1:30'), findsNothing);
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    expect(clock, findsNothing);
    expect(player.remote.seeks.single.inSeconds, greaterThan(90));
  });

  testWidgets('a screen reader can still move the line by five seconds', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final line = tester
        .widgetList<Semantics>(
          find.descendant(
            of: find.byType(LookTimeline),
            matching: find.byType(Semantics),
          ),
        )
        .singleWhere((widget) => widget.properties.onIncrease != null);
    line.properties.onIncrease!();
    await tester.pump();
    expect(player.remote.seeks, [const Duration(seconds: 5)]);
    expect(player.preview.value, isNull);
  });

  testWidgets('a cancelled drag clears the line without sending a seek', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final finger = await player.hold(tester);
    await finger.cancel();
    await tester.pump();
    expect(player.preview.value, isNull);
    expect(player.remote.seeks, isEmpty);
  });

  testWidgets('a second finger leaves the held line where it is', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final first = await player.hold(tester);
    final held = player.preview.value!;
    final middle = tester.getCenter(find.byType(LookTimeline));
    final second = await tester.startGesture(middle - const Offset(60, 0));
    await second.moveTo(middle);
    await second.cancel();
    await tester.pump();
    expect(player.preview.value, held);
    await first.up();
    await tester.pump();
    expect(player.remote.seeks, [held]);
    expect(player.preview.value, isNull);
  });

  testWidgets('a seek that ends late leaves a newer preview in place', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final ready = Completer<void>();
    player.remote.onSeek = () => ready.future;
    final first = await player.hold(tester);
    await first.up();
    await tester.pump();
    final next = await tester.startGesture(
      tester.getCenter(find.byType(LookTimeline)) - const Offset(50, 0),
    );
    final held = player.preview.value;
    expect(held, isNotNull);
    expect(held, isNot(player.remote.seeks.single));
    ready.complete();
    await tester.pump();
    expect(player.preview.value, held);
    await next.cancel();
    expect(player.preview.value, isNull);
  });

  testWidgets('a failed seek still releases the timeline', (tester) async {
    final player = _Player();
    await player.open(tester);
    player.remote.onSeek = () async => throw StateError('Seek failed');
    final seek = player.playback.beginSeek()!..move(.5);
    await expectLater(seek.finish(), throwsStateError);
    expect(player.preview.value, isNull);
    await tester.pump();
  });

  testWidgets('turning a held timeline upright releases the old finger', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final finger = await player.hold(tester);
    player.view.value = const LookTimeline(
      line: LookLine.straight,
      size: Size(40, 300),
    );
    await tester.pump();
    await tester.pump();
    expect(player.preview.value, isNull);
    await finger.up();
    expect(player.remote.seeks, isEmpty);
  });

  testWidgets('a line removed under the finger releases its preview', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final finger = await player.hold(tester);
    player.view.value = const SizedBox();
    await tester.pump();
    expect(player.preview.value, isNull);
    await finger.up();
    expect(player.remote.seeks, isEmpty);
  });

  testWidgets('an old release cannot commit a newer preview', (tester) async {
    final player = _Player();
    await player.open(tester);
    final finger = await player.hold(tester);
    const next = Duration(seconds: 27);
    final token = player.preview.begin(next);
    await finger.up();
    await tester.pump();
    expect(player.preview.value, next);
    expect(player.remote.seeks, isEmpty);
    player.preview.end(token);
  });

  testWidgets('the next lock screen song cannot inherit a held position', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester, shared: false);
    final finger = await player.hold(tester);
    player.songs.add(_song.copyWith(id: 'two', title: 'Song two'));
    await tester.pump();
    expect(player.playback.item?.id, 'two');
    expect(player.playback.seekPreview.value, isNull);
    await finger.up();
    expect(player.remote.seeks, isEmpty);
  });

  testWidgets('a disc includes the first turn while a tap still wins at rest', (
    tester,
  ) async {
    final player = _Player()..showDisc();
    await player.open(tester);
    final middle = tester.getCenter(find.byType(LookArtView));
    final finger = await tester.startGesture(middle + const Offset(75, 0));
    await finger.moveTo(middle + const Offset(0, 75));
    await tester.pump();
    // One turn takes 18 seconds. There was only one movement event.
    expect(player.preview.value?.inMilliseconds, closeTo(4500, 2));
    await finger.up();
    await tester.pump();
    expect(player.remote.seeks.single.inMilliseconds, closeTo(4500, 2));
    expect(player.preview.value, isNull);
    expect(player.remote.toggles, 0);
    await tester.tapAt(middle);
    await tester.pump();
    expect(player.remote.toggles, 1);
    expect(player.remote.seeks, hasLength(1));
  });

  testWidgets('cancelling a disc never sends the last turn to playback', (
    tester,
  ) async {
    final player = _Player()..showDisc();
    await player.open(tester);
    final middle = tester.getCenter(find.byType(LookArtView));
    final finger = await tester.startGesture(middle + const Offset(75, 0));
    await finger.moveTo(middle + const Offset(60, 45));
    await finger.moveTo(middle + const Offset(0, 75));
    await tester.pump();
    expect(player.preview.value, isNotNull);
    await finger.cancel();
    await tester.pump();
    expect(player.preview.value, isNull);
    expect(player.remote.seeks, isEmpty);
  });
}
