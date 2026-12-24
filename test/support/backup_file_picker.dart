import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:share_plus/share_plus.dart' show XFile;

/// Serves one JSON backup holding [data], read from memory.
class BackupBytesPicker extends FilePickerPlatform {
  BackupBytesPicker(this.data, {this.readGate});

  final Map<String, Object> data;

  /// Holds the file's read until it completes.
  final Future<void>? readGate;
  int opened = 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final bytes = utf8.encode(
      jsonEncode({'magic': BackupService.magic, 'data': data}),
    );
    opened++;
    return _MemoryFile(Uint8List.fromList(bytes), readGate: readGate);
  }
}

/// A picked file with no local path, as some document providers give.
base class _MemoryFile extends PlatformFile {
  _MemoryFile(this.bytes, {this.readGate});

  final Uint8List bytes;
  final Future<void>? readGate;

  @override
  String get name => 'backup.json';

  @override
  Uri get uri => Uri.parse('memory:backup.json');

  @override
  XFile get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => bytes.length;

  @override
  Future<int?> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async {
    await readGate;
    return bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}
