import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/audiobooks/audiobook_names.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';

/// One file or folder an audiobook folder listing returned.
@immutable
class AudiobookEntry {
  const AudiobookEntry({
    required this.name,
    required this.location,
    this.isDirectory = false,
    this.size,
    this.modified,
    this.title,
    this.duration,
    this.coverSource,
    this.order,
  });

  final String name;

  /// What [AudiobookListing.list] and playback open for this entry.
  final String location;
  final bool isDirectory;
  final int? size;
  final DateTime? modified;

  /// A title a server already knows for this file, read before any probe.
  final String? title;

  /// A length a server already knows for this file.
  final Duration? duration;

  /// A cover source a server already knows for this file.
  final String? coverSource;

  /// A play order a server gives, which wins over the file name order.
  final int? order;
}

/// The listing could not reach the folder: not mounted, permission lost,
/// server out of reach. A scan that meets it keeps the books it had.
class AudiobookFolderUnavailable implements Exception {
  const AudiobookFolderUnavailable(this.location, [this.cause]);

  final String location;
  final Object? cause;

  @override
  String toString() => 'Audiobook folder unavailable: $location ($cause)';
}

/// Lists one level of an audiobook folder, so the scan runs the same over
/// a disk path, an Android document tree and network storage.
abstract interface class AudiobookListing {
  /// The entries directly inside [location]. Throws
  /// [AudiobookFolderUnavailable] when the folder cannot be read.
  Future<List<AudiobookEntry>> list(String location);

  /// Copies the file at [location] to [output]; false when it cannot.
  Future<bool> copy(String location, File output);
}

/// A plain path, read with `dart:io`.
class LocalAudiobookListing implements AudiobookListing {
  const LocalAudiobookListing();

  @override
  Future<List<AudiobookEntry>> list(String location) async {
    final directory = Directory(location);
    final entries = <AudiobookEntry>[];
    try {
      await for (final entity in directory.list(followLinks: false)) {
        final name = entity.uri.pathSegments
            .where((part) => part.isNotEmpty)
            .lastOrNull;
        if (name == null) continue;
        final decoded = Uri.decodeComponent(name);
        if (entity is Directory) {
          entries.add(
            AudiobookEntry(
              name: decoded,
              location: entity.path,
              isDirectory: true,
            ),
          );
        } else if (entity is File) {
          final stat = await entity.stat();
          entries.add(
            AudiobookEntry(
              name: decoded,
              location: entity.path,
              size: stat.size,
              modified: stat.modified,
            ),
          );
        }
      }
    } on FileSystemException catch (error) {
      throw AudiobookFolderUnavailable(location, error);
    }
    return entries;
  }

  @override
  Future<bool> copy(String location, File output) async {
    try {
      await File(location).copy(output.path);
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

/// An Android document tree, listed one folder at a time through the
/// bridge. Sizes and modified times come from one stat per audio or image
/// file, as the folder listing call returns only names and kinds.
class DocumentTreeAudiobookListing implements AudiobookListing {
  const DocumentTreeAudiobookListing();

  /// The folder document uri of a picked tree uri: the listing call opens
  /// folder documents, and a bare `.../tree/<id>` uri names none.
  @visibleForTesting
  static String folderDocumentUri(String treeUri) {
    final uri = Uri.tryParse(treeUri);
    if (uri == null || uri.scheme != 'content') return treeUri;
    final segments = uri.pathSegments;
    if (segments.length == 2 && segments[0] == 'tree') {
      final trimmed = treeUri.endsWith('/')
          ? treeUri.substring(0, treeUri.length - 1)
          : treeUri;
      final id = trimmed.substring(trimmed.lastIndexOf('/') + 1);
      return '$trimmed/document/$id';
    }
    return treeUri;
  }

  static bool _wantsStat(String name) {
    final extension = AudiobookNames.extension(name);
    return extension == 'mp4' ||
        AudiobookNames.audioExtensions.contains(extension) ||
        AudiobookNames.imageExtensions.contains(extension);
  }

  @override
  Future<List<AudiobookEntry>> list(String location) async {
    final List<({String name, String uri, bool folder})>? children;
    try {
      children = await PlatformBridge.listSafFolder(
        folderDocumentUri(location),
      );
    } on Object catch (error) {
      throw AudiobookFolderUnavailable(location, error);
    }
    if (children == null) throw AudiobookFolderUnavailable(location);
    final entries = <AudiobookEntry>[];
    for (final child in children) {
      if (child.folder) {
        entries.add(
          AudiobookEntry(
            name: child.name,
            location: child.uri,
            isDirectory: true,
          ),
        );
        continue;
      }
      if (AudiobookNames.isHidden(child.name) || !_wantsStat(child.name)) {
        continue;
      }
      int? size;
      DateTime? modified;
      try {
        final stat = await PlatformBridge.safStat(child.uri);
        if (stat['exists'] == false) continue;
        size = (stat['size'] as num?)?.toInt();
        final ms = (stat['modified'] as num?)?.toInt();
        if (ms != null && ms > 0) {
          modified = DateTime.fromMillisecondsSinceEpoch(ms);
        }
      } on Object {
        // Without a stat the file still plays; it is only re-read each scan.
      }
      entries.add(
        AudiobookEntry(
          name: child.name,
          location: child.uri,
          size: size,
          modified: modified,
        ),
      );
    }
    return entries;
  }

  @override
  Future<bool> copy(String location, File output) async {
    try {
      final temp = await PlatformBridge.copyContentUriToTemp(location);
      if (temp == null || temp.isEmpty) return false;
      final file = File(temp);
      try {
        await file.copy(output.path);
      } finally {
        await file.delete().catchError((Object _) => file);
      }
      return true;
    } on Object {
      return false;
    }
  }
}

/// A folder of a saved network storage connection, as a `network://`
/// source.
class NetworkAudiobookListing implements AudiobookListing {
  NetworkAudiobookListing({NetworkStorageService? storage})
    : _storage = storage ?? NetworkStorageService.instance;

  final NetworkStorageService _storage;

  @override
  Future<List<AudiobookEntry>> list(String location) async {
    final uri = Uri.tryParse(location);
    if (uri == null || uri.scheme != 'network' || uri.host.isEmpty) {
      throw AudiobookFolderUnavailable(location, 'Not a network source');
    }
    final id = uri.host;
    // Server folders end in a slash that the listing call needs.
    final path = uri.pathSegments.join('/');
    final List<NetworkEntry> listed;
    try {
      final connection = await _storage.connection(id);
      listed = await _storage.list(connection, path);
    } on Object catch (error) {
      throw AudiobookFolderUnavailable(location, error);
    }
    return [
      for (final entry in listed)
        AudiobookEntry(
          name: entry.name,
          location: NetworkStorageService.source(id, entry.path),
          isDirectory: entry.directory,
          size: entry.size,
          modified: entry.modifiedTime == null || entry.modifiedTime! <= 0
              ? null
              : DateTime.fromMillisecondsSinceEpoch(entry.modifiedTime!),
          title: entry.song?.title,
          duration: switch (entry.song?.metadata['duration']) {
            final int seconds when seconds > 0 => Duration(seconds: seconds),
            _ => null,
          },
          coverSource: entry.song?.coverPath == null
              ? null
              : NetworkStorageService.source(id, entry.song!.coverPath!),
          order: _serverOrder(entry.song?.data),
        ),
    ];
  }

  /// Disc and track number a server lists a song with, as one sort key.
  static int? _serverOrder(Map<String, dynamic>? data) {
    final track = (data?['track'] as num?)?.toInt();
    if (track == null || track <= 0) return null;
    final disc = (data?['discNumber'] as num?)?.toInt() ?? 0;
    return disc.clamp(0, 999) * 100000 + track;
  }

  @override
  Future<bool> copy(String location, File output) async {
    final staged = File('${output.path}.part');
    try {
      await _storage.downloadCover(location, staged);
      await staged.rename(output.path);
      return true;
    } on Object {
      await staged.delete().catchError((Object _) => staged);
      return false;
    }
  }
}
