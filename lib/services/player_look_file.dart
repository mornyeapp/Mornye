import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:path/path.dart' as p;

/// A player made with a newer version of the app.
class PlayerLookTooNew implements Exception {
  const PlayerLookTooNew();
}

/// A player or a lock screen as a file, to hand to someone else: what it is
/// put together from and the pictures people added to it, in a zip that packs
/// nothing. So nothing in it is larger than the file itself.
abstract final class PlayerLookFile {
  static const extension = 'mornyeplayer';
  static const mimeType = 'application/octet-stream';

  /// What a file may hold at most.
  static const largest = 64 * 1024 * 1024;

  /// The pictures one player file may carry.
  static const _mostPictures = 60;

  static const _version = 1;
  static const _about = 'player.json';
  static const _pictures = 'pictures/';

  static bool isNamed(String name) =>
      p.extension(name).toLowerCase() == '.$extension';

  /// Whether the file at [path] is one, whatever it is called: some apps hand
  /// a file over without its name.
  static Future<bool> isOne(String path) async {
    try {
      final head = await File(path)
          .openRead(0, 30 + _about.length)
          .fold(<int>[], (bytes, more) => bytes..addAll(more));
      return head.length == 30 + _about.length &&
          head[0] == 0x50 &&
          head[1] == 0x4b &&
          latin1.decode(head.sublist(30)) == _about;
    } on FileSystemException {
      return false;
    }
  }

  /// A name for the file that every system takes.
  static String nameFor(String look) {
    final name = look
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    return '${name.isEmpty ? 'Player' : name}.$extension';
  }

  /// [look] under [name] by [by], with its pictures.
  static Future<Uint8List> write(
    PlayerLook look, {
    required String name,
    required String by,
    LookPictures? pictures,
  }) async {
    final store = pictures ?? LookPictures.instance;
    final names = <String, String>{};
    final files = <ArchiveFile>[];
    var length = 0;
    for (final id in look.pictures) {
      if (id.startsWith('asset:')) {
        names[id] = id;
        continue;
      }
      final bytes = await store.copyToShare(id);
      if (bytes == null) continue;
      length += bytes.length;
      if (length > largest) throw const FormatException('Too large');
      final name = 'p${files.length + 1}';
      names[id] = name;
      files.add(_file('$_pictures$name', bytes));
    }
    if (names.length > _mostPictures) {
      throw const FormatException('Too many pictures');
    }
    final json = {
      'mornyePlayer': _version,
      'look': _withPictures(
        look,
        names,
      ).copyWith(number: 1, name: () => name, by: () => by).toJson(),
    };
    final about = utf8.encode(jsonEncode(json));
    // Stored entries have short, known names. Leave room for both sets of
    // headers so the buffer can take each picture directly, in one copy.
    final output = OutputMemoryStream(
      size: length + about.length + 192 * (files.length + 1) + 22,
    );
    final encoder = ZipEncoder()..startEncode(output);
    final slice = Stopwatch()..start();
    encoder.add(_file(_about, about));
    for (final file in files) {
      // Let input and frames through between photos, including on slow phones.
      if (slice.elapsedMicroseconds >= 1500) {
        await Future<void>.delayed(Duration.zero);
        slice.reset();
      }
      encoder.add(file);
    }
    encoder.endEncode();
    final result = output.getBytes();
    if (result.length > largest) throw const FormatException('Too large');
    return result;
  }

  static ArchiveFile _file(String name, List<int> bytes) =>
      ArchiveFile.noCompress(name, bytes.length, bytes);

  /// The player in [bytes], its pictures added to the ones here. Throws for
  /// what is none.
  static Future<PlayerLook> read(
    Uint8List bytes, {
    LookPictures? pictures,
    void Function(PlayerLook)? check,
  }) async {
    if (bytes.length > largest) throw const FormatException('Too large');
    final store = pictures ?? LookPictures.instance;
    final archive = ZipDecoder().decodeBytes(bytes);
    Uint8List content(String name) {
      final file = archive.findFile(name);
      if (file == null ||
          file.compression != CompressionType.none ||
          file.size > bytes.length) {
        throw FormatException('No $name');
      }
      return file.content;
    }

    final json = jsonDecode(utf8.decode(content(_about)));
    if (json is! Map || json['mornyePlayer'] is! int) {
      throw const FormatException('No player');
    }
    if (json['mornyePlayer'] as int > _version) throw const PlayerLookTooNew();
    final look = PlayerLook.fromJson(json['look']);
    if (look == null) throw const FormatException('No player');
    if (!LookKind.of(look).ready.any((ready) => ready.id == look.base)) {
      throw const PlayerLookTooNew();
    }

    check?.call(look);
    final names = <String, String>{};
    final incoming = <String, Uint8List>{};
    var remaining = bytes.length;
    for (final id in look.pictures.take(_mostPictures)) {
      if (id.startsWith('asset:')) {
        // A newer app can come with more of them.
        if (readyLookPictures.contains(id)) names[id] = id;
        continue;
      }
      if (!LookPictures.isOwn(id)) throw const FormatException('No picture');
      final data = content('$_pictures$id');
      remaining -= data.length;
      if (remaining < 0) throw const FormatException('Too large');
      incoming[id] = data;
    }
    names.addAll(await store.addShared(incoming));
    return _withPictures(look, names).copyWith(by: () => look.by ?? '');
  }

  /// [look] with its pictures under the names in [to], without the ones that
  /// have none there.
  static PlayerLook _withPictures(PlayerLook look, Map<String, String> to) {
    final background = look.background;
    final under = background == null ? null : to[background.picture];
    return look.copyWith(
      background: () =>
          under == null ? null : background!.copyWith(picture: under),
      picture: () => to[look.picture],
      pages: {
        for (final MapEntry(key: form, value: page) in look.pages.entries)
          form: page.copyWith(
            stickers: [
              for (final sticker in page.stickers)
                if (sticker.picture == null || to[sticker.picture] != null)
                  LookSticker(
                    id: sticker.id,
                    at: sticker.at,
                    style: sticker.style,
                    picture: to[sticker.picture],
                    words: sticker.words,
                    front: sticker.front,
                  ),
            ],
          ),
      },
    );
  }
}
