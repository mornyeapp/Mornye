import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/audiobooks/audiobooks_screen.dart';
import 'package:mornye/screens/podcasts/podcasts_screen.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/podcasts/podcast_folder.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart' show isContentUri;
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_playback.dart';

/// Asks for the notification permission; true once notices may show.
/// Desktops and Android before 13 need no request.
final notificationPermissionRequestProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    if (!Platform.isAndroid && !Platform.isIOS) return true;
    final status = await Permission.notification.request();
    return status.isGranted || status.isProvisional;
  },
);

/// Whether this platform can save episodes to a folder the listener picks.
bool get podcastFolderSupported =>
    isDesktopPlatform || defaultTargetPlatform == TargetPlatform.android;

/// Asks for the episode folder: a path on a computer, a storage tree on
/// Android. Null when the listener cancels.
final podcastFolderPickerProvider =
    Provider<
      Future<({String folder, String label})?> Function(
        String title,
        String current,
      )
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
          return (folder: path, label: path);
        }
        final result = await PlatformBridge.pickSafTree();
        final tree = result?['tree_uri'] as String? ?? '';
        if (tree.isEmpty) return null;
        final name = result?['display_name'] as String? ?? '';
        return (folder: tree, label: name.isEmpty ? tree : name);
      },
    );

/// Settings for podcasts and audiobooks: new episodes, their downloads and
/// the audiobook folders.
class PodcastsSettingsPage extends ConsumerWidget {
  const PodcastsSettingsPage({super.key});

  Future<void> _pickFolder(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider);
    ({String folder, String label})? picked;
    try {
      picked = await ref.read(podcastFolderPickerProvider)(
        l10n.settingsPodcastFolder,
        settings.podcastFolder,
      );
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(
            l10n.snackbarFolderPickerFailed(context.friendlyError(error)),
          ),
        );
      }
      return;
    }
    if (picked == null || !context.mounted) return;
    final library = [
      settings.localLibraryPath,
      for (final source in ref.read(localLibraryProvider).sources) source.path,
    ];
    if (podcastFolderInLibrary(picked.folder, library)) {
      showAppSnackBar(
        context,
        content: Text(l10n.settingsPodcastFolderInLibrary),
      );
      return;
    }
    ref
        .read(settingsProvider.notifier)
        .setPodcastFolder(picked.folder, label: picked.label);
  }

  Future<void> _setNotice(
    BuildContext context,
    WidgetRef ref,
    bool enabled,
  ) async {
    final notifier = ref.read(settingsProvider.notifier);
    if (!enabled) {
      notifier.setPodcastNewEpisodeNotice(false);
      return;
    }
    final granted = await ref.read(notificationPermissionRequestProvider)();
    if (!context.mounted) return;
    if (granted) {
      notifier.setPodcastNewEpisodeNotice(true);
    } else {
      showAppSnackBar(
        context,
        content: Text(context.l10n.setupNotificationSkipped),
      );
    }
  }

  /// Opens a content page. The desktop settings form leaves Settings for
  /// Radio's [page] in the main window instead, while Radio is shown.
  void _openContent(
    BuildContext context,
    WidgetRef ref,
    RadioTabPage page,
    WidgetBuilder builder,
  ) {
    if (MornyeSettingsForm.of(context) &&
        ref.read(settingsProvider).showsRadioTab) {
      radioTabPage.value = page;
      if (ShellNavigationService.requestTab(ShellTab.radio)) {
        ShellNavigationService.radioTabNavigatorKey.currentState?.popUntil(
          (route) => route.isFirst,
        );
        return;
      }
    }
    pushPage<void>(context, builder);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final downloadsSize = ref.watch(
      podcastDownloadsSizeProvider.select((s) => s.value),
    );
    // Only a Material phone draws what the options do.
    final phone = materialPhoneLayout(context);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.settingsSpokenSection),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                if (phone)
                  SettingsPreviewRow(
                    height: RadioTabPreview.height,
                    child: RadioTabPreview(on: settings.showRadioTab),
                  ),
                SettingsSwitchItem(
                  icon: Icons.radio_outlined,
                  title: l10n.settingsRadioTab,
                  // On a Material tablet the tab takes the place of Settings.
                  subtitle:
                      shellSettingsIsTab(
                        mornye: context.isMornye,
                        showRadio: false,
                        phone: shellPhoneLayout(MediaQuery.sizeOf(context)),
                      )
                      ? l10n.settingsRadioTabMovesSettings
                      : l10n.settingsRadioTabSubtitle,
                  value: settings.showRadioTab,
                  onChanged: notifier.setShowRadioTab,
                ),
              ],
            ),
          ),
          ...settingsSectionSlivers(
            title: l10n.libraryPodcasts,
            children: [
              if (phone)
                SettingsPreviewRow(
                  height: EpisodesPreview.height,
                  child: EpisodesPreview(
                    check: settings.podcastAutoRefresh,
                    notify: settings.podcastNewEpisodeNotice,
                    download: settings.podcastAutoDownload,
                    removePlayed: settings.podcastRemovePlayedDownloads,
                  ),
                ),
              SettingsSwitchItem(
                icon: Icons.refresh,
                title: l10n.settingsPodcastAutoRefresh,
                subtitle: l10n.settingsPodcastAutoRefreshSubtitle,
                value: settings.podcastAutoRefresh,
                onChanged: notifier.setPodcastAutoRefresh,
              ),
              SettingsSwitchItem(
                icon: Icons.notifications_outlined,
                title: l10n.settingsPodcastNotice,
                subtitle: l10n.settingsPodcastNoticeSubtitle,
                value: settings.podcastNewEpisodeNotice,
                onChanged: (value) => _setNotice(context, ref, value),
              ),
              SettingsSwitchItem(
                icon: Icons.download_outlined,
                title: l10n.settingsPodcastAutoDownload,
                subtitle: l10n.settingsPodcastAutoDownloadSubtitle,
                value: settings.podcastAutoDownload,
                onChanged: notifier.setPodcastAutoDownload,
              ),
              SettingsSwitchItem(
                icon: Icons.delete_sweep_outlined,
                title: l10n.settingsPodcastRemovePlayed,
                subtitle: l10n.settingsPodcastRemovePlayedSubtitle,
                value: settings.podcastRemovePlayedDownloads,
                onChanged: notifier.setPodcastRemovePlayedDownloads,
              ),
              if (podcastFolderSupported) ...[
                SettingsItem(
                  icon: Icons.folder_outlined,
                  title: l10n.settingsPodcastFolder,
                  subtitle: settings.podcastFolder.isEmpty
                      ? l10n.settingsPodcastFolderApp
                      : settings.podcastFolderLabel.isNotEmpty
                      ? settings.podcastFolderLabel
                      : settings.podcastFolder,
                  onTap: () => _pickFolder(context, ref),
                ),
                if (settings.podcastFolder.isNotEmpty)
                  SettingsItem(
                    icon: Icons.phone_android_outlined,
                    title: l10n.settingsPodcastFolderUseApp,
                    // Acts at once: no page arrow.
                    trailing: const SizedBox.shrink(),
                    onTap: () => notifier.setPodcastFolder(''),
                  ),
              ],
              SettingsItem(
                icon: Icons.sd_storage_outlined,
                title: l10n.settingsPodcastDownloads,
                subtitle: switch (downloadsSize) {
                  null => null,
                  <= 0 => l10n.settingsPodcastDownloadsNone,
                  final bytes => l10n.settingsPodcastDownloadsSize(
                    formatBytes(bytes),
                  ),
                },
                onTap: () => _openContent(
                  context,
                  ref,
                  RadioTabPage.podcasts,
                  (_) => const PodcastsScreen(),
                ),
                showDivider: false,
              ),
            ],
          ),
          ...settingsSectionSlivers(
            title: l10n.libraryAudiobooks,
            children: [
              SettingsItem(
                icon: Icons.folder_outlined,
                title: l10n.settingsAudiobookFolders,
                subtitle: l10n.settingsAudiobookFoldersSubtitle,
                onTap: () => _openContent(
                  context,
                  ref,
                  RadioTabPage.audiobooks,
                  (_) => const AudiobooksScreen(),
                ),
                showDivider: false,
              ),
            ],
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}
