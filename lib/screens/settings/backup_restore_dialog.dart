import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_checkbox.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';

/// Asks which categories of [bundle] to restore; null when cancelled.
/// [foreignHistory] says why the download history starts turned off.
Future<BackupSelection?> showBackupRestoreDialog(
  BuildContext context,
  BackupBundle bundle, {
  required bool foreignHistory,
}) => showAppDialog<BackupSelection>(
  context: context,
  builder: (_) =>
      _BackupRestoreDialog(bundle: bundle, foreignHistory: foreignHistory),
);

class _BackupRestoreDialog extends StatefulWidget {
  const _BackupRestoreDialog({
    required this.bundle,
    required this.foreignHistory,
  });

  final BackupBundle bundle;
  final bool foreignHistory;

  @override
  State<_BackupRestoreDialog> createState() => _BackupRestoreDialogState();
}

class _BackupRestoreDialogState extends State<_BackupRestoreDialog> {
  BackupBundle get _bundle => widget.bundle;

  // A category the backup does not hold stays off.
  late bool _settings = _bundle.hasSettings || _bundle.profile != null;
  late bool _history = _bundle.hasHistory && !widget.foreignHistory;
  late bool _collections = _bundle.hasCollections;
  late bool _extensions = _bundle.hasExtensions;
  late bool _listening = _bundle.hasListening;
  late bool _learning = _bundle.hasLearning;

  bool get _hasSelection =>
      _settings ||
      _history ||
      _collections ||
      _extensions ||
      _listening ||
      _learning;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bundle = _bundle;
    return AppAlertDialog(
      title: Text(l10n.backupRestoreConfirmTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.backupRestoreSelectMessage),
          const SizedBox(height: 12),
          if (bundle.hasSettings || bundle.profile != null)
            _Category(
              key: const ValueKey('backup-restore-settings'),
              title: l10n.backupContentsSettings,
              value: _settings,
              onChanged: (value) => setState(() => _settings = value),
              details: [
                if (bundle.profile != null)
                  _ContentRow(
                    icon: Icons.person_outline,
                    label: l10n.profileTitle,
                  ),
              ],
            ),
          if (bundle.hasHistory)
            _Category(
              key: const ValueKey('backup-restore-history'),
              title: l10n.backupSelectHistory,
              value: _history,
              onChanged: (value) => setState(() => _history = value),
              details: [
                _ContentRow(
                  icon: Icons.history,
                  label: l10n.backupContentsHistory(bundle.historyCount),
                ),
                if (widget.foreignHistory)
                  _ContentRow(
                    icon: Icons.info_outline,
                    label: l10n.backupRestoreOtherDeviceHistory,
                  ),
              ],
            ),
          if (bundle.hasCollections)
            _Category(
              key: const ValueKey('backup-restore-collections'),
              title: l10n.backupSelectCollections,
              value: _collections,
              onChanged: (value) => setState(() => _collections = value),
              details: [
                _ContentRow(
                  icon: Icons.favorite_outline,
                  label: l10n.backupContentsLiked(bundle.likedCount),
                ),
                _ContentRow(
                  icon: Icons.bookmark_outline,
                  label: l10n.backupContentsWishlist(bundle.wishlistCount),
                ),
                _ContentRow(
                  icon: Icons.queue_music_outlined,
                  label: l10n.backupContentsPlaylists(bundle.playlistCount),
                ),
                if (bundle.favoriteArtistCount > 0)
                  _ContentRow(
                    icon: Icons.person_outline,
                    label: l10n.backupContentsArtists(
                      bundle.favoriteArtistCount,
                    ),
                  ),
              ],
            ),
          if (bundle.hasExtensions)
            _Category(
              key: const ValueKey('backup-restore-extensions'),
              title: l10n.backupSelectExtensions,
              value: _extensions,
              onChanged: (value) => setState(() => _extensions = value),
              details: [
                if (bundle.extensionCount > 0)
                  _ContentRow(
                    icon: Icons.extension_outlined,
                    label: l10n.backupContentsExtensions(bundle.extensionCount),
                  ),
              ],
            ),
          if (bundle.hasListening)
            _Category(
              key: const ValueKey('backup-restore-listening'),
              title: l10n.backupSelectListening,
              value: _listening,
              onChanged: (value) => setState(() => _listening = value),
              details: [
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
                    label: l10n.backupContentsStations(
                      bundle.favoriteStationCount,
                    ),
                  ),
              ],
            ),
          if (bundle.hasLearning)
            _Category(
              key: const ValueKey('backup-restore-learning'),
              title: l10n.backupSelectLearning,
              value: _learning,
              onChanged: (value) => setState(() => _learning = value),
            ),
        ],
      ),
      actions: [
        AppDialogAction(
          isDefault: true,
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: true,
          isDestructive: true,
          onPressed: !_hasSelection
              ? null
              : () => Navigator.pop(
                  context,
                  BackupSelection(
                    settings: _settings,
                    history: _history,
                    collections: _collections,
                    extensions: _extensions,
                    listening: _listening,
                    learning: _learning,
                  ),
                ),
          child: Text(l10n.backupRestoreConfirmButton),
        ),
      ],
    );
  }
}

/// One category's switch with what the backup holds of it underneath.
class _Category extends StatelessWidget {
  const _Category({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.details = const [],
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  final List<Widget> details;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (context.isMornye && isDesktopPlatform)
        DesktopCheckRow(title: title, value: value, onChanged: onChanged)
      else if (context.isMornye)
        AppSwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          value: value,
          onChanged: onChanged,
        )
      else
        AppCheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          value: value,
          onChanged: (value) => onChanged(value ?? false),
        ),
      ...details,
      if (details.isNotEmpty) const SizedBox(height: 6),
    ],
  );
}

class _ContentRow extends StatelessWidget {
  const _ContentRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
