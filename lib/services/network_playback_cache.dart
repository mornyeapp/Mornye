import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mornye/services/network_offline_saver.dart';
import 'package:mornye/services/network_storage_error.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/network_stream_quality.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('NetworkPlaybackCache');

/// One transfer of a network song: its identity and its whole file.
abstract interface class NetworkPlaybackTransfer {
  /// See [NetworkFileDownload.identity].
  Future<String?> identity(String source);

  /// Writes the whole file of [source] to [output]; throws when it ends
  /// early, the transfer is closed, or [progress] throws.
  Future<void> download(
    String source,
    File output, {
    required void Function() checkpoint,
    required void Function(int received, int? total) progress,
  });

  void close();
}

class _StorageTransfer implements NetworkPlaybackTransfer {
  _StorageTransfer(
    NetworkStorageService storage, {
    required bool playback,
    required int kbps,
  }) : _download = NetworkFileDownload(
         storage,
         playback: playback,
         streamKbps: kbps,
       );

  final NetworkFileDownload _download;

  @override
  Future<String?> identity(String source) => _download.identity(source);

  @override
  Future<void> download(
    String source,
    File output, {
    required void Function() checkpoint,
    required void Function(int received, int? total) progress,
  }) => _download.download(
    source,
    output,
    checkpoint: checkpoint,
    progress: progress,
  );

  @override
  void close() => _download.close();
}

class _Entry {
  _Entry(this.file, this.size, this.identity, this.verifiedAt, this.kbps);

  final String file;
  final int size;
  final String? identity;
  final int kbps;

  /// When the server last confirmed [identity]; never persisted, so a copy
  /// from an earlier run is checked once before it plays.
  DateTime? verifiedAt;

  Map<String, Object?> toJson(String source) => {
    'source': source,
    'file': file,
    'size': size,
    'identity': identity,
    if (kbps > 0) 'kbps': kbps,
  };
}

class _Job {
  _Job(this.source, this.transfer, this.kbps);

  final String source;
  final NetworkPlaybackTransfer transfer;
  final int kbps;
  bool cancelled = false;

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    transfer.close();
  }

  void check() {
    if (cancelled) throw const _Cancelled();
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}

class _TooLarge implements Exception {
  const _TooLarge();
}

/// Complete local copies of the network songs around the one playing, so
/// the next song opens from disk instead of waiting for the server. Songs
/// download one at a time to a temporary name and appear only once whole,
/// so a partial file never plays. The least recently played copies go
/// first once the cache holds more than [maxBytes] or [maxFiles], never a
/// song still wanted or just handed to the player.
class NetworkPlaybackCache {
  NetworkPlaybackCache({
    Future<Directory> Function()? directory,
    NetworkStorageService? storage,
    NetworkPlaybackTransfer Function()? transfer,
    bool Function(String source)? cacheable,
    SourceDeletionEvents? connectionRemovals,
    DateTime Function()? now,
    this.maxBytes = 1024 * 1024 * 1024,
    this.maxFiles = 32,
    this.maxFileBytes = 256 * 1024 * 1024,
    this.verifiedFor = const Duration(minutes: 10),
    this.verifyTimeout = const Duration(seconds: 3),
    this.retryAfter = const Duration(minutes: 5),
  }) : _directory = directory ?? _defaultDirectory,
       _storage = storage ?? NetworkStorageService.instance,
       _transfer = transfer,
       _cacheable = cacheable ?? _defaultCacheable,
       _now = now ?? DateTime.now {
    (connectionRemovals ?? _storage.connectionRemovals).subscribe(_removeHost);
  }

  static final instance = NetworkPlaybackCache();

  final Future<Directory> Function() _directory;
  final NetworkStorageService _storage;
  final NetworkPlaybackTransfer Function()? _transfer;
  final bool Function(String) _cacheable;
  final DateTime Function() _now;
  final int maxBytes, maxFiles, maxFileBytes;

  /// How long a copy plays without asking the server whether it changed.
  final Duration verifiedFor;

  /// How long that question may delay a song before its copy plays as is.
  final Duration verifyTimeout;

  /// How long a song whose download failed waits before another try.
  final Duration retryAfter;

  static const _indexName = 'index.json';

  /// Copies in least recently used order.
  final _entries = <String, _Entry>{};
  final _failed = <String, ({DateTime at, bool retryable})>{};

  /// Songs larger than [maxFileBytes], which stream for the rest of the run.
  final _tooLarge = <String>{};
  final _waiters = <String, Completer<bool>>{};

  /// Bumped by [invalidate], so a download that started before it is
  /// discarded instead of stored.
  final _epochs = <String, int>{};
  final _recent = <String>[];
  List<String> _wanted = const [];
  // More than one song may start streaming before the next queue update.
  final _streaming = <String>{};
  String? _playbackSource;
  _Job? _active;
  Future<void>? _loading;
  Future<void> _saving = Future.value();
  String? _root;
  bool _pumping = false;
  bool _unavailable = false;

  static Future<Directory> _defaultDirectory() async => Directory(
    p.join((await getApplicationCacheDirectory()).path, 'network_playback'),
  );

  static bool _defaultCacheable(String source) =>
      canSaveNetworkOfflineSource(source) && _extension(source).isNotEmpty;

  NetworkPlaybackTransfer _newTransfer({
    required bool playback,
    int kbps = 0,
  }) =>
      _transfer?.call() ??
      _StorageTransfer(_storage, playback: playback, kbps: kbps);

  /// The lower-case file extension of [source] with its dot, or empty when
  /// it has none a player can use as a type hint.
  static String _extension(String source) {
    final name = Uri.tryParse(source)?.pathSegments.lastOrNull ?? '';
    final dot = name.lastIndexOf('.');
    final suffix = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,10}$').hasMatch(suffix) ? '.$suffix' : '';
  }

  /// Whether [path] is one of these copies.
  bool owns(String path) {
    final root = _root;
    return root != null && p.isWithin(root, path);
  }

  Future<int?> _quality(String source) async {
    try {
      return await _storage.playbackKbps(source).timeout(verifyTimeout);
    } catch (_) {
      // An unknown cap must never start a full-size transfer.
      return null;
    }
  }

  // The cap limits transfers. Reuse a better copy already on disk, but
  // never play a mobile conversion after switching back to Original.
  Future<_Entry?> _playbackEntry(String source) async {
    final entry = _entries[source];
    if (entry == null || entry.kbps == 0) return entry;
    final kbps = await _quality(source);
    if (!identical(entry, _entries[source])) return null;
    if (kbps == null || (kbps > 0 && entry.kbps >= kbps)) return entry;
    await _drop(source, entry);
    return null;
  }

  /// The complete copy of [source], or null when there is none yet or the
  /// server reports that its file changed.
  Future<String?> lookup(String source, {bool forPlayback = false}) async {
    if (_unavailable || !_cacheable(source)) return null;
    try {
      await _ensureLoaded();
    } catch (_) {
      return null;
    }
    final entry = await _playbackEntry(source);
    if (entry == null) return null;
    final file = File(p.join(_root!, entry.file));
    if (!await file.exists() || await file.length() != entry.size) {
      await _drop(source, entry);
      return null;
    }
    final verifiedAt = entry.verifiedAt;
    if (verifiedAt == null || _now().difference(verifiedAt) > verifiedFor) {
      final epoch = _epochs[source] ?? 0;
      final transfer = _newTransfer(playback: forPlayback);
      String? current;
      var known = false;
      try {
        current = await transfer.identity(source).timeout(verifyTimeout);
        known = true;
      } catch (_) {
        // A server out of reach cannot have a newer file to offer.
      } finally {
        transfer.close();
      }
      if (!identical(_entries[source], entry) ||
          (_epochs[source] ?? 0) != epoch) {
        return null;
      }
      if (known) {
        if (current == null || current != entry.identity) {
          await _drop(source, entry);
          unawaited(_pump());
          return null;
        }
        entry.verifiedAt = _now();
      } else if (entry.identity == null) {
        return null;
      }
    }
    _entries
      ..remove(source)
      ..[source] = entry;
    _recent
      ..remove(source)
      ..add(source);
    if (_recent.length > 2) _recent.removeAt(0);
    _save();
    return file.path;
  }

  /// Keeps copies of [sources], in order of priority, downloading the ones
  /// missing one at a time. A download of a song no longer listed stops.
  void want(
    List<String> sources, {
    bool forPlayback = false,
    String? playingSource,
  }) {
    if (_unavailable) return;
    final wanted = <String>[];
    for (final source in sources) {
      if (_cacheable(source) && !wanted.contains(source)) wanted.add(source);
    }
    if (wanted.isEmpty && _wanted.isEmpty && _active == null) return;
    _wanted = List.unmodifiable(wanted);
    _playbackSource = forPlayback ? wanted.firstOrNull : null;
    final active = _active;
    if (active != null && !wanted.contains(active.source)) active.cancel();
    _streaming.clear();
    if (playingSource != null) streamInstead(playingSource);
    for (final source in _waiters.keys.toList()) {
      if (!wanted.contains(source)) _complete(source, false);
    }
    unawaited(_pump());
  }

  /// An early skip can start a live stream while the next song is still
  /// being prefetched. Stop that capped transfer as soon as the player
  /// takes over, even before its first position update.
  void streamInstead(String source) {
    if (!_wanted.contains(source) || source == _playbackSource) return;
    _streaming.add(source);
    final active = _active;
    if (active != null && active.source == source && active.kbps > 0) {
      active.cancel();
    }
  }

  /// Stop prioritizing a copy once the player no longer waits for it.
  void finishPlaybackWait(String source) {
    if (_playbackSource == source) _playbackSource = null;
  }

  /// Whether [source] has a complete copy within [within]. False at once
  /// when it is not wanted or its download failed recently.
  Future<bool> ready(String source, Duration within) async {
    if (_unavailable) return false;
    try {
      await _ensureLoaded();
    } catch (_) {
      return false;
    }
    if (_entries.containsKey(source) && await _playbackEntry(source) != null) {
      return true;
    }
    if (!_wanted.contains(source) || _failedRecently(source)) return false;
    if (within <= Duration.zero) return false;
    final waiter = _waiters.putIfAbsent(source, Completer<bool>.new);
    // A lookup may have just discarded a lower-quality copy.
    unawaited(_pump());
    return waiter.future.timeout(within, onTimeout: () => false);
  }

  /// Whether [source] is wanted and its copy can still arrive: not stored
  /// yet, and its download has not failed recently.
  bool arriving(String source) =>
      !_unavailable &&
      _wanted.contains(source) &&
      !_entries.containsKey(source) &&
      !_failedRecently(source);

  /// Forgets the copy of [source], as after its file was edited or deleted.
  /// A song still wanted downloads again.
  Future<void> invalidate(String source) async {
    _epochs[source] = (_epochs[source] ?? 0) + 1;
    _failed.remove(source);
    _tooLarge.remove(source);
    final active = _active;
    if (active != null && active.source == source) active.cancel();
    if (_loading == null || _unavailable) return;
    try {
      await _ensureLoaded();
    } catch (_) {
      return;
    }
    final entry = _entries[source];
    if (entry != null) await _drop(source, entry);
    unawaited(_pump());
  }

  Future<void> _removeHost(String id) async {
    for (final source in [..._entries.keys, ?_active?.source]) {
      if (Uri.tryParse(source)?.host == id) await invalidate(source);
    }
  }

  bool _inCooldown(String source) {
    final failure = _failed[source];
    return failure != null && _now().difference(failure.at) < retryAfter;
  }

  bool _failedRecently(String source) {
    if (_tooLarge.contains(source)) return true;
    if (!_inCooldown(source)) return false;
    // Only the song being opened gets a second read after a dropped
    // connection. A failed retry observes the normal cache cooldown.
    return source != _playbackSource || !_failed[source]!.retryable;
  }

  void _complete(String source, bool ready) {
    final waiter = _waiters.remove(source);
    if (waiter != null && !waiter.isCompleted) waiter.complete(ready);
  }

  Future<void> _ensureLoaded() => _loading ??= _load();

  /// Reads the index and deletes every file it does not list, such as the
  /// temporary file of a download that stopped with the app.
  Future<void> _load() async {
    try {
      final root = await _directory();
      await root.create(recursive: true);
      _root = root.path;
      final index = File(p.join(root.path, _indexName));
      final kept = <String>{};
      if (await index.exists()) {
        try {
          final json = jsonDecode(await index.readAsString()) as Map;
          for (final row in json['entries'] as List) {
            final source = (row as Map)['source'] as String;
            final name = row['file'] as String;
            final size = (row['size'] as num).toInt();
            final file = File(p.join(root.path, name));
            if (p.basename(name) != name ||
                !await file.exists() ||
                await file.length() != size) {
              continue;
            }
            _entries.remove(source);
            _entries[source] = _Entry(
              name,
              size,
              row['identity'] as String?,
              null,
              row['kbps'] as int? ?? 0,
            );
            kept.add(name);
          }
        } catch (error) {
          _log.w('Network playback index was unreadable: $error');
          _entries.clear();
          kept.clear();
        }
      }
      await for (final entity in root.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (name == _indexName || kept.contains(name)) continue;
        try {
          await entity.delete(recursive: true);
        } on FileSystemException {
          // Still open elsewhere; the next start removes it.
        }
      }
      _save();
    } catch (_) {
      _unavailable = true;
      for (final source in _waiters.keys.toList()) {
        _complete(source, false);
      }
      rethrow;
    }
  }

  /// Wait for index writes already queued before removing the cache directory.
  Future<void> flush() => _saving;

  void _save() {
    final root = _root;
    if (root == null) return;
    final rows = [
      for (final MapEntry(:key, :value) in _entries.entries) value.toJson(key),
    ];
    _saving = _saving.then((_) async {
      final temp = File(p.join(root, '$_indexName.tmp'));
      try {
        await temp.writeAsString(jsonEncode({'entries': rows}), flush: true);
        await temp.rename(p.join(root, _indexName));
      } catch (error) {
        _log.w('Network playback index was not saved: $error');
      }
    });
  }

  /// Removes [entry] from the index. A file the player still holds open on
  /// Windows stays until the next start.
  Future<void> _drop(String source, _Entry entry) async {
    if (identical(_entries[source], entry)) _entries.remove(source);
    _save();
    try {
      await File(p.join(_root!, entry.file)).delete();
    } on FileSystemException {
      // Gone already, or still open.
    }
  }

  Future<void> _pump() async {
    if (_pumping || _unavailable) return;
    _pumping = true;
    try {
      await _ensureLoaded();
      while (true) {
        final wanted = _wanted;
        final source = wanted
            .where((s) => !_entries.containsKey(s) && !_failedRecently(s))
            .firstOrNull;
        if (source == null) break;
        // Choose at the start of each transfer. A queued song can start on
        // mobile data even if its predecessor started on Wi-Fi.
        final kbps = await _quality(source);
        if (!identical(wanted, _wanted)) continue;
        if (kbps == null) {
          _failed[source] = (at: _now(), retryable: false);
          _complete(source, false);
          continue;
        }
        if (kbps > 0 && _streaming.contains(source)) {
          // The player already has this stream. Don't fetch it again for replay.
          _wanted = _wanted.where((s) => s != source).toList();
          _complete(source, false);
          continue;
        }
        await _download(source, kbps);
      }
    } catch (error) {
      _log.w('Network playback cache unavailable: $error');
    } finally {
      _pumping = false;
    }
    for (final source in _waiters.keys.toList()) {
      if (!_wanted.contains(source) ||
          _entries.containsKey(source) ||
          _failedRecently(source)) {
        _complete(source, _entries.containsKey(source));
      }
    }
  }

  Future<void> _download(String source, int kbps) async {
    final retry = _inCooldown(source);
    if (retry) _log.i('Retrying a network read for playback');
    final job = _Job(
      source,
      _newTransfer(playback: source == _playbackSource, kbps: kbps),
      kbps,
    );
    _active = job;
    final epoch = _epochs[source] ?? 0;
    final root = _root!;
    final temp = File(
      p.join(root, '${sha256.convert(utf8.encode(source))}.part'),
    );
    try {
      String? identity;
      try {
        identity = await job.transfer.identity(source);
      } catch (_) {
        // Some servers refuse HEAD; such a copy plays only while fresh.
        job.check();
      }
      job.check();
      // The folder may have been cleared with the app cache meanwhile.
      await Directory(root).create(recursive: true);
      await job.transfer.download(
        source,
        temp,
        checkpoint: job.check,
        progress: (received, total) {
          if ((total ?? received) > maxFileBytes) throw const _TooLarge();
        },
      );
      job.check();
      final size = await temp.length();
      job.check();
      if ((_epochs[source] ?? 0) != epoch) throw const _Cancelled();
      // A new name for each version keeps a copy the player holds open
      // from blocking its replacement.
      final version = identity ?? '${_now().microsecondsSinceEpoch}';
      final key = sha256.convert(utf8.encode('$source\n$version\n$kbps'));
      final ext = _extension(source);
      final suffix = kbps == 0
          ? ext
          : '.${networkStreamSuffix(kbps: kbps, suffix: ext.substring(1))}';
      final name = '$key$suffix';
      await temp.rename(p.join(root, name));
      if (job.cancelled || (_epochs[source] ?? 0) != epoch) {
        await _deleteQuietly(File(p.join(root, name)));
        throw const _Cancelled();
      }
      final previous = _entries.remove(source);
      if (previous != null && previous.file != name) {
        await _deleteQuietly(File(p.join(root, previous.file)));
      }
      _entries[source] = _Entry(name, size, identity, _now(), kbps);
      _failed.remove(source);
      await _evict();
      _save();
      _complete(source, true);
    } on _Cancelled {
      await _deleteQuietly(temp);
      if (!_wanted.contains(source)) _complete(source, false);
    } catch (error) {
      if (job.cancelled) {
        await _deleteQuietly(temp);
        if (!_wanted.contains(source)) _complete(source, false);
      } else {
        if (error is _TooLarge) {
          _tooLarge.add(source);
        } else {
          final reason = classifyNetworkStorageError(error);
          final transient =
              reason == NetworkStorageError.timeout ||
              reason == NetworkStorageError.unreachable;
          _failed[source] = (at: _now(), retryable: !retry && transient);
          _log.w(
            'Network song was not cached: ${reason.name} (${error.runtimeType})',
          );
        }
        await _deleteQuietly(temp);
        if (_failedRecently(source)) _complete(source, false);
      }
    } finally {
      job.transfer.close();
      if (identical(_active, job)) _active = null;
    }
  }

  /// Drops the least recently used copies over the bounds, never one that
  /// is wanted or was just handed to the player.
  Future<void> _evict() async {
    var bytes = _entries.values.fold<int>(0, (sum, entry) => sum + entry.size);
    final kept = {..._wanted, ..._recent};
    for (final source in _entries.keys.toList()) {
      if (bytes <= maxBytes && _entries.length <= maxFiles) break;
      if (kept.contains(source)) continue;
      final entry = _entries[source]!;
      try {
        await File(p.join(_root!, entry.file)).delete();
      } on FileSystemException {
        if (await File(p.join(_root!, entry.file)).exists()) continue;
      }
      _entries.remove(source);
      bytes -= entry.size;
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Never written, or already removed.
    }
  }
}
