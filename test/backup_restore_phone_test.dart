import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/backup_restore_page.dart';
import 'package:mornye/services/auto_backup.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews_files.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

const _phone = Size(390, 844);

class _Runner extends AutoBackupRunner {
  _Runner()
    : super(
        settings: () =>
            (enabled: false, frequency: 'daily', folder: '', bookmark: ''),
        writeBackup: (_) => throw UnimplementedError(),
        loadStatus: () async => const AutoBackupStatus(),
        saveStatus: (_) async {},
      );

  @override
  Future<void> check() async {}
}

class _Status extends AutoBackupStatusNotifier {
  @override
  AutoBackupStatus build() => const AutoBackupStatus();
}

class _Extensions extends ExtensionNotifier {
  _Extensions(this.installed);

  final bool installed;

  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      if (installed)
        Extension.fromJson({
          'id': 'example-a',
          'name': 'example-a',
          'display_name': 'Example',
          'version': '1.0.0',
          'enabled': true,
        }),
    ],
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  bool mornye = false,
  bool extensions = false,
  AppSettings settings = const AppSettings(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
      extensionProvider.overrideWith(() => _Extensions(extensions)),
      autoBackupRunnerProvider.overrideWithValue(_Runner()),
      autoBackupStatusProvider.overrideWith(_Status.new),
      autoBackupFolderPickerProvider.overrideWithValue(
        (title, current) async =>
            (folder: '/backups', label: 'Backups', bookmark: ''),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const BackupRestorePage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder _row(String title) => find.text(title, skipOffstage: false);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets('a phone opens on Create and Restore in the accent colour', (
    tester,
  ) async {
    await _pump(tester);
    final primary = AppTheme.light().colorScheme.primary;
    for (final key in ['backup-create', 'backup-restore']) {
      final row = tester.widget<SettingsItem>(find.byKey(ValueKey(key)));
      expect(row.titleColor, primary, reason: key);
      expect(row.iconColor, primary, reason: key);
    }
    final create = tester.getRect(find.byKey(const ValueKey('backup-create')));
    final restore = tester.getRect(
      find.byKey(const ValueKey('backup-restore')),
    );
    // Both on the first screen, before what a backup holds.
    expect(restore.bottom, lessThan(_phone.height / 2));
    expect(
      create.top,
      lessThan(tester.getRect(find.byType(BackupContentsPreview)).top),
    );
    expect(find.text(l10n.backupRestoreHint), findsOneWidget);
  });

  testWidgets('the contents drawing lights the kinds the backup takes', (
    tester,
  ) async {
    await _pump(tester, extensions: true);
    BackupContentsPreview drawing() =>
        tester.widget(find.byType(BackupContentsPreview));
    expect(drawing().history, isTrue);
    expect(drawing().secretsShown, isTrue);
    await tester.tap(find.text(l10n.backupSelectHistory));
    await tester.pumpAndSettle();
    expect(drawing().history, isFalse);
    await tester.tap(find.text(l10n.backupSettingsOnly));
    await tester.pumpAndSettle();
    expect(drawing().settings, isTrue);
    expect(drawing().collections, isFalse);
    expect(drawing().extensions, isFalse);
  });

  testWidgets('credentials show only with extensions to back up', (
    tester,
  ) async {
    await _pump(tester);
    expect(_row(l10n.backupIncludeSecrets), findsNothing);
    expect(
      tester
          .widget<BackupContentsPreview>(find.byType(BackupContentsPreview))
          .secretsShown,
      isFalse,
    );
  });

  testWidgets('credentials follow the Extensions switch once installed', (
    tester,
  ) async {
    await _pump(tester, extensions: true);
    expect(_row(l10n.backupIncludeSecrets), findsOneWidget);
    final extensions = find.widgetWithText(
      SettingsSwitchItem,
      l10n.backupSelectExtensions,
      skipOffstage: false,
    );
    tester.widget<SettingsSwitchItem>(extensions).onChanged!(false);
    await tester.pumpAndSettle();
    expect(_row(l10n.backupIncludeSecrets), findsNothing);
    expect(
      tester
          .widget<BackupContentsPreview>(find.byType(BackupContentsPreview))
          .extensions,
      isFalse,
    );
  });

  testWidgets('automatic backup shows its rows and rhythm once on', (
    tester,
  ) async {
    final container = await _pump(tester);
    BackupRhythmPreview rhythm() =>
        tester.widget(find.byType(BackupRhythmPreview, skipOffstage: false));
    expect(rhythm().on, isFalse);
    for (final title in [
      l10n.backupAutoFolder,
      l10n.backupAutoFrequency,
      l10n.backupAutoStatus,
    ]) {
      expect(_row(title), findsNothing, reason: title);
    }
    final toggle = find.byKey(const ValueKey('backup-auto'));
    await tester.scrollUntilVisible(
      toggle,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    tester.widget<SettingsSwitchItem>(toggle).onChanged!(true);
    await tester.pumpAndSettle();
    expect(rhythm().on, isTrue);
    expect(rhythm().weekly, isFalse);
    expect(rhythm().keep, autoBackupKeep);
    for (final title in [
      l10n.backupAutoFolder,
      l10n.backupAutoFrequency,
      l10n.backupAutoStatus,
    ]) {
      expect(_row(title), findsOneWidget, reason: title);
    }
    container
        .read(settingsProvider.notifier)
        .setAutoBackupFrequency(autoBackupWeekly);
    await tester.pumpAndSettle();
    expect(rhythm().weekly, isTrue);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      '${mornye ? 'Mornye' : 'A tablet'} keeps the page without drawings',
      (tester) async {
        if (!mornye) {
          SharedPreferences.setMockInitialValues({});
        }
        await _pump(tester, mornye: mornye);
        if (!mornye) {
          // A tablet-sized window: the page as it was.
          tester.view.physicalSize = const Size(800, 1280);
          await tester.pumpAndSettle();
        }
        expect(find.byType(BackupContentsPreview), findsNothing);
        expect(find.byType(BackupRhythmPreview), findsNothing);
        expect(_row(l10n.backupExportSectionTitle), findsOneWidget);
        expect(_row(l10n.backupRestoreHint), findsNothing);
        final create = tester.widget<SettingsItem>(
          find.byKey(const ValueKey('backup-create'), skipOffstage: false),
        );
        expect(create.titleColor, isNull);
      },
    );
  }
}
