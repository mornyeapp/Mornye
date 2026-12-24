import 'dart:async';
import 'dart:io';

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/backup_restore_flow.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/file_export.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/auto_backup.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart' show isContentUri;
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_files.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';

/// A folder chosen for automatic backups: a path or storage tree, the name
/// it is shown by, and on iOS its access bookmark.
typedef AutoBackupPickedFolder = ({
  String folder,
  String label,
  String bookmark,
});

/// Asks for the automatic backup folder: a path on a computer, a storage
/// tree on Android, a Files folder with a kept grant on iOS. Null when the
/// person cancels.
final autoBackupFolderPickerProvider =
    Provider<
      Future<AutoBackupPickedFolder?> Function(String title, String current)
    >(
      (ref) => (title, current) async {
        if (isDesktopPlatform) {
          final path = await pickDesktopDirectoryPath(
            dialogTitle: title,
            initialDirectory: await resolveDesktopPickerInitialDirectory(
              isContentUri(current) ? null : current,
            ),
          );
          if (path == null || path.isEmpty) return null;
          return (folder: path, label: path, bookmark: '');
        }
        if (Platform.isIOS) {
          final picked = await PlatformBridge.pickIosDirectory();
          if (picked == null) return null;
          return (
            folder: picked.path,
            label: picked.path
                .split('/')
                .lastWhere(
                  (part) => part.isNotEmpty,
                  orElse: () => picked.path,
                ),
            bookmark: picked.bookmark,
          );
        }
        final result = await PlatformBridge.pickSafTree();
        final tree = result?['tree_uri'] as String? ?? '';
        if (tree.isEmpty) return null;
        final name = result?['display_name'] as String? ?? '';
        return (folder: tree, label: name.isEmpty ? tree : name, bookmark: '');
      },
    );

class BackupRestorePage extends ConsumerStatefulWidget {
  const BackupRestorePage({super.key});

  @override
  ConsumerState<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends ConsumerState<BackupRestorePage> {
  static final _log = AppLogger('BackupRestorePage');

  bool _isExporting = false;
  bool _isImporting = false;
  bool _includeSecrets = false;
  bool _includeSettings = true;
  bool _includeHistory = true;
  bool _includeCollections = true;
  bool _includeExtensions = true;
  bool _includeListening = true;
  bool _includeLearning = true;

  bool get _isBusy => _isExporting || _isImporting;
  bool get _hasSelection =>
      _includeSettings ||
      _includeHistory ||
      _includeCollections ||
      _includeExtensions ||
      _includeListening ||
      _includeLearning;

  Future<void> _createBackup() async {
    if (_isBusy || !_hasSelection) return;
    setState(() => _isExporting = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await writeAppBackup(
        ref.read,
        BackupSelection(
          settings: _includeSettings,
          history: _includeHistory,
          collections: _includeCollections,
          extensions: _includeExtensions,
          secrets: _includeSecrets,
          listening: _includeListening,
          learning: _includeLearning,
        ),
      );

      if (!mounted) return;
      final exported = await exportGeneratedFile(file, l10n.backupTitle);
      if (mounted && exported) {
        messenger.showSnackBar(SnackBar(content: Text(l10n.backupCreated)));
      }
    } catch (e, stack) {
      _log.e('Failed to create backup: $e', e, stack);
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.backupCreateFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _restoreBackup() async {
    if (_isBusy) return;
    await pickAndRestoreBackup(
      context,
      ref,
      onBusy: (busy) {
        if (mounted) setState(() => _isImporting = busy);
      },
    );
  }

  /// Asks for the automatic backup folder; true once one is saved.
  Future<bool> _pickAutoBackupFolder() async {
    final l10n = context.l10n;
    AutoBackupPickedFolder? picked;
    try {
      picked = await ref.read(autoBackupFolderPickerProvider)(
        l10n.backupAutoFolder,
        ref.read(settingsProvider).autoBackupFolder,
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(
            l10n.snackbarFolderPickerFailed(context.friendlyError(error)),
          ),
        );
      }
      return false;
    }
    if (picked == null || !mounted) return false;
    ref
        .read(settingsProvider.notifier)
        .setAutoBackupFolder(
          picked.folder,
          label: picked.label,
          bookmark: picked.bookmark,
        );
    _checkAutoBackup();
    return true;
  }

  /// Turning on without a folder asks for one first.
  Future<void> _setAutoBackup(bool enabled) async {
    if (enabled &&
        ref.read(settingsProvider).autoBackupFolder.isEmpty &&
        !await _pickAutoBackupFolder()) {
      return;
    }
    if (!mounted) return;
    ref.read(settingsProvider.notifier).setAutoBackupEnabled(enabled);
    _checkAutoBackup();
  }

  /// A backup newly due after a change is saved right away.
  void _checkAutoBackup() =>
      unawaited(ref.read(autoBackupRunnerProvider).check());

  String _autoBackupStatusText(AutoBackupStatus status) {
    final l10n = context.l10n;
    if (status.running) return l10n.backupAutoRunning;
    final format = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).add_jm();
    final last = status.lastSuccess == null
        ? null
        : format.format(status.lastSuccess!);
    final error = switch (status.error) {
      null => null,
      AutoBackupStatus.folderUnavailable => l10n.backupAutoFolderUnavailable,
      final reason => l10n.backupAutoFailed(context.friendlyError(reason)),
    };
    if (error == null) return last ?? l10n.backupAutoNever;
    return last == null
        ? error
        : '$error\n${l10n.backupAutoPreviousSuccess(last)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = ref.watch(settingsProvider);
    final autoBackup = ref.watch(autoBackupStatusProvider);
    final phone = materialPhoneLayout(context);

    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: l10n.backupTitle),
            if (phone)
              ..._phoneSlivers(settings, autoBackup)
            else ...[
              ...settingsSectionSlivers(
                title: l10n.backupExportSectionTitle,
                children: [
                  _settingsOnlyRow(),
                  ..._includeRows(),
                  _secretsRow(),
                  _createRow(),
                ],
              ),
              ...settingsSectionSlivers(
                title: l10n.backupImportSectionTitle,
                children: [_restoreRow()],
              ),
              ...settingsSectionSlivers(
                title: l10n.backupAutoSectionTitle,
                children: [
                  _autoBackupRow(settings),
                  if (settings.autoBackupEnabled) ...[
                    _autoFolderRow(settings),
                    _autoFrequencyRow(settings),
                    _autoStatusRow(autoBackup),
                  ],
                ],
              ),
            ],
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// A phone's page: the two actions first, then what a backup takes and
  /// the automatic backups, each with a drawing of its choice.
  List<Widget> _phoneSlivers(AppSettings settings, AutoBackupStatus status) {
    final l10n = context.l10n;
    final hasExtensions = ref.watch(
      extensionProvider.select((state) => state.extensions.isNotEmpty),
    );
    final primary = Theme.of(context).colorScheme.primary;
    return [
      SliverToBoxAdapter(
        child: SettingsGroup(
          connected: true,
          children: [
            _createRow(accent: primary),
            _restoreRow(accent: primary, subtitle: l10n.backupRestoreHint),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.backupContentsTitle),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: BackupContentsPreview.height,
              child: BackupContentsPreview(
                settings: _includeSettings,
                history: _includeHistory,
                collections: _includeCollections,
                listening: _includeListening,
                learning: _includeLearning,
                extensions: _includeExtensions,
                secrets: _includeSecrets,
                secretsShown: hasExtensions,
              ),
            ),
            _settingsOnlyRow(),
            ..._includeRows(),
            // Credentials belong to extensions: shown while there are some
            // and the backup takes them.
            SettingsReveal(
              visible: hasExtensions && _includeExtensions,
              label: l10n.backupIncludeSecrets,
              child: _secretsRow(compact: true),
            ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.backupAutoSectionTitle),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: BackupRhythmPreview.height,
              child: BackupRhythmPreview(
                on: settings.autoBackupEnabled,
                weekly: settings.autoBackupFrequency == autoBackupWeekly,
                keep: autoBackupKeep,
              ),
            ),
            _autoBackupRow(settings),
            SettingsReveal(
              visible: settings.autoBackupEnabled,
              label: l10n.backupAutoFolder,
              child: _autoFolderRow(settings),
            ),
            SettingsReveal(
              visible: settings.autoBackupEnabled,
              label: l10n.backupAutoFrequency,
              child: _autoFrequencyRow(settings),
            ),
            SettingsReveal(
              visible: settings.autoBackupEnabled,
              label: l10n.backupAutoStatus,
              child: _autoStatusRow(status),
            ),
          ],
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
    ];
  }

  Widget _settingsOnlyRow() => SettingsItem(
    icon: Icons.settings_outlined,
    title: context.l10n.backupSettingsOnly,
    onTap: _isBusy
        ? null
        : () => setState(() {
            _includeSettings = true;
            _includeHistory = false;
            _includeCollections = false;
            _includeExtensions = false;
            _includeListening = false;
            _includeLearning = false;
            _includeSecrets = false;
          }),
  );

  List<Widget> _includeRows() {
    final l10n = context.l10n;
    return [
      SettingsSwitchItem(
        icon: Icons.settings_outlined,
        title: l10n.backupContentsSettings,
        subtitle: l10n.backupIncludesProfile,
        value: _includeSettings,
        onChanged: _isBusy
            ? null
            : (value) => setState(() => _includeSettings = value),
      ),
      SettingsSwitchItem(
        icon: Icons.history,
        title: l10n.backupSelectHistory,
        value: _includeHistory,
        onChanged: _isBusy
            ? null
            : (value) => setState(() => _includeHistory = value),
      ),
      SettingsSwitchItem(
        icon: Icons.library_music_outlined,
        title: l10n.backupSelectCollections,
        subtitle: l10n.backupSelectCollectionsDescription,
        value: _includeCollections,
        onChanged: _isBusy
            ? null
            : (value) => setState(() => _includeCollections = value),
      ),
      SettingsSwitchItem(
        icon: Icons.podcasts,
        title: l10n.backupSelectListening,
        subtitle: l10n.backupSelectListeningDescription,
        value: _includeListening,
        onChanged: _isBusy
            ? null
            : (value) => setState(() => _includeListening = value),
      ),
      SettingsSwitchItem(
        icon: Icons.auto_awesome_outlined,
        title: l10n.backupSelectLearning,
        subtitle: l10n.backupSelectLearningDescription,
        value: _includeLearning,
        onChanged: _isBusy
            ? null
            : (value) => setState(() => _includeLearning = value),
      ),
      SettingsSwitchItem(
        icon: Icons.extension_outlined,
        title: l10n.backupSelectExtensions,
        value: _includeExtensions,
        onChanged: _isBusy
            ? null
            : (value) => setState(() {
                _includeExtensions = value;
                if (!value) _includeSecrets = false;
              }),
      ),
    ];
  }

  /// [compact] leaves out the note on extensions, for a row that is only
  /// shown while extensions are in the backup.
  Widget _secretsRow({bool compact = false}) {
    final l10n = context.l10n;
    return SettingsSwitchItem(
      icon: Icons.vpn_key_outlined,
      title: l10n.backupIncludeSecrets,
      // Greyed with extensions left out; the subtitle says why.
      subtitle: _includeExtensions || compact
          ? l10n.backupIncludeSecretsDescription
          : '${l10n.backupIncludeSecretsDescription}\n\n'
                '${l10n.backupIncludeSecretsNeedsExtensions(l10n.backupSelectExtensions)}',
      value: _includeSecrets,
      onChanged: _isBusy || !_includeExtensions
          ? null
          : (value) => setState(() => _includeSecrets = value),
    );
  }

  /// [accent] colours the icon and title, for the page's main actions.
  Widget _createRow({Color? accent}) {
    final l10n = context.l10n;
    // Greyed with nothing selected; the subtitle says why.
    return SettingsDimmed(
      enabled: _hasSelection,
      child: SettingsItem(
        key: const ValueKey('backup-create'),
        icon: Icons.ios_share,
        iconColor: accent,
        title: l10n.backupExportButton,
        titleColor: accent,
        subtitle: _hasSelection
            ? l10n.backupSelectedExportDescription
            : l10n.backupSelectAtLeastOne,
        onTap: _isBusy || !_hasSelection ? null : _createBackup,
        trailing: _isExporting
            ? const AppLoadingIndicator(size: 20, strokeWidth: 2)
            : accent != null
            ? const SizedBox.shrink()
            : null,
        showDivider: false,
      ),
    );
  }

  Widget _restoreRow({Color? accent, String? subtitle}) => SettingsItem(
    key: const ValueKey('backup-restore'),
    icon: Icons.settings_backup_restore,
    iconColor: accent,
    title: context.l10n.backupImportButton,
    titleColor: accent,
    subtitle: subtitle ?? context.l10n.backupImportSectionDescription,
    onTap: _isBusy ? null : _restoreBackup,
    trailing: _isImporting
        ? const AppLoadingIndicator(size: 20, strokeWidth: 2)
        : accent != null
        ? const SizedBox.shrink()
        : null,
    showDivider: false,
  );

  Widget _autoBackupRow(AppSettings settings) => SettingsSwitchItem(
    key: const ValueKey('backup-auto'),
    icon: Icons.schedule,
    title: context.l10n.backupAuto,
    subtitle: context.l10n.backupAutoDescription,
    value: settings.autoBackupEnabled,
    onChanged: _setAutoBackup,
    showDivider: settings.autoBackupEnabled,
  );

  Widget _autoFolderRow(AppSettings settings) => SettingsItem(
    icon: Icons.folder_outlined,
    title: context.l10n.backupAutoFolder,
    subtitle: settings.autoBackupFolderLabel.isNotEmpty
        ? settings.autoBackupFolderLabel
        : settings.autoBackupFolder.isNotEmpty
        ? settings.autoBackupFolder
        : context.l10n.backupAutoFolderNotChosen,
    onTap: _pickAutoBackupFolder,
  );

  Widget _autoFrequencyRow(AppSettings settings) => SettingsSegmentedRow(
    icon: Icons.update,
    title: context.l10n.backupAutoFrequency,
    description: context.l10n.backupAutoFrequencyDescription,
    labels: {
      autoBackupDaily: context.l10n.backupAutoDaily,
      autoBackupWeekly: context.l10n.backupAutoWeekly,
    },
    selected: settings.autoBackupFrequency,
    onChanged: (frequency) {
      ref.read(settingsProvider.notifier).setAutoBackupFrequency(frequency);
      _checkAutoBackup();
    },
    showDivider: true,
  );

  Widget _autoStatusRow(AutoBackupStatus status) => SettingsItem(
    key: const ValueKey('backup-auto-status'),
    icon: status.error == null ? Icons.history : Icons.error_outline,
    title: context.l10n.backupAutoStatus,
    subtitle: _autoBackupStatusText(status),
    trailing: status.running
        ? const AppLoadingIndicator(size: 20, strokeWidth: 2)
        : null,
    showDivider: false,
  );
}
