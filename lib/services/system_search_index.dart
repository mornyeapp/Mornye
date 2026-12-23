import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One song, album, artist or playlist as the system's search shows it.
/// [cover] is a file on this device or a web address.
typedef SystemSearchEntry = ({
  String id,
  bool song,
  String title,
  String subtitle,
  String artist,
  String album,
  int seconds,
  String? cover,
});

/// Changes whenever [entry] would look or be found differently.
String systemSearchFingerprint(SystemSearchEntry entry) {
  // FNV-1a, since String.hashCode may differ between two app versions.
  var hash = 0x811c9dc5;
  for (final part in [
    entry.title,
    entry.subtitle,
    entry.artist,
    entry.album,
    '${entry.seconds}',
    entry.cover ?? '',
  ]) {
    for (var i = 0; i < part.length; i++) {
      hash = ((hash ^ part.codeUnitAt(i)) * 0x01000193) & 0xffffffff;
    }
    hash = ((hash ^ 0x1f) * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(36);
}

/// Keeps the Library in the device's own search (Spotlight on iOS). It sends
/// only what changed since the last run, in small batches, and takes out what
/// is gone. Nothing leaves the device.
///
/// What is indexed is noted in a file in the cache folder, which no backup
/// carries to a new device: without the file the index starts over.
class SystemSearchIndex {
  SystemSearchIndex({
    MethodChannel channel = const MethodChannel('com.zarz.mornye/spotlight'),
    Future<Directory> Function()? directory,
    Future<String?> Function(String url)? storedCover,
    this.batchSize = 200,
    this.pause = const Duration(milliseconds: 40),
  }) : _channel = channel,
       _directory = directory ?? getApplicationCacheDirectory,
       _storedCover = storedCover;

  static final _log = AppLogger('SystemSearch');

  final MethodChannel _channel;
  final Future<Directory> Function() _directory;

  /// The file kept for a web cover, if any; it must not download.
  final Future<String?> Function(String url)? _storedCover;
  final int batchSize;

  /// The rest between two batches, for the interface and the system.
  final Duration pause;

  int _changes = 0;

  Future<File> _file(String name) async =>
      File(p.join((await _directory()).path, name));
  Future<File> _notes() => _file('system_search_index.tsv');
  Future<File> _changedMark() => _file('system_search_index.changed');

  /// Whether the device has such a search. [onReindex] runs when the system
  /// lost its index and asks for all of it again.
  Future<bool> start({required void Function() onReindex}) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'reindex') return false;
      await _forget();
      onReindex();
      return true;
    });
    try {
      final answer = await _channel.invokeMapMethod<String, Object?>('start');
      if (answer?['reindex'] == true) await _forget();
      return answer?['supported'] == true;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      _log.w('Search index unavailable: ${error.code}');
      return false;
    }
  }

  Future<void> _forget() async => deleteFileQuietly(await _notes());

  /// Notes that the Library changed, so the next [update] reads it even in a
  /// later run of the app and with the same stamp.
  Future<void> markChanged() async {
    _changes++;
    final mark = await _changedMark();
    if (!await mark.exists()) await mark.create(recursive: true);
  }

  /// Brings the index in step with what [read] gives, a batch at a time.
  /// Reads nothing while [stamp] is the one of the last run and nothing was
  /// [markChanged]. False when it stopped early; the next call goes on.
  Future<bool> update({
    required String stamp,
    required Stream<List<SystemSearchEntry>> Function() read,
  }) async {
    final changes = _changes;
    final notes = await _notes();
    final mark = await _changedMark();
    try {
      final known = await notes.exists() ? await _readNotes(notes.path) : null;
      if (known != null && known.stamp == stamp && !await mark.exists()) {
        return true;
      }
      if (known == null) {
        await _channel.invokeMethod<void>('clear');
        await notes.create(recursive: true);
      }
      final before = known?.entries ?? const <String, String>{};
      final after = <String, String>{};
      final waiting = <SystemSearchEntry>[];
      await for (final page in read()) {
        for (final entry in page) {
          final fingerprint = systemSearchFingerprint(entry);
          if (after.containsKey(entry.id)) continue;
          after[entry.id] = fingerprint;
          if (before[entry.id] != fingerprint) waiting.add(entry);
        }
        while (waiting.length >= batchSize) {
          await _send(waiting.sublist(0, batchSize), notes);
          waiting.removeRange(0, batchSize);
        }
        await Future<void>.delayed(pause);
      }
      if (waiting.isNotEmpty) await _send(waiting, notes);
      final gone = [
        for (final id in before.keys)
          if (!after.containsKey(id)) id,
      ];
      for (var i = 0; i < gone.length; i += batchSize) {
        await _channel.invokeMethod<void>(
          'remove',
          gone.sublist(i, (i + batchSize).clamp(0, gone.length)),
        );
        await Future<void>.delayed(pause);
      }
      await _writeNotes(notes.path, stamp, after);
      // A change during the run may have come after its page was read.
      if (changes == _changes) await deleteFileQuietly(mark);
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      _log.w('Could not update the search index: ${error.code}');
      return false;
    }
  }

  Future<void> _send(List<SystemSearchEntry> entries, File notes) async {
    final covers = <String, String?>{};
    for (final entry in entries) {
      final cover = entry.cover;
      if (cover == null || covers.containsKey(cover)) continue;
      covers[cover] = cover.startsWith('http')
          ? await _storedCover?.call(cover)
          : cover;
    }
    // Known before they are sent, so a run that ends here leaves nothing in
    // the index that a later one would not take out.
    await notes.writeAsString(
      [for (final entry in entries) '?\t${entry.id}\n'].join(),
      mode: FileMode.append,
      flush: true,
    );
    await _channel.invokeMethod<void>('index', [
      for (final entry in entries)
        {
          'id': entry.id,
          'song': entry.song,
          'title': entry.title,
          'subtitle': entry.subtitle,
          'artist': entry.artist,
          'album': entry.album,
          'seconds': entry.seconds,
          'cover': covers[entry.cover],
        },
    ]);
    await Future<void>.delayed(pause);
  }

  static Future<({String stamp, Map<String, String> entries})> _readNotes(
    String path,
  ) => Isolate.run(() {
    var stamp = '';
    final entries = <String, String>{};
    for (final line in const LineSplitter().convert(
      File(path).readAsStringSync(),
    )) {
      final tab = line.indexOf('\t');
      if (tab < 0) continue;
      final value = line.substring(0, tab);
      final id = line.substring(tab + 1);
      value == '#' ? stamp = id : entries[id] = value;
    }
    return (stamp: stamp, entries: entries);
  });

  static Future<void> _writeNotes(
    String path,
    String stamp,
    Map<String, String> entries,
  ) => Isolate.run(() {
    final staged = File('$path.partial');
    final text = StringBuffer('#\t$stamp\n');
    for (final MapEntry(key: id, value: fingerprint) in entries.entries) {
      text.write('$fingerprint\t$id\n');
    }
    staged
      ..writeAsStringSync(text.toString(), flush: true)
      ..renameSync(path);
  });
}
