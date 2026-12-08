import 'dart:async';
import 'dart:io';

import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkDirectDownload');

/// Fetches a desktop song straight from the server its library is on, from
/// the signed [urls] the desktop offered it with (`transfers.offer`), tried
/// in order. True once [output] holds the whole file; false when none of
/// them gave it, and the caller then downloads it through the desktop.
/// [checkpoint] throws to cancel: that is not caught here.
typedef LinkDirectDownload =
    Future<bool> Function(
      List<String> urls,
      File output, {
      required void Function() checkpoint,
      required void Function(int received, int? total) progress,
      int expectedSize,
    });

/// How long a server gets to answer before the next url (or the desktop)
/// is tried: short, since away from home the home address never answers.
const linkDirectConnectTimeout = Duration(seconds: 4);
const _answerTimeout = Duration(seconds: 15);

/// The longest pause between two chunks of the file.
const _chunkTimeout = Duration(seconds: 30);

/// [LinkDirectDownload] over plain HTTP(S). The urls carry their own
/// signature: no Link key is sent, and none is logged (only the host).
Future<bool> linkDirectDownload(
  List<String> urls,
  File output, {
  required void Function() checkpoint,
  required void Function(int received, int? total) progress,
  int expectedSize = 0,
  HttpClient Function()? newClient,
}) async {
  for (final url in urls) {
    checkpoint();
    final uri = Uri.tryParse(url);
    if (uri == null) continue;
    final client = (newClient ?? HttpClient.new)()
      ..connectionTimeout = linkDirectConnectTimeout;
    var cancelled = false;
    try {
      final request = await client.getUrl(uri).timeout(_answerTimeout);
      final response = await request.close().timeout(_answerTimeout);
      if (response.statusCode != HttpStatus.ok) {
        unawaited(response.drain<void>().catchError((_) {}));
        throw HttpException('answered ${response.statusCode}', uri: uri);
      }
      final length = response.contentLength;
      final total = length > 0
          ? length
          : expectedSize > 0
          ? expectedSize
          : null;
      var received = 0;
      final sink = output.openWrite();
      try {
        await for (final chunk in response.timeout(_chunkTimeout)) {
          try {
            checkpoint();
          } on Object {
            cancelled = true;
            rethrow;
          }
          sink.add(chunk);
          received += chunk.length;
          progress(received, total);
        }
      } finally {
        await sink.close();
      }
      if (total != null && received != total) {
        throw HttpException('ended at $received of $total bytes', uri: uri);
      }
      return true;
    } on Object catch (error) {
      await _discard(output);
      if (cancelled) rethrow;
      _log.i('Could not download from ${uri.host} directly: $error');
    } finally {
      client.close(force: true);
    }
  }
  return false;
}

Future<void> _discard(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // A leftover temporary file is cleaned with the cache.
  }
}
