import 'dart:convert';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_look_editor.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/look_curve.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/player_look/look_curve_painter.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bent = [LookPath.circle, LookPath.arc, LookPath.edge];
const _covers = [
  LookArt.cover,
  LookArt.record,
  LookArt.deck,
  LookArt.disc,
  LookArt.cd,
  LookArt.tape,
];
const _length = Duration(minutes: 3, seconds: 20);

LookLayoutResult _layOut(PlayerLook look, LookForm form) => layOutLook(
  look,
  LookStage.fit(
    form,
    Size(form.width, form.height),
    top: LookStage.headerOf(form),
    bottom: LookStage.footOf(form),
  ),
  titleHeight: (width, size, lines) => size * 2.1,
  lyrics: true,
  upcoming: 4,
);

Offset _middle(LookItem item) => Offset(item.cx, item.cy);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PlayerLook ready(String id) =>
      readyPlayerLooks.firstWhere((look) => look.id == id);

  LookCurve around(PlayerLook look, LookForm form, {bool rtl = false}) =>
      lookCurve(
        look,
        look.art,
        _layOut(look, form).items[LookSlot.line]!,
        rtl: rtl,
      );

  test('a player keeps the way of its line', () {
    final look = ready('ring').copyWith(
      id: 'ring-1',
      base: 'ring',
      path: LookPath.edge,
      pages: {
        for (final form in LookForm.values)
          form: ready('ring')
              .page(form)
              .copyWith(
                ring: () => const LookItem(cx: .1, cy: -.2, w: 1.4, turn: .5),
              ),
      },
    );
    expect(PlayerLook.fromJson(jsonDecode(jsonEncode(look.toJson()))), look);

    final json = look.toJson()..['path'] = 'from a later version';
    expect(PlayerLook.fromJson(json)!.path, LookPath.line);
    json.remove('path');
    expect(PlayerLook.fromJson(json)!.path, LookPath.line);
  });

  for (final form in LookForm.values) {
    test('the line, the cover and the rest fit on a ${form.name}', () {
      final page = Rect.fromLTWH(0, 0, form.width, form.height);
      for (final layout in const [
        LookLayout.classic,
        LookLayout.large,
        LookLayout.side,
      ]) {
        for (final art in _covers) {
          for (final path in _bent) {
            final look = ready(
              'turntable',
            ).copyWith(layout: layout, art: art, path: path);
            final result = _layOut(look, form);
            final reason = '${layout.name} ${art.name} ${path.name}';
            expect(result.curved, isTrue, reason: reason);
            final ring = result.items[LookSlot.line]!;
            final used = lookCurve(look, art, ring).room.shift(_middle(ring));
            expect(
              page.inflate(1).expandToInclude(used),
              page.inflate(1),
              reason: reason,
            );
            expect(
              used.overlaps(
                Rect.fromLTWH(
                  result.items[LookSlot.buttons]!.left,
                  result.items[LookSlot.buttons]!.top,
                  result.items[LookSlot.buttons]!.w,
                  result.items[LookSlot.buttons]!.h,
                ).deflate(2),
              ),
              isFalse,
              reason: reason,
            );
            expect(
              result.items[LookSlot.cover]!.w,
              greaterThan(90),
              reason: reason,
            );
          }
        }
      }
    });
  }

  test('a line goes around a disc from its start to its end', () {
    final look = ready('ring');
    final ring = _layOut(look, LookForm.phone).items[LookSlot.line]!;
    final cover = _layOut(look, LookForm.phone).items[LookSlot.cover]!;
    final curve = around(look, LookForm.phone);
    expect(curve.closed, isTrue);
    for (final point in curve.points) {
      expect(point.distance, moreOrLessEquals(ring.w / 2, epsilon: .5));
      expect(point.distance, greaterThan(cover.w / 2));
    }
    // From the lower left over the top to the lower right.
    expect(curve.points.first.dx, lessThan(0));
    expect(curve.points.first.dy, greaterThan(0));
    expect(curve.at(curve.length / 2).dy, moreOrLessEquals(-ring.w / 2));
    expect(curve.points.last.dx, greaterThan(0));
    // The other way round where people read from the right.
    final other = around(look, LookForm.phone, rtl: true);
    expect(other.points.first.dx, greaterThan(0));
  });

  test('a finger on the line finds its place in the song', () {
    for (final path in _bent) {
      final curve = around(
        ready('classic').copyWith(path: path),
        LookForm.phone,
      );
      for (final place in const [0.0, .1, .37, .5, .82, 1.0]) {
        final at = curve.at(curve.length * place, 9);
        final (away, found) = curve.nearest(at);
        expect(away, moreOrLessEquals(9, epsilon: 1.5), reason: path.name);
        expect(found, moreOrLessEquals(place, epsilon: .02), reason: path.name);
      }
    }
  });

  test('a finger that crosses the gap does not jump to the other end', () {
    final curve = around(ready('ring'), LookForm.phone);
    final start = curve.points.first;
    expect(curve.placeOf(start), 0);
    expect(curve.placeOf(start, before: .96), 1);
    expect(curve.placeOf(curve.points.last, before: .04), 0);
    expect(
      curve.placeOf(curve.at(curve.length * .3), before: .1),
      closeTo(.3, .01),
    );
  });

  test('a line that leaves the page keeps the part inside', () {
    final look = ready('ring');
    const ring = LookItem(cx: 100, cy: 800, w: 700, h: 700);
    const room = Rect.fromLTRB(16, 90, 396, 903);
    final curve = lookCurve(look, look.art, ring, room: room);
    expect(curve.whole, isFalse);
    expect(curve.length, greaterThan(140));
    for (final point in curve.points) {
      expect(room.inflate(1).contains(point + _middle(ring)), isTrue);
    }
    // It reads from left to right.
    expect(curve.points.first.dx, lessThan(curve.points.last.dx));
  });

  test('the title lies over a line that crosses it', () {
    final order = lookOrder(ready('ring').page(LookForm.phone));
    expect(
      order.indexOf(LookSlot.title),
      greaterThan(order.indexOf(LookSlot.line)),
    );
  });

  test('small covers and lyrics keep a straight line', () {
    final ring = ready('ring');
    final page = ring.page(LookForm.phone);
    expect(lookCurves(ring, page), isTrue);
    for (final look in [
      ring.copyWith(layout: LookLayout.panel),
      ring.copyWith(layout: LookLayout.queue),
      ring.copyWith(art: LookArt.words),
      ring.copyWith(path: LookPath.line),
    ]) {
      expect(lookCurves(look, page), isFalse);
    }
    for (final part in const [LookPart.cover, LookPart.timeline]) {
      final without = page.copyWith(parts: {...page.parts}..remove(part));
      expect(lookCurves(ring, without), isFalse, reason: part.name);
    }
  });

  group('the editor', () {
    late PlayerLookEditor editor;
    void sync() => editor
      ..items = _layOut(editor.look, LookForm.phone).items
      ..curve = editor.curved ? around(editor.look, LookForm.phone) : null;
    void open(PlayerLook look) {
      editor = PlayerLookEditor(
        look: look,
        form: LookForm.phone,
        keep: (look) =>
            look.ready ? look.copyWith(id: 'copy', base: look.id) : look,
        random: math.Random(3),
      );
      addTearDown(editor.dispose);
      sync();
    }

    test('bends the line and takes it back', () {
      open(ready('turntable'));
      expect(editor.curved, isFalse);
      editor.setPath(LookPath.circle);
      expect(editor.curved, isTrue);
      expect(editor.look.layout, ready('turntable').layout);
      editor.undo();
      expect(editor.curved, isFalse);
    });

    test('moves the ring by itself, and along with its cover', () {
      open(ready('ring'));
      final ring = editor.items[LookSlot.line]!;
      final at = _middle(ring) + Offset(ring.w / 2, 0);
      editor
        ..begin(LookSlot.line, LookGrip.move, at)
        ..pull(at + const Offset(20, 30), near: 0)
        ..letGo();
      sync();
      final moved = editor.items[LookSlot.line]!;
      expect(moved.cx, moreOrLessEquals(ring.cx + 20, epsilon: 1));
      expect(moved.cy, moreOrLessEquals(ring.cy + 30, epsilon: 1));

      final cover = editor.items[LookSlot.cover]!;
      editor
        ..begin(LookSlot.cover, LookGrip.move, _middle(cover))
        ..pull(_middle(cover) + const Offset(0, 60), near: 0)
        ..letGo();
      sync();
      expect(
        editor.items[LookSlot.line]!.cy,
        moreOrLessEquals(moved.cy + 60, epsilon: 1),
      );

      // Another way starts around the cover again.
      editor.setPath(LookPath.arc);
      expect(editor.page.ring, isNull);
    });

    test('takes the middle of a ring for its cover', () {
      open(ready('ring'));
      final ring = editor.items[LookSlot.line]!;
      expect(editor.isOver(LookSlot.line, _middle(ring)), isFalse);
      expect(editor.partAt(_middle(ring)), LookSlot.cover);
    });
  });

  group('on the player', () {
    const song = MediaItem(
      id: 'song',
      title: 'A song',
      artist: 'An artist',
      duration: _length,
    );

    Future<PlaybackSeekPreview> pump(
      WidgetTester tester,
      PlayerLook look, {
      bool still = true,
    }) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final preview = PlaybackSeekPreview();
      addTearDown(preview.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(song),
            ),
            playQueueProvider.overrideWith((ref) => Stream.value([song])),
            playbackStateProvider.overrideWith((ref) => const Stream.empty()),
            systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: child!,
            ),
            home: LookPlaybackScope(
              seekPreview: preview,
              child: Builder(
                builder: (context) => LookPlayer(
                  look: look,
                  form: LookForm.phone,
                  cover: Theme.of(context).colorScheme,
                  insets: EdgeInsets.only(
                    top: LookStage.headerOf(LookForm.phone),
                    bottom: LookStage.footOf(LookForm.phone),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(Duration(milliseconds: still ? 400 : 40));
      return preview;
    }

    testWidgets('one line bends into its next shape', (tester) async {
      Finder lines() => find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is LookCurvePainter,
      );
      final look = ready('classic');
      await pump(tester, look, still: false);
      await tester.pump(const Duration(seconds: 1));
      expect(lines(), findsNothing);
      for (final path in [..._bent, LookPath.line]) {
        await pump(tester, look.copyWith(path: path), still: false);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(lines(), findsOneWidget, reason: '${path.name}, step $i');
        }
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
      }
      expect(lines(), findsNothing);
    });

    for (final path in _bent) {
      testWidgets('a drag along the ${path.name} seeks', (tester) async {
        final look = ready('classic').copyWith(path: path);
        final preview = await pump(tester, look);
        // Where it really stands: measured by its own words.
        final box = tester.getRect(find.bySemanticsLabel('Playback position'));
        final ring = _layOut(look, LookForm.phone).items[LookSlot.line]!;
        final curve = around(look, LookForm.phone);
        final middle = box.center;
        expect(box.width, greaterThanOrEqualTo(ring.w));

        final finger = await tester.startGesture(
          middle + curve.at(curve.length * .5),
        );
        for (final place in const [.52, .56, .6, .65, .7]) {
          await finger.moveTo(middle + curve.at(curve.length * place));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(
          preview.value!.inMilliseconds / _length.inMilliseconds,
          closeTo(.7, .03),
        );
        await finger.cancel();
        await tester.pump(const Duration(milliseconds: 400));
        expect(preview.value, isNull);
      });
    }

    testWidgets('the middle of a ring stays the cover\'s', (tester) async {
      final preview = await pump(
        tester,
        ready('classic').copyWith(path: LookPath.circle),
      );
      final box = tester.getRect(find.bySemanticsLabel('Playback position'));
      final finger = await tester.startGesture(box.center);
      await finger.moveBy(const Offset(0, -30));
      await tester.pump();
      await finger.moveBy(const Offset(0, -30));
      await tester.pump();
      expect(preview.value, isNull);
      await finger.cancel();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });
}
