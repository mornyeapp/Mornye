import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/history_row_mapper.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/services/sqlite_native_snapshot.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/native_platform_name.dart';

typedef BackupHistoryPageLoader =
    Future<List<Map<String, dynamic>>> Function(int limit, int offset);

/// How a restore treats the download history already on this device. The
/// names are the native import job's modes.
enum HistoryRestoreMode {
  /// Keeps current downloads; backup entries replace those with their id.
  merge,

  /// Clears current downloads first.
  replace,
}

Future<void> _writeBackupMetadataInBackground(
  String path,
  Map<String, dynamic> metadata,
  String? collectionsJson,
) => Isolate.run(() {
  if (collectionsJson == null) {
    File(path).writeAsStringSync(jsonEncode(metadata), flush: true);
    return;
  }
  // The collections exporter already encoded this trusted object on its
  // worker. Passing the immutable string avoids cloning its full map graph
  // onto another worker. Write it directly, preserving metadata key order.
  final output = File(path).openSync(mode: FileMode.write);
  final buffer = StringBuffer();
  try {
    buffer.write('{');
    var first = true;
    for (final entry in metadata.entries) {
      if (!first) buffer.write(',');
      first = false;
      buffer
        ..write(jsonEncode(entry.key))
        ..write(':');
      if (entry.key != 'data') {
        buffer.write(jsonEncode(entry.value));
        continue;
      }
      final data = entry.value as Map<String, dynamic>;
      buffer.write('{');
      var firstData = true;
      for (final field in data.entries) {
        if (!firstData) buffer.write(',');
        firstData = false;
        buffer
          ..write(jsonEncode(field.key))
          ..write(':');
        if (field.key == 'collections') {
          output.writeStringSync(buffer.toString());
          buffer.clear();
          output.writeStringSync(collectionsJson);
        } else {
          buffer.write(jsonEncode(field.value));
        }
      }
      buffer.write('}');
    }
    buffer.write('}');
    output
      ..writeStringSync(buffer.toString())
      ..flushSync();
  } finally {
    output.closeSync();
  }
});

/// Parsed contents of a backup file. ZIP backups keep large history and cover
/// payloads on disk until restore consumes them.
class BackupBundle {
  final int formatVersion;
  final String appVersion;
  final DateTime? createdAt;
  final Map<String, dynamic>? settings;
  final UserProfile? profile;
  final List<Map<String, dynamic>> history;
  final Map<String, dynamic> collections;
  final Map<String, dynamic> playlistCovers;
  final Map<String, dynamic> extensions;

  /// The live radio favorites and recents, as `RadioNotifier.exportJson`
  /// wrote them; empty in a backup without them.
  final Map<String, dynamic> radio;

  /// The followed shows, as `PodcastsNotifier.exportJson` wrote them.
  final Map<String, dynamic> podcasts;

  /// The audiobook folders, as `AudiobooksNotifier.exportJson` wrote them.
  final Map<String, dynamic> audiobooks;

  /// Small stored choices by preference key, as `exportChoicesBackup` read
  /// them; empty in a backup without them.
  final Map<String, dynamic> choices;

  /// The extracted pictures people added to a player, by their ids.
  final Map<String, String> playerPictures;

  /// The extracted listening statistics and learning, as
  /// `writeLearningFile` wrote them; null in a backup without them.
  final String? learningPath;
  final bool hasHistory;
  final String? _historyNdjsonPath;
  final int? _historyCount;
  final String? _temporaryDirectoryPath;

  const BackupBundle({
    required this.formatVersion,
    required this.appVersion,
    required this.createdAt,
    required this.settings,
    required this.history,
    required this.collections,
    required this.playlistCovers,
    required this.extensions,
    this.radio = const {},
    this.podcasts = const {},
    this.audiobooks = const {},
    this.choices = const {},
    this.playerPictures = const {},
    this.learningPath,
    this.profile,
    this.hasHistory = true,
    String? historyNdjsonPath,
    int? historyCount,
    String? temporaryDirectoryPath,
  }) : _historyNdjsonPath = historyNdjsonPath,
       _historyCount = historyCount,
       _temporaryDirectoryPath = temporaryDirectoryPath;

  bool get hasSettings => settings != null && settings!.isNotEmpty;
  bool get hasCollections => collections.isNotEmpty;
  bool get hasLearning => learningPath != null;
  int get historyCount => _historyCount ?? history.length;

  Stream<Map<String, dynamic>> streamHistory() async* {
    if (_historyNdjsonPath == null) {
      yield* Stream.fromIterable(history);
      return;
    }
    await for (final line in File(
      _historyNdjsonPath,
    ).openRead().transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      final decoded = jsonDecode(line);
      if (decoded is Map) yield Map<String, dynamic>.from(decoded);
    }
  }

  Future<void> cleanup() async {
    final path = _temporaryDirectoryPath;
    if (path == null || path.isEmpty) return;
    try {
      final directory = Directory(path);
      if (await directory.exists()) await directory.delete(recursive: true);
    } catch (_) {}
  }

  int _collectionListCount(String key) {
    final value = collections[key];
    return value is List ? value.length : 0;
  }

  int get likedCount => _collectionListCount('loved');
  int get wishlistCount => _collectionListCount('wishlist');
  int get playlistCount => _collectionListCount('playlists');
  int get favoriteArtistCount => _collectionListCount('favoriteArtists');

  int get extensionCount {
    final items = extensions['items'];
    return items is List ? items.length : 0;
  }

  bool get hasExtensions => extensionCount > 0;

  static int _listCount(Map<String, dynamic> map, String key) {
    final value = map[key];
    return value is List ? value.length : 0;
  }

  int get favoriteStationCount => _listCount(radio, 'favorites');
  int get followedShowCount => _listCount(podcasts, 'shows');
  int get audiobookFolderCount => _listCount(audiobooks, 'folders');

  /// Whether the backup holds podcasts, audiobooks or live radio.
  bool get hasListening =>
      favoriteStationCount > 0 ||
      _listCount(radio, 'recents') > 0 ||
      followedShowCount > 0 ||
      audiobookFolderCount > 0 ||
      _listCount(podcasts, 'progress') > 0 ||
      _listCount(audiobooks, 'progress') > 0;
}

class BackupService {
  static final _log = AppLogger('BackupService');

  static const String magic = 'mornye-backup';
  static const String _legacyMagic = 'spotiflac-backup';
  // V3 permits omitted categories. Older readers reject it instead of treating
  // an omitted history as an empty history and clearing existing downloads.
  static const int formatVersion = 3;
  static const String fileExtension = 'sflb';
  static const int _historyPageSize = 500;
  static const int _maxMetadataBytes = 8 << 20;
  static const int _maxHistoryBytes = 512 << 20;
  static const int _maxCoverBytes = 20 << 20;
  static const int _maxAllCoversBytes = 256 << 20;
  static const int _maxProfilePhotoBytes = 2 << 20;
  static const String _profilePhotoEntry = 'profile/avatar.png';
  static const int _maxLearningBytes = 256 << 20;
  static const int _maxAllPicturesBytes = 256 << 20;

  static String _pictureEntry(String id) => 'pictures/$id';

  /// The entry with listening statistics and what recommendations learned.
  static const String learningEntry = 'learning.ndjson';

  /// [writeLearning] writes the learning entry to the path it is given; null
  /// leaves the entry out. [playerPictures] are files by their ids, the most
  /// important first: what no longer fits is left out.
  static Future<File> writeBackupArchive({
    required Map<String, dynamic>? settings,
    required BackupHistoryPageLoader loadHistoryPage,
    required Map<String, dynamic> collections,
    String? collectionsJson,
    required Map<String, Map<String, String>> playlistCoverFiles,
    required Map<String, dynamic> extensions,
    Directory? outputDirectory,
    Directory? temporaryDirectory,
    bool includeHistory = true,
    UserProfile? profile,
    Map<String, dynamic> radio = const {},
    Map<String, dynamic> podcasts = const {},
    Map<String, dynamic> audiobooks = const {},
    Map<String, dynamic> choices = const {},
    Map<String, String> playerPictures = const {},
    Future<void> Function(String path)? writeLearning,
  }) async {
    if (collectionsJson != null && collections.isNotEmpty) {
      throw ArgumentError('Provide collections as a map or encoded JSON');
    }
    final output = await _newBackupFile(outputDirectory);
    final tempRoot = temporaryDirectory ?? await getTemporaryDirectory();
    final staging = await Directory(
      p.join(
        tempRoot.path,
        'mornye_backup_${DateTime.now().microsecondsSinceEpoch}',
      ),
    ).create(recursive: true);
    final historyFile = File(p.join(staging.path, 'history.ndjson'));
    final metadataFile = File(p.join(staging.path, 'metadata.json'));
    final learningFile = File(p.join(staging.path, learningEntry));
    final partFile = File('${output.path}.part');

    try {
      var historyCount = 0;
      if (includeHistory && PlatformBridge.supportsCoreBackend) {
        final database = await HistoryDatabase.instance.database;
        historyCount = await exportNativeHistory(database, historyFile.path);
      } else {
        var offset = 0;
        final historySink = historyFile.openWrite();
        try {
          while (includeHistory) {
            final page = await loadHistoryPage(_historyPageSize, offset);
            for (final item in page) {
              historySink.writeln(jsonEncode(item));
            }
            await historySink.flush();
            historyCount += page.length;
            offset += page.length;
            if (page.length < _historyPageSize) break;
          }
          await historySink.flush();
        } finally {
          await historySink.close();
        }
      }

      final coverManifest = <String, Map<String, String>>{};
      var coverIndex = 0;
      for (final entry in playlistCoverFiles.entries) {
        final sourcePath = entry.value['path'] ?? '';
        final source = File(sourcePath);
        if (sourcePath.isEmpty || !await source.exists()) continue;
        var ext = (entry.value['ext'] ?? p.extension(sourcePath)).toLowerCase();
        if (!RegExp(r'^\.[a-z0-9]{1,8}$').hasMatch(ext)) ext = '.jpg';
        final archiveName = 'covers/cover_${coverIndex++}$ext';
        coverManifest[entry.key] = {'ext': ext, 'file': archiveName};
      }

      final pictures = <String, String>{};
      var pictureBytes = 0;
      for (final MapEntry(key: id, value: path) in playerPictures.entries) {
        final stat = await FileStat.stat(path);
        if (stat.type != FileSystemEntityType.file ||
            stat.size > LookPictures.largestFile ||
            pictureBytes + stat.size > _maxAllPicturesBytes) {
          continue;
        }
        pictureBytes += stat.size;
        pictures[id] = path;
      }

      final photoPath = profile?.photoPath;
      if (photoPath != null &&
          await File(photoPath).length() > _maxProfilePhotoBytes) {
        throw const FormatException('Profile photo is too large');
      }
      final metadata = {
        'magic': magic,
        'format_version': formatVersion,
        'app': AppInfo.appName,
        'app_version': AppInfo.displayVersion,
        'created_at': DateTime.now().toIso8601String(),
        'history_count': historyCount,
        'data': {
          'settings': ?settings,
          if (profile != null)
            'profile': {
              'name': profile.name,
              if (photoPath != null) 'photo': _profilePhotoEntry,
              'shape': ?profile.shape,
            },
          if (collectionsJson != null || collections.isNotEmpty)
            'collections': collections,
          if (coverManifest.isNotEmpty) 'playlist_covers': coverManifest,
          if (extensions.isNotEmpty) 'extensions': extensions,
          if (radio.isNotEmpty) 'radio': radio,
          if (podcasts.isNotEmpty) 'podcasts': podcasts,
          if (audiobooks.isNotEmpty) 'audiobooks': audiobooks,
          if (choices.isNotEmpty) 'choices': choices,
          if (pictures.isNotEmpty)
            'player_pictures': pictures.keys.toList(growable: false),
        },
      };
      await writeBackupMetadata(
        metadataFile.path,
        metadata,
        collectionsJson: collectionsJson,
      );

      if (writeLearning != null) await writeLearning(learningFile.path);

      if (await partFile.exists()) await partFile.delete();
      final archiveFiles = <({String path, String name, bool store})>[
        (path: metadataFile.path, name: 'metadata.json', store: false),
        if (includeHistory)
          (path: historyFile.path, name: 'history.ndjson', store: false),
        if (writeLearning != null)
          (path: learningFile.path, name: learningEntry, store: false),
        if (photoPath != null)
          (path: photoPath, name: _profilePhotoEntry, store: true),
      ];
      for (final entry in coverManifest.entries) {
        final sourcePath = playlistCoverFiles[entry.key]?['path'];
        if (sourcePath == null) continue;
        archiveFiles.add((
          path: sourcePath,
          name: entry.value['file']!,
          store: true,
        ));
      }
      // Pictures are packed already.
      for (final MapEntry(key: id, value: path) in pictures.entries) {
        archiveFiles.add((path: path, name: _pictureEntry(id), store: true));
      }
      if (PlatformBridge.supportsCoreBackend) {
        final result = await PlatformBridge.runNativeDataJob({
          'operation': 'backup_archive_write',
          'output_path': partFile.path,
          'files': [
            for (final file in archiveFiles)
              {'path': file.path, 'name': file.name, 'store': file.store},
          ],
        });
        if (result['published'] != true ||
            result['count'] != archiveFiles.length) {
          throw const FormatException('Incomplete native backup archive');
        }
      } else {
        await _encodeArchiveInBackground(partFile.path, archiveFiles);
      }
      if (await output.exists()) await output.delete();
      await partFile.rename(output.path);
      _log.i('Streaming backup written to ${output.path}');
      return output;
    } finally {
      try {
        if (await staging.exists()) await staging.delete(recursive: true);
      } catch (_) {}
      await deleteFileQuietly(partFile);
    }
  }

  // archive's file-backed encoder still performs compression and writes
  // synchronously. Pass only paths to the worker; database/plugin callbacks
  // and the paged history loader stay on their owning isolate.
  static Future<void> _encodeArchiveInBackground(
    String outputPath,
    List<({String path, String name, bool store})> files,
  ) => Isolate.run(() async {
    final encoder = ZipFileEncoder()..create(outputPath);
    try {
      for (final file in files) {
        await encoder.addFile(
          File(file.path),
          file.name,
          file.store ? ZipFileEncoder.store : null,
        );
      }
    } finally {
      await encoder.close();
    }
  });

  static Future<File> _newBackupFile([Directory? outputDirectory]) async {
    final dir = outputDirectory ?? await getApplicationDocumentsDirectory();
    final backupsDir =
        outputDirectory ?? Directory(p.join(dir.path, 'backups'));
    await backupsDir.create(recursive: true);
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return File(p.join(backupsDir.path, 'mornye_backup_$stamp.$fileExtension'));
  }

  static Future<BackupBundle?> parseFile(
    String path, {
    Directory? temporaryDirectory,
  }) async {
    final tempRoot = temporaryDirectory ?? await getTemporaryDirectory();
    final BackupBundle? bundle;
    if (PlatformBridge.supportsCoreBackend) {
      bundle = await _hasZipHeader(File(path))
          ? await _parseArchiveNative(path, tempRoot)
          : await _parseLegacyNative(path, tempRoot);
    } else {
      bundle = await _parseFileInBackground(path, tempRoot.path);
    }
    if (bundle == null) {
      _log.w('Backup file could not be read: invalid or unsupported contents');
    }
    return bundle;
  }

  /// Called inside the history notifier's write queue. Native work uses a
  /// private database; the live SQLite owner publishes the complete result.
  /// [mode] merge keeps current downloads; backup entries replace same ids.
  static Future<void> restoreHistory(
    BackupBundle bundle, {
    HistoryRestoreMode mode = HistoryRestoreMode.merge,
  }) async {
    if (!bundle.hasHistory) return;
    // Another device's document URIs only match local files, so this path
    // always merges.
    if (!Platform.isAndroid &&
        await bundle.streamHistory().any(
          (item) => isContentUri(item['filePath'] as String?),
        )) {
      final library = await LibraryDatabase.instance.openWithHistory();
      await mergeDocumentHistory(library, bundle);
      return;
    }
    final database = await HistoryDatabase.instance.database;
    if (PlatformBridge.supportsCoreBackend &&
        bundle._historyNdjsonPath != null) {
      await restoreNativeHistory(database, bundle, mode: mode);
      return;
    }
    // Desktop and legacy in-memory callers retain the established codec.
    if (mode == HistoryRestoreMode.replace) {
      await HistoryDatabase.instance.clearAll();
    }
    var batch = <Map<String, dynamic>>[];
    await for (final item in bundle.streamHistory()) {
      batch.add(item);
      if (batch.length < _historyPageSize) continue;
      await HistoryDatabase.instance.upsertBatch(batch);
      batch = <Map<String, dynamic>>[];
    }
    if (batch.isNotEmpty) await HistoryDatabase.instance.upsertBatch(batch);
  }

  @visibleForTesting
  static Future<void> mergeDocumentHistory(
    Database library,
    BackupBundle bundle,
  ) => sqlite.transactionWithBusyRetry(library, (txn) async {
    var count = 0;
    await for (final record in bundle.streamHistory()) {
      count++;
      final row = HistoryRowMapper.jsonToDbRow(record);
      var path = row['file_path'] as String? ?? '';
      if (isContentUri(path)) {
        // Require the same release and recording. Two local candidates
        // are ambiguous even if their tags match.
        if ((row['track_name'] as String? ?? '').trim().isEmpty ||
            (row['album_name'] as String? ?? '').trim().isEmpty) {
          continue;
        }
        final isrc = row['isrc_norm'] as String;
        final candidates = await txn.rawQuery(
          '''
          SELECT file_path, format, bit_depth, sample_rate, bitrate, isrc
          FROM ${LibrarySchema.visibleView} WHERE album_key = ? AND match_key = ?
          ''',
          [row['album_key'], row['match_key']],
        );
        final files = <Map<String, Object?>>[];
        for (final candidate in candidates) {
          final candidateIsrc = HistoryDatabase.normalizeIsrc(
            candidate['isrc'] as String?,
          );
          if (isrc.isNotEmpty &&
              candidateIsrc.isNotEmpty &&
              isrc != candidateIsrc) {
            continue;
          }
          final local = candidate['file_path'] as String;
          if (p.isAbsolute(local) && await File(local).exists()) {
            files.add(candidate);
            if (files.length > 1) break;
          }
        }
        if (files.length != 1) continue;
        for (final field in [
          'file_path',
          'format',
          'bit_depth',
          'sample_rate',
          'bitrate',
        ]) {
          row[field] = files.single[field];
        }
        path = row['file_path'] as String;
        row.addAll({
          'origin_file_path': null,
          'storage_mode': null,
          'download_tree_uri': null,
          'saf_relative_dir': null,
          'saf_file_name': null,
          'saf_repaired': 0,
          'quality': null,
        });
      } else if (!path.startsWith('network://') &&
          !(p.isAbsolute(path) && await File(path).exists())) {
        continue;
      }
      final existing = await txn.rawQuery(
        'SELECT file_path FROM history_db.history WHERE id = ? OR file_path = ?',
        [row['id'], path],
      );
      if (existing.any((old) => !isContentUri(old['file_path'] as String?))) {
        continue;
      }
      final batch = txn.batch();
      batch.insert(
        'history_db.history',
        row,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      sqlite.putPathKeysInBatch(
        batch,
        'history_db.history_path_keys',
        row['id'] as String,
        path,
      );
      await batch.commit(noResult: true);
    }
    if (bundle._historyCount != null && count != bundle._historyCount) {
      throw const FormatException('Incomplete history restore');
    }
  });

  @visibleForTesting
  static Future<int> exportNativeHistory(Database database, String path) async {
    final staging = await Directory.systemTemp.createTemp('history-export-');
    var detached = true;
    try {
      final snapshotPath = p.join(staging.path, 'history.db');
      await createNativeSqliteSnapshot(
        database,
        snapshotPath,
        tables: const ['history'],
        version: HistoryDatabase.schemaVersion,
      );
      final result = await PlatformBridge.runNativeDataJob({
        'operation': 'backup_history_export',
        'history_path': snapshotPath,
        'ndjson_path': path,
        'platform': nativePlatformName(),
        if (Platform.isIOS)
          'documents_path': (await getApplicationDocumentsDirectory()).path,
      });
      if (result['published'] != true || result['count'] is! int) {
        throw const FormatException('Incomplete native history backup');
      }
      return result['count'] as int;
    } on NativeSqliteSnapshotDetachException {
      detached = false;
      _log.w('Retaining history export staging after a failed database detach');
      rethrow;
    } finally {
      if (detached) {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException catch (error) {
          _log.w('Could not remove history export staging: $error');
        }
      }
    }
  }

  @visibleForTesting
  static Future<void> restoreNativeHistory(
    Database database,
    BackupBundle bundle, {
    HistoryRestoreMode mode = HistoryRestoreMode.merge,
  }) async {
    final staging = await Directory.systemTemp.createTemp('history-restore-');
    var detached = true;
    try {
      final snapshotPath = p.join(staging.path, 'history.db');
      // A merge starts from the current rows; the snapshot is published whole.
      await createNativeSqliteSnapshot(
        database,
        snapshotPath,
        tables: const ['history', 'history_path_keys'],
        version: HistoryDatabase.schemaVersion,
        copyRows: mode == HistoryRestoreMode.merge,
      );
      final result = await PlatformBridge.runNativeDataJob({
        'operation': 'backup_history_import',
        'history_path': snapshotPath,
        'ndjson_path': bundle._historyNdjsonPath,
        if (bundle._historyCount != null)
          'expected_count': bundle._historyCount,
        'platform': nativePlatformName(),
        'mode': mode.name,
      });
      if (result['committed'] != true) {
        throw const FormatException('Incomplete native history restore');
      }
      detached = await replaceTablesFromNativeSnapshot(
        database,
        snapshotPath,
        tables: const ['history', 'history_path_keys'],
        deleteOrder: const ['history_path_keys', 'history'],
      );
      if (!detached) {
        _log.w(
          'History restored; retaining staging after a failed database detach',
        );
      }
    } on NativeSqliteSnapshotDetachException {
      detached = false;
      _log.w(
        'Retaining history restore staging after a failed database detach',
      );
      rethrow;
    } finally {
      if (detached) {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException catch (error) {
          _log.w('Could not remove history restore staging: $error');
        }
      }
    }
  }

  static Future<bool> _hasZipHeader(File file) async {
    final header = await file
        .openRead(0, 4)
        .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));
    return header.length == 4 &&
        header[0] == 0x50 &&
        header[1] == 0x4b &&
        header[2] == 0x03 &&
        header[3] == 0x04;
  }

  static Future<BackupBundle?> _parseLegacyNative(
    String path,
    Directory temporary,
  ) async {
    await temporary.create(recursive: true);
    final staging = await temporary.createTemp('mornye_legacy_backup_');
    try {
      final historyPath = p.join(staging.path, 'history.ndjson');
      final metadataPath = p.join(staging.path, 'metadata.json');
      final result = await PlatformBridge.runNativeDataJob({
        'operation': 'backup_split_legacy',
        'input_path': path,
        'ndjson_path': historyPath,
        'metadata_path': metadataPath,
      });
      if (result['published'] != true || result['count'] is! int) {
        throw const FormatException('Incomplete legacy backup staging');
      }
      final parsed = await Isolate.run(
        () => parse(File(metadataPath).readAsStringSync()),
      );
      if (parsed == null) throw const FormatException('Invalid backup');
      return BackupBundle(
        formatVersion: parsed.formatVersion,
        appVersion: parsed.appVersion,
        createdAt: parsed.createdAt,
        settings: parsed.settings,
        profile: parsed.profile,
        history: const [],
        hasHistory: parsed.hasHistory,
        historyCount: result['count'] as int,
        historyNdjsonPath: parsed.hasHistory ? historyPath : null,
        collections: parsed.collections,
        playlistCovers: parsed.playlistCovers,
        extensions: parsed.extensions,
        radio: parsed.radio,
        podcasts: parsed.podcasts,
        audiobooks: parsed.audiobooks,
        choices: parsed.choices,
        temporaryDirectoryPath: staging.path,
      );
    } catch (error) {
      await staging.delete(recursive: true);
      _log.w('Legacy backup native parse failed: $error');
      return null;
    }
  }

  static Future<BackupBundle?> _parseArchiveNative(
    String path,
    Directory temporary,
  ) async {
    String? stagingPath;
    try {
      await temporary.create(recursive: true);
      final result = await PlatformBridge.runNativeDataJob({
        'operation': 'backup_archive_read',
        'input_path': path,
        'temporary_directory': temporary.path,
      });
      stagingPath = result['temporary_directory_path'] as String?;
      if (result['published'] != true || stagingPath == null) {
        throw const FormatException('Incomplete native backup staging');
      }
      // ZIP decompression and large payloads remain native/on disk; only the
      // bounded metadata is hydrated into Flutter models on a Dart worker.
      return await Isolate.run(() {
        final root =
            jsonDecode(
                  File(result['metadata_path'] as String).readAsStringSync(),
                )
                as Map;
        final data = root['data'] as Map;
        final rawProfile = data['profile'] as Map?;
        final historyPath = result['history_path'] as String?;
        return BackupBundle(
          formatVersion: root['format_version'] as int,
          appVersion: root['app_version'] as String? ?? '',
          createdAt: DateTime.tryParse(root['created_at'] as String? ?? ''),
          settings: _mapOrNull(data['settings']),
          profile: rawProfile == null
              ? null
              : UserProfile(
                  name: rawProfile['name'] as String,
                  photoPath: result['profile_photo_path'] as String?,
                  shape: rawProfile['shape'] as String?,
                ),
          history: const [],
          hasHistory: historyPath != null,
          historyNdjsonPath: historyPath,
          historyCount: (root['history_count'] as num?)?.toInt(),
          collections: _mapOrEmpty(data['collections']),
          playlistCovers: _mapOrEmpty(result['playlist_covers']),
          extensions: _mapOrEmpty(data['extensions']),
          radio: _mapOrEmpty(data['radio']),
          podcasts: _mapOrEmpty(data['podcasts']),
          audiobooks: _mapOrEmpty(data['audiobooks']),
          choices: _mapOrEmpty(data['choices']),
          playerPictures: {
            for (final MapEntry(:key, :value) in _mapOrEmpty(
              result['player_pictures'],
            ).entries)
              if (value is String) key: value,
          },
          learningPath: result['learning_path'] as String?,
          temporaryDirectoryPath: stagingPath,
        );
      });
    } catch (error) {
      if (stagingPath != null) {
        try {
          await Directory(stagingPath).delete(recursive: true);
        } catch (_) {}
      }
      _log.w('Backup archive native parse failed: $error');
      return null;
    }
  }

  static Future<BackupBundle?> _parseFileInBackground(
    String path,
    String temporaryPath,
  ) => Isolate.run(() => _parseFile(path, temporaryPath));

  static Future<BackupBundle?> _parseFile(
    String path,
    String temporaryPath,
  ) async {
    final file = File(path);
    final isZip = await _hasZipHeader(file);
    return isZip
        ? _parseArchive(file, temporaryDirectory: Directory(temporaryPath))
        : parse(await file.readAsString());
  }

  static Future<BackupBundle?> _parseArchive(
    File file, {
    required Directory temporaryDirectory,
  }) async {
    InputFileStream? input;
    Archive? archive;
    Directory? extractionDir;
    try {
      input = InputFileStream(file.path);
      archive = ZipDecoder().decodeStream(input);
      final metadataEntry = archive.find('metadata.json');
      final historyEntry = archive.find('history.ndjson');
      final learningArchiveEntry = archive.find(learningEntry);
      if (metadataEntry == null ||
          metadataEntry.size > _maxMetadataBytes ||
          (historyEntry != null && historyEntry.size > _maxHistoryBytes) ||
          (learningArchiveEntry != null &&
              learningArchiveEntry.size > _maxLearningBytes)) {
        return null;
      }
      final rootRaw = jsonDecode(utf8.decode(metadataEntry.content));
      if (rootRaw is! Map) return null;
      final root = Map<String, dynamic>.from(rootRaw);
      final version = root['format_version'];
      if ((root['magic'] != magic && root['magic'] != _legacyMagic) ||
          (version != 2 && version != formatVersion)) {
        return null;
      }
      if (version == 2 && historyEntry == null) {
        return null;
      }
      final dataRaw = root['data'];
      if (dataRaw is! Map) return null;
      final data = Map<String, dynamic>.from(dataRaw);

      extractionDir = await Directory(
        p.join(
          temporaryDirectory.path,
          'mornye_restore_${DateTime.now().microsecondsSinceEpoch}',
        ),
      ).create(recursive: true);
      String? historyPath;
      if (historyEntry != null) {
        historyPath = p.join(extractionDir.path, 'history.ndjson');
        writeArchiveEntry(historyEntry, OutputFileStream(historyPath));
      }
      String? learningPath;
      if (learningArchiveEntry != null) {
        learningPath = p.join(extractionDir.path, learningEntry);
        writeArchiveEntry(learningArchiveEntry, OutputFileStream(learningPath));
      }

      final restoredCovers = <String, dynamic>{};
      final coverManifest = data['playlist_covers'];
      if (coverManifest is Map) {
        var index = 0;
        var extractedCoverBytes = 0;
        for (final manifestEntry in coverManifest.entries) {
          if (manifestEntry.value is! Map) continue;
          final cover = Map<String, dynamic>.from(manifestEntry.value as Map);
          final archiveName = cover['file']?.toString() ?? '';
          if (!archiveName.startsWith('covers/') ||
              archiveName.contains('..')) {
            continue;
          }
          final archiveEntry = archive.find(archiveName);
          if (archiveEntry == null || archiveEntry.size > _maxCoverBytes) {
            continue;
          }
          if (extractedCoverBytes + archiveEntry.size > _maxAllCoversBytes) {
            break;
          }
          var ext = cover['ext']?.toString() ?? '.jpg';
          if (!RegExp(r'^\.[a-z0-9]{1,8}$').hasMatch(ext)) ext = '.jpg';
          final coverPath = p.join(extractionDir.path, 'cover_${index++}$ext');
          writeArchiveEntry(archiveEntry, OutputFileStream(coverPath));
          extractedCoverBytes += archiveEntry.size;
          restoredCovers[manifestEntry.key.toString()] = {
            'ext': ext,
            'path': coverPath,
          };
        }
      }

      final restoredPictures = <String, String>{};
      if (data['player_pictures'] case final List<Object?> ids) {
        var bytes = 0;
        for (final id in ids.whereType<String>().toSet()) {
          if (!LookPictures.isOwn(id)) continue;
          final entry = archive.find(_pictureEntry(id));
          if (entry == null ||
              !entry.isFile ||
              entry.size > LookPictures.largestFile ||
              bytes + entry.size > _maxAllPicturesBytes) {
            continue;
          }
          bytes += entry.size;
          final path = p.join(extractionDir.path, id);
          writeArchiveEntry(entry, OutputFileStream(path));
          restoredPictures[id] = path;
        }
      }

      UserProfile? profile;
      if (data.containsKey('profile')) {
        final rawProfile = data['profile'];
        if (rawProfile is! Map || rawProfile['name'] is! String) {
          throw const FormatException('Invalid profile');
        }
        String? photoPath;
        if (rawProfile['photo'] != null) {
          if (rawProfile['photo'] != _profilePhotoEntry) {
            throw const FormatException('Invalid profile photo entry');
          }
          final photoEntry = archive.find(_profilePhotoEntry);
          if (photoEntry == null ||
              !photoEntry.isFile ||
              photoEntry.size > _maxProfilePhotoBytes) {
            throw const FormatException('Missing or oversized profile photo');
          }
          photoPath = p.join(extractionDir.path, 'profile.png');
          writeArchiveEntry(photoEntry, OutputFileStream(photoPath));
        }
        profile = UserProfile(
          name: rawProfile['name'] as String,
          photoPath: photoPath,
          shape: switch (rawProfile['shape']) {
            final String shape => shape,
            _ => null,
          },
        );
      }

      return BackupBundle(
        formatVersion: version as int,
        appVersion: root['app_version'] as String? ?? '',
        createdAt: DateTime.tryParse(root['created_at'] as String? ?? ''),
        settings: _mapOrNull(data['settings']),
        profile: profile,
        history: const [],
        hasHistory: historyEntry != null,
        historyNdjsonPath: historyPath,
        historyCount: (root['history_count'] as num?)?.toInt(),
        collections: _mapOrEmpty(data['collections']),
        playlistCovers: restoredCovers,
        extensions: _mapOrEmpty(data['extensions']),
        radio: _mapOrEmpty(data['radio']),
        podcasts: _mapOrEmpty(data['podcasts']),
        audiobooks: _mapOrEmpty(data['audiobooks']),
        choices: _mapOrEmpty(data['choices']),
        playerPictures: restoredPictures,
        learningPath: learningPath,
        temporaryDirectoryPath: extractionDir.path,
      );
    } catch (e) {
      _log.w('Backup archive parse failed: $e');
      if (extractionDir != null) {
        try {
          await extractionDir.delete(recursive: true);
        } catch (_) {}
      }
      return null;
    } finally {
      if (input != null) await input.close();
    }
  }

  /// Consumes and closes the output even when an archive payload cannot be read.
  @visibleForTesting
  static void writeArchiveEntry(ArchiveFile entry, OutputFileStream output) {
    try {
      entry.writeContent(output);
    } finally {
      output.closeSync();
    }
  }

  /// [collectionsJson] is the trusted JSON object from the collection export
  /// worker. Its empty placeholder in metadata retains the normal key order.
  @visibleForTesting
  static Future<void> writeBackupMetadata(
    String path,
    Map<String, dynamic> metadata, {
    String? collectionsJson,
  }) => _writeBackupMetadataInBackground(path, metadata, collectionsJson);

  static BackupBundle? parse(String content) {
    dynamic decoded;
    try {
      decoded = jsonDecode(content);
    } catch (e) {
      _log.w('Backup parse failed: not valid JSON ($e)');
      return null;
    }
    if (decoded is! Map) return null;
    final root = Map<String, dynamic>.from(decoded);
    if ((root['magic'] != magic && root['magic'] != _legacyMagic) ||
        root['data'] is! Map) {
      return null;
    }
    final data = Map<String, dynamic>.from(root['data'] as Map);
    final history = <Map<String, dynamic>>[];
    if (data['history'] is List) {
      for (final item in data['history'] as List) {
        if (item is Map) history.add(Map<String, dynamic>.from(item));
      }
    }
    return BackupBundle(
      formatVersion: (root['format_version'] as num?)?.toInt() ?? 1,
      appVersion: root['app_version'] as String? ?? '',
      createdAt: DateTime.tryParse(root['created_at'] as String? ?? ''),
      settings: _mapOrNull(data['settings']),
      history: history,
      hasHistory: data['history'] is List,
      collections: _mapOrEmpty(data['collections']),
      playlistCovers: _mapOrEmpty(data['playlist_covers']),
      extensions: _mapOrEmpty(data['extensions']),
      radio: _mapOrEmpty(data['radio']),
      podcasts: _mapOrEmpty(data['podcasts']),
      audiobooks: _mapOrEmpty(data['audiobooks']),
      choices: _mapOrEmpty(data['choices']),
    );
  }

  static Map<String, dynamic>? _mapOrNull(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;

  static Map<String, dynamic> _mapOrEmpty(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
}
