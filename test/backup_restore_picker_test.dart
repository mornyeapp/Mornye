import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/backup_restore_page.dart';
import 'package:mornye/services/auto_backup.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/widgets/app_checkbox.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _BackupFilePicker extends FilePickerPlatform {
  bool opened = false;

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
    opened = true;
    // A custom JSON/SFLB filter becomes JSON-only on Android because SFLB
    // has no system MIME mapping.
    expect(type, FileType.any);
    expect(allowedExtensions, isNull);
    return null;
  }
}

/// Serves one JSON backup holding [data], read from memory.
class _BackupBytesPicker extends FilePickerPlatform {
  _BackupBytesPicker(this.data, {this.readGate});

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

class _Settings extends FixedSettingsNotifier {
  @override
  Future<void> restoreFromBackup(Map<String, dynamic> json) async {}
}

class _FailingHistory extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();

  @override
  Future<void> restoreFromBackupOperation(Future<void> Function() restore) =>
      Future.error(StateError('history write failed'));
}

class _Radio extends RadioNotifier {
  _Radio(this.restored);

  final List<String> restored;

  @override
  RadioState build() => RadioState(isLoaded: true);

  @override
  Future<void> restoreFromBackup(Map<String, dynamic> json) async =>
      restored.add('radio');
}

class _Podcasts extends PodcastsNotifier {
  _Podcasts(this.restored);

  final List<String> restored;

  @override
  PodcastsState build() => const PodcastsState(isLoaded: true);

  @override
  Future<int> restoreFromBackup(Object? json) async {
    restored.add('podcasts');
    return 2;
  }
}

class _Audiobooks extends AudiobooksNotifier {
  _Audiobooks(this.restored);

  final List<String> restored;

  @override
  AudiobooksState build() => AudiobooksState(isLoaded: true);

  @override
  Future<void> restoreFromBackup(Object json) async =>
      restored.add('audiobooks');
}

Map<String, Object> _historyEntry(String path) => {
  'id': 'song',
  'trackName': 'Song',
  'artistName': 'Artist',
  'albumName': 'Album',
  'filePath': path,
  'downloadedAt': '2026-01-02',
  'service': 'example',
};

Finder _category(String name) => find.descendant(
  of: find.byKey(ValueKey('backup-restore-$name')),
  matching: find.byType(AppCheckboxListTile),
);

bool _isOn(WidgetTester tester, String name) =>
    tester.widget<AppCheckboxListTile>(_category(name)).value;

Future<void> _toggle(WidgetTester tester, String name) async {
  await tester.tap(_category(name));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'settings-only preset and empty selection update export controls',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: BackupRestorePage(),
          ),
        ),
      );
      await tester.tap(find.text('Settings only'));
      await tester.pumpAndSettle();
      final switches = tester
          .widgetList<SettingsSwitchItem>(find.byType(SettingsSwitchItem))
          .toList();
      // Settings, history, collections, listening, learning, extensions,
      // secrets.
      expect(switches.map((item) => item.value), [
        true,
        false,
        false,
        false,
        false,
        false,
        false,
      ]);
      expect(switches.last.onChanged, isNull);
      // The greyed credentials switch names the switch it depends on.
      expect(
        switches.last.subtitle,
        endsWith('\n\nUsed only while Extensions and their settings is on.'),
      );
      switches.first.onChanged!(false);
      await tester.pumpAndSettle();
      final export = tester
          .widgetList<SettingsItem>(find.byType(SettingsItem))
          .firstWhere((item) => item.icon == Icons.ios_share);
      expect(export.onTap, isNull);
      expect(
        export.subtitle,
        'Select at least one category to create a backup.',
      );
      // Greyed like every other row that cannot be used.
      expect(
        tester
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.byKey(const ValueKey('backup-create')),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity,
        0.5,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('restore does not exclude backups with an unknown MIME type', (
    tester,
  ) async {
    final original = FilePickerPlatform.instance;
    final picker = _BackupFilePicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupRestorePage(),
        ),
      ),
    );
    final restore = find.text('Choose backup file');
    await tester.scrollUntilVisible(restore, 300);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(picker.opened, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a restore that fails after settings says it stopped part way', (
    tester,
  ) async {
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _BackupBytesPicker({
      'settings': const AppSettings().toJson(),
      'history': <Object>[],
    });
    addTearDown(() => FilePickerPlatform.instance = original);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_FailingHistory.new),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupRestorePage(),
        ),
      ),
    );
    final restore = find.text('Choose backup file');
    await tester.scrollUntilVisible(restore, 300);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge with current history'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Restore stopped part way.'), findsOneWidget);
    expect(find.text('Failed to restore backup'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shows, audiobook folders and stations are counted and restored',
    (tester) async {
      final original = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _BackupBytesPicker({
        'radio': {
          'favorites': [
            {'id': 'radio:custom:1'},
          ],
        },
        'podcasts': {
          'shows': [
            {'id': 'show-1'},
            {'id': 'show-2'},
          ],
        },
        'audiobooks': {
          'folders': [
            {'id': 'folder-1'},
          ],
        },
      });
      addTearDown(() => FilePickerPlatform.instance = original);
      final restored = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            radioProvider.overrideWith(() => _Radio(restored)),
            podcastsProvider.overrideWith(() => _Podcasts(restored)),
            audiobooksProvider.overrideWith(() => _Audiobooks(restored)),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: BackupRestorePage(),
          ),
        ),
      );
      expect(find.text('Podcasts, audiobooks and live radio'), findsOneWidget);
      final restore = find.text('Choose backup file');
      await tester.scrollUntilVisible(restore, 300);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(find.text('2 followed shows'), findsOneWidget);
      expect(find.text('1 audiobook folder'), findsOneWidget);
      expect(find.text('1 favorite station'), findsOneWidget);
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(restored, ['radio', 'podcasts', 'audiobooks']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('only the categories left on are restored', (tester) async {
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _BackupBytesPicker({
      'history': [_historyEntry('/music/song.flac')],
      'podcasts': {
        'shows': [
          {'id': 'show-1'},
        ],
      },
    });
    addTearDown(() => FilePickerPlatform.instance = original);
    final restored = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadHistoryProvider.overrideWith(
            () => _RecordingHistory(restored),
          ),
          podcastsProvider.overrideWith(() => _Podcasts(restored)),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupRestorePage(),
        ),
      ),
    );
    final restore = find.text('Choose backup file');
    await tester.scrollUntilVisible(restore, 300);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(_isOn(tester, 'history'), isTrue);
    expect(_isOn(tester, 'listening'), isTrue);
    // The backup holds no settings, so there is nothing to choose.
    expect(find.byKey(const ValueKey('backup-restore-settings')), findsNothing);
    expect(find.textContaining('another kind of device'), findsNothing);

    await _toggle(tester, 'history');
    await _toggle(tester, 'listening');
    // With everything off there is nothing to restore.
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Restore this backup?'), findsOneWidget);

    await _toggle(tester, 'listening');
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    // Without the downloads there is no merge or replace question.
    expect(find.text('Restore download history'), findsNothing);
    expect(restored, ['podcasts']);
    expect(tester.takeException(), isNull);
  });

  testWidgets("another system's downloads are left out unless turned on", (
    tester,
  ) async {
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _BackupBytesPicker({
      'history': [
        _historyEntry(
          Platform.isWindows ? '/home/me/Song.flac' : r'C:\Musica\Song.flac',
        ),
      ],
      'podcasts': {
        'shows': [
          {'id': 'show-1'},
        ],
      },
    });
    addTearDown(() => FilePickerPlatform.instance = original);
    final restored = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadHistoryProvider.overrideWith(
            () => _RecordingHistory(restored),
          ),
          podcastsProvider.overrideWith(() => _Podcasts(restored)),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupRestorePage(),
        ),
      ),
    );
    Future<void> openDialog() async {
      final restore = find.text('Choose backup file');
      await tester.scrollUntilVisible(restore, 300);
      await tester.tap(restore);
      await tester.pumpAndSettle();
    }

    await openDialog();
    expect(_isOn(tester, 'history'), isFalse);
    expect(find.textContaining('another kind of device'), findsOneWidget);
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(restored, ['podcasts']);

    restored.clear();
    await openDialog();
    await _toggle(tester, 'history');
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge with current history'));
    await tester.pumpAndSettle();
    expect(restored, ['history', 'podcasts']);
    expect(tester.takeException(), isNull);
  });

  test('a backup is foreign when most of its downloads are', () async {
    final foreign = Platform.isWindows
        ? '/home/me/Song.flac'
        : r'C:\Musica\Song.flac';
    const local = '/music/Song.flac';
    const document = 'content://documents/song';
    Future<bool> check(List<String> paths) =>
        BackupService.isHistoryFromAnotherSystem(
          BackupService.parse(
            jsonEncode({
              'magic': BackupService.magic,
              'data': {
                'history': [for (final path in paths) _historyEntry(path)],
              },
            }),
          )!,
        );
    expect(await check([foreign]), isTrue);
    expect(await check([foreign, foreign, local]), isTrue);
    expect(await check([foreign, local]), isFalse);
    expect(await check([local]), isFalse);
    // A phone's documents are matched to local files on a computer.
    expect(await check([document]), isFalse);
    expect(await check([]), isFalse);
  });

  testWidgets('a backup with nothing in it says so instead of restoring', (
    tester,
  ) async {
    final original = FilePickerPlatform.instance;
    // Extensions only, made while none were installed.
    FilePickerPlatform.instance = _BackupBytesPicker({
      'extensions': {'items': <Object>[]},
    });
    addTearDown(() => FilePickerPlatform.instance = original);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupRestorePage(),
        ),
      ),
    );
    final restore = find.text('Choose backup file');
    await tester.scrollUntilVisible(restore, 300);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(find.text('This backup has nothing to restore.'), findsOneWidget);
    expect(find.text('Restore'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reading a chosen backup shows the spinner and blocks a repeat', (
    tester,
  ) async {
    final original = FilePickerPlatform.instance;
    final read = Completer<void>();
    final picker = _BackupBytesPicker({
      'settings': const AppSettings().toJson(),
    }, readGate: read.future);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(_Settings.new)],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupRestorePage(),
        ),
      ),
    );
    final restore = find.text('Choose backup file');
    await tester.scrollUntilVisible(restore, 300);
    await tester.tap(restore);
    await tester.pump();
    await tester.pump();
    expect(picker.opened, 1);
    final row = find.ancestor(of: restore, matching: find.byType(SettingsItem));
    expect(
      find.descendant(of: row, matching: find.byType(AppLoadingIndicator)),
      findsOneWidget,
    );
    await tester.tap(restore);
    await tester.pump();
    expect(picker.opened, 1);

    read.complete();
    await tester.pumpAndSettle();
    expect(find.text('Restore'), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byType(AppLoadingIndicator)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a backup with downloads asks to merge, the default, or replace',
    (tester) async {
      final original = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _BackupBytesPicker({'history': <Object>[]});
      addTearDown(() => FilePickerPlatform.instance = original);
      final restores = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadHistoryProvider.overrideWith(
              () => _RecordingHistory(restores),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: BackupRestorePage(),
          ),
        ),
      );
      Future<void> openSheet() async {
        final restore = find.text('Choose backup file');
        await tester.scrollUntilVisible(restore, 300);
        await tester.tap(restore);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
      }

      await openSheet();
      expect(find.text('Restore download history'), findsOneWidget);
      final merge = find.byKey(const ValueKey('backup-history-merge'));
      final replace = find.byKey(const ValueKey('backup-history-replace'));
      expect(
        tester.getTopLeft(merge).dy,
        lessThan(tester.getTopLeft(replace).dy),
      );
      expect(
        tester
            .widget<SettingsChoiceMark>(
              find.descendant(
                of: merge,
                matching: find.byType(SettingsChoiceMark),
              ),
            )
            .selected,
        isTrue,
      );
      // Dismissing the question cancels the restore.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Restore download history'), findsNothing);
      expect(restores, isEmpty);

      await openSheet();
      await tester.tap(find.text('Replace current history'));
      await tester.pumpAndSettle();
      expect(restores, ['history']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('turning on automatic backup asks for a folder and shows it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final runner = _CountingRunner();
    final asked = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          autoBackupRunnerProvider.overrideWithValue(runner),
          autoBackupStatusProvider.overrideWith(
            () => _FixedAutoBackupStatus(
              AutoBackupStatus(lastSuccess: DateTime(2026, 12, 8, 9, 30)),
            ),
          ),
          autoBackupFolderPickerProvider.overrideWithValue((
            title,
            current,
          ) async {
            asked.add(title);
            return (folder: '/backups', label: 'Backups', bookmark: '');
          }),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupRestorePage(),
        ),
      ),
    );
    final toggle = find.byKey(const ValueKey('backup-auto'));
    await tester.scrollUntilVisible(toggle, 300);
    expect(find.text('Backup folder'), findsNothing);
    tester.widget<SettingsSwitchItem>(toggle).onChanged!(true);
    await tester.pumpAndSettle();
    expect(asked, ['Backup folder']);
    expect(tester.widget<SettingsSwitchItem>(toggle).value, isTrue);
    final status = find.byKey(const ValueKey('backup-auto-status'));
    await tester.scrollUntilVisible(status, 300);
    expect(find.text('Backups'), findsOneWidget);
    expect(find.text('Daily'), findsWidgets);
    expect(find.text('Weekly'), findsWidgets);
    // The time's space before AM is a narrow no-break space in newer CLDR.
    expect(
      tester.widget<SettingsItem>(status).subtitle,
      matches(RegExp(r'^Dec 8, 2026 9:30\sAM$')),
    );
    expect(runner.checks, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lost backup folder says so with the last good backup', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              const AppSettings(
                autoBackupEnabled: true,
                autoBackupFolder: '/backups',
              ),
            ),
          ),
          autoBackupRunnerProvider.overrideWithValue(_CountingRunner()),
          autoBackupStatusProvider.overrideWith(
            () => _FixedAutoBackupStatus(
              AutoBackupStatus(
                lastSuccess: DateTime(2026, 12, 1, 8),
                lastAttempt: DateTime(2026, 12, 9, 8),
                error: AutoBackupStatus.folderUnavailable,
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupRestorePage(),
        ),
      ),
    );
    final status = find.byKey(const ValueKey('backup-auto-status'));
    await tester.scrollUntilVisible(status, 300);
    expect(
      tester.widget<SettingsItem>(status).subtitle,
      matches(
        RegExp(
          r'^Last try failed: the backup folder could not be reached\. '
          r'Choose it again\.\nPrevious backup: Dec 1, 2026 8:00\sAM$',
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}

class _RecordingHistory extends DownloadHistoryNotifier {
  _RecordingHistory(this.restores);

  final List<String> restores;

  @override
  DownloadHistoryState build() => DownloadHistoryState();

  @override
  Future<void> restoreFromBackupOperation(
    Future<void> Function() restore,
  ) async => restores.add('history');
}

/// Counts checks instead of saving backups.
class _CountingRunner extends AutoBackupRunner {
  _CountingRunner()
    : super(
        settings: () =>
            (enabled: false, frequency: 'daily', folder: '', bookmark: ''),
        writeBackup: (_) => throw UnimplementedError(),
        loadStatus: () async => const AutoBackupStatus(),
        saveStatus: (_) async {},
      );

  int checks = 0;

  @override
  Future<void> check() async => checks++;
}

class _FixedAutoBackupStatus extends AutoBackupStatusNotifier {
  _FixedAutoBackupStatus(this.initial);

  final AutoBackupStatus initial;

  @override
  AutoBackupStatus build() => initial;
}
