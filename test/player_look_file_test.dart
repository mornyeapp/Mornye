import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/player_look_file.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// A picture of [width] by 40, see-through on its left where [cutOut].
Future<Uint8List> _picture({int width = 60, bool cutOut = false}) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTRB(cutOut ? width / 2 : 0, 0, width + 0.0, 40),
    ui.Paint()..color = const ui.Color(0xFF3366AA),
  );
  final image = await recorder.endRecording().toImage(width, 40);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return Uint8List.sublistView(data!);
}

/// The image itself must still be large after camera notes are removed.
Future<Uint8List> _detailedCutOut() async {
  const width = 400;
  final random = Random(42);
  final pixels = Uint8List(width * width * 4);
  for (var i = 0; i < pixels.length; i += 4) {
    if (i < pixels.length ~/ 8) continue;
    pixels[i] = random.nextInt(256);
    pixels[i + 1] = random.nextInt(256);
    pixels[i + 2] = random.nextInt(256);
    pixels[i + 3] = 255;
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: width,
    height: width,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await descriptor.instantiateCodec();
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  codec.dispose();
  descriptor.dispose();
  buffer.dispose();
  return Uint8List.sublistView(data!);
}

/// [png] with a note in it, as a camera leaves the place of a photo.
Uint8List _withNote(Uint8List png, String note) {
  final body = [...ascii.encode('tEXt'), ...latin1.encode('Place\x00$note')];
  Uint8List number(int value) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, value);
  // After the signature and the header.
  const at = 33;
  return Uint8List.fromList([
    ...png.sublist(0, at),
    ...number(body.length - 4),
    ...body,
    ...number(getCrc32(body)),
    ...png.sublist(at),
  ]);
}

class _CountingStore extends LookPictures {
  _CountingStore(Directory folder) : super(directory: () async => folder);

  int scans = 0;

  @override
  Future<List<String>> added() {
    scans++;
    return super.added();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory folder;
  LookPictures store(String name) =>
      LookPictures(directory: () async => Directory(p.join(folder.path, name)));

  setUp(() => folder = Directory.systemTemp.createTempSync('look_file'));
  tearDown(() => folder.deleteSync(recursive: true));

  final desk = readyPlayerLooks.firstWhere((look) => look.id == 'desk');

  /// One that shows [background] and [sticker], and words.
  PlayerLook own({required String background, required String sticker}) {
    const at = LookItem(cx: 100, cy: 200, w: 80);
    return desk
        .copyWith(
          id: 'desk-1',
          base: 'desk',
          background: () => LookBackground(picture: background, blur: .4),
        )
        .withPage(
          LookForm.phone,
          desk
              .page(LookForm.phone)
              .copyWith(
                stickers: [
                  for (final (id, picture, words) in [
                    ('s1', sticker, null),
                    ('s2', null, 'Hello'),
                    ('s3', 'asset:moon', null),
                  ])
                    LookSticker(
                      id: id,
                      at: at,
                      style: StickerStyle.plain,
                      picture: picture,
                      words: words,
                    ),
                ],
              ),
        );
  }

  Uint8List archive(
    Object? about, {
    Map<String, List<int>> pictures = const {},
    bool packed = false,
  }) {
    final archive = Archive();
    void add(String name, List<int> bytes) => archive.addFile(
      packed
          ? ArchiveFile.bytes(name, bytes)
          : ArchiveFile.noCompress(name, bytes.length, bytes),
    );
    add('player.json', utf8.encode(jsonEncode(about)));
    pictures.forEach((name, bytes) => add('pictures/$name', bytes));
    return ZipEncoder().encodeBytes(archive);
  }

  test('a player arrives with its pictures', () async {
    final mine = store('mine');
    final theirs = store('theirs');
    final look = own(
      background: await mine.add(await _picture()),
      sticker: await mine.add(await _picture(width: 90, cutOut: true)),
    );
    final bytes = await PlayerLookFile.write(
      look,
      name: 'Rainy desk',
      by: 'Kim',
      pictures: mine,
    );
    final read = await PlayerLookFile.read(bytes, pictures: theirs);

    expect(read.name, 'Rainy desk');
    expect(read.by, 'Kim');
    expect(read.background!.blur, .4);
    final under = await theirs.load(read.background!.picture);
    expect((under!.image.width, under.cutOut), (60, false));
    final [picture, words, moon] = read.page(LookForm.phone).stickers;
    final cut = await theirs.load(picture.picture!);
    expect((cut!.image.width, cut.cutOut), (90, true));
    expect(words.words, 'Hello');
    expect(moon.picture, 'asset:moon');
    expect(await theirs.added(), hasLength(2));

    // Once more: the pictures are here already.
    expect(await PlayerLookFile.read(bytes, pictures: theirs), read);
    expect(await theirs.added(), hasLength(2));
  });

  test('an import scans once and only displays pictures on demand', () async {
    final theirs = _CountingStore(folder);
    final first = await _picture(width: 90);
    final second = await _picture(width: 70);
    final bytes = archive(
      {
        'mornyePlayer': 1,
        'look': own(background: 'p1', sticker: 'p2').toJson(),
      },
      pictures: {'p1': first, 'p2': second},
    );
    final received = await PlayerLookFile.read(bytes, pictures: theirs);
    expect(theirs.scans, 1);
    final ids = received.pictures.where(LookPictures.isOwn).toList();
    expect(ids, hasLength(2));
    expect(ids.map((id) => theirs.peek(id)), everyElement(isNull));
    // A newer, different file of the same size is not a match.
    await File(
      p.join(folder.path, 'p999'),
    ).writeAsBytes(Uint8List(second.length));
    theirs.scans = 0;
    expect(await PlayerLookFile.read(bytes, pictures: theirs), received);
    expect(theirs.scans, 1);
    expect(await theirs.added(), hasLength(3));
    expect((await theirs.load(ids.first))!.image.width, 90);
  });

  test('an unsupported player leaves the gallery untouched', () async {
    final mine = _CountingStore(folder);
    final bytes = archive(
      {
        'mornyePlayer': 1,
        'look': own(background: 'p1', sticker: 'p1').toJson(),
      },
      pictures: {'p1': await _picture()},
    );
    await expectLater(
      PlayerLookFile.read(
        bytes,
        pictures: mine,
        check: (look) => throw UnsupportedError(look.id),
      ),
      throwsUnsupportedError,
    );
    expect(mine.scans, 0);
    expect(folder.listSync(), isEmpty);
  });

  test(
    'overlapping imports share one copy, even after a failed import',
    () async {
      final mine = store('mine');
      final same = await _picture();
      final previous = await mine.add(same);
      final photo = await _picture(width: 110);
      final imports = await Future.wait([
        for (var i = 0; i < 2; i++) mine.addShared({'a': same, 'b': photo}),
      ]);
      expect(imports.first, imports.last);
      expect(imports.first['a'], previous);
      final newImage = await _picture(width: 130);
      await expectLater(
        mine.addShared({'a': same, 'b': newImage, 'c': Uint8List(4)}),
        throwsFormatException,
      );
      final retry = await mine.addShared({'b': photo, 'a': same});
      expect(retry, imports.first);
      expect(await mine.added(), unorderedEquals(imports.first.values));
    },
  );

  test(
    'a large player keeps transparency and drops camera notes on its way back',
    () async {
      final source = store('original');
      final destination = store('copy');
      final detailed = _withNote(await _detailedCutOut(), 'Place of origin');
      final file = archive(
        {
          'mornyePlayer': 1,
          'look': own(background: 'p1', sticker: 'p2').toJson(),
        },
        pictures: {'p1': detailed, 'p2': detailed},
      );
      final read = await PlayerLookFile.read(file, pictures: source);
      final [id] = read.pictures.where(LookPictures.isOwn).toList();
      expect((await source.load(id))!.cutOut, isTrue);
      final shared = await PlayerLookFile.write(
        read,
        name: 'Light',
        by: '',
        pictures: source,
      );
      expect(shared.length, lessThan(file.length));
      expect(shared.length, greaterThan(256 * 1024));
      expect(latin1.decode(shared), isNot(contains('Place of origin')));
      final arrived = await PlayerLookFile.read(shared, pictures: destination);
      final [copy] = arrived.pictures.where(LookPictures.isOwn).toList();
      final picture = (await destination.load(copy))!;
      expect((picture.image.width, picture.cutOut), (400, true));
    },
  );

  test('a photo leaves without what the camera wrote into it', () async {
    final mine = store('mine');
    final photo = _withNote(await _picture(), 'Home, sweet home');
    expect(latin1.decode(photo), contains('sweet home'));
    final look = own(background: await mine.add(photo), sticker: 'asset:mug');
    final bytes = await PlayerLookFile.write(
      look,
      name: 'Desk',
      by: '',
      pictures: mine,
    );
    expect(latin1.decode(bytes), isNot(contains('sweet home')));
    expect(ZipDecoder().decodeBytes(bytes).files, hasLength(2));
  });

  test('a picture that is gone is left out', () async {
    final mine = store('mine');
    final bytes = await PlayerLookFile.write(
      own(background: 'p1', sticker: 'p2'),
      name: 'Desk',
      by: '',
      pictures: mine,
    );
    final read = await PlayerLookFile.read(bytes, pictures: store('theirs'));
    expect(read.background, isNull);
    expect(read.page(LookForm.phone).stickers.map((s) => s.id), ['s2', 's3']);
  });

  test('refuses what is no player, and keeps no picture of it', () async {
    final theirs = store('theirs');
    final look = own(background: 'p1', sticker: 'p2').toJson();
    final good = await _picture();
    Future<void> refused(Uint8List bytes, [Matcher? error]) => expectLater(
      PlayerLookFile.read(bytes, pictures: theirs),
      throwsA(error ?? anything),
    );

    // What is changed below makes the difference.
    final whole = await PlayerLookFile.read(
      archive(
        {'mornyePlayer': 1, 'look': look},
        pictures: {'p1': good, 'p2': good},
      ),
      pictures: store('others'),
    );
    // The two are the same picture, which is kept once.
    expect(whole.pictures.where(LookPictures.isOwn), hasLength(1));

    // One that was started from an empty page is known.
    final started = LookKind.player
        .blank(LookForm.phone)
        .copyWith(id: 'blank-1', base: PlayerLook.blankId);
    final bytes = archive({'mornyePlayer': 1, 'look': started.toJson()});
    expect((await PlayerLookFile.read(bytes)).base, PlayerLook.blankId);

    await refused(Uint8List.fromList(utf8.encode('no zip at all')));
    await refused(archive({'look': look}));
    await refused(archive({'mornyePlayer': 1}));
    await refused(
      archive({'mornyePlayer': 2, 'look': look}),
      isA<PlayerLookTooNew>(),
    );
    await refused(
      archive({
        'mornyePlayer': 1,
        'look': {...look, 'base': 'later'},
      }),
      isA<PlayerLookTooNew>(),
    );
    // The second picture is none, is missing, or is larger than any we write.
    for (final second in [
      utf8.encode('no picture'),
      null,
      await _picture(width: 1800),
    ]) {
      await refused(
        archive(
          {'mornyePlayer': 1, 'look': look},
          pictures: {'p1': good, 'p2': ?second},
        ),
      );
    }
    // Packed bytes could be far larger than the file.
    await refused(
      archive(
        {'mornyePlayer': 1, 'look': look},
        pictures: {'p1': good, 'p2': good},
        packed: true,
      ),
    );
    await refused(
      archive({
        'mornyePlayer': 1,
        'look': own(background: '../../p1', sticker: 'asset:moon').toJson(),
      }),
    );
    expect(await theirs.added(), isEmpty);
  });

  test('keeps places, words and stickers within what can be drawn', () async {
    Object sticker(int i) => {
      'id': 's$i',
      'at': {'cx': 1e30, 'cy': -1e30, 'w': 1e30, 'turn': 1e30},
      'words': 'x' * 5000,
    };
    final json = {
      ...desk.copyWith(id: 'desk-1', base: 'desk').toJson(),
      'name': 'n' * 5000,
      'pages': {
        'phone': {
          'parts': ['cover'],
          'stickers': [for (var i = 0; i < 500; i++) sticker(i)],
        },
      },
    };
    final read = await PlayerLookFile.read(
      archive({'mornyePlayer': 1, 'look': json}),
      pictures: store('theirs'),
    );
    expect(read.name!.length, lessThan(400));
    final stickers = read.page(LookForm.phone).stickers;
    expect(stickers, hasLength(LookPage.mostStickers));
    expect(stickers.first.words!.length, lessThan(1000));
    expect(stickers.first.at.w, lessThan(5000));
    expect(stickers.first.at.cy, greaterThan(-5000));
  });

  test('names the file so that every system takes it', () {
    expect(PlayerLookFile.nameFor('My Turntable 2'), endsWith('.mornyeplayer'));
    expect(PlayerLookFile.nameFor('a/b: "c"?'), 'a b c.mornyeplayer');
    expect(PlayerLookFile.nameFor('../..'), 'Player.mornyeplayer');
    expect(PlayerLookFile.isNamed('Desk.MORNYEPLAYER'), isTrue);
    expect(PlayerLookFile.isNamed('Desk.mp3'), isFalse);
  });

  test('knows one without its name', () async {
    final file = File(p.join(folder.path, 'document'));
    file.writeAsBytesSync(
      await PlayerLookFile.write(desk, name: 'Desk', by: ''),
    );
    expect(await PlayerLookFile.isOne(file.path), isTrue);
    file.writeAsStringSync('PK' * 40);
    expect(await PlayerLookFile.isOne(file.path), isFalse);
    expect(await PlayerLookFile.isOne(p.join(folder.path, 'gone')), isFalse);
  });

  test(
    'a player opened first of all leaves the saved ones as they are',
    () async {
      final saved = PlayerLooks(
        chosen: 'desk-1',
        own: [desk.copyWith(id: 'desk-1', base: 'desk')],
      );
      SharedPreferences.setMockInitialValues({
        LookKind.player.prefsKey: jsonEncode(saved.toJson()),
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(playerLooksProvider.notifier);
      final opened = desk.copyWith(
        id: 'desk-1',
        base: 'desk',
        name: () => 'Rainy desk',
        by: () => 'Kim',
      );

      final taken = await notifier.take(opened);
      PlayerLooks looks() => container.read(playerLooksProvider);
      expect(looks().chosen, 'desk-1');
      expect(looks().own, [saved.own.single, taken]);
      expect(taken.id, isNot('desk-1'));

      // Opened again it is the same one, and it takes no number of our own.
      expect(await notifier.take(opened), taken);
      expect(looks().own, hasLength(2));
      notifier.remove(saved.own.single);
      expect(notifier.copyOf(desk).number, 1);
    },
  );
}
