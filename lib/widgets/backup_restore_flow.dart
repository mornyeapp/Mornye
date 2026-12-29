import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/learning_backup.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';

final _log = AppLogger('BackupRestore');

/// Lets the person pick a backup file, shows what is in it and restores it.
/// Returns whether all of it was restored; messages come up as snack bars.
///
/// [onBusy] follows the reading and the restoring. With [firstSetup] nothing
/// is on the device yet: it asks no merge question and says nothing at the
/// end, which setup does itself.
Future<bool> pickAndRestoreBackup(
  BuildContext context,
  WidgetRef ref, {
  required ValueChanged<bool> onBusy,
  bool firstSetup = false,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);

  BackupBundle? bundle;
  try {
    // Android resolves custom extensions to MIME types. It recognizes JSON
    // but not SFLB, so mixing them hides our own backups. Validate contents
    // with BackupService after selection instead of filtering by extension.
    final picked = await FilePicker.pickFile(type: FileType.any);
    if (picked == null || !context.mounted) return false;
    // A large archive takes a while to read: show the row's spinner.
    onBusy(true);
    final path = picked.path;
    bundle = path != null
        ? await BackupService.parseFile(path)
        : BackupService.parse(utf8.decode(await picked.readAsBytes()));
  } catch (e) {
    _log.e('Failed to read backup file: $e');
    messenger.showSnackBar(SnackBar(content: Text(l10n.backupInvalidFile)));
    return false;
  } finally {
    onBusy(false);
  }

  if (bundle == null) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.backupInvalidFile)));
    return false;
  }

  // For example a backup of extensions made while none were installed.
  if (!bundle.hasSettings &&
      bundle.profile == null &&
      !bundle.hasHistory &&
      !bundle.hasCollections &&
      !bundle.hasExtensions &&
      !bundle.hasListening &&
      !bundle.hasLearning) {
    await bundle.cleanup();
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.backupNothingToRestore)),
    );
    return false;
  }

  if (!context.mounted) {
    await bundle.cleanup();
    return false;
  }
  // A backup with downloads asks how to treat the current ones.
  final historyMode = bundle.hasHistory && !firstSetup
      ? await _confirmWithHistoryMode(context, bundle)
      : await _confirmRestore(context, bundle, firstSetup: firstSetup)
      ? HistoryRestoreMode.merge
      : null;
  if (historyMode == null || !context.mounted) {
    await bundle.cleanup();
    return false;
  }

  onBusy(true);
  // A failure after this turns true leaves part of the backup applied.
  var replacedAny = false;
  try {
    if (bundle.profile != null) {
      await ref
          .read(userProfileProvider.notifier)
          .restoreFromBackup(bundle.profile!);
      replacedAny = true;
    }
    if (bundle.hasSettings) {
      await ref
          .read(settingsProvider.notifier)
          .restoreFromBackup(bundle.settings!);
      replacedAny = true;
    }
    if (bundle.hasHistory) {
      await ref
          .read(downloadHistoryProvider.notifier)
          .restoreFromBackupOperation(
            () => BackupService.restoreHistory(bundle!, mode: historyMode),
          );
      replacedAny = true;
    }
    if (bundle.hasCollections) {
      await ref
          .read(libraryCollectionsProvider.notifier)
          .restoreFromBackup(
            bundle.collections,
            coverImages: bundle.playlistCovers,
          );
      replacedAny = true;
    }
    await restoreChoicesBackup(ref.read, bundle);
    if (await restoreListeningBackup(ref.read, bundle)) replacedAny = true;
    if (bundle.learningPath case final path?) {
      await restoreLearningBackup(path);
      replacedAny = true;
    }

    ExtensionRestoreResult? extResult;
    if (bundle.hasExtensions) {
      extResult = await ref
          .read(extensionProvider.notifier)
          .restoreFromBackup(bundle.extensions);
    }

    final failedExtensions = extResult?.failed ?? 0;
    final message = [
      if (!firstSetup) ...[l10n.backupRestored, l10n.backupRestoreRestartHint],
      if (failedExtensions > 0)
        l10n.backupExtensionsRestoreFailed(failedExtensions),
    ];
    if (message.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(message.join('\n')),
          duration: const Duration(seconds: 6),
        ),
      );
    }
    return true;
  } catch (e, stack) {
    _log.e('Failed to restore backup: $e', e, stack);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          replacedAny
              ? l10n.backupRestorePartlyFailed
              : l10n.backupRestoreFailed,
        ),
      ),
    );
    return false;
  } finally {
    await bundle.cleanup();
    onBusy(false);
  }
}

/// Both questions of a backup with downloads, null when it is not restored.
/// Back from the second leads to the first.
Future<HistoryRestoreMode?> _confirmWithHistoryMode(
  BuildContext context,
  BackupBundle bundle,
) => SheetFlow.run(context, (flow) async {
  final l10n = context.l10n;
  final confirm = flow.step<bool>(
    (_) => SheetQuestionPage(
      title: l10n.backupRestoreConfirmTitle,
      content: _restoreContents(l10n, bundle, firstSetup: false),
      confirmLabel: l10n.backupRestoreConfirmButton,
      cancelLabel: l10n.dialogCancel,
      removes: true,
    ),
    otherwise: () => _confirmRestore(context, bundle, firstSetup: false),
  );
  final mode = flow.step<HistoryRestoreMode>(
    (_) => AppBottomSheet(
      title: l10n.backupHistoryModeTitle,
      child: const SingleChildScrollView(child: _HistoryModes()),
    ),
    otherwise: () => _chooseHistoryMode(context),
  );
  while (await confirm.ask() ?? false) {
    if (await mode.ask() case final picked?) return picked;
  }
  return null;
});

/// Merge, the first row and marked as the default, or Replace; null when
/// the sheet is dismissed.
Future<HistoryRestoreMode?> _chooseHistoryMode(BuildContext context) {
  final l10n = context.l10n;
  return showAppBottomSheet<HistoryRestoreMode>(
    context: context,
    title: l10n.backupHistoryModeTitle,
    builder: (_) => const _HistoryModes(),
  );
}

class _HistoryModes extends StatelessWidget {
  const _HistoryModes();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SettingsGroup(
        children: [
          SettingsItem(
            key: const ValueKey('backup-history-merge'),
            title: l10n.backupHistoryMerge,
            subtitle: l10n.backupHistoryMergeDescription,
            trailing: const SettingsChoiceMark(selected: true),
            onTap: () => Navigator.pop(context, HistoryRestoreMode.merge),
          ),
          SettingsItem(
            key: const ValueKey('backup-history-replace'),
            title: l10n.backupHistoryReplace,
            subtitle: l10n.backupHistoryReplaceDescription,
            trailing: const SettingsChoiceMark(selected: false),
            showDivider: false,
            onTap: () => Navigator.pop(context, HistoryRestoreMode.replace),
          ),
        ],
      ),
    );
  }
}

Future<bool> _confirmRestore(
  BuildContext context,
  BackupBundle bundle, {
  required bool firstSetup,
}) {
  final l10n = context.l10n;
  return showAppConfirmDialog(
    context,
    title: l10n.backupRestoreConfirmTitle,
    confirmLabel: l10n.backupRestoreConfirmButton,
    // On a device that is in use, restoring can replace what is there.
    cancelIsDefault: !firstSetup,
    destructive: !firstSetup,
    content: _restoreContents(l10n, bundle, firstSetup: firstSetup),
  );
}

/// What the backup holds, under what restoring it does.
Widget _restoreContents(
  AppLocalizations l10n,
  BackupBundle bundle, {
  required bool firstSetup,
}) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      firstSetup ? l10n.setupRestoreMessage : l10n.backupSelectedRestoreMessage,
    ),
    const SizedBox(height: 16),
    Builder(
      builder: (dialogContext) => Text(
        l10n.backupContentsTitle,
        style: Theme.of(
          dialogContext,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
    const SizedBox(height: 6),
    if (bundle.hasSettings)
      _ContentRow(
        icon: Icons.settings_outlined,
        label: l10n.backupContentsSettings,
      ),
    if (bundle.profile != null)
      _ContentRow(icon: Icons.person_outline, label: l10n.profileTitle),
    if (bundle.hasHistory)
      _ContentRow(
        icon: Icons.history,
        label: l10n.backupContentsHistory(bundle.historyCount),
      ),
    if (bundle.hasCollections)
      _ContentRow(
        icon: Icons.favorite_outline,
        label: l10n.backupContentsLiked(bundle.likedCount),
      ),
    if (bundle.hasCollections)
      _ContentRow(
        icon: Icons.bookmark_outline,
        label: l10n.backupContentsWishlist(bundle.wishlistCount),
      ),
    if (bundle.hasCollections)
      _ContentRow(
        icon: Icons.queue_music_outlined,
        label: l10n.backupContentsPlaylists(bundle.playlistCount),
      ),
    if (bundle.favoriteArtistCount > 0)
      _ContentRow(
        icon: Icons.person_outline,
        label: l10n.backupContentsArtists(bundle.favoriteArtistCount),
      ),
    if (bundle.extensionCount > 0)
      _ContentRow(
        icon: Icons.extension_outlined,
        label: l10n.backupContentsExtensions(bundle.extensionCount),
      ),
    if (bundle.followedShowCount > 0)
      _ContentRow(
        icon: Icons.podcasts,
        label: l10n.backupContentsShows(bundle.followedShowCount),
      ),
    if (bundle.audiobookFolderCount > 0)
      _ContentRow(
        icon: Icons.auto_stories_outlined,
        label: l10n.backupContentsAudiobookFolders(bundle.audiobookFolderCount),
      ),
    if (bundle.favoriteStationCount > 0)
      _ContentRow(
        icon: Icons.radio_outlined,
        label: l10n.backupContentsStations(bundle.favoriteStationCount),
      ),
    if (bundle.hasLearning)
      _ContentRow(
        icon: Icons.auto_awesome_outlined,
        label: l10n.backupSelectLearning,
      ),
  ],
);

class _ContentRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _ContentRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          AppIcon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
