import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android folders on a test host: they are there, and the system calls every
/// file in them absent, as it does for one an app may not see.
final class AndroidStorage extends IOOverrides {
  static const _folders = [
    '/storage/emulated/0/Music',
    '/storage/emulated/0/Android/data/app/files',
    '/data/user/0/app/files',
  ];

  static bool _holds(String path) =>
      _folders.any((folder) => path == folder || path.startsWith('$folder/'));

  @override
  File createFile(String path) =>
      _holds(path) ? _AbsentFile(path) : super.createFile(path);

  @override
  Future<FileSystemEntityType> fseGetType(String path, bool followLinks) =>
      _folders.contains(path)
      ? Future.value(FileSystemEntityType.directory)
      : super.fseGetType(path, followLinks);
}

class _AbsentFile extends Fake implements File {
  _AbsentFile(this.path);

  @override
  final String path;

  @override
  Future<bool> exists() async => false;

  @override
  Future<FileStat> stat() => FileStat.stat(path);

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      throw PathNotFoundException(path, const OSError('No such file', 2));
}

/// Answers the permission checks until the test ends.
void setMediaAccess({required bool granted}) {
  const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (_) async => granted ? 1 : 0);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}
