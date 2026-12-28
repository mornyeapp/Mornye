import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/link/link_cover_shrink.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The same small, private pictures for listening here and history from Link.
/// Album mates share one file. Neither an audio file nor a network request
/// is needed to show the picture again.
class ListeningCoverStore {
  ListeningCoverStore({required this.directory});

  static final instance = ListeningCoverStore(
    directory: () async => Directory(
      p.join((await getApplicationSupportDirectory()).path, 'listening_covers'),
    ),
  );

  static const maxCoverBytes = 512 * 1024;
  static const maxSourceBytes = 24 * 1024 * 1024;
  static const maxStoreBytes = 128 * 1024 * 1024;
  static final _name = RegExp(r'^[0-9a-f]{64}\.png$');

  final Future<Directory> Function() directory;
  Directory? _root;
  final _recent = <(String, DateTime, int), String>{};
  Future<void> _tail = Future.value();
  int? _storedBytes;

  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static Future<String?> cachedFile(String reference) async {
    final value = normalizeStoredCoverReference(reference);
    if (value == null) return null;
    if (CoverStore.fetches(value)) await CoverStore.instance.warmUp();
    return CoverStore.instance.cachedFileAsync(value);
  }

  static Future<Uint8List?> thumbnail(String path) async {
    try {
      final source = File(path);
      if (await source.length() > maxSourceBytes) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in source.openRead(0, maxSourceBytes + 1)) {
        builder.add(chunk);
      }
      if (builder.length > maxSourceBytes) return null;
      final bytes = await shrinkLinkCover(builder.takeBytes(), maxSize: 256);
      return bytes != null && bytes.length <= maxCoverBytes ? bytes : null;
    } on FileSystemException {
      return null;
    }
  }

  /// Copy while the player still has the displayed file, even if it is a
  /// temporary tag extraction. Only the content hash goes into the index.
  Future<String?> keep(
    String? reference,
    String? displayed,
  ) => _serial(() async {
    for (final value in <String>{?displayed, ?reference}) {
      try {
        final path = value.startsWith('https://') || value.startsWith('http://')
            ? (await CoverCacheManager.stored(value))?.file.path
            : await cachedFile(value);
        if (path == null) continue;
        final stat = await File(path).stat();
        if (stat.type != FileSystemEntityType.file) continue;
        final key = (path, stat.modified, stat.size);
        final previous = _recent[key];
        if (previous != null && await File(previous).exists()) {
          return p.basename(previous);
        }
        final bytes = await thumbnail(path);
        if (bytes == null) continue;
        final saved = await _save(bytes);
        if (saved == null) return null;
        if (_recent.length >= 64) _recent.remove(_recent.keys.first);
        _recent[key] = saved;
        return p.basename(saved);
      } on Object {
        // Artwork is optional. A missing cache must never lose listening time.
      }
    }
    return null;
  });

  /// Only resolve names written by this store, even after restoring history.
  Future<String?> lookup(String name) async {
    if (!_name.hasMatch(name)) return null;
    final root = _root ??= await directory();
    final file = File(p.join(root.path, name));
    return await file.exists() ? file.path : null;
  }

  Future<String?> save(Uint8List bytes) => _serial(() => _save(bytes));

  Future<String?> _save(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxCoverBytes) return null;
    final root = _root ??= await directory();
    await root.create(recursive: true);
    final name = sha256.convert(bytes).toString();
    final target = File(p.join(root.path, '$name.png'));
    if (await target.exists()) return target.path;
    if (_storedBytes == null) {
      var total = 0;
      await for (final entry in root.list(followLinks: false)) {
        if (entry is File) total += await entry.length();
      }
      _storedBytes = total;
    }
    if (_storedBytes! + bytes.length > maxStoreBytes) return null;
    final staged = File('${target.path}.part');
    try {
      await staged.writeAsBytes(bytes, flush: true);
      await staged.rename(target.path);
      _storedBytes = _storedBytes! + bytes.length;
      return target.path;
    } finally {
      if (await staged.exists()) await staged.delete();
    }
  }

  Future<void> clear() => _serial(() async {
    _recent.clear();
    _storedBytes = null;
    final root = _root ?? await directory();
    _root = null;
    if (!await root.exists()) return;
    await for (final entry in root.list(followLinks: false)) {
      if (entry is File && _name.hasMatch(p.basename(entry.path))) {
        await entry.delete();
      }
    }
  });
}
