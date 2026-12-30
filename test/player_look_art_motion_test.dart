import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_look/look_art.dart';
import 'package:mornye/widgets/player_look/look_art_painters.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_title.dart';

class _Songs {
  _Songs(this.tester);

  final WidgetTester tester;
  final _songs = StreamController<MediaItem>.broadcast(sync: true);
  final _index = ValueNotifier(0);
  final _still = ValueNotifier(false);
  final _metadata = PlayerMetadataController();

  static Uri _uri(int index) => Uri.parse('file:///artwork/$index.png');

  Finder picture(int index) => find.byWidgetPredicate(
    (widget) =>
        widget is PlayerArtwork && widget.artUri == _uri(index).toString(),
  );

  Duration get length => AppMotion.spatialSlow(
    tester.element(find.byType(LookArtView)),
    const AppMotionSpec(Duration(milliseconds: 650), Curves.easeInOut),
  ).duration;

  Future<void> show(
    LookArt art, {
    bool playing = false,
    LookFinish? finish,
  }) async {
    addTearDown(() async {
      await _songs.close();
      _index.dispose();
      _still.dispose();
      _metadata.dispose();
    });
    final theme = AppTheme.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => _songs.stream,
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playbackPlayingProvider.overrideWith((ref) => playing),
          calmAnimationsProvider(
            MotionArea.player,
          ).overrideWith((ref) => false),
        ],
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: ValueListenableBuilder(
                valueListenable: _index,
                builder: (context, index, child) => LookPlaybackScope(
                  index: index,
                  next: const [],
                  metadata: _metadata,
                  child: child!,
                ),
                child: ValueListenableBuilder(
                  valueListenable: _still,
                  builder: (context, still, child) =>
                      LookStill(still: still, child: child!),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 260,
                        height: 260 * art.tall,
                        child: LookArtView(
                          look: finish == null
                              ? readyPlayerLooks.first
                              : readyPlayerLooks.first.withFinish(finish),
                          art: art,
                          cover: theme.colorScheme,
                        ),
                      ),
                      const SizedBox(
                        width: 260,
                        height: 155,
                        child: LookTitleView(
                          title: LookTitle.plain,
                          width: 260,
                          size: 30,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await go(1);
    await move(1.8);
    expect(picture(1), findsWidgets);
    expect(find.text('Song 1'), findsOneWidget);
  }

  Future<void> go(int index) async {
    _index.value = index;
    _songs.add(
      MediaItem(
        id: '$index',
        title: 'Song $index',
        artist: 'Artist $index',
        duration: const Duration(minutes: 4),
        artUri: _uri(index),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> move(double fraction) async {
    final duration = length * fraction;
    const frame = Duration(microseconds: 8333);
    for (var at = Duration.zero; at < duration; at += frame) {
      await tester.pump(at + frame > duration ? duration - at : frame);
    }
  }
}

void main() {
  for (final art in [
    LookArt.disc,
    LookArt.cd,
    LookArt.deck,
    LookArt.record,
    LookArt.tape,
  ]) {
    testWidgets('switching songs leaves the ${art.name} pictures built', (
      tester,
    ) async {
      final songs = _Songs(tester);
      await songs.show(art);
      await songs.go(2);
      final before = debugOnRebuildDirtyWidget;
      var builds = 0;
      debugOnRebuildDirtyWidget = (element, once) {
        before?.call(element, once);
        if (element.widget is PlayerArtwork) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = before);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(builds, 0);
      await songs.move(1.1);
      expect(songs.picture(1), findsNothing);
      expect(songs.picture(2), findsWidgets);
    });

    testWidgets('a second skip keeps the visible ${art.name} in place', (
      tester,
    ) async {
      final songs = _Songs(tester);
      await songs.show(art);
      await songs.go(2);
      await songs.move(.22);
      final edge = tester.getTopLeft(songs.picture(1).first);
      await songs.go(3);
      expect(songs.picture(1), findsWidgets);
      expect(
        tester.getTopLeft(songs.picture(1).first),
        offsetMoreOrLessEquals(edge),
      );
      await songs.move(1.1);
      expect(songs.picture(1), findsNothing);
      expect(songs.picture(2), findsNothing);
      expect(songs.picture(3), findsWidgets);
    });
  }

  testWidgets('a clean change keeps the original disc curve and travel', (
    tester,
  ) async {
    final songs = _Songs(tester);
    await songs.show(LookArt.disc);
    final center = tester.getCenter(songs.picture(1)).dx;
    await songs.go(2);
    final clock = songs.length;
    const step = Duration(microseconds: 8333);
    for (var i = 1; i <= 24; i++) {
      await tester.pump(step);
      final fraction = (step * i).inMicroseconds / clock.inMicroseconds;
      final eased = Curves.easeInOut.transform(fraction);
      expect(
        tester.getCenter(songs.picture(1)).dx,
        closeTo(center - eased * 260 * .7, .1),
      );
      expect(
        tester.getCenter(songs.picture(2)).dx,
        closeTo(center + (1 - eased) * 260 * .7, .1),
      );
    }
  });

  for (final overlap in [false, true]) {
    testWidgets('short skips keep a visible disc and title, overlap $overlap', (
      tester,
    ) async {
      final songs = _Songs(tester);
      await songs.show(LookArt.disc);
      var dimmest = 1.0;
      final interval = overlap
          ? songs.length * .35
          : const Duration(microseconds: 83330);
      final frame = overlap
          ? const Duration(microseconds: 16667)
          : const Duration(microseconds: 8333);
      for (var song = 2; song < 14; song++) {
        await songs.go(song);
        for (var at = Duration.zero; at < interval; at += frame) {
          await tester.pump(at + frame > interval ? interval - at : frame);
          for (final box in tester.renderObjectList(find.byType(StepSwap))) {
            final frames = StepSwap.debugMotionOf(box);
            if (frames == null) continue;
            expect(frames, hasLength(lessThanOrEqualTo(3)));
            final peak = frames
                .map((f) => f.alpha)
                .reduce((a, b) => a > b ? a : b);
            if (peak < dimmest) dimmest = peak;
          }
        }
      }
      expect(dimmest, greaterThan(.06));
      await songs.move(1.1);
      expect(songs.picture(13), findsOneWidget);
      expect(find.byType(PlayerArtwork), findsOneWidget);
      expect(find.text('Song 13'), findsOneWidget);
    });
  }

  for (final finish in LookFinish.of(LookArt.tape)) {
    testWidgets('${finish.name} winds without redrawing the label', (
      tester,
    ) async {
      final songs = _Songs(tester);
      await songs.show(LookArt.tape, finish: finish);
      final paints = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<LookTapePainter>()
          .toList();
      final label = paints.singleWhere((p) => p.layer == LookTapeLayer.shell);
      final reels = paints.singleWhere((p) => p.layer == LookTapeLayer.window);
      final packs = paints.where((p) => p.layer == LookTapeLayer.backing);
      expect(packs.length, finish == LookFinish.tapeClear ? 1 : 0);
      var labels = 0;
      var turns = 0;
      void countLabel() => labels++;
      void countTurn() => turns++;
      label.addListener(countLabel);
      reels.addListener(countTurn);
      final playback = LookPlayback.of(
        tester.element(find.byType(LookArtView)),
      );
      final session = playback.seekPreview.begin(Duration.zero);
      try {
        labels = turns = 0;
        for (var i = 1; i <= 12; i++) {
          playback.seekPreview.update(session, Duration(seconds: i));
          await tester.pump(const Duration(microseconds: 8333));
        }
        expect(turns, 12);
        expect(labels, 0);
        final at = turns;
        LookSpin.turnBy(.2);
        expect(turns, at + 1);
        expect(labels, 0);
      } finally {
        label.removeListener(countLabel);
        reels.removeListener(countTurn);
        playback.seekPreview.end(session);
      }
    });
  }

  testWidgets('a stationary cassette follows the last skip in either half', (
    tester,
  ) async {
    final songs = _Songs(tester);
    await songs.show(LookArt.tape);
    await songs.go(2);
    await songs.move(.67);
    final edge = tester.getTopLeft(songs.picture(2));
    await songs.go(3);
    expect(
      tester.getTopLeft(songs.picture(2)),
      offsetMoreOrLessEquals(edge, epsilon: .1),
    );
    await songs.move(.05);
    final leaving = tester.getTopLeft(songs.picture(2));
    await songs.go(2);
    expect(
      tester.getTopLeft(songs.picture(2)),
      offsetMoreOrLessEquals(leaving, epsilon: .1),
    );
    await songs.move(1.1);
    expect(songs.picture(2), findsOneWidget);
  });

  testWidgets('turning back takes both records from their current positions', (
    tester,
  ) async {
    final songs = _Songs(tester);
    await songs.show(LookArt.disc);
    await songs.go(2);
    await songs.move(.47);
    final a = tester.getCenter(songs.picture(1));
    final b = tester.getCenter(songs.picture(2));
    expect(a.dx, lessThan(b.dx));
    await songs.go(1);
    expect(tester.getCenter(songs.picture(1)), offsetMoreOrLessEquals(a));
    expect(tester.getCenter(songs.picture(2)), offsetMoreOrLessEquals(b));
    await songs.move(1.1);
    expect(songs.picture(1), findsOneWidget);
    expect(songs.picture(2), findsNothing);
  });

  testWidgets('a returning title keeps one copy and does not jump', (
    tester,
  ) async {
    final songs = _Songs(tester);
    await songs.show(LookArt.disc);
    await songs.go(2);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    final first = tester.getCenter(find.text('Song 1'));
    await songs.go(1);
    expect(find.text('Song 1'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Song 1')),
      offsetMoreOrLessEquals(first),
    );
  });

  testWidgets('a card that becomes a still settles on the current song', (
    tester,
  ) async {
    final songs = _Songs(tester);
    await songs.show(LookArt.disc);
    await songs.go(2);
    await songs.move(.2);
    songs._still.value = true;
    await tester.pump();
    expect(songs.picture(1), findsNothing);
    expect(songs.picture(2), findsOneWidget);
    expect(find.text('Song 1'), findsNothing);
    await songs.go(3);
    expect(songs.picture(3), findsOneWidget);
    expect(find.text('Song 3'), findsOneWidget);
    expect(find.text('Song 2'), findsNothing);
  });

  testWidgets('a cassette keeps its visible label through an early skip', (
    tester,
  ) async {
    final songs = _Songs(tester);
    await songs.show(LookArt.tape);
    String label() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<LookTapePainter>()
        .first
        .title;
    await songs.go(2);
    await songs.move(.25);
    expect(label(), 'Song 1');
    await songs.go(3);
    expect(label(), 'Song 1');
    await songs.move(.4);
    expect(label(), 'Song 3');
  });
}
