import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/file_export.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/learning_backup.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';

/// Reads a provider, as `WidgetRef.read` and `ProviderContainer.read` do.
typedef BackupProviderReader = T Function<T>(ProviderListenable<T> provider);

/// The live radio lists, followed shows and audiobook folders for a backup,
/// each under its own key of the backup's data.
@visibleForTesting
Future<
  ({
    Map<String, dynamic> radio,
    Map<String, dynamic> podcasts,
    Map<String, dynamic> audiobooks,
  })
>
exportListeningBackup(BackupProviderReader read) async {
  final books = jsonDecode(
    await read(audiobooksProvider.notifier).exportJson(),
  );
  return (
    radio: await read(radioProvider.notifier).exportJson(),
    podcasts: Map<String, dynamic>.from(
      await read(podcastsProvider.notifier).exportJson(),
    ),
    audiobooks: books is Map
        ? Map<String, dynamic>.from(books)
        : <String, dynamic>{},
  );
}

/// Puts back what [exportListeningBackup] saved; a backup without a part
/// leaves that part as it is. Returns whether anything was restored.
@visibleForTesting
Future<bool> restoreListeningBackup(
  BackupProviderReader read,
  BackupBundle bundle,
) async {
  var restored = false;
  if (bundle.radio.isNotEmpty) {
    await read(radioProvider.notifier).restoreFromBackup(bundle.radio);
    restored = true;
  }
  if (bundle.podcasts.isNotEmpty) {
    await read(podcastsProvider.notifier).restoreFromBackup(bundle.podcasts);
    restored = true;
  }
  if (bundle.audiobooks.isNotEmpty) {
    await read(
      audiobooksProvider.notifier,
    ).restoreFromBackup(bundle.audiobooks);
    restored = true;
  }
  return restored;
}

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
      final settings = _includeSettings
          ? ref.read(settingsProvider).toJson()
          : null;
      String? collectionsJson;
      var covers = <String, Map<String, String>>{};
      if (_includeCollections) {
        final notifier = ref.read(libraryCollectionsProvider.notifier);
        collectionsJson = await notifier.exportCollectionsJson();
        covers = await notifier.exportPlaylistCoverFiles();
      }
      final extensions = _includeExtensions
          ? await ref
                .read(extensionProvider.notifier)
                .exportBackup(includeSecrets: _includeSecrets)
          : <String, dynamic>{};
      final listening = _includeListening
          ? await exportListeningBackup(ref.read)
          : null;

      final file = await BackupService.writeBackupArchive(
        settings: settings,
        profile: _includeSettings
            ? await ref.read(userProfileProvider.future)
            : null,
        includeHistory: _includeHistory,
        loadHistoryPage: (limit, offset) =>
            HistoryDatabase.instance.getAll(limit: limit, offset: offset),
        collections: const {},
        collectionsJson: collectionsJson,
        playlistCoverFiles: covers,
        extensions: extensions,
        radio: listening?.radio ?? const {},
        podcasts: listening?.podcasts ?? const {},
        audiobooks: listening?.audiobooks ?? const {},
        writeLearning: _includeLearning ? writeLearningBackup : null,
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
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);

    BackupBundle? bundle;
    try {
      // Android resolves custom extensions to MIME types. It recognizes JSON
      // but not SFLB, so mixing them hides our own backups. Validate contents
      // with BackupService after selection instead of filtering by extension.
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null || !mounted) return;
      // A large archive takes a while to read: show the row's spinner.
      setState(() => _isImporting = true);
      final path = picked.path;
      bundle = path != null
          ? await BackupService.parseFile(path)
          : BackupService.parse(utf8.decode(await picked.readAsBytes()));
    } catch (e) {
      _log.e('Failed to read backup file: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.backupInvalidFile)));
      return;
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }

    if (bundle == null) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.backupInvalidFile)));
      return;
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
      return;
    }

    if (!mounted) {
      await bundle.cleanup();
      return;
    }
    final confirmed = await _confirmRestore(bundle);
    if (!confirmed || !mounted) {
      await bundle.cleanup();
      return;
    }

    setState(() => _isImporting = true);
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
              () => BackupService.restoreHistory(bundle!),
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

      final message = StringBuffer(l10n.backupRestored)
        ..write('\n')
        ..write(l10n.backupRestoreRestartHint);
      if (extResult != null && extResult.failed > 0) {
        message
          ..write('\n')
          ..write(l10n.backupExtensionsRestoreFailed(extResult.failed));
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text(message.toString()),
          duration: const Duration(seconds: 6),
        ),
      );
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
    } finally {
      await bundle.cleanup();
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<bool> _confirmRestore(BackupBundle bundle) {
    final l10n = context.l10n;
    return showAppConfirmDialog(
      context,
      title: l10n.backupRestoreConfirmTitle,
      confirmLabel: l10n.backupRestoreConfirmButton,
      cancelIsDefault: true,
      destructive: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.backupSelectedRestoreMessage),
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
              label: l10n.backupContentsAudiobookFolders(
                bundle.audiobookFolderCount,
              ),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: l10n.backupTitle),
            ...settingsSectionSlivers(
              title: l10n.backupExportSectionTitle,
              children: [
                SettingsItem(
                  icon: Icons.settings_outlined,
                  title: l10n.backupSettingsOnly,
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
                ),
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
                SettingsSwitchItem(
                  icon: Icons.vpn_key_outlined,
                  title: l10n.backupIncludeSecrets,
                  // Greyed with extensions left out; the subtitle says why.
                  subtitle: _includeExtensions
                      ? l10n.backupIncludeSecretsDescription
                      : '${l10n.backupIncludeSecretsDescription}\n\n'
                            '${l10n.backupIncludeSecretsNeedsExtensions(l10n.backupSelectExtensions)}',
                  value: _includeSecrets,
                  onChanged: _isBusy || !_includeExtensions
                      ? null
                      : (value) => setState(() => _includeSecrets = value),
                ),
                // Greyed with nothing selected; the subtitle says why.
                SettingsDimmed(
                  enabled: _hasSelection,
                  child: SettingsItem(
                    key: const ValueKey('backup-create'),
                    icon: Icons.ios_share,
                    title: l10n.backupExportButton,
                    subtitle: _hasSelection
                        ? l10n.backupSelectedExportDescription
                        : l10n.backupSelectAtLeastOne,
                    onTap: _isBusy || !_hasSelection ? null : _createBackup,
                    trailing: _isExporting
                        ? const AppLoadingIndicator(size: 20, strokeWidth: 2)
                        : null,
                    showDivider: false,
                  ),
                ),
              ],
            ),
            ...settingsSectionSlivers(
              title: l10n.backupImportSectionTitle,
              children: [
                SettingsItem(
                  icon: Icons.settings_backup_restore,
                  title: l10n.backupImportButton,
                  subtitle: l10n.backupImportSectionDescription,
                  onTap: _isBusy ? null : _restoreBackup,
                  trailing: _isImporting
                      ? const AppLoadingIndicator(size: 20, strokeWidth: 2)
                      : null,
                  showDivider: false,
                ),
              ],
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }
}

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
