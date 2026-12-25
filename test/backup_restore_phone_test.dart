import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/backup_restore_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/services/auto_backup.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/settings_part_page.dart';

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
  Size size = _phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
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
        home: mornye
            ? const BackupRestorePage()
            : const SettingsPartPage(SettingsPart.backup),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder _row(String title) => find.text(title, skipOffstage: false);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  for (final (name, size) in [
    ('phone', _phone),
    ('tablet', const Size(800, 1280)),
  ]) {
    testWidgets('a $name opens on Create and Restore in the accent colour', (
      tester,
    ) async {
      await _pump(tester, size: size);
      final primary = AppTheme.light().colorScheme.primary;
      for (final key in ['backup-create', 'backup-restore']) {
        final row = tester.widget<SettingsItem>(find.byKey(ValueKey(key)));
        expect(row.titleColor, primary, reason: key);
        expect(row.iconColor, primary, reason: key);
      }
      final create = tester.getRect(
        find.byKey(const ValueKey('backup-create')),
      );
      final restore = tester.getRect(
        find.byKey(const ValueKey('backup-restore')),
      );
      // Both on the first screen, before what a backup holds.
      expect(restore.bottom, lessThan(size.height / 2));
      final contents = tester.getRect(find.text(l10n.backupContentsTitle));
      expect(create.top, lessThan(contents.top));
      expect(restore.bottom, lessThan(contents.top));
      expect(find.text(l10n.backupRestoreHint), findsOneWidget);
    });
  }

  testWidgets('the switches show the kinds the backup takes', (tester) async {
    // Tall enough to build every row.
    await _pump(tester, extensions: true, size: const Size(390, 2400));
    bool on(String title) => tester
        .widget<SettingsSwitchItem>(
          find.widgetWithText(SettingsSwitchItem, title),
        )
        .value;
    final others = [
      l10n.backupSelectHistory,
      l10n.backupSelectCollections,
      l10n.backupSelectListening,
      l10n.backupSelectLearning,
      l10n.backupSelectExtensions,
    ];
    for (final title in [l10n.backupContentsSettings, ...others]) {
      expect(on(title), isTrue, reason: title);
    }
    await tester.tap(find.text(l10n.backupSelectHistory));
    await tester.pumpAndSettle();
    expect(on(l10n.backupSelectHistory), isFalse);
    await tester.tap(find.text(l10n.backupSettingsOnly));
    await tester.pumpAndSettle();
    expect(on(l10n.backupContentsSettings), isTrue);
    for (final title in others) {
      expect(on(title), isFalse, reason: title);
    }
  });

  testWidgets('credentials show only with extensions to back up', (
    tester,
  ) async {
    await _pump(tester);
    expect(_row(l10n.backupIncludeSecrets), findsNothing);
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
  });

  testWidgets('automatic backup shows its rows once on', (tester) async {
    final container = await _pump(tester);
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
    expect(container.read(settingsProvider).autoBackupEnabled, isTrue);
    for (final title in [
      l10n.backupAutoFolder,
      l10n.backupAutoFrequency,
      l10n.backupAutoStatus,
    ]) {
      expect(_row(title), findsOneWidget, reason: title);
    }
    String frequency() => tester
        .widget<SettingsSegmentedRow>(
          find.widgetWithText(
            SettingsSegmentedRow,
            l10n.backupAutoFrequency,
            skipOffstage: false,
          ),
        )
        .selected;
    expect(frequency(), autoBackupDaily);
    container
        .read(settingsProvider.notifier)
        .setAutoBackupFrequency(autoBackupWeekly);
    await tester.pumpAndSettle();
    expect(frequency(), autoBackupWeekly);
  });

  testWidgets('Mornye keeps the page without drawings', (tester) async {
    await _pump(tester, mornye: true);
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(_row(l10n.backupExportSectionTitle), findsOneWidget);
    expect(_row(l10n.backupRestoreHint), findsNothing);
    final create = tester.widget<SettingsItem>(
      find.byKey(const ValueKey('backup-create'), skipOffstage: false),
    );
    expect(create.titleColor, isNull);
  });
}
