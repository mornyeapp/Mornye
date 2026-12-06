import 'dart:convert';
import 'dart:io';

import 'package:mornye/services/autoplay_history.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/music_player_service.dart';

const _version = 1;

/// What a backup keeps of the listening statistics and of what autoplay and
/// recommendations learned. It keeps logs; models learn again from them.
class LearningSnapshot {
  const LearningSnapshot({
    this.model,
    this.rotation = const {},
    this.tables = const {},
  });

  /// The autoplay model, as [AutoplayPersonalization] encodes it.
  final String? model;

  /// The fingerprints of songs autoplay suggested lately, oldest first.
  final Map<String, Object?> rotation;

  /// Rows by store and table, such as `taste.plays`.
  final Map<String, List<Map<String, Object?>>> tables;

  /// The tables of [store], by table name.
  Map<String, List<Map<String, Object?>>> of(String store) => {
    for (final MapEntry(:key, :value) in tables.entries)
      if (key.startsWith('$store.')) key.substring(store.length + 1): value,
  };
}

/// Writes [snapshot] to [path], one JSON value per line, and returns the
/// number of lines.
Future<int> writeLearningFile(String path, LearningSnapshot snapshot) async {
  final sink = File(path).openWrite();
  var lines = 0;
  void line(Map<String, Object?> value) {
    sink.writeln(jsonEncode(value));
    lines++;
  }

  try {
    line({'version': _version});
    if (snapshot.model case final model?) line({'model': model});
    if (snapshot.rotation.isNotEmpty) line({'rotation': snapshot.rotation});
    for (final MapEntry(key: part, value: rows) in snapshot.tables.entries) {
      for (final row in rows) {
        line({'part': part, 'row': row});
      }
    }
    await sink.flush();
  } finally {
    await sink.close();
  }
  return lines;
}

/// Reads a file [writeLearningFile] wrote. Lines it does not know are
/// skipped; a file of another kind or a later version throws.
Future<LearningSnapshot> readLearningFile(String path) async {
  String? model;
  var rotation = <String, Object?>{};
  final tables = <String, List<Map<String, Object?>>>{};
  var first = true;
  await for (final line in File(
    path,
  ).openRead().transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.trim().isEmpty) continue;
    final value = jsonDecode(line);
    if (first) {
      first = false;
      if (value is! Map || value['version'] != _version) {
        throw const FormatException('Not a learning backup of this version');
      }
      continue;
    }
    if (value is! Map) continue;
    switch (value) {
      case {'model': final String encoded}:
        model = encoded;
      case {'rotation': final Map<String, Object?> entries}:
        rotation = Map.of(entries);
      case {'part': final String part, 'row': final Map<String, Object?> row}:
        tables.putIfAbsent(part, () => []).add(Map.of(row));
    }
  }
  if (first) throw const FormatException('Empty learning backup');
  return LearningSnapshot(model: model, rotation: rotation, tables: tables);
}

/// Collects what [runtime]'s stores learned, after saving what is pending.
Future<LearningSnapshot> collectLearning([MusicPlayerRuntime? runtime]) async {
  final target = runtime ?? musicPlayerRuntime;
  await listeningRecorder.flush();
  final statistics = await ListeningStatisticsStore.instance.backupTables();
  final outcomes = await target.suggestionOutcomes.backupTables();
  return LearningSnapshot(
    model: await target.personalization.backupModel(),
    rotation: await _rotation(target).backupEntries(),
    tables: {
      for (final MapEntry(:key, :value) in statistics.entries)
        'statistics.$key': value,
      'taste.plays': await target.taste.backupPlays(),
      'ranker.outcomes': await target.ranker.backupOutcomes(),
      for (final MapEntry(:key, :value) in outcomes.entries)
        'outcomes.$key': value,
    },
  );
}

/// Replaces what [runtime]'s stores learned with [snapshot]. A store the
/// snapshot has nothing for is left empty, as in the backed up app.
Future<void> applyLearning(
  LearningSnapshot snapshot, [
  MusicPlayerRuntime? runtime,
]) async {
  final target = runtime ?? musicPlayerRuntime;
  await listeningRecorder.flush();
  await ListeningStatisticsStore.instance.restoreTables(
    snapshot.of('statistics'),
  );
  await target.personalization.restoreModel(snapshot.model);
  await _rotation(target).restoreEntries(snapshot.rotation);
  await target.taste.restorePlays(snapshot.of('taste')['plays'] ?? const []);
  await target.ranker.restoreOutcomes(
    snapshot.of('ranker')['outcomes'] ?? const [],
  );
  await target.suggestionOutcomes.restoreTables(snapshot.of('outcomes'));
}

/// Writes the learning entry of a backup to [path].
Future<int> writeLearningBackup(String path) async =>
    writeLearningFile(path, await collectLearning());

/// Restores the learning entry of a backup from [path].
Future<void> restoreLearningBackup(String path) async =>
    applyLearning(await readLearningFile(path));

// Without a player yet, the stored rotation is read and written directly.
AutoplayHistory _rotation(MusicPlayerRuntime runtime) {
  final handler = runtime.handler;
  return handler != null && !handler.isDisposed
      ? handler.autoplayHistory
      : AutoplayHistory();
}
