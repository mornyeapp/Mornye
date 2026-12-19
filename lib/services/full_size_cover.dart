import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// Folder picture names in the order the Library scan prefers them.
const _folderImageStems = ['cover', 'folder', 'front', 'album', 'albumart'];
const _folderImageExtensions = ['jpg', 'jpeg', 'png', 'webp'];
final _discFolder = RegExp(r'^(disc|disk|cd)[ _.-]*\d+(\W|$)');

/// The largest picture the app can show for a cover: the picture inside
/// [songFile] or beside it, else [cover] at its largest known size.
Future<String?> resolveFullSizeCover({
  String? cover,
  String? songFile,
  Future<String?> Function(String songFile)? readEmbedded,
}) async {
  final song = DownloadedEmbeddedCoverResolver.cleanFilePath(songFile);
  if (DownloadedEmbeddedCoverResolver.isLocalSource(song)) {
    try {
      final embedded = await (readEmbedded ?? _readEmbedded)(song);
      if (embedded != null && embedded.isNotEmpty) return embedded;
    } catch (_) {}
    final folder = await folderImageBeside(song);
    if (folder != null) return folder;
  }
  final source = cover?.trim();
  if (source == null || source.isEmpty) return null;
  if (isHttpCoverUrl(source)) return highResCoverUrl(source) ?? source;
  return source;
}

Future<String?> _readEmbedded(String songFile) =>
    DownloadedEmbeddedCoverResolver.resolveOrExtract(songFile);

/// The folder picture (cover.jpg and the like) the Library scan would take
/// for [songFile], read at full size. A disc folder falls back to its parent.
Future<String?> folderImageBeside(String songFile) async {
  if (!p.isAbsolute(songFile)) return null;
  var directory = Directory(p.dirname(songFile));
  for (var level = 0; level < 2; level++) {
    final found = await _folderImageIn(directory);
    if (found != null) return found;
    final name = p.basename(directory.path).toLowerCase();
    if (!_discFolder.hasMatch(name)) break;
    directory = directory.parent;
  }
  return null;
}

Future<String?> _folderImageIn(Directory directory) async {
  String? best;
  var bestRank = 1 << 30;
  try {
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final name = p.basename(entry.path);
      final rank = _folderImageRank(name);
      if (rank != null && rank < bestRank) {
        best = entry.path;
        bestRank = rank;
      }
    }
  } on FileSystemException {
    return null;
  }
  return best;
}

int? _folderImageRank(String name) {
  if (name.startsWith('.')) return null;
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return null;
  final stem = _folderImageStems.indexOf(name.substring(0, dot).toLowerCase());
  final extension = _folderImageExtensions.indexOf(
    name.substring(dot + 1).toLowerCase(),
  );
  if (stem < 0 || extension < 0) return null;
  return stem * _folderImageExtensions.length + extension;
}
