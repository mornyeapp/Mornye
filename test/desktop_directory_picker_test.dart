import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/desktop_folders.dart';

class _Picker extends FilePickerPlatform {
  _Picker(this.result, {this.rejectInitialDirectory = false});

  final String? result;
  final bool rejectInitialDirectory;
  final startingFolders = <String?>[];

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    startingFolders.add(initialDirectory);
    if (rejectInitialDirectory && initialDirectory != null) {
      throw StateError('The shell could not open its starting folder');
    }
    return result;
  }
}

void main() {
  _Picker usePicker(String? result, {bool rejectInitialDirectory = false}) {
    final original = FilePickerPlatform.instance;
    final picker = _Picker(
      result,
      rejectInitialDirectory: rejectInitialDirectory,
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);
    return picker;
  }

  test('returns the picked folder as the same plain path', () async {
    usePicker('/Users/someone/Music/Mornye');
    expect(await pickDesktopDirectoryPath(), '/Users/someone/Music/Mornye');
  });

  test('keeps spaces and non-ASCII names', () async {
    usePicker('/Volumes/Data/Música Nueva');
    expect(await pickDesktopDirectoryPath(), '/Volumes/Data/Música Nueva');
  });

  test('a cancelled picker returns null', () async {
    final picker = usePicker(null);
    expect(await pickDesktopDirectoryPath(initialDirectory: 'Music'), isNull);
    expect(picker.startingFolders, ['Music']);
  });

  test('reopens the picker if the shell rejects its starting folder', () async {
    final picker = usePicker(null, rejectInitialDirectory: true);
    expect(await pickDesktopDirectoryPath(initialDirectory: 'Music'), isNull);
    expect(picker.startingFolders, ['Music', null]);
  });
}
