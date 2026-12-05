import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mornye/services/ffmpeg_metadata.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('ArtistPictures');

/// The most a chosen picture keeps on its longest side.
const _customMaxDimension = 1024;

/// A name without a picture is looked up again after this long.
const artistPictureLookupInterval = Duration(days: 30);

/// What is kept for one Library artist's portrait.
class ArtistPictureRecord {
  const ArtistPictureRecord({this.custom, this.found, this.lookedUp});

  factory ArtistPictureRecord.fromJson(Map<String, dynamic> json) {
    final lookedUp = json['lookedUp'];
    return ArtistPictureRecord(
      custom: json['custom'] as String?,
      found: json['found'] as String?,
      lookedUp: lookedUp is int
          ? DateTime.fromMillisecondsSinceEpoch(lookedUp)
          : null,
    );
  }

  /// The picture the person chose: a file name in the store's folder.
  final String? custom;

  /// A picture found by the artist's name: a link.
  final String? found;

  /// When the name was last looked up, with or without a result.
  final DateTime? lookedUp;

  bool get isEmpty => custom == null && found == null && lookedUp == null;

  /// Whether the name should be looked up at [now]: never asked, or asked
  /// without a result [artistPictureLookupInterval] ago.
  bool lookupDue(DateTime now) {
    if (found != null) return false;
    final asked = lookedUp;
    return asked == null ||
        now.difference(asked) >= artistPictureLookupInterval;
  }

  Map<String, dynamic> toJson() => {
    'custom': ?custom,
    'found': ?found,
    'lookedUp': ?lookedUp?.millisecondsSinceEpoch,
  };
}

/// Portraits of Library artists, keyed by the name the Artists page groups
/// by: the picture the person chose (a file here) and the one found by name
/// (a link). One index file; a chosen picture is never dropped on its own.
class ArtistPictureStore {
  ArtistPictureStore({
    Future<Directory> Function()? directory,
    Future<bool> Function(String input, String output)? resize,
  }) : _directory = directory ?? getApplicationSupportDirectory,
       _resize = resize ?? _resizeWithFFmpeg;

  static final instance = ArtistPictureStore();

  final Future<Directory> Function() _directory;
  final Future<bool> Function(String input, String output) _resize;
  Map<String, ArtistPictureRecord>? _records;
  Future<void> _writing = Future.value();

  static Future<bool> _resizeWithFFmpeg(String input, String output) =>
      FFmpegMetadata.resizeCoverArt(
        inputPath: input,
        outputPath: output,
        maxDimension: _customMaxDimension,
      );

  Future<Directory> get _root async =>
      Directory(p.join((await _directory()).path, 'artist_pictures'));

  Future<Map<String, ArtistPictureRecord>> _load() async {
    final loaded = _records;
    if (loaded != null) return loaded;
    final records = <String, ArtistPictureRecord>{};
    try {
      // One small file, read once and in one go, so a row's picture never
      // waits on the file system twice.
      final index = File(p.join((await _root).path, 'index.json'));
      if (index.existsSync()) {
        final json = jsonDecode(index.readAsStringSync());
        for (final MapEntry(:key, :value) in (json as Map).entries) {
          if (value is Map<String, dynamic>) {
            records['$key'] = ArtistPictureRecord.fromJson(value);
          }
        }
      }
    } catch (error) {
      _log.w('Ignoring the artist picture index: ${error.runtimeType}');
    }
    return _records ??= records;
  }

  /// Changes [artist]'s record and saves the index; one change at a time.
  Future<void> _update(
    String artist,
    ArtistPictureRecord Function(ArtistPictureRecord) change,
  ) {
    final key = libraryArtistKey(artist);
    if (key.isEmpty) return Future.value();
    return _writing = _writing.then((_) async {
      final records = await _load();
      final next = change(records[key] ?? const ArtistPictureRecord());
      if (next.isEmpty) {
        records.remove(key);
      } else {
        records[key] = next;
      }
      final root = await _root;
      await root.create(recursive: true);
      final draft = File(p.join(root.path, 'index.json.tmp'));
      await draft.writeAsString(
        jsonEncode({
          for (final entry in records.entries) entry.key: entry.value.toJson(),
        }),
      );
      await draft.rename(p.join(root.path, 'index.json'));
    });
  }

  Future<ArtistPictureRecord?> read(String artist) async =>
      (await _load())[libraryArtistKey(artist)];

  /// The file of the picture chosen for [artist]; null without one or when
  /// the file is gone.
  Future<String?> customPath(String artist) async {
    final name = (await read(artist))?.custom;
    if (name == null) return null;
    final file = File(p.join((await _root).path, name));
    return file.existsSync() ? file.path : null;
  }

  /// Keeps a copy of the image at [sourcePath], at most 1024 pixels a side,
  /// as [artist]'s picture and returns its path. Throws when the image
  /// cannot be read.
  Future<String> setCustom(String artist, String sourcePath) async {
    final key = libraryArtistKey(artist);
    if (key.isEmpty) throw ArgumentError.value(artist, 'artist');
    final root = await _root;
    await root.create(recursive: true);
    // A new name each time: a replaced picture never shows from a cache.
    final digest = sha1.convert(utf8.encode(key)).toString().substring(0, 16);
    final name = '$digest-${DateTime.now().microsecondsSinceEpoch}.jpg';
    final path = p.join(root.path, name);
    if (!await _resize(sourcePath, path)) {
      await deleteFileQuietly(File(path));
      throw StateError('Unable to read the chosen picture');
    }
    String? previous;
    await _update(artist, (record) {
      previous = record.custom;
      return ArtistPictureRecord(
        custom: name,
        found: record.found,
        lookedUp: record.lookedUp,
      );
    });
    if (previous != null && previous != name) {
      await deleteFileQuietly(File(p.join(root.path, previous)));
    }
    return path;
  }

  /// Forgets the picture chosen for [artist] and deletes its file.
  Future<void> removeCustom(String artist) async {
    String? previous;
    await _update(artist, (record) {
      previous = record.custom;
      return ArtistPictureRecord(
        found: record.found,
        lookedUp: record.lookedUp,
      );
    });
    if (previous != null) {
      await deleteFileQuietly(File(p.join((await _root).path, previous)));
    }
  }

  /// Records a lookup of [artist] by name at [now]: the picture's link, or
  /// null when none was found.
  Future<void> saveLookup(String artist, String? url, {DateTime? now}) =>
      _update(
        artist,
        (record) => ArtistPictureRecord(
          custom: record.custom,
          found: url ?? record.found,
          lookedUp: now ?? DateTime.now(),
        ),
      );
}
