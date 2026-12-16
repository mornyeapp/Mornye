import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:path_provider/path_provider.dart';

/// Copies imported fonts into app storage; never persists a picker/container path.
class CustomFontService {
  CustomFontService({
    Future<Directory> Function()? directory,
    Future<void> Function(String, Uint8List)? loadFont,
  }) : _directory = directory ?? _fontDirectory,
       _loadFont = loadFont ?? _register;

  static const maxBytes = 10 * 1024 * 1024;
  static final instance = CustomFontService();
  final Future<Directory> Function() _directory;
  final Future<void> Function(String, Uint8List) _loadFont;
  final Map<String, Future<String>> _loads = {};
  static final _idPattern = RegExp(r'^[a-f0-9]{64}$');

  static Future<Directory> _fontDirectory() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/custom_fonts',
  ).create(recursive: true);

  static Future<void> _register(String family, Uint8List bytes) async {
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  static void _checkSize(int length) {
    if (length < 12 || length > maxBytes) {
      throw const FormatException('Invalid font size');
    }
  }

  static void validate(Uint8List bytes) {
    _checkSize(bytes.length);
    final data = ByteData.sublistView(bytes);
    final signature = data.getUint32(0);
    if (signature != 0x00010000 && signature != 0x4f54544f) {
      throw const FormatException('Expected a TTF or OTF font');
    }
    final count = data.getUint16(4);
    if (count == 0 || 12 + count * 16 > bytes.length) {
      throw const FormatException('Invalid font table directory');
    }
    for (var i = 0; i < count; i++) {
      final table = 12 + i * 16;
      final offset = data.getUint32(table + 8);
      final length = data.getUint32(table + 12);
      if (offset > bytes.length || length > bytes.length - offset) {
        throw const FormatException('Truncated font table');
      }
    }
  }

  static String _validatedId(Uint8List bytes) {
    validate(bytes);
    return sha256.convert(bytes).toString();
  }

  static Future<String> _idOf(Uint8List bytes) async {
    final Map<String, dynamic> result;
    try {
      result = await PlatformBridge.runNativeDataJob({
        'operation': 'validate_custom_font',
      }, bytes: bytes);
    } on MissingPluginException {
      return Isolate.run(() => _validatedId(bytes));
    }
    final invalid = result['invalid'];
    if (invalid is String &&
        const {
          'Invalid font size',
          'Expected a TTF or OTF font',
          'Invalid font table directory',
          'Truncated font table',
        }.contains(invalid) &&
        !result.containsKey('sha256')) {
      throw FormatException(invalid);
    }
    final id = result['sha256'];
    if (id is String &&
        id.length == 64 &&
        _idPattern.hasMatch(id) &&
        !result.containsKey('invalid')) {
      return id;
    }
    throw const FormatException('Invalid font validation response');
  }

  static Future<Uint8List?> _readStored(String path) async {
    final file = await File(path).open();
    try {
      final length = await file.length();
      _checkSize(length);
      var bytes = await file.read(length);
      if (bytes.length < length) {
        var offset = bytes.length;
        if (offset == 0) return null;
        bytes = Uint8List(length)..setRange(0, offset, bytes);
        while (offset < length) {
          final count = await file.readInto(bytes, offset, length);
          if (count == 0) return null;
          offset += count;
        }
      }
      // A growing file must still fit the size that was validated.
      if (await file.readByte() != -1) return null;
      return bytes;
    } finally {
      await file.close();
    }
  }

  Future<String> import(Uint8List source) async {
    _checkSize(source.length);
    // The picker or caller can reuse its buffer while validation is in flight.
    final bytes = Uint8List.fromList(source).asUnmodifiableView();
    final id = await _idOf(bytes);
    await _load(id, bytes);
    final directory = await _directory();
    final destination = File('${directory.path}/$id.font');
    if (!await destination.exists()) {
      final staging = await directory.createTemp('.install-');
      try {
        final staged = await File(
          '${staging.path}/font',
        ).writeAsBytes(bytes, flush: true);
        try {
          await staged.rename(destination.path);
        } on FileSystemException {
          // A concurrent import can already have published this digest.
          if (!await destination.exists()) rethrow;
        }
      } finally {
        await staging.delete(recursive: true);
      }
    }
    return id;
  }

  Future<String> _load(String id, Uint8List bytes) =>
      _loads.putIfAbsent(id, () async {
        final family = 'ImportedFont_$id';
        try {
          await _loadFont(family, bytes);
          return family;
        } catch (_) {
          _loads.remove(id);
          rethrow;
        }
      });

  Future<String?> restore(String id) async {
    if (!_idPattern.hasMatch(id)) return null;
    try {
      final bytes = await _readStored('${(await _directory()).path}/$id.font');
      if (bytes == null || await _idOf(bytes) != id) return null;
      return await _load(id, bytes);
    } catch (_) {
      // Missing fonts after restoring preferences fall back to the theme font.
      return null;
    }
  }
}
