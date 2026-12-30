import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone queries do without the JSON functions Android 13 lacks', () {
    final functions = RegExp(r'\bjson_(each|tree|group|extract|valid|array)');
    final users = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final line in file.readAsLinesSync())
            if (functions.hasMatch(line)) '${file.path}: ${line.trim()}',
    ];
    // The star sort is offered on computers only.
    expect(users, hasLength(2));
    expect(users, everyElement(contains('NOT IN (SELECT value')));
  });
}
