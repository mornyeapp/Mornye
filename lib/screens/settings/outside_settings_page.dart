import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/notification_permission.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';

/// How the app looks outside its window, and which notices it sends.
class OutsideSettingsPage extends ConsumerWidget {
  const OutsideSettingsPage({super.key});

  Future<void> _tellEpisodes(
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
    if (granted) {
      notifier.setPodcastNewEpisodeNotice(true);
    } else if (context.mounted) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.setupNotificationSkipped),
      );
    }
  }

  /// Opens the widget's own editor, for launchers without Edit.
  Future<void> _editWidget(
    BuildContext context, {
    bool downloads = false,
  }) async {
    final opened = await PlatformBridge.openPlayerWidgetSettings(
      downloads: downloads,
    );
    if (opened || !context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.appearancePlayerWidgetUnavailable),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final look = ref.watch(settingsProvider.select((s) => s.outsideLook));
    final builtInPlayer = ref.watch(
      settingsProvider.select((s) => s.usesBuiltInPlayer),
    );
    final episodes = ref.watch(
      settingsProvider.select((s) => s.podcastNewEpisodeNotice),
    );
    final updates = ref.watch(
      settingsProvider.select((s) => s.checkForUpdates),
    );
    final set = ref.read(settingsProvider.notifier).setOutsideLook;
    final android = defaultTargetPlatform == TargetPlatform.android;

    return SettingsPageFrame(
      title: l10n.outsideTitle,
      slivers: [
        SliverToBoxAdapter(
          child: SettingsGroup(
            children: [
              SettingsSegmentedRow(
                icon: Icons.interests_outlined,
                title: l10n.outsideShape,
                labels: {
                  OutsideShape.shapes.name: l10n.outsideShapeShapes,
                  OutsideShape.rounded.name: l10n.outsideShapeRounded,
                  OutsideShape.circle.name: l10n.outsideShapeCircle,
                },
                selected: look.cut.name,
                onChanged: (id) =>
                    set(look.copyWith(shape: OutsideShape.parse(id))),
                showDivider: true,
              ),
              SettingsSwitchItem(
                icon: Icons.palette_outlined,
                title: l10n.outsideCoverColors,
                subtitle: l10n.outsideCoverColorsSubtitle,
                value: look.coverColors,
                onChanged: (on) => set(look.copyWith(coverColors: on)),
              ),
              SettingsSwitchItem(
                icon: Icons.photo_library_outlined,
                title: l10n.outsidePictures,
                subtitle: l10n.outsidePicturesSubtitle,
                value: look.pictures,
                onChanged: (on) => set(look.copyWith(pictures: on)),
                showDivider: !isDesktopPlatform,
              ),
              // A computer shows the run on its icon instead.
              if (!isDesktopPlatform)
                SettingsSegmentedRow(
                  icon: Icons.timelapse_outlined,
                  title: l10n.outsideCount,
                  description: android
                      ? l10n.outsideCountStatusBar
                      : l10n.outsideCountIsland,
                  labels: {
                    OutsideCount.songs.name: l10n.shelfTabSongs,
                    OutsideCount.percent.name: l10n.outsideCountPercent,
                    OutsideCount.off.name: l10n.audioInfoOff,
                  },
                  selected: look.count.name,
                  onChanged: (id) =>
                      set(look.copyWith(count: OutsideCount.parse(id))),
                ),
            ],
          ),
        ),
        ...settingsSectionSlivers(
          title: l10n.outsideNotices,
          children: [
            SettingsSwitchItem(
              icon: Icons.download_done_outlined,
              title: l10n.outsideNoticeDownloads,
              value: look.downloads,
              onChanged: (on) => set(look.copyWith(downloads: on)),
            ),
            SettingsSwitchItem(
              icon: Icons.library_music_outlined,
              title: l10n.outsideNoticeLibrary,
              value: look.library,
              onChanged: (on) => set(look.copyWith(library: on)),
              showDivider: builtInPlayer || hasVersionNotice,
            ),
            if (builtInPlayer)
              SettingsSwitchItem(
                icon: Icons.podcasts,
                title: l10n.settingsPodcastNotice,
                subtitle: l10n.settingsPodcastNoticeSubtitle,
                value: episodes,
                onChanged: (on) => unawaited(_tellEpisodes(context, ref, on)),
                showDivider: hasVersionNotice,
              ),
            if (hasVersionNotice)
              SettingsSwitchItem(
                icon: Icons.new_releases_outlined,
                title: l10n.outsideNoticeVersions,
                subtitle: updates
                    ? null
                    : l10n.outsideNoticeVersionsOff(l10n.optionsCheckUpdates),
                value: look.versions && updates,
                enabled: updates,
                onChanged: (on) => set(look.copyWith(versions: on)),
                showDivider: false,
              ),
          ],
        ),
        if (hasHomeScreenWidgets)
          ...settingsSectionSlivers(
            title: l10n.outsideWidgets,
            children: [
              SettingsSegmentedRow(
                icon: Icons.style_outlined,
                title: l10n.outsideWidgetDesign,
                labels: outsideStyleLabels(l10n),
                selected: look.widgets.name,
                onChanged: (id) =>
                    set(look.copyWith(widgets: OutsideStyle.parse(id))),
                showDivider: editsHomeScreenWidgets,
              ),
              if (editsHomeScreenWidgets) ...[
                if (builtInPlayer)
                  SettingsItem(
                    key: const ValueKey('player-widget-settings'),
                    icon: Icons.widgets_outlined,
                    title: l10n.appearancePlayerWidget,
                    subtitle: l10n.appearancePlayerWidgetSubtitle,
                    onTap: () => unawaited(_editWidget(context)),
                  ),
                SettingsItem(
                  key: const ValueKey('downloads-widget-settings'),
                  icon: Icons.downloading_outlined,
                  title: l10n.outsideDownloadsWidget,
                  subtitle: l10n.outsideDownloadsWidgetSubtitle,
                  onTap: () => unawaited(_editWidget(context, downloads: true)),
                  showDivider: false,
                ),
              ],
            ],
          ),
      ],
    );
  }
}

/// Whether the app tells of a new version. On an iPhone it comes from where
/// the app was installed.
bool get hasVersionNotice => defaultTargetPlatform != TargetPlatform.iOS;

/// Whether the app has widgets for this device's home screen.
bool get hasHomeScreenWidgets =>
    editsHomeScreenWidgets || defaultTargetPlatform == TargetPlatform.iOS;

/// Whether the widgets open their editor from here: an Android phone or
/// tablet. An iPhone edits a widget where it stands.
bool get editsHomeScreenWidgets =>
    defaultTargetPlatform == TargetPlatform.android && !isAndroidTv;

/// The choices of [OutsideStyle]; the styles keep their names as in
/// Appearance.
Map<String, String> outsideStyleLabels(AppLocalizations l10n) => {
  OutsideStyle.app.name: l10n.outsideDesignApp,
  OutsideStyle.material.name: 'Material',
  OutsideStyle.mornye.name: 'Cupertino',
};
