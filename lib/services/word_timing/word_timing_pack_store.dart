import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mornye/services/verified_download.dart';
import 'package:mornye/services/word_timing/word_timing_pack.dart';
import 'package:path_provider/path_provider.dart';

/// The language packs on this device, there only after an explicit download.
class WordTimingPackStore {
  WordTimingPackStore({Future<Directory> Function()? root})
    : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;
  late final Future<Directory> _folder = _openFolder();

  static const _ending = '.tzf';

  Future<Directory> _openFolder() async {
    final folder = Directory('${(await _root()).path}/word_timing');
    // Once, before a download can write here.
    await deletePartialDownloads(folder);
    return folder;
  }

  Future<File> file(WordTimingPack pack) async =>
      File('${(await _folder).path}/${pack.id}$_ending');

  /// The packs that are here, with the room each takes.
  Future<Map<String, int>> installed() async {
    final sizes = <String, int>{};
    for (final pack in wordTimingPacks) {
      final stat = await (await file(pack)).stat();
      if (stat.type == FileSystemEntityType.file) sizes[pack.id] = stat.size;
    }
    return sizes;
  }

  Future<void> remove(WordTimingPack pack) async {
    final model = await file(pack);
    if (await model.exists()) await model.delete();
  }

  /// Downloads and unpacks [pack]. [progress] hears the bytes received so
  /// far; closing [client] stops it, and nothing half done stays behind.
  Future<void> download(
    WordTimingPack pack,
    http.Client client,
    void Function(int received) progress,
  ) async => downloadPinnedFile(
    (url: pack.url, size: pack.size, checksum: pack.checksum),
    await file(pack),
    client,
    progress: progress,
    unpack: gzip.decoder,
  );
}
