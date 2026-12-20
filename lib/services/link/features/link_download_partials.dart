import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Downloads from a paired computer that broke off, kept so the next try
/// fetches only the rest (Link contract 13.9). Each is `<key>.part` beside
/// `<key>.json` `{"validator","total","misses","missedSince"}`, the key a
/// hash of the computer's and the song's id. A part goes once its song is
/// whole, when the run is cancelled, when the server refuses the song or
/// the disk is full, after two requests for its bytes in a row got no
/// answer while the session stayed up ([LinkDownloadPartial.missed]), and
/// at [prune] when older than [maxAge]
/// or when the newer ones fill [maxBytes]. A part of all [total] bytes
/// waits only for its proof.
class LinkDownloadPartials {
  LinkDownloadPartials(
    this.directory, {
    this.maxAge = const Duration(days: 7),
    this.maxBytes = 2 << 30,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Where the parts are kept; created when missing.
  final Future<Directory> Function() directory;
  final Duration maxAge;
  final int maxBytes;
  final DateTime Function() _now;

  Future<Directory> _directory() async {
    final dir = await directory();
    await dir.create(recursive: true);
    return dir;
  }

  static String _key(String serverId, String songId) => sha256
      .convert(utf8.encode('$serverId\n$songId'))
      .toString()
      .substring(0, 32);

  /// The kept download of [songId] from the computer [serverId]; it holds
  /// no bytes when nothing usable is kept.
  Future<LinkDownloadPartial> open(String serverId, String songId) async {
    final dir = await _directory();
    final key = _key(serverId, songId);
    final partial = LinkDownloadPartial._(
      File(p.join(dir.path, '$key.part')),
      File(p.join(dir.path, '$key.json')),
    );
    try {
      final meta = jsonDecode(await partial._meta.readAsString());
      if (meta is Map) {
        final validator = meta['validator'];
        final total = meta['total'];
        final misses = meta['misses'];
        final since = meta['missedSince'];
        partial
          ..validator = validator is String && validator.isNotEmpty
              ? validator
              : null
          ..total = total is int && total > 0 ? total : null
          .._misses = misses is int && misses > 0 ? misses : 0
          .._missedSince = since is int
              ? DateTime.fromMillisecondsSinceEpoch(since)
              : null;
      }
    } on Object {
      // No record: nothing to go on from.
    }
    final held = await partial.file.exists() ? await partial.file.length() : 0;
    final total = partial.total;
    if (partial.validator == null ||
        held == 0 ||
        (total != null && held > total)) {
      await partial.discard();
    }
    return partial;
  }

  /// Forgets the kept download of [songId] from [serverId].
  Future<void> forget(String serverId, String songId) async =>
      (await open(serverId, songId)).discard();

  /// Removes parts older than [maxAge], then the oldest beyond [maxBytes],
  /// and records without their part.
  Future<void> prune() async {
    final dir = await _directory();
    final parts = <({File file, DateTime modified, int size})>[];
    final records = <String>{};
    try {
      await for (final entry in dir.list()) {
        if (entry is! File) continue;
        final name = p.basename(entry.path);
        if (name.endsWith('.json')) {
          records.add(p.basenameWithoutExtension(name));
        } else if (name.endsWith('.part')) {
          final stat = await entry.stat();
          parts.add((file: entry, modified: stat.modified, size: stat.size));
        } else {
          await _delete(entry);
        }
      }
    } on FileSystemException {
      return;
    }
    parts.sort((a, b) => b.modified.compareTo(a.modified));
    final oldest = _now().subtract(maxAge);
    var bytes = 0;
    final kept = <String>{};
    for (final part in parts) {
      final key = p.basenameWithoutExtension(part.file.path);
      if (part.modified.isBefore(oldest) || bytes + part.size > maxBytes) {
        await _delete(part.file);
        await _delete(File(p.join(dir.path, '$key.json')));
      } else {
        bytes += part.size;
        kept.add(key);
      }
    }
    for (final key in records.difference(kept)) {
      await _delete(File(p.join(dir.path, '$key.json')));
    }
  }

  static Future<void> _delete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Gone already, or removed with the cache.
    }
  }
}

/// One kept download: [file] holds its first bytes, which came with the
/// strong `ETag` [validator] from a file of [total] bytes.
class LinkDownloadPartial {
  LinkDownloadPartial._(this.file, this._meta);

  final File file;
  final File _meta;
  String? validator;
  int? total;

  /// Requests for the held bytes in a row that got no answer while the
  /// session stayed up, and when the first of them was asked.
  int _misses = 0;
  DateTime? _missedSince;

  /// The file now being written: kept only with a [validator].
  Future<void> begin(String? validator, int? total) async {
    this.validator = validator;
    this.total = total;
    _misses = 0;
    _missedSince = null;
    if (validator == null) {
      await LinkDownloadPartials._delete(_meta);
      return;
    }
    await _write();
  }

  /// A request for the held bytes asked at [asked] got no answer in time,
  /// with the session to the computer up since [upSince] (no later than
  /// [asked]). The second such miss with no break of the session since the
  /// first drops the bytes: a computer that cannot serve a range (or prove
  /// a joined file) in time gets asked for the whole song next.
  Future<void> missed(DateTime asked, {required DateTime upSince}) async {
    if (validator == null) return;
    final since = _missedSince;
    if (since != null && !upSince.isAfter(since)) {
      _misses++;
    } else {
      _misses = 1;
      _missedSince = asked;
    }
    if (_misses >= 2) return discard();
    await _write();
  }

  Future<void> _write() => _meta.writeAsString(
    jsonEncode({
      'validator': validator,
      'total': total,
      'misses': _misses,
      'missedSince': ?_missedSince?.millisecondsSinceEpoch,
    }),
    flush: true,
  );

  /// Moves the whole file to [output] and forgets the record.
  Future<void> moveTo(File output) async {
    await LinkDownloadPartials._delete(_meta);
    try {
      await file.rename(output.path);
    } on FileSystemException {
      // Another volume: copy, then remove.
      await file.copy(output.path);
      await LinkDownloadPartials._delete(file);
    }
  }

  /// Forgets the bytes and the record.
  Future<void> discard() async {
    validator = null;
    total = null;
    await LinkDownloadPartials._delete(file);
    await LinkDownloadPartials._delete(_meta);
  }
}
