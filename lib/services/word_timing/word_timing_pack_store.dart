import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/services/word_timing/word_timing_pack.dart';
import 'package:path_provider/path_provider.dart';

/// The language packs on this device, there only after an explicit download.
class WordTimingPackStore {
  WordTimingPackStore({Future<Directory> Function()? root})
    : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;
  late final Future<Directory> _folder = _openFolder();

  static const _ending = '.tzf';
  static const _patience = Duration(seconds: 45);

  Future<Directory> _openFolder() async {
    final folder = Directory('${(await _root()).path}/word_timing');
    // Once, before a download can write here: what an app that was closed
    // halfway left behind.
    if (await folder.exists()) {
      await for (final entry in folder.list()) {
        if (entry is File && entry.path.endsWith('.part')) {
          await entry.delete();
        }
      }
    }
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
  ) async {
    final target = await file(pack);
    await target.parent.create(recursive: true);
    final partial = File('${target.path}.part');
    try {
      final response = await client
          .send(http.Request('GET', pack.url))
          .timeout(_patience);
      if (response.statusCode != 200) {
        await response.stream.listen(null).cancel();
        throw const HttpException('Language pack download failed');
      }
      var received = 0;
      final digest = _DigestSink();
      final hash = sha256.startChunkedConversion(digest);
      final sink = partial.openWrite();
      try {
        await sink.addStream(
          response.stream
              .timeout(_patience)
              .map((bytes) {
                received += bytes.length;
                if (received > pack.size) throw const FormatException();
                hash.add(bytes);
                progress(received);
                return bytes;
              })
              .transform(gzip.decoder),
        );
      } finally {
        await sink.close();
      }
      hash.close();
      if (received != pack.size || '${digest.value}' != pack.checksum) {
        throw const FormatException('Invalid language pack');
      }
      await partial.rename(target.path);
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
