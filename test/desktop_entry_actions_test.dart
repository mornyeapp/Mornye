@TestOn('!windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/services/app_actions.dart';

const _entry = 'linux/packaging/com.zarz.mornye.desktop';

/// The keys of each group, in order.
Map<String, Map<String, String>> _groups(String text) {
  final groups = <String, Map<String, String>>{};
  var group = '';
  for (final line in text.split('\n')) {
    if (line.startsWith('[')) {
      group = line.substring(1, line.lastIndexOf(']'));
      expect(groups, isNot(contains(group)));
      groups[group] = {};
    } else if (line.contains('=')) {
      final at = line.indexOf('=');
      final key = line.substring(0, at);
      expect(groups[group], isNot(contains(key)), reason: '$group $key');
      groups[group]![key] = line.substring(at + 1);
    }
  }
  return groups;
}

void main() {
  final l10n = AppLocalizationsEn();

  test('the desktop entry offers every action of the app', () {
    final groups = _groups(File(_entry).readAsStringSync());
    expect(
      groups['Desktop Entry']!['Actions'],
      'shuffle;loved;recognize;search;',
    );
    expect(groups, hasLength(AppAction.values.length + 1));
    for (final action in AppAction.values) {
      expect(groups['Desktop Action ${action.name}'], {
        'Name': action.title(l10n),
        'Exec': 'mornye --action=${action.name}',
      });
    }
  });

  test('packaging adds the translated names', () async {
    final arbs =
        Directory('lib/l10n/arb')
            .listSync()
            .map((file) => file.path)
            .where((path) => path.endsWith('.arb'))
            .toList()
          ..sort();
    final result = await Process.run('awk', [
      '-f',
      'linux/packaging/translate_desktop_entry.awk',
      ...arbs,
      _entry,
    ], stdoutEncoding: systemEncoding);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final source = _groups(File(_entry).readAsStringSync());
    final packaged = _groups(result.stdout as String);
    // Only names are added, and only to the actions.
    expect(packaged['Desktop Entry'], source['Desktop Entry']);
    expect(packaged.keys, source.keys);
    for (final MapEntry(key: group, value: keys) in packaged.entries) {
      for (final MapEntry(:key, :value) in keys.entries) {
        if (source[group]!.containsKey(key)) {
          expect(value, source[group]![key]);
        } else {
          expect(key, matches(r'^Name\[[a-z]{2}(_[A-Z]{2})?\]$'));
          expect(value, isNot(source[group]!['Name']));
        }
      }
    }
    final search = packaged['Desktop Action search']!;
    expect(search['Name[de]'], 'Suche');
    expect(search['Name[es]'], 'Buscar');
    expect(search, isNot(contains('Name[en]')));
  });
}
