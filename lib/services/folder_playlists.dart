import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/m3u_playlist_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;

final _log = AppLogger('FolderPlaylists');

class FolderPlaylist {
  const FolderPlaylist(
    this.source,
    this.relativePath,
    this.location,
    this.filePaths,
  );

  final LocalLibrarySource source;
  final String relativePath;
  final String location;

  /// Some document providers use opaque IDs. Track names come from the listing.
  final Map<String, String> filePaths;
  String get name => p.posix.basenameWithoutExtension(relativePath);
}

Future<T> _withFolder<T>(
  LocalLibrarySource source,
  Future<T> Function(String) read,
) async {
  final bookmark = source.bookmark;
  if (bookmark == null || bookmark.isEmpty) return read(source.path);
  final access = await PlatformBridge.startAccessingIosBookmark(bookmark);
  if (access == null) {
    throw const FileSystemException('Library folder unavailable');
  }
  try {
    return await read(access.path);
  } finally {
    await PlatformBridge.stopAccessingIosBookmark(access);
  }
}

Future<List<FolderPlaylist>> discoverFolderPlaylists(
  List<LocalLibrarySource> sources, {
  bool Function()? cancelled,
}) async {
  final found = <FolderPlaylist>[];
  for (final source in sources) {
    if (!source.enabled ||
        !source.available ||
        source.path.startsWith('network://')) {
      continue;
    }
    if (cancelled?.call() == true) break;
    await _withFolder(source, (root) async {
      final saf = root.startsWith('content://');
      final paths = <String, String>{};
      final pending = [
        (saf ? PlatformBridge.safFolderDocumentUri(root) : root, ''),
      ];
      final visited = <String>{};
      while (pending.isNotEmpty && cancelled?.call() != true) {
        final (folder, parent) = pending.removeLast();
        if (!visited.add(folder)) continue;
        void add(String name, String location, bool directory) {
          if (name.isEmpty || name.startsWith('.') || name.contains('/')) {
            return;
          }
          final relative = p.posix.join(parent, name);
          if (directory) {
            pending.add((location, relative));
          } else if (const {
            '.m3u',
            '.m3u8',
          }.contains(p.posix.extension(name).toLowerCase())) {
            found.add(FolderPlaylist(source, relative, location, paths));
          } else {
            paths[location] = relative;
          }
        }

        try {
          if (saf) {
            final children = await PlatformBridge.listSafFolder(folder);
            if (children == null) {
              throw const FileSystemException('Folder unavailable');
            }
            for (final child in children) {
              add(child.name, child.uri, child.folder);
            }
          } else {
            await for (final entry in Directory(
              folder,
            ).list(followLinks: false)) {
              if (entry is Directory || entry is File) {
                add(p.basename(entry.path), entry.path, entry is Directory);
              }
            }
          }
        } on Exception catch (error) {
          _log.w('Could not list a playlist folder: $error');
        }
      }
    }).catchError(
      (Object error) => _log.w('Could not access a playlist source: $error'),
    );
  }
  found.sort(
    (a, b) =>
        a.relativePath.toLowerCase().compareTo(b.relativePath.toLowerCase()),
  );
  return found;
}

typedef FolderPlaylistMatches = ({
  List<String> ids,
  int missing,
  int ambiguous,
});

FolderPlaylistMatches resolveFolderPlaylist(
  String text,
  String playlistPath,
  Map<String, String> paths,
) {
  if (RegExp(r'^#EXT-X-', multiLine: true).hasMatch(text)) {
    return (ids: [], missing: 0, ambiguous: 0);
  }
  final exact = <String, String>{};
  final folded = <String, String>{};
  Map<String, String>? tails;
  void index(Map<String, String> table, String path, String id) {
    table.update(path, (old) => old == id ? id : '', ifAbsent: () => id);
  }

  for (final entry in paths.entries) {
    final path = p.posix.normalize(entry.value);
    index(exact, path, entry.key);
    index(folded, path.toLowerCase(), entry.key);
  }
  Map<String, String> indexTails() {
    final result = <String, String>{};
    for (final entry in folded.entries) {
      final parts = entry.key.split('/');
      for (var i = 0; i < parts.length; i++) {
        index(result, parts.sublist(i).join('/'), entry.value);
      }
    }
    return result;
  }

  String? match(String path) {
    path = path.replaceAll('\\', '/');
    if (p.windows.isAbsolute(path) || p.posix.isAbsolute(path)) {
      if (paths.containsKey(path)) return path;
      final absoluteTails = tails ??= indexTails();
      final parts = p.posix.normalize(path).toLowerCase().split('/');
      for (var i = 0; i < parts.length; i++) {
        final id = absoluteTails[parts.sublist(i).join('/')];
        if (id != null) return id;
      }
      return null;
    }
    final anchored = p.posix.normalize(
      p.posix.join(p.posix.dirname(playlistPath), path),
    );
    return exact[anchored] ?? folded[anchored.toLowerCase()];
  }

  final ids = <String>[];
  var missing = 0;
  var ambiguous = 0;
  for (final entry in M3uPlaylistService.parseM3uEntries(
    text.replaceFirst(RegExp(r'^\uFEFF'), ''),
  )) {
    var path = entry.path;
    final uri = Uri.tryParse(path);
    if (uri?.scheme == 'file') {
      try {
        path = '/${uri!.pathSegments.join('/')}';
      } on FormatException {
        missing++;
        continue;
      }
    } else if (uri?.hasScheme == true && !p.windows.isAbsolute(path)) {
      missing++;
      continue;
    }
    var id = match(path);
    if (id == null && path.contains('%') && uri?.scheme != 'file') {
      try {
        id = match(Uri.decodeComponent(path));
      } on ArgumentError {
        // A literal percent sign is legal in a filename.
      } on FormatException {
        // Keep malformed encoded paths unavailable.
      }
    }
    if (id == null) {
      missing++;
    } else if (id.isEmpty) {
      ambiguous++;
    } else {
      ids.add(id);
    }
  }
  return (ids: ids, missing: missing, ambiguous: ambiguous);
}

typedef FolderPlaylistContents = ({
  List<UnifiedLibraryItem> tracks,
  int missing,
  int ambiguous,
});

Future<FolderPlaylistContents> readFolderPlaylist(
  FolderPlaylist playlist,
) async {
  final text = await _withFolder(playlist.source, (root) async {
    if (root.startsWith('content://')) {
      final result = await PlatformBridge.readSafText(
        playlist.location,
        16 * 1024 * 1024,
      );
      if (result == null) {
        throw const FileSystemException('Could not read playlist');
      }
      return result;
    }
    final bytes = await File(
      p.joinAll([root, ...playlist.relativePath.split('/')]),
    ).readAsBytes();
    return utf8.decode(bytes, allowMalformed: true);
  });
  final db = LibraryDatabase.instance;
  final matches = await compute(_resolveFiles, (
    text: text,
    playlist: playlist,
  ));
  final paths = matches.ids.toSet();
  final localIds = await db.getPhysicalFileIdsByPath(paths);
  final rows = await db.getByIds(localIds.values.toSet().toList());
  final local = {
    for (final row in rows)
      row['id'] as String: UnifiedLibraryItem.fromLocalLibrary(
        LocalLibraryItem.fromJson(row),
      ),
  };
  final byPath = {for (final path in paths) path: ?local[localIds[path]]};
  final downloaded = await HistoryDatabase.instance.findByFilePaths(
    paths.where((path) => !byPath.containsKey(path)),
  );
  for (final entry in downloaded.entries) {
    byPath[entry.key] = UnifiedLibraryItem.fromDownloadHistory(
      DownloadHistoryItem.fromJson(entry.value),
    );
  }
  final tracks = [for (final path in matches.ids) ?byPath[path]];
  return (
    tracks: tracks,
    missing: matches.missing + matches.ids.length - tracks.length,
    ambiguous: matches.ambiguous,
  );
}

FolderPlaylistMatches _resolveFiles(
  ({String text, FolderPlaylist playlist}) request,
) => resolveFolderPlaylist(
  request.text,
  request.playlist.relativePath,
  request.playlist.filePaths,
);
