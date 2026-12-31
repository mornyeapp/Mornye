import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_look_editor.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/player_look_file.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlayerLook _ready(String id) =>
    readyLockLooks.firstWhere((look) => look.id == id);

/// One people made from a ready one.
PlayerLook _own(String base) =>
    _ready(base).copyWith(id: '$base-1', base: base);

Map<String, LookItem> _items(
  PlayerLook look,
  LookForm form, {
  bool lyrics = true,
}) => layOutLook(
  look,
  LookStage.fit(form, Size(form.width, form.height), lock: true),
  titleHeight: (width, size, lines) => size * 2.1,
  lyrics: lyrics,
  upcoming: 4,
).items;

Rect _boxOf(LookItem item) =>
    Rect.fromLTWH(item.left, item.top, item.w, item.h);

Future<ProviderContainer> _container({
  Object? saved,
  LockPlayerStyle style = LockPlayerStyle.clock,
}) async {
  SharedPreferences.setMockInitialValues({
    LookKind.lock.prefsKey: ?(saved == null ? null : jsonEncode(saved)),
  });
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(
        AppSettings(lockPlayer: LockPlayerLook(style: style)),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.read(lockLooksProvider);
  await container.read(lockLooksProvider.notifier).whenLoaded();
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the first three are the ones the app always had', () {
    expect([
      for (final look in readyLockLooks.take(3)) lockStyleOf(look),
    ], LockPlayerStyle.values);
    for (final look in readyLockLooks.skip(3)) {
      expect(lockStyleOf(look), isNull, reason: look.id);
    }
    expect(lockStyleOf(_own('clock')), isNull);
  });

  test('a player of the same name is not one of them', () {
    for (final look in readyPlayerLooks) {
      expect(lockStyleOf(look), isNull, reason: look.id);
    }
  });

  test('every one survives the settings, and the way to the lock screen', () {
    for (final look in readyLockLooks) {
      final own = _own(look.id);
      expect(PlayerLook.fromJson(jsonDecode(jsonEncode(own))), own);
      expect(lockLookFrom(jsonDecode(jsonEncode(own))), own);
      expect(lockLookFrom(jsonDecode(jsonEncode(look))), look);
    }
    expect(lockLookFrom({'id': 'somewhere'}), isNull);
    expect(lockLookFrom('odd'), isNull);
    final odd = LookClock.fromJson({'face': 'sun', 'weight': 7})!;
    expect((odd.face, odd.weight), (LookFace.round, 1));
  });

  test('a player and a lock screen keep to their own parts', () {
    final json = _own('record').toJson();
    final pages = json['pages']! as Map<String, Object?>;
    for (final page in pages.values) {
      (page! as Map<String, Object?>)['parts'] = [
        for (final part in LookPart.values) part.name,
      ];
    }
    final look = PlayerLook.fromJson(json)!;
    expect(look.page(LookForm.phone).parts, contains(LookPart.lock));
    expect(look.page(LookForm.phone).parts, contains(LookPart.lyrics));
    expect(look.page(LookForm.phone).parts, isNot(contains(LookPart.devices)));
    // Nothing is pressed on a computer that is left alone.
    final idle = look.page(LookForm.computer).parts;
    expect(idle, isNot(contains(LookPart.controls)));
    expect(idle, isNot(contains(LookPart.lock)));
    expect(idle.any((part) => part.isButton), isFalse);
    expect(idle, contains(LookPart.clock));
  });

  group('the one in use', () {
    test('is the style of the settings until another is chosen', () async {
      final container = await _container(style: LockPlayerStyle.lyrics);
      expect(container.read(lockLookProvider).id, 'lyrics');

      final looks = container.read(lockLooksProvider.notifier);
      looks.choose('bedside');
      expect(container.read(lockLookProvider).id, 'bedside');
      looks.choose('cover');
      expect(container.read(lockLookProvider).id, 'cover');
      expect(
        container.read(settingsProvider).lockPlayer.style,
        LockPlayerStyle.cover,
      );
    });

    test('is read again, and players stay out of it', () async {
      final own = _own('dial');
      final container = await _container(
        saved: {
          'chosen': own.id,
          'own': [
            own.toJson(),
            readyPlayerLooks[1].copyWith(id: 'dial-2', base: 'dial').toJson(),
          ],
        },
      );
      expect(container.read(lockLooksProvider).own, [own]);
      expect(container.read(lockLookProvider), own);
      container.read(lockLooksProvider.notifier).remove(own);
      expect(container.read(lockLookProvider).id, 'dial');
    });
  });

  for (final form in LookForm.values) {
    test('every one has its parts on a ${form.name}', () {
      final page = Offset.zero & Size(form.width, form.height);
      for (final look in readyLockLooks) {
        final items = _items(look, form);
        expect(items, contains(LookSlot.clock), reason: look.id);
        for (final MapEntry(key: slot, value: item) in items.entries) {
          // Covers and pictures may run over the edge.
          if (!LookSlot.flat.contains(slot)) continue;
          final box = _boxOf(item);
          final reason = '${look.id} $slot $box';
          expect(box.left, greaterThanOrEqualTo(-1), reason: reason);
          expect(box.right, lessThanOrEqualTo(page.right + 1), reason: reason);
          expect(box.top, greaterThanOrEqualTo(0), reason: reason);
          expect(box.bottom, lessThanOrEqualTo(page.bottom), reason: reason);
        }
      }
    });

    test('its lyrics find room on a ${form.name}', () {
      for (final look in readyLockLooks) {
        final own = _own(look.id);
        final sings = lockLookSings(own, form);
        expect(sings, look.id == 'lyrics', reason: look.id);

        final open = lockLookTurned(own, lyrics: true);
        expect(lockLookSings(open, form), isTrue, reason: look.id);
        final items = _items(open, form);
        final lyrics = _boxOf(items[LookSlot.lyric]!).deflate(1);
        for (final slot in LookSlot.flat) {
          if (slot == LookSlot.lyric || items[slot] == null) continue;
          expect(
            _boxOf(items[slot]!).deflate(1).overlaps(lyrics),
            isFalse,
            reason: '${look.id} $slot',
          );
        }
        // The buttons people chose stay where they were chosen for.
        expect(
          open.page(form).parts.where((part) => part.isButton),
          unorderedEquals(own.page(form).parts.where((part) => part.isButton)),
          reason: look.id,
        );

        final closed = lockLookTurned(open, lyrics: false);
        expect(lockLookSings(closed, form), isFalse, reason: look.id);
      }
    });
  }

  group('the editor', () {
    late PlayerLookEditor editor;
    PlayerLookEditor open(PlayerLook look, [LookForm form = LookForm.phone]) {
      editor = PlayerLookEditor(look: look, form: form, keep: (look) => look);
      addTearDown(editor.dispose);
      return editor;
    }

    double shareOf(LookItem item) => item.h / item.w;

    test('fills an empty page by chance, or with what is chosen', () {
      for (final form in LookForm.values) {
        final blank = LookKind.lock.blank(form);
        open(blank, form).surprise();
        expect(editor.page.parts, {
          LookPart.clock,
          LookPart.cover,
          LookPart.title,
          LookPart.timeline,
          if (form != LookForm.computer) LookPart.controls,
        });
        editor.undo();
        expect(editor.look.pages, blank.pages);

        // Also with the one it has already.
        editor.setDate(blank.clock!.date);
        expect(editor.shows(LookPart.date), isTrue);
        editor
          ..toggle(LookPart.clock)
          ..setClock((clock) => clock.copyWith(face: LookFace.flip));
        expect(editor.shows(LookPart.clock), isTrue);
      }
    });

    test('gives every kind of clock its own proportions', () {
      for (final form in LookForm.values) {
        open(_own('record'), form);
        for (final face in LookFace.values) {
          editor.setClock((clock) => clock.copyWith(face: face));
          final item = _items(editor.look, form)[LookSlot.clock]!;
          final box = _boxOf(item);
          final reason = '${form.name} ${face.name} $box';
          expect(box.left, greaterThanOrEqualTo(-1), reason: reason);
          expect(box.right, lessThanOrEqualTo(form.width + 1), reason: reason);
          expect(box.bottom, lessThanOrEqualTo(form.height), reason: reason);
          if (face.ratio(editor.clockFlow) case final ratio?) {
            expect(shareOf(item), closeTo(ratio, ratio * .06), reason: reason);
          }
        }
      }
    });

    test('stands the digits up and lays them down', () {
      open(_own('fill'));
      for (final flow in LookFlow.values) {
        editor.stand(flow);
        expect(editor.clockFlow, flow);
      }
      while (editor.canUndo) {
        editor.undo();
      }
      expect(editor.look, _own('fill'));
    });

    test('a calendar needs larger letters than words', () {
      open(_own('record')).setDate(LookDate.sheet);
      final sheet = editor.itemOf(LookSlot.date)!;
      expect(sheet.size, greaterThanOrEqualTo(26));
      expect(
        shareOf(sheet.copyWith(w: sheet.size * LookClock.sheetWide)),
        closeTo(LookClock.sheetTall, .01),
      );
      editor.setDate(LookDate.short);
      expect(editor.itemOf(LookSlot.date)!.size, 20);
    });

    test('pulling a corner keeps the digits whole', () {
      open(_own('bedside')).select(LookSlot.clock);
      final before = editor.itemOf(LookSlot.clock)!;
      final corner = Offset(before.left + before.w, before.top + before.h);
      expect(editor.begin(LookSlot.clock, LookGrip.size, corner), isTrue);
      editor
        ..pull(corner - const Offset(120, 60))
        ..letGo();
      final after = editor.itemOf(LookSlot.clock)!;
      expect(after.w, lessThan(before.w));
      expect(shareOf(after), closeTo(shareOf(before), .02));
    });

    test('puts another lock screen together by chance', () {
      final before = open(_own('record')).look;
      for (var i = 0; i < 12; i++) {
        editor.surprise();
        final look = editor.look;
        expect(look.isLock, isTrue);
        expect(look.clock, isNot(before.clock));
        final page = look.page(LookForm.phone);
        expect(page.parts, contains(LookPart.clock));
        expect(PlayerLook.fromJson(jsonDecode(jsonEncode(look))), look);
        editor.undo();
      }
      expect(editor.look, before);
    });
  });

  test('a lock screen arrives as one, with its picture', () async {
    final folder = Directory.systemTemp.createTempSync('lock_look');
    addTearDown(() => folder.deleteSync(recursive: true));
    final pictures = LookPictures(
      directory: () async => Directory('${folder.path}/pictures'),
    );
    final look = _own('window');
    final bytes = await PlayerLookFile.write(
      look,
      name: 'Rain',
      by: 'Kim',
      pictures: pictures,
    );
    final read = await PlayerLookFile.read(bytes, pictures: pictures);
    expect(LookKind.of(read), LookKind.lock);
    expect((read.name, read.by), ('Rain', 'Kim'));
    expect(read.background, look.background);
    expect(read.clock, look.clock);
    expect(read.pages, look.pages);
  });
}
