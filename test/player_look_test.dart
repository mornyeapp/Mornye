import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Brightness, ColorScheme;
import 'package:mornye/controllers/player_look_editor.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _titleHeight(double width, double size, int lines) => size * 2.1;

LookLayoutResult _layOut(PlayerLook look, LookForm form, {int upcoming = 4}) =>
    layOutLook(
      look,
      LookStage.fit(
        form,
        Rect.fromLTWH(0, 0, form.width, form.height).size,
        top: LookStage.headerOf(form),
        bottom: LookStage.footOf(form),
      ),
      titleHeight: _titleHeight,
      lyrics: true,
      upcoming: upcoming,
    );

Future<ProviderContainer> _container({
  String? saved,
  MediaItem? playing,
}) async {
  SharedPreferences.setMockInitialValues({
    PlayerLooksNotifier.prefsKey: ?saved,
  });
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
      final saved = prefs.getString(PlayerLooksNotifier.prefsKey)!;
      expect(PlayerLooks.fromJson(jsonDecode(saved)), looks());

      notifier.remove(looks().look);
      expect(looks().chosen, 'giant');
      expect(looks().own.single.id, first.id);
      notifier.remove(ready('giant'));
      expect(looks().all, contains(ready('giant')));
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
    expect(on(LookColor.picture), Brightness.dark);
    expect(on(LookColor.cover), Brightness.light);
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
      for (final part in LookPart.values) {
        if (editor.look.has(LookForm.phone, part)) editor.toggle(part);
      }
      expect(_layOut(editor.look, LookForm.phone).items.keys, [
        LookSlot.buttons,
      ]);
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
