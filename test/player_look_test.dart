import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui'
    show
        Canvas,
        Color,
        ImageByteFormat,
        Offset,
        Paint,
        PictureRecorder,
        Rect,
        Size;

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Brightness,
        Center,
        ColorScheme,
        MaterialApp,
        Text,
        TextScaler,
        TextStyle;
import 'package:mornye/controllers/player_look_editor.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/look_text.dart';
import 'package:mornye/widgets/player_look/look_ground.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _titleHeight(double width, double size, int lines) => size * 2.1;

LookStage _stageOf(LookForm form) => LookStage.fit(
  form,
  Size(form.width, form.height),
  top: LookStage.headerOf(form),
  bottom: LookStage.footOf(form),
);

LookLayoutResult _layOut(
  PlayerLook look,
  LookForm form, {
  int upcoming = 4,
  double letters = 1,
  LookTitleHeight titleHeight = _titleHeight,
}) => layOutLook(
  look,
  _stageOf(form),
  titleHeight: titleHeight,
  lyrics: true,
  upcoming: upcoming,
  letters: letters,
);

Future<ProviderContainer> _container({
  String? saved,
  MediaItem? playing,
}) async {
  SharedPreferences.setMockInitialValues({LookKind.player.prefsKey: ?saved});
  final container = ProviderContainer(
    overrides: [
      currentMediaItemProvider.overrideWithBuild(
        (ref, notifier) => Stream.value(playing),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.listen(currentMediaItemProvider, (_, _) {});
  container.read(playerLooksProvider);
  await pumpEventQueue();
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PlayerLook ready(String id) =>
      readyPlayerLooks.firstWhere((look) => look.id == id);

  group('saved players', () {
    test('come back as they were', () {
      for (final look in readyPlayerLooks) {
        final own = look.copyWith(id: '${look.id}-1', base: look.id, number: 2);
        expect(
          PlayerLook.fromJson(jsonDecode(jsonEncode(own.toJson()))),
          own,
          reason: look.id,
        );
      }
    });

    test('with unknown or broken values take the usual ones', () {
      final look = PlayerLook.fromJson({
        'id': 'classic-1',
        'base': 'classic',
        'layout': 'from a later version',
        'art': 4,
        'pages': {'phone': 'none', 'watch': <String, Object>{}},
      })!;
      expect(look.layout, LookLayout.classic);
      expect(look.art, LookArt.cover);
      expect(look.page(LookForm.phone).parts, contains(LookPart.cover));

      expect(PlayerLook.fromJson(null), isNull);
      expect(PlayerLook.fromJson({'id': 'x'}), isNull);
      final looks = PlayerLooks.fromJson({
        'chosen': 'gone',
        'own': [
          {'id': 'a', 'base': 'no such player'},
          7,
        ],
      });
      expect(looks.own, isEmpty);
      expect(looks.look.isClassic, isTrue);
    });

    test('are kept, counted and deleted', () async {
      final container = await _container();
      final notifier = container.read(playerLooksProvider.notifier);
      PlayerLooks looks() => container.read(playerLooksProvider);

      final first = notifier.copyOf(ready('giant'));
      notifier.keep(first);
      final second = notifier.copyOf(ready('giant'));
      notifier
        ..keep(second.copyWith(id: 'giant-2'))
        ..choose('giant-2');
      expect(looks().own.map((look) => look.number), [1, 2]);
      expect(looks().look.id, 'giant-2');
      // A copy stands right behind the player it was made from.
      final ids = [for (final look in looks().all) look.id];
      expect(ids.indexOf(first.id), ids.indexOf('giant') + 1);

      await pumpEventQueue();
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(LookKind.player.prefsKey)!;
      expect(PlayerLooks.fromJson(jsonDecode(saved)), looks());

      notifier.remove(looks().look);
      expect(looks().chosen, 'giant');
      expect(looks().own.single.id, first.id);
      notifier.remove(ready('giant'));
      expect(looks().all, contains(ready('giant')));
    });

    test('go back to the ready one, and are then nobody else\'s', () async {
      final container = await _container();
      final notifier = container.read(playerLooksProvider.notifier);
      final desk = ready('desk');
      final mine = notifier
          .copyOf(desk)
          .copyWith(buttons: LookButtons.joined, name: () => 'Evening');
      notifier.keep(mine);
      final fresh = notifier.fresh(mine, LookForm.phone);
      expect((fresh.id, fresh.name), (mine.id, 'Evening'));
      expect(fresh.pages, desk.pages);
      expect(fresh.buttons, desk.buttons);

      final theirs = notifier.fresh(
        mine.copyWith(id: 'desk-2', by: () => 'Kim'),
        LookForm.phone,
      );
      expect((theirs.name, theirs.by), (null, null));
      expect(theirs.number, 1);
      // A ready one is as it came already.
      expect(notifier.fresh(desk, LookForm.phone), desk);
    });

    test('can start from an empty page', () async {
      final container = await _container();
      final notifier = container.read(playerLooksProvider.notifier);
      PlayerLooks looks() => container.read(playerLooksProvider);
      for (var i = 0; i < 2; i++) {
        final blank = LookKind.player.blank(LookForm.phone);
        notifier.keep(notifier.copyOf(blank).copyWith(id: 'blank-$i'));
      }
      expect(looks().own.map((look) => look.number), [1, 2]);
      expect(looks().all.take(3).map((look) => look.id), [
        'blank-0',
        'blank-1',
        PlayerLook.classicId,
      ]);
      expect(PlayerLooks.fromJson(jsonDecode(jsonEncode(looks()))), looks());
      notifier
        ..choose('blank-1')
        ..remove(looks().look);
      expect(looks().look.isClassic, isTrue);
    });

    test('come back from a backup', () async {
      final container = await _container();
      final notifier = container.read(playerLooksProvider.notifier);
      notifier.choose('desk');
      await notifier.restoreFromBackup(jsonEncode({'chosen': 'record'}));
      expect(container.read(playerLooksProvider).chosen, 'record');
    });
  });

  group('the player shown', () {
    const song = MediaItem(id: 'song', title: 'Song');
    String saved(String id) => jsonEncode({'chosen': id});

    test('is null for the classic one', () async {
      final container = await _container(playing: song);
      expect(container.read(shownPlayerLookProvider), isNull);
    });

    test('is the chosen one, and docks only as a panel', () async {
      var container = await _container(saved: saved('record'), playing: song);
      expect(container.read(shownPlayerLookProvider)?.id, 'record');
      expect(container.read(dockedPlayerLookProvider), isNull);

      container = await _container(saved: saved('panel'), playing: song);
      expect(container.read(dockedPlayerLookProvider)?.id, 'panel');
    });

    test('leaves the radio to the classic one', () async {
      final container = await _container(
        saved: saved('panel'),
        playing: const MediaItem(
          id: 'station',
          title: 'Station',
          extras: {'kind': 'radio'},
        ),
      );
      expect(container.read(shownPlayerLookProvider), isNull);
      expect(container.read(dockedPlayerLookProvider), isNull);
    });
  });

  test('large system text grows small letters more than large ones', () {
    const usual = LookTextScaler(TextScaler.noScaling);
    expect(usual.scale(13), 13);
    expect(usual.letters, 1);
    const large = LookTextScaler(TextScaler.linear(2));
    expect(large.letters, moreOrLessEquals(1.5));
    expect(large.scale(40), moreOrLessEquals(48));
    expect(large.scale(100), moreOrLessEquals(120));
    expect(const LookTextScaler(TextScaler.linear(.5)).letters, 1);
  });

  testWidgets('text on the screen follows a change of the system text size', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const MaterialApp(
        home: LookTextScale(
          child: Center(child: Text('0:36', style: TextStyle(fontSize: 13))),
        ),
      ),
    );
    double tall() => tester.getSize(find.text('0:36')).height;
    final before = tall();
    for (final (system, drawn) in const [(1.3, 1.3), (2.0, 1.5), (1.0, 1.0)]) {
      tester.platformDispatcher.textScaleFactorTestValue = system;
      await tester.pump();
      expect(tall(), moreOrLessEquals(before * drawn, epsilon: 1));
    }
  });

  test('small text can be read on a picture of any lightness', () async {
    const at = Rect.fromLTWH(0, 0, 100, 40);
    for (var step = 0; step <= 10; step++) {
      final gray = Color.from(
        alpha: 1,
        red: step / 10,
        green: step / 10,
        blue: step / 10,
      );
      final recorder = PictureRecorder();
      Canvas(recorder).drawPaint(Paint()..color = gray);
      final image = await recorder.endRecording().toImage(48, 48);
      final bytes = await image.toByteData(format: ImageByteFormat.png);
      final picture = await LookPicture.read(bytes!.buffer.asUint8List());
      for (final app in const [ColorScheme.light(), ColorScheme.dark()]) {
        for (final color in LookColor.values) {
          final scheme = lookScheme(color, cover: app, app: app, behind: true);
          final strength = lookShadeFor(
            picture,
            at,
            at,
            fade: .1,
            page: scheme.surface,
            text: scheme.onSurfaceVariant,
          );
          var under = gray;
          for (final alpha in [.1, strength]) {
            under = Color.alphaBlend(
              scheme.surface.withValues(alpha: alpha),
              under,
            );
          }
          final lights = [
            under.computeLuminance() + .05,
            scheme.onSurfaceVariant.computeLuminance() + .05,
          ]..sort();
          expect(
            lights.last / lights.first,
            greaterThan(4.5),
            reason: '$color, ${app.brightness}, $gray, $strength',
          );
        }
      }
    }
  });

  test('the ground of a timeline reaches under its times', () {
    const line = LookItem.box(24, 100, 300, 44);
    for (final letters in const [1.0, 1.5]) {
      final text = LookTimeline.withTimes(line, letters);
      expect(text.top, 100);
      // Its times start 20 below the middle.
      expect(text.top + text.h, 100 + 22 + 20 + 24 + (letters - 1) * 16);
    }
    // The largest has them inside.
    const bar = LookItem.box(24, 100, 300, 88);
    expect(LookTimeline.withTimes(bar, 1), bar);
  });

  test('a dark picture keeps its text light in the light mode', () async {
    final rain = (await LookPictures().load('asset:rain'))!;
    expect(rain.darkUnder(.16), isTrue);
    // Hardly anything of it is left under so much of a light page.
    expect(rain.darkUnder(.8), isFalse);

    const app = ColorScheme.light();
    Brightness on(LookColor color) => lookScheme(
      color,
      cover: app,
      app: app,
      picture: rain.color,
      dark: rain.darkUnder(.16),
    ).brightness;
    for (final color in LookColor.values) {
      expect(on(color), Brightness.dark, reason: color.name);
    }
    expect(lookScheme(LookColor.cover, cover: app, app: app), app);
  });

  group('every layout', () {
    for (final form in LookForm.values) {
      test('keeps its controls on a ${form.name}', () {
        final page = Rect.fromLTWH(0, 0, form.width, form.height);
        for (final layout in LookLayout.values) {
          final look = ready('turntable').copyWith(layout: layout);
          final items = _layOut(look, form).items;
          for (final slot in [LookSlot.buttons, LookSlot.line]) {
            final item = items[slot]!;
            final reason = '${layout.name} $slot';
            expect(item.w, greaterThan(0), reason: reason);
            expect(item.left, greaterThanOrEqualTo(-.5), reason: reason);
            expect(
              item.left + item.w,
              lessThan(page.right + 1),
              reason: reason,
            );
            expect(item.top, greaterThanOrEqualTo(0), reason: reason);
            expect(item.top + item.h, lessThan(page.bottom), reason: reason);
          }
        }
      });
    }

    for (final form in LookForm.values) {
      test('keeps its parts apart with large text on a ${form.name}', () {
        for (final look in readyPlayerLooks) {
          if (look.isClassic || look.layout == LookLayout.queue) continue;
          // As tall as it gets on so many lines, with its artist.
          double titleHeight(double width, double size, int lines) =>
              size * (1.3 * math.min(lines, 2) + 1.2);
          final panel = look.layout == LookLayout.panel;
          final layout = panel
              ? layOutPanel(
                  look,
                  form,
                  width: 400,
                  titleHeight: titleHeight,
                  lyrics: false,
                  upcoming: 4,
                  letters: 1.5,
                ).layout
              : _layOut(look, form, letters: 1.5, titleHeight: titleHeight);
          final page = panel ? 400.0 : _stageOf(form).page.width;
          final parts = [
            for (final slot in LookSlot.flat)
              if (layout.items[slot] case final item?)
                if (!layout.curved || slot != LookSlot.line)
                  (slot, Rect.fromLTWH(item.left, item.top, item.w, item.h)),
          ];
          for (final (i, (slot, at)) in parts.indexed) {
            final name = '${look.id}: $slot $at';
            expect(at.left, greaterThanOrEqualTo(-1), reason: name);
            expect(at.right, lessThanOrEqualTo(page + 1), reason: name);
            for (final (other, below) in parts.skip(i + 1)) {
              expect(
                at.deflate(1).overlaps(below.deflate(1)),
                isFalse,
                reason: '$name, $other $below',
              );
            }
          }
        }
      });
    }

    test('gives a longer title less size, not the place of the next part', () {
      for (final id in const ['mixtape', 'giant']) {
        final look = ready(id);
        final items = _layOut(
          look,
          LookForm.phone,
          titleHeight: (width, size, lines) => size * (1.1 * lines + .8),
        ).items;
        final title = items[LookSlot.title]!;
        final line = items[LookSlot.line]!;
        expect(title.size, greaterThan(15), reason: id);
        expect(
          title.top + title.h,
          lessThanOrEqualTo(line.top + 1),
          reason: id,
        );
      }
    });

    test('fills a phone also with no song to follow', () {
      const form = LookForm.phone;
      for (final layout in LookLayout.values) {
        final items = _layOut(
          ready('classic').copyWith(layout: layout),
          form,
          upcoming: 0,
        ).items;
        final low = items.values
            .map((item) => item.top + item.h)
            .reduce(math.max);
        expect(low, greaterThan(form.height * .7), reason: layout.name);
      }
    });

    test('fits windows of other shapes', () {
      for (final (form, width, height) in const [
        (LookForm.phone, 360.0, 640.0),
        (LookForm.phone, 480.0, 1100.0),
        (LookForm.phone, 800.0, 1280.0),
        (LookForm.tablet, 1024.0, 600.0),
        (LookForm.computer, 2560.0, 1080.0),
      ]) {
        final stage = LookStage.fit(
          form,
          Rect.fromLTWH(0, 0, width, height).size,
          top: 60,
          bottom: 20,
        );
        final drawn = stage.page.width * stage.scale;
        expect(drawn, lessThan(math.max(width, 1) * 1.4));
        final item = lookStart[form]![LookSlot.buttons]!;
        final back = stage.lift(stage.place(item));
        expect(back.cx, moreOrLessEquals(item.cx));
        expect(back.cy, moreOrLessEquals(item.cy));
      }
    });

    test('of the standing panel stays inside it', () {
      for (final form in const [LookForm.tablet, LookForm.computer]) {
        for (final room in const [640.0, 720.0, 776.0, 900.0]) {
          final (:layout, :height) = layOutPanel(
            ready('panel'),
            form,
            width: 400,
            titleHeight: _titleHeight,
            lyrics: false,
            upcoming: 4,
            room: room,
          );
          expect(height, room);
          for (final MapEntry(key: slot, value: item) in layout.items.entries) {
            final tall = item.h == 0 ? item.w : item.h;
            expect(item.cy + tall / 2, lessThanOrEqualTo(room), reason: slot);
            expect(item.top, greaterThanOrEqualTo(0), reason: slot);
          }
        }
      }
    });

    test('of the standing panel leaves room for the list in it', () {
      double room({required bool small, double height = 720}) {
        final items = layOutPanel(
          ready('panel'),
          LookForm.tablet,
          width: 400,
          titleHeight: _titleHeight,
          lyrics: false,
          upcoming: 4,
          small: small,
          room: height,
        ).layout.items;
        expect(items[LookSlot.cover]!.w, small ? 48 : greaterThan(140));
        final title = items[LookSlot.title]!;
        return items[LookSlot.line]!.top -
            math.max(standingPanelInside, title.top + title.h);
      }

      expect(room(small: true), greaterThan(380));
      expect(room(small: true), greaterThan(room(small: false)));
      // A tablet of 800 high, with its interface a fifth larger.
      expect(room(small: true, height: 571), greaterThan(300));
    });
  });

  group('the editor', () {
    late List<PlayerLook> kept;
    late PlayerLookEditor editor;

    PlayerLookEditor open(PlayerLook look, [LookForm form = LookForm.phone]) {
      kept = [];
      editor = PlayerLookEditor(
        look: look,
        form: form,
        keep: (look) {
          final own = look.ready
              ? look.copyWith(id: 'copy', base: look.id)
              : look;
          kept.add(own);
          return own;
        },
        random: math.Random(3),
      )..items = _layOut(look, form).items;
      addTearDown(editor.dispose);
      return editor;
    }

    test('keeps places for the usual text size', () {
      final look = ready('turntable');
      double tall(double letters) => _layOut(
        look,
        LookForm.computer,
        letters: letters,
      ).items[LookSlot.next]!.h;
      expect(tall(1.5), greaterThan(tall(1)));

      open(look, LookForm.computer)
        ..letters = 1.5
        ..items = _layOut(look, LookForm.computer, letters: 1.5).items;
      final title = editor.items[LookSlot.title]!;
      final at = Offset(title.cx, title.cy);
      editor
        ..begin(LookSlot.title, LookGrip.move, at)
        ..pull(at + const Offset(0, -40), near: 0)
        ..letGo();
      expect(editor.look.layout, LookLayout.free);
      expect(editor.page.items[LookSlot.next]!.h, tall(1));
    });

    test('changes a copy and takes every step back', () {
      final turntable = ready('turntable');
      open(turntable)
        ..change((look) => look.copyWith(title: LookTitle.round))
        ..change((look) => look.copyWith(line: LookLine.bar));
      expect(editor.look.id, 'copy');
      expect(editor.look.base, 'turntable');
      expect(turntable.ready, isTrue);

      editor.undo();
      expect(editor.look.title, LookTitle.round);
      expect(editor.look.line, turntable.line);
      editor.undo();
      expect(editor.look.title, turntable.title);
      expect(editor.canUndo, isFalse);
      editor.undo();
      expect(kept.last, editor.look);
    });

    test('sets the parts free when one is dragged', () {
      open(ready('turntable'));
      final before = {...editor.items};
      final title = before[LookSlot.title]!;
      final at = Offset(title.cx, title.cy);
      expect(editor.begin(LookSlot.title, LookGrip.move, at), isTrue);
      editor
        ..pull(at + const Offset(24, -120), near: 0)
        ..letGo();
      expect(editor.look.layout, LookLayout.free);
      final items = editor.page.items;
      expect(items[LookSlot.title]!.cy, moreOrLessEquals(title.cy - 120));
      // The others stay where they stood.
      expect(
        items[LookSlot.buttons]!.cy,
        moreOrLessEquals(before[LookSlot.buttons]!.cy),
      );
      expect(kept, hasLength(1));

      editor.undo();
      expect(editor.look.layout, ready('turntable').layout);
    });

    test('a repeated snap only reports changed places and guides', () {
      open(ready('turntable'));
      final cover = editor.items[LookSlot.cover]!;
      final middle = Offset(cover.cx, cover.cy);
      editor.begin(LookSlot.cover, LookGrip.move, middle);
      editor.pull(middle + const Offset(2, 48));
      expect(editor.guides, isNotEmpty);
      var updates = 0;
      editor.addListener(() => updates++);
      for (var i = 0; i < 12; i++) {
        editor.pull(middle + Offset((i % 5).toDouble(), 48));
      }
      expect(updates, 0);
      editor.pull(middle + const Offset(80, 48));
      expect(updates, 1);
      editor.letGo();
      expect(editor.guides, isEmpty);
      expect(kept, hasLength(1));
    });

    test('a pinch on a fixed size part leaves a ready look alone', () {
      final look = ready('turntable');
      open(look)
        ..begin(LookSlot.title, LookGrip.move, Offset.zero)
        ..pinch(1.3, 0)
        ..letGo();
      expect(editor.look, same(look));
      expect(editor.resting, isTrue);
      expect(kept, isEmpty);
      expect(editor.canUndo, isFalse);
    });

    test('lets a cover grow past the edge and turn', () {
      open(ready('turntable'));
      final cover = editor.items[LookSlot.cover]!;
      final corner = Offset(cover.cx + cover.w / 2, cover.cy);
      editor
        ..begin(LookSlot.cover, LookGrip.size, corner)
        ..pull(corner + Offset(cover.w, 0), near: 0)
        ..letGo();
      expect(
        editor.page.items[LookSlot.cover]!.w,
        greaterThan(LookForm.phone.width),
      );
    });

    test('adds pictures and words, and takes them away', () {
      open(ready('classic'))
        ..addPicture('asset:x', cutOut: true)
        ..addWords('Road trip');
      expect(editor.page.stickers, hasLength(2));
      expect(editor.look.pictures, {'asset:x'});
      expect(editor.sticker?.words, 'Road trip');
      editor.removeSelected();
      expect(editor.page.stickers, hasLength(1));
      expect(editor.selected, isNull);

      editor.setBackground('asset:y');
      expect(editor.look.color, LookColor.picture);
      editor.removeSelected();
      expect(editor.look.background, isNull);
      expect(editor.look.color, LookColor.cover);
    });

    test('never takes the play buttons away', () {
      open(ready('classic'))
        ..select(LookSlot.buttons)
        ..removeSelected();
      expect(editor.canUndo, isFalse);
      for (final part in LookPart.values.where(
        (part) => part.isFor(LookForm.phone, lock: false),
      )) {
        if (editor.look.has(LookForm.phone, part)) editor.toggle(part);
      }
      expect(_layOut(editor.look, LookForm.phone).items.keys, [
        LookSlot.buttons,
      ]);
    });

    test('puts parts beside each other on an empty page', () {
      const parts = [
        LookPart.cover,
        LookPart.title,
        LookPart.timeline,
        LookPart.shuffle,
        LookPart.volume,
      ];
      for (final form in LookForm.values) {
        for (final order in [
          parts,
          parts.reversed,
          [LookPart.lyricLine, LookPart.nextSong, ...parts.take(3)],
        ]) {
          open(LookKind.player.blank(form), form);
          order.forEach(editor.toggle);
          final page = editor.look.page(form);
          final cover = page.items[LookSlot.cover]!;
          final reason = '${form.name}, $order';
          expect(cover.w, greaterThan(form.height * .16), reason: reason);
          final title = page.items[LookSlot.title]!;
          expect(
            Rect.fromCenter(
              center: Offset(cover.cx, cover.cy),
              width: cover.w,
              height: cover.w,
            ).overlaps(Rect.fromLTWH(title.left, title.top, title.w, title.h)),
            isFalse,
            reason: reason,
          );
        }
      }
    });

    test('brings a part onto the page with the look chosen for it', () {
      final blank = LookKind.player.blank(LookForm.phone);
      open(blank).dress(
        LookPart.title,
        (look) => look.copyWith(title: LookTitle.values.last),
      );
      expect(editor.look.title, LookTitle.values.last);
      expect(editor.page.parts, {LookPart.title});
      // Taken away, it comes back where it was.
      editor.changePage(
        (page) => page.copyWith(
          items: {
            ...page.items,
            LookSlot.title: page.items[LookSlot.title]!.copyWith(cy: 200),
          },
        ),
      );
      editor
        ..toggle(LookPart.title)
        ..dress(LookPart.title, (look) => look);
      expect(editor.page.items[LookSlot.title]!.cy, 200);
      editor.undo();
      expect(editor.page.parts, isEmpty);

      // A line around the cover needs both.
      open(blank).setPath(LookPath.circle);
      expect(editor.page.parts, {LookPart.cover, LookPart.timeline});
      expect(editor.curved, isTrue);
      open(blank).setPath(blank.path);
      expect(editor.page.parts, {LookPart.timeline});

      open(blank).setCover('asset:moon');
      editor
        ..toggle(LookPart.cover)
        ..setCover('asset:moon');
      expect(editor.look.picture, 'asset:moon');
      expect(editor.shows(LookPart.cover), isTrue);
      editor.setCover('asset:moon');
      expect(editor.look.picture, isNull);
    });

    test('gives an empty page its main parts in another layout', () {
      const whole = {LookPart.cover, LookPart.title, LookPart.timeline};
      for (final form in LookForm.values) {
        final blank = LookKind.player.blank(form);
        for (final layout in LookLayout.values) {
          open(blank, form).setLayout(layout);
          expect(
            editor.page.parts,
            layout == LookLayout.free ? isEmpty : whole,
            reason: '${form.name}, ${layout.name}',
          );
        }
        open(blank, form).surprise();
        expect(editor.page.parts, whole);
      }
    });

    test('puts another player together by chance', () {
      final before = open(ready('classic')).look;
      editor.surprise();
      final look = editor.look;
      expect(look.layout, isNot(before.layout));
      expect(look.art, isNot(before.art));
      expect(look.title, isNot(before.title));
      expect(look.line, isNot(before.line));
      expect(look.buttons, isNot(before.buttons));
      expect(look.color, isNot(before.color));
      editor.undo();
      expect(editor.look.layout, before.layout);
    });

    test('keeps the parts of each form apart', () {
      open(ready('classic'), LookForm.computer).toggle(LookPart.sleepTimer);
      expect(editor.look.has(LookForm.computer, LookPart.sleepTimer), isTrue);
      expect(editor.look.has(LookForm.phone, LookPart.sleepTimer), isFalse);
    });
  });
}
