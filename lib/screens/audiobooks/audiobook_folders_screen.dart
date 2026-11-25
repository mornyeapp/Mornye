import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/saf_display_path.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/audiobooks/audiobook_add_folder.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The audiobook folders with their book counts: add another, rescan or
/// pick again one that cannot be read, and remove one (the files stay).
class AudiobookFoldersScreen extends ConsumerWidget {
  const AudiobookFoldersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(audiobooksProvider.select((s) => s.folders));
    final loaded = ref.watch(audiobooksProvider.select((s) => s.isLoaded));
    void add() => unawaited(addAudiobookFolder(context, ref));
    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.audiobookFolders),
            if (loaded && folders.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.folder_outlined,
                  title: context.l10n.audiobookEmptyTitle,
                  message: context.l10n.audiobookEmptyMessage,
                  action: ExpressiveButton(
                    onPressed: add,
                    icon: const AppIcon.adaptive(Icons.add),
                    child: Text(context.l10n.audiobookAddFolder),
                  ),
                ),
              )
            else if (loaded)
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: wideListInset(context),
                ),
                sliver: SliverList.list(
                  children: [
                    SettingsGroup(
                      children: [
                        for (final (index, folder) in folders.indexed)
                          _FolderRow(
                            key: ValueKey('audiobook-folder:${folder.id}'),
                            folder: folder,
                            showDivider: index < folders.length - 1,
                          ),
                      ],
                    ),
                    SizedBox(height: context.tokens.gapMd),
                    SettingsGroup(
                      children: [
                        SettingsItem(
                          icon: Icons.add,
                          showIconInMornye: true,
                          iconColor: Theme.of(context).colorScheme.primary,
                          title: context.l10n.audiobookFolderAddAnother,
                          titleColor: Theme.of(context).colorScheme.primary,
                          trailing: const SizedBox.shrink(),
                          onTap: add,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }
}

/// Where [folder] is, as the listener reads it.
String _place(AudiobookFolder folder) => switch (folder.kind) {
  AudiobookFolderKind.documentTree => formatSafUriForDisplay(folder.location),
  AudiobookFolderKind.localPath => folder.location,
  AudiobookFolderKind.network => '',
};

class _FolderRow extends ConsumerWidget {
  const _FolderRow({
    super.key,
    required this.folder,
    required this.showDivider,
  });

  final AudiobookFolder folder;
  final bool showDivider;

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(audiobooksProvider.notifier);
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.audiobookFolderRemoveTitle,
      message: context.l10n.audiobookFolderRemoveMessage,
      confirmLabel: context.l10n.dialogRemove,
      destructive: true,
      errorConfirm: true,
      cancelIsDefault: true,
    );
    if (confirmed) await notifier.removeFolder(folder.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      audiobooksProvider.select((s) => s.booksIn(folder.id).length),
    );
    final failure = ref.watch(
      audiobooksProvider.select((s) => s.failures[folder.id]),
    );
    final scan = ref.watch(audiobooksProvider.select((s) => s.scan));
    final scanning = scan.running && scan.folderId == folder.id;
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final place = _place(folder);
    final network = folder.kind == AudiobookFolderKind.network;
    final status = scanning
        ? (scan.total > 0
              ? l10n.audiobookScanReading(scan.read, scan.total)
              : l10n.audiobookScanLooking)
        : l10n.audiobookBookCount(count);
    return SettingsItem(
      icon: network ? Icons.cloud_outlined : Icons.folder_outlined,
      showIconInMornye: true,
      iconColor: failure == null ? null : colorScheme.error,
      title: folder.name,
      subtitle: [
        network ? l10n.networkStorage : place,
        status,
      ].where((part) => part.isNotEmpty).join(' · '),
      showDivider: showDivider,
      footer: failure == null
          ? null
          : _FolderProblem(
              folder: folder,
              failure: failure,
              busy: scan.running,
            ),
      trailing: AppIconButton(
        tooltip: l10n.dialogRemove,
        icon: const AppIcon.adaptive(Icons.delete_outline),
        onPressed: () => unawaited(_remove(context, ref)),
      ),
    );
  }
}

/// Why [folder] cannot be read, with the ways out: try the scan again, and
/// for a folder of this device, pick it again to give the app access.
class _FolderProblem extends ConsumerWidget {
  const _FolderProblem({
    required this.folder,
    required this.failure,
    required this.busy,
  });

  final AudiobookFolder folder;
  final AudiobookScanFailure failure;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final onDevice = folder.kind != AudiobookFolderKind.network;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          failure == AudiobookScanFailure.unavailable
              ? l10n.audiobookFolderUnavailable
              : l10n.audiobookFolderFailed,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
        Wrap(
          spacing: context.tokens.gapSm,
          children: [
            ExpressiveButton(
              text: true,
              onPressed: busy
                  ? null
                  : () => unawaited(
                      ref
                          .read(audiobooksProvider.notifier)
                          .rescan(folderId: folder.id),
                    ),
              icon: const AppIcon.adaptive(Icons.refresh),
              child: Text(l10n.dialogRetry),
            ),
            if (onDevice)
              ExpressiveButton(
                text: true,
                onPressed: () =>
                    unawaited(addAudiobookDeviceFolder(context, ref)),
                icon: const AppIcon.adaptive(Icons.folder_outlined),
                child: Text(l10n.audiobookFolderChooseAgain),
              ),
          ],
        ),
      ],
    );
  }
}
