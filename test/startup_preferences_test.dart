import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/startup_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory directory;
  late File file;
  late int loads;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    directory = Directory.systemTemp.createTempSync('startup_preferences');
    file = File(p.join(directory.path, 'shared_preferences.json'));
    loads = 0;
  });

  tearDown(() => directory.deleteSync(recursive: true));

  // Reads the file the way the Linux and Windows plugins do.
  Future<SharedPreferences> load() async {
    loads++;
    if (file.existsSync()) jsonDecode(file.readAsStringSync());
    return SharedPreferences.getInstance();
  }

  Future<SharedPreferences> start({bool usesJsonFile = true}) =>
      loadStartupPreferences(
        load: load,
        supportDirectory: () async => directory,
        usesJsonFile: usesJsonFile,
      );

  List<File> damagedCopies() => directory
      .listSync()
      .whereType<File>()
      .where((entry) => p.basename(entry.path).contains('.damaged-'))
      .toList();

  test('a readable file is loaded once and left alone', () async {
    file.writeAsStringSync('{"flutter.a":"b"}');

    await start();

    expect(loads, 1);
    expect(file.existsSync(), isTrue);
    expect(damagedCopies(), isEmpty);
  });

  test('a file cut short is kept aside and startup goes on', () async {
    const content = '{"flutter.a":"b","flutter.settings":"{';
    file.writeAsStringSync(content);

    await start();

    expect(loads, 2);
    expect(file.existsSync(), isFalse);
    expect(damagedCopies().single.readAsStringSync(), content);
  });

  test('a file that is not UTF-8 is kept aside', () async {
    file.writeAsBytesSync([0x7b, 0xff, 0xfe]);

    await start();

    expect(file.existsSync(), isFalse);
    expect(damagedCopies(), hasLength(1));
  });

  test('a file that cannot be opened keeps its place', () async {
    file.writeAsStringSync('{}');

    await expectLater(
      loadStartupPreferences(
        load: () async => throw const FileSystemException(
          'Cannot open file',
          'shared_preferences.json',
          OSError('Permission denied', 13),
        ),
        supportDirectory: () async => directory,
        usesJsonFile: true,
      ),
      throwsA(isA<FileSystemException>()),
    );

    expect(file.existsSync(), isTrue);
    expect(damagedCopies(), isEmpty);
  });

  test('a plugin failure cannot move a valid settings file', () async {
    const content = '{"flutter.a":"keep"}';
    file.writeAsStringSync(content);

    for (final failure in const [
      FormatException('Invalid plugin response'),
      FileSystemException('Transient read failure'),
    ]) {
      await expectLater(
        loadStartupPreferences(
          load: () async => throw failure,
          supportDirectory: () async => directory,
          usesJsonFile: true,
        ),
        throwsA(same(failure)),
      );
      expect(file.readAsStringSync(), content);
      expect(damagedCopies(), isEmpty);
    }
  });

  test('platforms without a preferences file report the error', () async {
    file.writeAsStringSync('{');

    await expectLater(
      start(usesJsonFile: false),
      throwsA(isA<FormatException>()),
    );

    expect(file.existsSync(), isTrue);
  });
}
