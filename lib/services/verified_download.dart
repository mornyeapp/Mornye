import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// A file with known contents, from a fixed address.
typedef PinnedFile = ({Uri url, int size, String checksum});

/// Downloads [file] to [target], through [unpack] if it is packed. [progress]
/// hears the bytes received so far; closing [client] stops it. Nothing half
/// done or different stays behind.
Future<void> downloadPinnedFile(
  PinnedFile file,
  File target,
  http.Client client, {
  required void Function(int received) progress,
  Converter<List<int>, List<int>>? unpack,
}) async {
  const patience = Duration(seconds: 45);
  await target.parent.create(recursive: true);
  final partial = File('${target.path}.part');
  try {
    final response = await client
        .send(http.Request('GET', file.url))
        .timeout(patience);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw const HttpException('Download failed');
    }
    var received = 0;
    final digest = _DigestSink();
    final hash = sha256.startChunkedConversion(digest);
    final sink = partial.openWrite();
    try {
      final bytes = response.stream.timeout(patience).map((bytes) {
        received += bytes.length;
        if (received > file.size) throw const FormatException();
        hash.add(bytes);
        progress(received);
        return bytes;
      });
      await sink.addStream(unpack == null ? bytes : bytes.transform(unpack));
    } finally {
      await sink.close();
    }
    hash.close();
    if (received != file.size || '${digest.value}' != file.checksum) {
      throw const FormatException('Not the file that was asked for');
    }
    await partial.rename(target.path);
  } finally {
    if (await partial.exists()) await partial.delete();
  }
}

/// Deletes what an app that was closed halfway left in [folder].
Future<void> deletePartialDownloads(Directory folder) async {
  if (!await folder.exists()) return;
  await for (final entry in folder.list()) {
    if (entry is File && entry.path.endsWith('.part')) await entry.delete();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
