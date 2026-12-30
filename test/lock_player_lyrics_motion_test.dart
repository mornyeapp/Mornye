import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/widgets/lock_player/lock_player_scene.dart';

final _lyrics = LockPlayerLyrics('song', [
  for (var i = 0; i < 480; i++)
    LockPlayerLine(
      i * 2.0,
      i.isEven ? 'A line that wraps onto several rows $i' : 'Short $i',
      [(i * 2.0, 0), (i * 2.0 + .5, 3)],
    ),
]);

void _style(
  LockPlayerScene scene,
  LockPlayerStyle style, {
  double scale = 1,
  bool jump = true,
}) {
  scene.setLayout(
    scene.layoutOf(
      page: const Size(400, 860),
      padding: EdgeInsets.zero,
      text: scale,
      leftAlone: false,
      style: style,
    ),
    jump: jump,
  );
}

void _paint(LockPlayerScene scene) {
  final recorder = ui.PictureRecorder();
  scene.paintLyrics(Canvas(recorder));
  recorder.endRecording().dispose();
}

void _rest(LockPlayerScene scene, int row) {
  for (var i = 0; i < 70; i++) {
    scene.step(.05, row * 2.0);
  }
  expect(scene.debugLyricOffsets[row], closeTo(0, .001));
}

void main() {
  for (final mornye in [false, true]) {
    final name = mornye ? 'Mornye' : 'Material';

    LockPlayerScene create({bool reduced = false}) {
      final scene = mornye
          ? LockPlayerScene.mornye(reduced: reduced)
          : LockPlayerScene(reduced: reduced);
      addTearDown(scene.dispose);
      scene.holdsStill = true;
      _style(scene, LockPlayerStyle.cover);
      scene
        ..step(0, 464)
        ..setLyrics(_lyrics, on: false);
      return scene;
    }

    testWidgets('$name measures only the lines in view when opened', (_) async {
      final scene = create();
      expect(scene.hasLyrics, isTrue);
      expect(scene.debugLyricOffsets, isEmpty);
      _style(scene, LockPlayerStyle.lyrics);
      _paint(scene);
      expect(scene.debugLyricOffsets[232], 0);
      expect(scene.debugLyricOffsets.length, inInclusiveRange(2, 16));
      _style(scene, LockPlayerStyle.cover);
      expect(scene.debugLyricOffsets, isEmpty);
      scene.step(.05, 918);
      _style(scene, LockPlayerStyle.lyrics, scale: 1.3);
      _paint(scene);
      expect(scene.debugLyricOffsets[459], 0);
      scene.setLyrics(LockPlayerLyrics.none, on: false);
      expect(scene.debugLyricOffsets, isEmpty);
    });

    testWidgets('$name keeps wrapped lines steady during a reversal', (
      _,
    ) async {
      final scene = create();
      _style(scene, LockPlayerStyle.lyrics);
      final step = scene.debugLyricOffsets[233]!;
      scene.step(0, 465.74);
      expect(scene.debugLyricOffsets[232], 0);
      scene.step(0, 465.75);
      expect(scene.debugLyricOffsets[233], step);
      var previous = step;
      for (var i = 0; i < 12; i++) {
        scene.step(1 / 120, 466);
        final offsets = scene.debugLyricOffsets;
        expect(offsets[233], lessThan(previous));
        expect(offsets[233]! - offsets[232]!, closeTo(step, .001));
        previous = offsets[233]!;
      }
      scene.step(0, 464);
      expect(scene.debugLyricOffsets[233], closeTo(previous, .001));
      _rest(scene, 232);
      _paint(scene);
    });

    testWidgets('$name keeps a distant seek within one page', (_) async {
      final scene = create();
      _style(scene, LockPlayerStyle.lyrics);
      _paint(scene);
      for (final row in [467, 24, 232, 0, 479, 124]) {
        scene.step(0, row * 2.0);
        expect(scene.debugLyricOffsets[row]!.abs(), lessThan(1250));
        for (var i = 0; i < 14; i++) {
          scene.step(1 / 60, row * 2.0);
          expect(scene.debugLyricOffsets.length, lessThan(32));
        }
        _paint(scene);
      }
      _rest(scene, 124);
      expect(scene.debugLyricOffsets.length, lessThan(16));
      _style(scene, LockPlayerStyle.lyrics, scale: 1.4);
      expect(scene.debugLyricOffsets[124], 0);
    });

    testWidgets('$name retains outgoing lines until the last visible frame', (
      _,
    ) async {
      final scene = create();
      _style(scene, LockPlayerStyle.lyrics);
      _style(scene, LockPlayerStyle.cover, jump: false);
      scene.step(.05, 464);
      expect(scene.debugLyricOffsets[232], 0);
      _style(scene, LockPlayerStyle.lyrics, jump: false);
      scene.step(.05, 464);
      expect(scene.debugLyricOffsets[232], 0);
      _style(scene, LockPlayerStyle.cover, jump: false);
      for (var i = 0; i < 140; i++) {
        scene.step(1 / 60, 464);
      }
      expect(scene.debugLyricOffsets, isEmpty);
      expect(scene.moves, isFalse);
    });

    testWidgets('$name settles on the last of many rapid seeks', (_) async {
      final scene = create();
      _style(scene, LockPlayerStyle.lyrics);
      for (var i = 0; i < 48; i++) {
        scene.step(1 / 120, (i * 173 % 480) * 2.0);
        expect(scene.debugLyricOffsets.length, lessThan(32));
      }
      _rest(scene, 451);
      expect(scene.debugLyricOffsets.keys.first, 451);
    });

    testWidgets('$name marks the lyric layer at most once per tick', (_) async {
      final scene = create();
      _style(scene, LockPlayerStyle.lyrics);
      scene.step(1 / 60, 466);
      var changes = 0;
      scene.lyrics.addListener(() => changes++);
      scene.step(1 / 60, 466);
      expect(changes, 1);
    });

    testWidgets('$name follows both ends immediately in reduced motion', (
      _,
    ) async {
      final scene = create(reduced: true);
      _style(scene, LockPlayerStyle.lyrics);
      for (final row in [1, 0, 479, 22]) {
        scene.step(0, row * 2.0);
        _paint(scene);
        expect(scene.debugLyricOffsets[row], 0);
        expect(scene.debugLyricOffsets.length, lessThan(16));
      }
    });
  }
}
