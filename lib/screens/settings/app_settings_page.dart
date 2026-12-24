import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

class AppSettingsPage extends ConsumerWidget {
  const AppSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final hasHistory = ref.watch(
      downloadHistoryProvider.select((state) => state.totalCount > 0),
    );
    final rows = _AppRows(
      context,
      ref,
      settings,
      hasHistory: hasHistory,
      page: this,
    );

    return MornyeSettingsTheme(
      child: PopScope(
        canPop: true,
        child: Scaffold(
          body: CustomScrollView(
            slivers: [
              AppSliverHeader.page(title: context.l10n.settingsApp),
              // Material groups the rows by purpose at every size, the rare
              // ones last; Mornye and a TV keep the long list.
              if (materialRefreshedLayout(context))
                ..._materialSlivers(context, rows, settings)
              else
                ..._allSlivers(context, rows, settings),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
              const NavBarSliverSpacer(),
            ],
          ),
        ),
      ),
    );
  }

  /// The page as Mornye and a TV show it.
  List<Widget> _allSlivers(
    BuildContext context,
    _AppRows rows,
    AppSettings settings,
  ) => [
    ...settingsSectionSlivers(
      title: context.l10n.sectionApp,
      connected: true,
      children: [
        rows.startupTab(),
        rows.extensionStore(),
        rows.autoUpdateExtensions(
          context.l10n.optionsAutoUpdateExtensionsSubtitle,
        ),
        rows.verificationBrowser(),
        rows.checkForUpdates(showDivider: settings.checkForUpdates),
        if (settings.checkForUpdates) rows.updateChannel(),
      ],
    ),

    ...settingsSectionSlivers(
      title: context.l10n.sectionData,
      children: [rows.cleanup(), rows.clearHistory(), rows.saveHistory()],
    ),

    ...settingsSectionSlivers(
      title: context.l10n.sectionDebug,
      children: [rows.logging()],
    ),
  ];

  List<Widget> _materialSlivers(
    BuildContext context,
    _AppRows rows,
    AppSettings settings,
  ) {
    final l10n = context.l10n;
    return [
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            // The drawing shows a phone's tab bar, which wider screens lack.
            if (materialPhoneLayout(context))
              SettingsPreviewRow(
                height: 128,
                child: StartupTabPreview(
                  tab: settings.effectiveStartupTab,
                  radio: settings.showsRadioTab,
                  repo: settings.showExtensionStore,
                ),
              ),
            rows.startupTab(),
            // A computer lists both, and without the built-in player there is
            // no Radio to choose instead.
            if (!isDesktopPlatform && settings.usesBuiltInPlayer)
              rows.settingsTab(),
            rows.extensionStore(),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.appSettingsUpdates),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            rows.checkForUpdates(),
            SettingsReveal(
              visible: settings.checkForUpdates,
              label: l10n.optionsUpdateChannel,
              child: rows.updateChannel(),
            ),
            rows.autoUpdateExtensions(l10n.optionsAutoUpdateExtensionsShort),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.appSettingsDownloadHistory),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [rows.saveHistory(), rows.clearHistory(), rows.cleanup()],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.settingsTroubleshooting),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [rows.verificationBrowser(), rows.logging()],
        ),
      ),
    ];
  }

  void _showDisableHistoryDialog(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colorScheme,
  ) {
    showAppDialog<void>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: Text(context.l10n.dialogDisableHistoryTitle),
        content: Text(context.l10n.dialogDisableHistoryMessage),
        actions: [
          AppDialogAction(
            isDefault: true,
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.dialogCancel),
          ),
          AppDialogAction(
            isDestructive: true,
            onPressed: () {
              ref.read(downloadHistoryProvider.notifier).clearHistory();
              ref.read(settingsProvider.notifier).setSaveDownloadHistory(false);
              Navigator.pop(context);
              showAppSnackBar(
                context,
                content: Text(context.l10n.snackbarHistoryCleared),
              );
            },
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            child: Text(context.l10n.dialogDisableAndClear),
          ),
        ],
      ),
    );
  }

  void _showClearHistoryDialog(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colorScheme,
  ) {
    showAppDialog<void>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: Text(context.l10n.dialogClearHistoryTitle),
        content: Text(context.l10n.dialogClearHistoryMessage),
        actions: [
          AppDialogAction(
            isDefault: true,
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.dialogCancel),
          ),
          AppDialogAction(
            isDestructive: true,
            onPressed: () {
              ref.read(downloadHistoryProvider.notifier).clearHistory();
              Navigator.pop(context);
              showAppSnackBar(
                context,
                content: Text(context.l10n.snackbarHistoryCleared),
              );
            },
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            child: Text(context.l10n.dialogClear),
          ),
        ],
      ),
    );
  }

  Future<void> _cleanupOrphanedDownloads(
    BuildContext context,
    WidgetRef ref,
  ) async {
    // The dialog sits on the root navigator, while this page may live in a
    // tab or settings detail navigator: popping through the page context
    // closed the page and left the blocking dialog up.
    final dialogNavigator = Navigator.of(context, rootNavigator: true);
    showAppDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AppAlertDialog(
        content: Row(
          children: [
            const AppLoadingIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text(context.l10n.cleanupOrphanedDownloads)),
          ],
        ),
      ),
    );
    try {
      final removed = await ref
          .read(downloadHistoryProvider.notifier)
          .cleanupOrphanedDownloads();
      dialogNavigator.pop();
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(
            removed > 0
                ? context.l10n.cleanupOrphanedDownloadsResult(removed)
                : context.l10n.cleanupOrphanedDownloadsNone,
          ),
        );
      }
    } catch (e) {
      dialogNavigator.pop();
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.snackbarError(context.friendlyError(e))),
        );
      }
    }
  }
}

/// The page's rows, shared by its two arrangements.
class _AppRows {
  _AppRows(
    this.context,
    this.ref,
    this.settings, {
    required this.hasHistory,
    required this.page,
  });

  final BuildContext context;
  final WidgetRef ref;
  final AppSettings settings;
  final bool hasHistory;
  final AppSettingsPage page;

  Widget startupTab() => SettingsSegmentedRow(
    icon: Icons.tab_outlined,
    title: context.l10n.optionsStartupTab,
    description: context.l10n.optionsStartupTabSubtitle,
    labels: {
      StartupTab.home.name: context.l10n.navHome,
      StartupTab.search.name: context.l10n.mornyeSearch,
      StartupTab.library.name: context.l10n.navLibrary,
      if (settings.showsRadioTab) StartupTab.radio.name: context.l10n.navRadio,
    },
    selected: settings.effectiveStartupTab.name,
    onChanged: (name) => ref
        .read(settingsProvider.notifier)
        .setStartupTab(StartupTab.values.byName(name)),
    showDivider: true,
  );

  /// Settings or Radio in the bar: one takes the place of the other.
  Widget settingsTab() => SettingsSwitchItem(
    key: const ValueKey('settings-tab'),
    icon: Icons.settings_outlined,
    title: context.l10n.optionsSettingsTab,
    subtitle: context.l10n.optionsSettingsTabSubtitle,
    value: !settings.showsRadioTab,
    onChanged: (v) => ref.read(settingsProvider.notifier).setShowRadioTab(!v),
  );

  Widget extensionStore() => SettingsSwitchItem(
    icon: Icons.extension_outlined,
    title: context.l10n.optionsExtensionStore,
    subtitle: context.l10n.optionsExtensionStoreSubtitle,
    value: settings.showExtensionStore,
    onChanged: (v) =>
        ref.read(settingsProvider.notifier).setShowExtensionStore(v),
  );

  Widget autoUpdateExtensions(String subtitle) => SettingsSwitchItem(
    icon: Icons.update,
    title: context.l10n.optionsAutoUpdateExtensions,
    subtitle: subtitle,
    value: settings.autoUpdateExtensions,
    onChanged: (v) =>
        ref.read(settingsProvider.notifier).setAutoUpdateExtensions(v),
  );

  Widget verificationBrowser() => _VerificationBrowserModeSelector(
    currentMode: settings.extensionVerificationBrowserMode,
    onChanged: (mode) => ref
        .read(settingsProvider.notifier)
        .setExtensionVerificationBrowserMode(mode),
  );

  Widget checkForUpdates({bool showDivider = true}) => SettingsSwitchItem(
    icon: Icons.system_update_outlined,
    title: context.l10n.optionsCheckUpdates,
    subtitle: context.l10n.optionsCheckUpdatesSubtitle,
    value: settings.checkForUpdates,
    onChanged: (v) => ref.read(settingsProvider.notifier).setCheckForUpdates(v),
    showDivider: showDivider,
  );

  Widget updateChannel() => _UpdateChannelSelector(
    currentChannel: settings.updateChannel,
    onChanged: (v) => ref.read(settingsProvider.notifier).setUpdateChannel(v),
  );

  Widget cleanup() => SettingsItem(
    icon: Icons.cleaning_services_outlined,
    title: context.l10n.cleanupOrphanedDownloads,
    subtitle: context.l10n.cleanupOrphanedDownloadsSubtitle,
    // Acts at once: no page arrow.
    trailing: const SizedBox.shrink(),
    onTap: () => page._cleanupOrphanedDownloads(context, ref),
  );

  Widget clearHistory() => SettingsDimmed(
    enabled: hasHistory,
    child: SettingsItem(
      icon: Icons.delete_forever_outlined,
      title: context.l10n.optionsClearHistory,
      subtitle: hasHistory
          ? context.l10n.optionsClearHistorySubtitle
          : context.l10n.queueEmptyHistory,
      onTap: hasHistory
          ? () => page._showClearHistoryDialog(
              context,
              ref,
              Theme.of(context).colorScheme,
            )
          : null,
    ),
  );

  Widget saveHistory() => SettingsSwitchItem(
    icon: Icons.history_toggle_off_outlined,
    title: context.l10n.settingsSaveDownloadHistory,
    subtitle: context.l10n.settingsSaveDownloadHistorySubtitle,
    value: settings.saveDownloadHistory,
    onChanged: (enabled) {
      if (enabled) {
        ref.read(settingsProvider.notifier).setSaveDownloadHistory(true);
        return;
      }

      final hasHistory = ref.read(downloadHistoryProvider).items.isNotEmpty;
      if (hasHistory) {
        page._showDisableHistoryDialog(
          context,
          ref,
          Theme.of(context).colorScheme,
        );
        return;
      }

      ref.read(settingsProvider.notifier).setSaveDownloadHistory(false);
    },
    showDivider: false,
  );

  Widget logging() => SettingsSwitchItem(
    icon: Icons.bug_report_outlined,
    title: context.l10n.optionsDetailedLogging,
    subtitle: settings.enableLogging
        ? context.l10n.optionsDetailedLoggingOn
        : context.l10n.optionsDetailedLoggingOff,
    value: settings.enableLogging,
    onChanged: (v) => ref.read(settingsProvider.notifier).setEnableLogging(v),
    showDivider: false,
  );
}

class _UpdateChannelSelector extends StatelessWidget {
  final String currentChannel;
  final ValueChanged<String> onChanged;
  const _UpdateChannelSelector({
    required this.currentChannel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // The shared row, so the title lines up with the rows around it.
    return SettingsSegmentedRow(
      icon: Icons.new_releases_outlined,
      title: context.l10n.optionsUpdateChannel,
      description: currentChannel == 'preview'
          ? context.l10n.optionsUpdateChannelPreview
          : context.l10n.optionsUpdateChannelStable,
      labels: {
        'stable': context.l10n.channelStable,
        'preview': context.l10n.channelPreview,
      },
      selected: currentChannel == 'preview' ? 'preview' : 'stable',
      onChanged: onChanged,
      footer: Row(
        children: [
          AppIcon(
            Icons.info_outline,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.optionsUpdateChannelWarning,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VerificationBrowserModeSelector extends StatelessWidget {
  final String currentMode;
  final ValueChanged<String> onChanged;

  const _VerificationBrowserModeSelector({
    required this.currentMode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final external = currentMode == 'external_first';
    return SettingsSegmentedRow(
      icon: Icons.open_in_browser,
      title: context.l10n.extensionVerificationBrowserTitle,
      description: external
          ? context.l10n.extensionVerificationBrowserSubtitleExternal
          : context.l10n.extensionVerificationBrowserSubtitleInApp,
      labels: {
        'external_first': context.l10n.extensionVerificationBrowserExternal,
        'in_app_first': context.l10n.extensionVerificationBrowserInApp,
      },
      selected: external ? 'external_first' : 'in_app_first',
      onChanged: onChanged,
      showDivider: true,
    );
  }
}
