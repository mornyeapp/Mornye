import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/saf_display_path.dart';
import 'package:path/path.dart' as p;

enum DeviceWrite { copied, same, conflict }

/// A picked folder, independent of the app's download and Library folders.
class DeviceFolder {
  const DeviceFolder(this.location, this.label);

  final String location;
  final String label;

  bool get _document => location.startsWith('content://');

  bool get isMusicFolder {
    // The Android picker may only return the tree URI. Only known storage
    // volumes have a file path we can infer from the document ID.
    final path = formatSafUriForDisplay(label.isEmpty ? location : label);
    return p.posix.basename(path.replaceAll(r'\', '/')).toLowerCase() ==
        'music';
  }

  bool get isFirmwareFolder =>
      _insideFirmware(label) ||
      _insideFirmware(
        _document ? Uri.parse(location).pathSegments.last : location,
      );

  static bool _insideFirmware(String path) =>
      path.toLowerCase().split(RegExp(r'[/\\:]')).contains('.rockbox');

  Future<int?> freeBytes() async {
    try {
      if (_document) return await PlatformBridge.safFreeBytes(location);
      if (Platform.isWindows) {
        final path = location;
        return await Isolate.run(() => _windowsFreeBytes(path));
      }
      final result = await Process.run(
        '/bin/df',
        ['-Pk', location],
        environment: {'LC_ALL': 'C'},
      );
      if (result.exitCode != 0) return null;
      final match = RegExp(
        r'\s+\d+\s+\d+\s+(\d+)\s+\d+%',
      ).firstMatch(result.stdout as String);
      return match == null ? null : int.parse(match[1]!) * 1024;
    } on Object {
      // Some document providers and mounted shares report no capacity.
      return null;
    }
  }

  Future<DeviceWrite> publish(
    File source,
    String relative, {
    String? playlistHeader,
  }) async {
    final parts = relative.split('/');
    if (isFirmwareFolder ||
        parts.any(
          (part) =>
              part.isEmpty ||
              part == '.' ||
              part == '..' ||
              part.contains(r'\') ||
              part.contains(':') ||
              part.toLowerCase() == '.rockbox',
        )) {
      throw const FormatException('Invalid device path');
    }
    final name = parts.removeLast();
    if (playlistHeader != null &&
        (!(name.endsWith('.m3u8') || name.endsWith('.m3u')) ||
            !playlistHeader.startsWith('#EXTM3U\n#MORNYE:'))) {
      throw const FormatException('Invalid playlist');
    }
    if (_document) {
      final status = await PlatformBridge.safTransferFile(
        treeUri: location,
        relativeDir: parts.join('/'),
        name: name,
        source: source.path,
        playlistHeader: playlistHeader,
      );
      if (status == null) throw const FileSystemException('Transfer failed');
      return DeviceWrite.values.byName(status);
    }

    // Never recreate a missing mount point or follow links out of the player.
    var parent = await Directory(location).resolveSymbolicLinks();
    if (_insideFirmware(parent)) {
      throw const FormatException('Invalid device folder');
    }
    for (final part in parts) {
      final directory = Directory(p.join(parent, part));
      if (await FileSystemEntity.type(directory.path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        await directory.create();
      }
      if (await FileSystemEntity.type(directory.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw FileSystemException('Invalid destination', directory.path);
      }
      parent = directory.path;
    }
    final target = File(p.join(parent, name));
    final type = await FileSystemEntity.type(target.path, followLinks: false);
    final exists = type != FileSystemEntityType.notFound;
    if (exists) {
      if (type != FileSystemEntityType.file) return DeviceWrite.conflict;
      if (await _sameBytes(source, target)) return DeviceWrite.same;
      if (playlistHeader == null || !await _ours(target, playlistHeader)) {
        return DeviceWrite.conflict;
      }
    }
    final staging = await Directory(parent).createTemp('.mornye-');
    try {
      final staged = await source.copy(p.join(staging.path, 'copy'));
      final size = await staged.length();
      if (size == 0 || size != await source.length()) {
        throw FileSystemException('Incomplete transfer', source.path);
      }
      // Reserve a new name exclusively. A concurrent copy must never replace
      // an unrelated file that appeared during the transfer.
      if (!exists) await target.create(exclusive: true);
      try {
        await staged.rename(target.path);
      } on Object {
        if (!exists && await target.length() == 0) await target.delete();
        rethrow;
      }
    } finally {
      await staging.delete(recursive: true);
    }
    return DeviceWrite.copied;
  }

  static Future<bool> _ours(File file, String header) async {
    final prefix = utf8.encode(header);
    final reader = await file.open();
    try {
      return listEquals(await reader.read(prefix.length), prefix);
    } finally {
      await reader.close();
    }
  }

  static Future<bool> _sameBytes(File source, File target) async {
    if (await source.length() != await target.length()) return false;
    final reader = await target.open();
    try {
      await for (final chunk in source.openRead()) {
        if (!listEquals(chunk, await reader.read(chunk.length))) return false;
      }
      return await reader.readByte() == -1;
    } finally {
      await reader.close();
    }
  }
}

int? _windowsFreeBytes(String path) => using((arena) {
  final query = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Int32 Function(
          Pointer<Utf16>,
          Pointer<Uint64>,
          Pointer<Uint64>,
          Pointer<Uint64>,
        ),
        int Function(
          Pointer<Utf16>,
          Pointer<Uint64>,
          Pointer<Uint64>,
          Pointer<Uint64>,
        )
      >('GetDiskFreeSpaceExW');
  final bytes = arena<Uint64>();
  final ok = query(
    path.toNativeUtf16(allocator: arena),
    bytes,
    nullptr,
    nullptr,
  );
  return ok == 0 ? null : bytes.value;
});
