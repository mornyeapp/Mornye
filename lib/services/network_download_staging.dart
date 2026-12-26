import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mornye/services/network_storage_service.dart';

/// Durable, per-queue-item handoff. A failed upload retains the finalized audio
/// and its original destination even if settings change before Retry.
class NetworkDownloadStaging {
  NetworkDownloadStaging({
    NetworkStorageService? storage,
    Future<Directory> Function()? directory,
  }) : _storage = storage ?? NetworkStorageService.instance,
       _directory = directory ?? getApplicationSupportDirectory;
  static final instance = NetworkDownloadStaging();
  final NetworkStorageService _storage;
  final Future<Directory> Function() _directory;

  Future<Directory> workDirectory(String id) async => Directory(
    p.join(
      (await _directory()).path,
      'network_downloads',
      sha256.convert(utf8.encode(id)).toString(),
    ),
  ).create(recursive: true);

  Future<Map<String, dynamic>?> read(String id) async {
    final dir = await workDirectory(id);
    final journal = File(p.join(dir.path, 'ready.json'));
    if (!await journal.exists()) {
      // Files left by an interrupted attempt occupy the names the downloader
      // publishes exclusively, so a fresh download would fail with "file
      // exists". Without a journal nothing here is reusable; clear it.
      if (!await dir.list().isEmpty) {
        await _discardDirectory(dir);
      }
      return null;
    }
    Map<String, dynamic> data;
    try {
      data = Map<String, dynamic>.from(
        jsonDecode(await journal.readAsString()) as Map,
      );
    } catch (_) {
      await _discardDirectory(dir);
      return null;
    }
    final rawLocal = data['localPath'];
    if (rawLocal is! String || rawLocal.isEmpty) {
      await _discardDirectory(dir);
      return null;
    }
    var local = rawLocal;
    if (!p.isWithin(dir.path, local)) {
      // A journal written by another installation (for example a Flatpak
      // build) points at that installation's support directory. Re-home it to
      // this installation's copy of the file when one exists.
      final owned = p.join(dir.path, p.basename(local));
      if (await File(owned).exists()) {
        local = owned;
      } else if (await File(local).exists()) {
        await File(local).copy(owned);
        final lyrics = File(p.setExtension(local, '.lrc'));
        if (await lyrics.exists()) {
          await lyrics.copy(p.setExtension(owned, '.lrc'));
        }
        local = owned;
      } else {
        await _discardDirectory(dir);
        return null;
      }
      data = {...data, 'localPath': local};
      await _writeJournal(dir, data);
    } else if (!await File(local).exists()) {
      // The audio was removed externally; drop the unusable journal so the
      // queue can perform a fresh download instead of failing forever.
      await _discardDirectory(dir);
      return null;
    }
    return data;
  }

  Future<void> _writeJournal(Directory dir, Map<String, dynamic> data) async {
    final temp = File(p.join(dir.path, 'ready.json.tmp'));
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(p.join(dir.path, 'ready.json'));
  }

  Future<void> _discardDirectory(Directory dir) async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// Keep the first finalized output and destination across upload retries.
  /// Provider URLs and authorization fields never enter the durable journal.
  Future<void> prepareCompletion({
    required String id,
    required String localPath,
    required String folder,
    required String relativeDir,
    required String quality,
    required Map<String, dynamic> track,
    required bool externalLrcWritten,
    required Map<String, dynamic> result,
  }) async {
    // Inspect an existing journal without cleanup: a fresh download lives in
    // this directory with its journal not written yet, so read() would throw
    // the finished audio away as "journal-less leftovers".
    final dir = await workDirectory(id);
    final journal = File(p.join(dir.path, 'ready.json'));
    if (await journal.exists()) {
      try {
        final existing = jsonDecode(await journal.readAsString());
        if (existing is Map &&
            existing['localPath'] is String &&
            await File(existing['localPath'] as String).exists()) {
          return;
        }
      } catch (_) {
        // A corrupt journal is replaced below with this fresh completion.
      }
    }
    await save(id, {
      'localPath': localPath,
      'folder': folder,
      'relativeDir': relativeDir,
      'quality': quality,
      'track': track,
      'externalLrcWritten': externalLrcWritten,
      'result': {
        for (final key in const [
          'service',
          'quality',
          'actual_bit_depth',
          'actual_sample_rate',
          'bitrate',
          'actual_bitrate',
          'audio_codec',
          'format',
          'genre',
          'label',
          'copyright',
          'title',
          'artist',
          'album',
          'release_date',
          'track_number',
          'disc_number',
          'total_tracks',
          'total_discs',
          'isrc',
          'composer',
          'explicit',
        ])
          if (result[key] != null) key: result[key],
      },
    });
  }

  Future<void> save(String id, Map<String, dynamic> data) async {
    final dir = await workDirectory(id);
    final original = data['localPath'] as String;
    if (!p.isWithin(dir.path, original)) {
      // A post-processing extension may return its own temporary output.
      final owned = p.join(dir.path, p.basename(original));
      if (!(await File(original).exists()) && await File(owned).exists()) {
        // The output was already re-homed by an earlier save.
      } else {
        await File(original).copy(owned);
        final lyrics = File(p.setExtension(original, '.lrc'));
        if (await lyrics.exists()) {
          await lyrics.copy(p.setExtension(owned, '.lrc'));
        }
      }
      data = {...data, 'localPath': owned};
    }
    await _writeJournal(dir, data);
  }

  Future<String> publish(
    String id, {
    required void Function() checkpoint,
    required void Function(int, int) progress,
  }) async {
    final data = await read(id);
    if (data == null) throw StateError('Network download is not ready');
    final file = File(data['localPath'] as String);
    checkpoint();
    var target = data['target'] as String?;
    if (target == null) {
      target = await _storage.prepareUpload(
        data['folder'] as String,
        data['relativeDir'] as String,
        p.basename(file.path),
      );
      data['target'] = target;
      await save(id, data);
    }
    // Reconcile the destination even after a process restart. Matching bytes
    // means an acknowledged/lost-response publication can be adopted safely.
    await _storage.publishUpload(
      target,
      file,
      '$id/audio',
      checkpoint: checkpoint,
      progress: progress,
    );
    final lrc = File(p.setExtension(file.path, '.lrc'));
    if (await lrc.exists()) {
      final uri = Uri.parse(target);
      final path = uri.pathSegments.join('/');
      final sidecar = NetworkStorageService.source(
        uri.host,
        p.posix.setExtension(path, '.lrc'),
      );
      await _storage.publishUpload(
        sidecar,
        lrc,
        '$id/lyrics',
        checkpoint: checkpoint,
        progress: (_, _) {},
      );
    }
    return target;
  }

  /// Redirects a prepared download away from a removed or read-only folder to
  /// [fallback], such as the currently configured network download folder.
  Future<String> recoverFolder(String id, String fallback) async {
    final data = await read(id);
    if (data == null) return fallback;
    final folder = data['folder'] as String? ?? '';
    final connections = await _storage.connections();
    if (_writableFolder(folder, connections)) return folder;
    if (!_writableFolder(fallback, connections)) return folder;
    data['folder'] = fallback;
    data.remove('target');
    await save(id, data);
    return fallback;
  }

  bool _writableFolder(String folder, List<NetworkConnection> connections) {
    final uri = Uri.tryParse(folder);
    if (uri == null ||
        uri.scheme != 'network' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && !uri.path.endsWith('/'))) {
      return false;
    }
    return connections.any((c) => c.id == uri.host && c.writable);
  }

  Future<void> discard(String id) async {
    final dir = await workDirectory(id);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
