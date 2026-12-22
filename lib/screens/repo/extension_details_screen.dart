import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/screens/settings/extension_detail_page.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/top_bar_frost.dart' show desktopRowFrost;
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderCircleButton, HeaderFilledButton, HeaderMetaItem, HeaderMetaRow;
import 'package:mornye/widgets/desktop/detail_header.dart'
    show desktopDetailBottomInset;
import 'package:mornye/widgets/desktop/track_table.dart' show TrackTableLayout;
import 'package:mornye/widgets/radio/radio_common.dart'
    show RadioSectionHeading;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/extension_repo_card.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/extension_icon_image.dart';

/// Material on a phone, where the page is set out as a Settings page.
/// Mornye, tablets, TV (directional navigation) and desktop keep theirs.
bool _plainDetails(BuildContext context) =>
    !context.isMornye &&
    !isDesktopPlatform &&
    MediaQuery.navigationModeOf(context) != NavigationMode.directional &&
    MediaQuery.sizeOf(context).shortestSide < 600;

class ExtensionDetailsScreen extends ConsumerStatefulWidget {
  final RepoExtension extension;

  const ExtensionDetailsScreen({super.key, required this.extension});

  @override
  ConsumerState<ExtensionDetailsScreen> createState() =>
      _ExtensionDetailsScreenState();
}

class _ExtensionDetailsScreenState
    extends ConsumerState<ExtensionDetailsScreen> {
  /// The repository picked to install from, while not installed.
  String? _installSource;

  @override
  Widget build(BuildContext context) {
    final storeState = ref.watch(repoProvider);

    final id = widget.extension.id.toLowerCase();
    final merged =
        storeState.extensions
            .where((e) => e.id.toLowerCase() == id)
            .firstOrNull ??
        widget.extension;
    final chosen = !merged.isInstalled && _installSource != null
        ? merged.sourceEntry(_installSource!)
        : null;
    final liveExtension = chosen?.copyWith(sources: merged.sources) ?? merged;
    final canChangeSource =
        merged.sources.length > 1 ||
        (merged.sourceMissing && merged.sources.isNotEmpty);
    final showRepository =
        storeState.hasMultipleRepositories || merged.sourceMissing;

    final isDownloading = storeState.busyIds.contains(liveExtension.id);
    final colorScheme = Theme.of(context).colorScheme;
    // Material's failure row has no card margin; it keeps the cards' edges.
    final noticePadding =
        const EdgeInsets.fromLTRB(16, 0, 16, 16) +
        EdgeInsets.symmetric(horizontal: wideListInset(context)) +
        (materialRefreshedLayout(context)
            ? const EdgeInsets.all(4)
            : EdgeInsets.zero);

    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktop(
        context,
        liveExtension,
        sourceMissing: merged.sourceMissing,
        canChangeSource: canChangeSource,
        showRepository: showRepository,
        isDownloading: isDownloading,
      );
    }
    if (_plainDetails(context)) {
      return _buildPhone(
        context,
        liveExtension,
        sourceMissing: merged.sourceMissing,
        canChangeSource: canChangeSource,
        showRepository: showRepository,
        isDownloading: isDownloading,
      );
    }

    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            _buildAppBar(context, liveExtension, colorScheme),
            _buildInfoCard(context, liveExtension, colorScheme, isDownloading),
            if (merged.sourceMissing)
              SliverToBoxAdapter(
                child: Padding(
                  padding: noticePadding,
                  child: ErrorCard(
                    key: const ValueKey('store-source-missing'),
                    error: canChangeSource
                        ? context.l10n.storeSourceMissing
                        : context.l10n.storeSourceMissingNoOther,
                    colorScheme: colorScheme,
                  ),
                ),
              ),
            // The store row warns about this too; say it before Install.
            if (liveExtension.requiresNewerApp)
              SliverToBoxAdapter(
                child: Padding(
                  padding: noticePadding,
                  child: ErrorCard(
                    key: const ValueKey('store-requires-newer-app'),
                    error: context.l10n.storeRequiresNewerApp(
                      liveExtension.minAppVersion ?? '',
                    ),
                    colorScheme: colorScheme,
                  ),
                ),
              ),
            _buildSectionHeader(
              context,
              context.l10n.aboutTitle,
              Icons.info_outline,
              colorScheme,
            ),
            _buildDescription(context, liveExtension, colorScheme),

            if (liveExtension.tags.isNotEmpty) ...[
              _buildSectionHeader(
                context,
                context.l10n.extensionDetailsTags,
                Icons.tag,
                colorScheme,
              ),
              _buildTags(context, liveExtension, colorScheme),
            ],

            _buildSectionHeader(
              context,
              context.l10n.extensionDetailsInformation,
              Icons.table_chart_outlined,
              colorScheme,
            ),
            _buildMetadataTable(
              context,
              liveExtension,
              colorScheme,
              showRepository: showRepository,
              onChangeRepository: canChangeSource
                  ? () => _changeRepository(liveExtension)
                  : null,
            ),

            _buildSectionHeader(
              context,
              context.l10n.extensionCapabilities,
              Icons.extension_outlined,
              colorScheme,
            ),
            _buildCapabilities(context, liveExtension, colorScheme),

            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// The page on a Material phone, set out as the installed extension's
  /// page: the name as the page title, the icon beside its version and kind,
  /// one strong action, the description folded to a few lines, the facts and
  /// capabilities as connected groups, and Uninstall last as a quiet row.
  Widget _buildPhone(
    BuildContext context,
    RepoExtension ext, {
    required bool sourceMissing,
    required bool canChangeSource,
    required bool showRepository,
    required bool isDownloading,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final l10n = context.l10n;
    // The installed copy, whose own page holds its switch and settings.
    final id = ext.id.toLowerCase();
    final installed = ext.isInstalled
        ? ref
              .watch(extensionProvider)
              .extensions
              .where((e) => e.id.toLowerCase() == id)
              .firstOrNull
        : null;
    final VoidCallback? openInstalled = installed == null
        ? null
        : () => pushPage<void>(
            context,
            (_) => ExtensionDetailPage(extensionId: installed.id),
          );

    final Widget action;
    if (isDownloading) {
      action = SizedBox(
        height: tokens.minTouchTarget,
        child: Center(child: AppLoadingIndicator(color: colorScheme.primary)),
      );
    } else {
      final (icon, label, onPressed) = ext.hasUpdate
          ? (
              Icons.update,
              '${l10n.storeUpdate} v${ext.version}',
              () => _updateExtension(ext),
            )
          : !ext.isInstalled
          ? (Icons.download, l10n.storeInstall, () => _installExtension(ext))
          : openInstalled != null
          ? (Icons.tune, l10n.extensionSettings, openInstalled)
          : (Icons.check, l10n.storeInstalled, null);
      action = ExpressiveButtonGroup(
        flexible: const {0},
        spacing: tokens.gapMd,
        slotWidth: tokens.minTouchTarget,
        children: [
          HeaderFilledButton(icon: icon, label: label, onPressed: onPressed),
          // While an update waits, the settings stay one tap away.
          if (ext.hasUpdate && openInstalled != null)
            HeaderCircleButton(
              icon: Icons.tune,
              tooltip: l10n.extensionSettings,
              onPressed: openInstalled,
            ),
        ],
      );
    }

    const iconSide = 64.0;
    final fallback = ColoredBox(
      color: colorScheme.surfaceContainerHigh,
      child: Center(
        child: Icon(
          _getCategoryIcon(ext.category),
          size: 30,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final head = Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox.square(
            dimension: iconSide,
            child: ext.iconUrl != null && ext.iconUrl!.isNotEmpty
                ? Image(
                    image: ExtensionIconImage(
                      NetworkImage(ext.iconUrl!),
                      extent:
                          (iconSide * MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                    ),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallback,
                  )
                : fallback,
          ),
        ),
        SizedBox(width: tokens.gapLg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.extensionsVersion(ext.version),
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  _getCategoryName(context, ext.category),
                  if (ext.isInstalled && !ext.hasUpdate) l10n.storeInstalled,
                ].join(' · '),
                style: quiet,
              ),
            ],
          ),
        ),
      ],
    );

    final capabilities = [
      if (ext.category == 'metadata' || ext.category == 'integration')
        (Icons.search, l10n.extensionMetadataProvider),
      if (ext.category == 'download')
        (Icons.download, l10n.extensionDownloadProvider),
      if (ext.category == 'lyrics')
        (Icons.lyrics, l10n.extensionLyricsProvider),
      if (ext.category == 'utility')
        (Icons.build, l10n.extensionUtilityFunctions),
    ];

    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: ext.displayName),
            SliverLayoutInfoBuilder(
              select: (constraints) => constraints.crossAxisExtent,
              builder: (context, width) => SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    settingsHorizontalInset(context, width),
                    8,
                    settingsHorizontalInset(context, width),
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      head,
                      // Said before the action they bear on.
                      if (sourceMissing) ...[
                        SizedBox(height: tokens.gapLg),
                        ErrorCard(
                          key: const ValueKey('store-source-missing'),
                          inline: true,
                          icon: Icons.link_off,
                          error: canChangeSource
                              ? l10n.storeSourceMissing
                              : l10n.storeSourceMissingNoOther,
                          colorScheme: colorScheme,
                        ),
                      ],
                      if (ext.requiresNewerApp) ...[
                        SizedBox(height: tokens.gapLg),
                        ErrorCard(
                          key: const ValueKey('store-requires-newer-app'),
                          inline: true,
                          icon: Icons.system_update,
                          error: l10n.storeRequiresNewerApp(
                            ext.minAppVersion ?? '',
                          ),
                          colorScheme: colorScheme,
                        ),
                      ],
                      SizedBox(height: tokens.gapXl),
                      action,
                      if (ext.description.isNotEmpty) ...[
                        SizedBox(height: tokens.gapXl),
                        ExtensionDescription(text: ext.description),
                      ],
                      if (ext.tags.isNotEmpty) ...[
                        SizedBox(height: tokens.gapSm),
                        Text(ext.tags.join(' · '), style: quiet),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            ...settingsSectionSlivers(
              title: l10n.extensionDetailsInformation,
              connected: true,
              children: [
                _MetadataRow(
                  label: l10n.extensionUpdated,
                  value: ext.updatedAt.isNotEmpty
                      ? _formatDate(context, ext.updatedAt)
                      : '-',
                  colorScheme: colorScheme,
                ),
                _MetadataRow(
                  label: l10n.extensionId,
                  value: ext.id,
                  colorScheme: colorScheme,
                ),
                _MetadataRow(
                  label: l10n.extensionMinAppVersion,
                  value: ext.minAppVersion ?? l10n.storeAnyVersion,
                  colorScheme: colorScheme,
                ),
                if (showRepository)
                  _MetadataRow(
                    key: const ValueKey('store-extension-repository'),
                    label: l10n.storeExtensionRepository,
                    value: ext.registryName.isEmpty
                        ? ext.registryUrl
                        : ext.registryName,
                    colorScheme: colorScheme,
                    onTap: canChangeSource
                        ? () => _changeRepository(ext)
                        : null,
                    tapLabel: l10n.storeChangeRepoTooltip,
                  ),
              ],
            ),
            if (capabilities.isNotEmpty)
              ...settingsSectionSlivers(
                title: l10n.extensionCapabilities,
                connected: true,
                children: [
                  for (final (icon, title) in capabilities)
                    SettingsItem(icon: icon, title: title),
                ],
              ),
            // Last and quiet: a red label on the group fill, no outline.
            if (ext.isInstalled) ...[
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
              SliverToBoxAdapter(
                child: SettingsGroup(
                  connected: true,
                  children: [
                    SettingsItem(
                      icon: Icons.delete_outline,
                      iconColor: colorScheme.error,
                      title: l10n.extensionsUninstall,
                      titleColor: colorScheme.error,
                      onTap: () => _uninstallExtension(ext),
                      showChevron: false,
                      showDivider: false,
                    ),
                  ],
                ),
              ),
            ],
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// The page on a Mornye computer, laid out as an album page: a floating
  /// back button, the icon beside a 26 pt name, 12 pt details and the album's
  /// Play pill, then 15 pt sections on the window background.
  Widget _buildDesktop(
    BuildContext context,
    RepoExtension ext, {
    required bool sourceMissing,
    required bool canChangeSource,
    required bool showRepository,
    required bool isDownloading,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    final inset = wideListInset(context) + TrackTableLayout.albumListInset;
    final body = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      color: colors.onSurface,
    );
    Widget section(String title, Widget child) => SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: RadioSectionHeading(title: title, inset: inset),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          sliver: SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: child,
              ),
            ),
          ),
        ),
      ],
    );
    Widget notice(Key key, String text) => Padding(
      key: key,
      padding: EdgeInsets.fromLTRB(inset, 0, inset, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              CupertinoIcons.exclamationmark_triangle_fill,
              size: 14,
              color: colors.error,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: body?.copyWith(fontSize: 12))),
        ],
      ),
    );

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            automaticallyImplyLeading: false,
            toolbarHeight: 52,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            flexibleSpace: desktopRowFrost(context),
            leadingWidth: 64,
            leading: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: HeaderCircleButton(
                  icon: CupertinoIcons.back,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  buttonSize: 36,
                  iconSize: 18,
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, 20),
              child: _buildDesktopHeader(context, ext, isDownloading),
            ),
          ),
          if (sourceMissing)
            SliverToBoxAdapter(
              child: notice(
                const ValueKey('store-source-missing'),
                canChangeSource
                    ? l10n.storeSourceMissing
                    : l10n.storeSourceMissingNoOther,
              ),
            ),
          if (ext.requiresNewerApp)
            SliverToBoxAdapter(
              child: notice(
                const ValueKey('store-requires-newer-app'),
                l10n.storeRequiresNewerApp(ext.minAppVersion ?? ''),
              ),
            ),
          section(
            l10n.aboutTitle,
            Text(ext.description, style: body?.copyWith(height: 1.4)),
          ),
          if (ext.tags.isNotEmpty)
            section(
              l10n.extensionDetailsTags,
              Text(
                ext.tags.join(' · '),
                style: body?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          section(
            l10n.extensionDetailsInformation,
            Wrap(
              spacing: 40,
              runSpacing: 14,
              children: [
                _DesktopInfoCell(
                  label: l10n.extensionUpdated,
                  value: ext.updatedAt.isNotEmpty
                      ? _formatDate(context, ext.updatedAt)
                      : '-',
                ),
                _DesktopInfoCell(label: l10n.extensionId, value: ext.id),
                _DesktopInfoCell(
                  label: l10n.extensionMinAppVersion,
                  value: ext.minAppVersion ?? l10n.storeAnyVersion,
                ),
                if (showRepository)
                  _DesktopInfoCell(
                    key: const ValueKey('store-extension-repository'),
                    label: l10n.storeExtensionRepository,
                    value: ext.registryName.isEmpty
                        ? ext.registryUrl
                        : ext.registryName,
                    onTap: canChangeSource
                        ? () => _changeRepository(ext)
                        : null,
                    tapLabel: l10n.storeChangeRepoTooltip,
                  ),
              ],
            ),
          ),
          section(
            l10n.extensionCapabilities,
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  for (final (label, enabled, last) in [
                    (
                      l10n.extensionMetadataProvider,
                      ext.category == 'metadata' ||
                          ext.category == 'integration',
                      false,
                    ),
                    (
                      l10n.extensionDownloadProvider,
                      ext.category == 'download',
                      false,
                    ),
                    (
                      l10n.extensionLyricsProvider,
                      ext.category == 'lyrics',
                      false,
                    ),
                    (
                      l10n.extensionUtilityFunctions,
                      ext.category == 'utility',
                      true,
                    ),
                  ])
                    _DesktopCapabilityRow(
                      label: label,
                      enabled: enabled,
                      showRule: !last,
                    ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: SizedBox(height: desktopDetailBottomInset),
          ),
        ],
      ),
    );
  }

  /// The icon beside the name and details, the actions on its bottom edge.
  Widget _buildDesktopHeader(
    BuildContext context,
    RepoExtension ext,
    bool isDownloading,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    const side = 128.0;
    final corners = BorderRadius.circular(28);
    // Opaque, so the shadow under the tile does not show through it.
    final fallback = ColoredBox(
      color: Color.alphaBlend(
        colors.onSurface.withValues(alpha: 0.07),
        theme.scaffoldBackgroundColor,
      ),
      child: Center(
        child: Icon(
          mornyeIconFor(_getCategoryIcon(ext.category)),
          size: 56,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    final Widget actions;
    if (isDownloading) {
      actions = const SizedBox(
        width: 130,
        height: 36,
        child: Center(child: AppLoadingIndicator(size: 18, strokeWidth: 2)),
      );
    } else if (ext.hasUpdate) {
      actions = HeaderFilledButton(
        icon: CupertinoIcons.arrow_clockwise,
        label: '${l10n.storeUpdate} v${ext.version}',
        onPressed: () => _updateExtension(ext),
      );
    } else if (ext.isInstalled) {
      actions = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          HeaderFilledButton(
            icon: CupertinoIcons.check_mark,
            label: l10n.storeInstalled,
            tonal: true,
            onPressed: null,
          ),
          HeaderCircleButton(
            icon: CupertinoIcons.trash,
            tooltip: l10n.extensionsUninstall,
            tonal: true,
            onPressed: () => _uninstallExtension(ext),
          ),
        ],
      );
    } else {
      actions = HeaderFilledButton(
        icon: CupertinoIcons.arrow_down_circle,
        label: l10n.storeInstall,
        onPressed: () => _installExtension(ext),
      );
    }
    return SizedBox(
      height: side,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: ShapeDecoration(
              shape: RoundedSuperellipseBorder(borderRadius: corners),
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRSuperellipse(
              borderRadius: corners,
              child: SizedBox.square(
                dimension: side,
                child: ext.iconUrl != null && ext.iconUrl!.isNotEmpty
                    ? Image(
                        image: ExtensionIconImage(
                          NetworkImage(ext.iconUrl!),
                          extent:
                              (side * MediaQuery.devicePixelRatioOf(context))
                                  .ceil(),
                        ),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => fallback,
                      )
                    : fallback,
              ),
            ),
          ),
          const SizedBox(width: 28),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 6),
                Text(
                  ext.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: colors.onSurface,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                HeaderMetaRow(
                  items: [
                    HeaderMetaItem(_getCategoryName(context, ext.category)),
                    HeaderMetaItem('v${ext.version}'),
                  ],
                ),
                const Spacer(),
                actions,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    RepoExtension ext,
    ColorScheme colorScheme,
  ) {
    final edgeInset = detailHeaderEdgeInset(context);
    return SliverAppBar(
      expandedHeight: 200,
      pinned: true,
      stretch: true,
      backgroundColor: colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      flexibleSpace: FlexibleSpaceBar(
        background: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: kToolbarHeight),
            child: Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                color: colorScheme.surfaceContainerHighest,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: ext.iconUrl != null && ext.iconUrl!.isNotEmpty
                    ? Image(
                        image: ExtensionIconImage(
                          NetworkImage(ext.iconUrl!),
                          extent: (100 * MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                        ),
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            _buildFallbackIcon(ext, colorScheme, 50),
                      )
                    : _buildFallbackIcon(ext, colorScheme, 50),
              ),
            ),
          ),
        ),
      ),
      leadingWidth: kToolbarHeight + edgeInset,
      leading: Padding(
        padding: EdgeInsetsDirectional.only(start: edgeInset),
        child: AppIconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: Icon(context.isMornye ? CupertinoIcons.back : Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
    );
  }

  Widget _buildFallbackIcon(
    RepoExtension ext,
    ColorScheme colorScheme,
    double size,
  ) {
    return Container(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        context.isMornye
            ? mornyeIconFor(_getCategoryIcon(ext.category))
            : _getCategoryIcon(ext.category),
        size: size,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildInfoCard(
    BuildContext context,
    RepoExtension ext,
    ColorScheme colorScheme,
    bool isDownloading,
  ) {
    return SliverToBoxAdapter(
      child: Padding(
        padding:
            const EdgeInsets.all(16) +
            EdgeInsets.symmetric(horizontal: wideListInset(context)),
        child: ExtensionRepoCard(
          color: colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ext.displayName,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colorScheme.onSurface,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    // Only the installed state is emphasized.
                    _Badge(
                      label: 'v${ext.version}',
                      color: colorScheme.surfaceContainerHighest,
                      textColor: colorScheme.onSurfaceVariant,
                    ),
                    _Badge(
                      label: _getCategoryName(context, ext.category),
                      color: colorScheme.surfaceContainerHighest,
                      textColor: colorScheme.onSurfaceVariant,
                    ),
                    if (ext.isInstalled)
                      _Badge(
                        label: context.l10n.storeInstalled,
                        color: colorScheme.primaryContainer,
                        textColor: colorScheme.onPrimaryContainer,
                        icon: Icons.check,
                      ),
                  ],
                ),

                const SizedBox(height: 24),

                if (isDownloading)
                  Center(child: AppLoadingIndicator(color: colorScheme.primary))
                else ...[
                  if (ext.hasUpdate)
                    ExpressiveButton(
                      onPressed: () => _updateExtension(ext),
                      icon: Icon(
                        context.isMornye
                            ? CupertinoIcons.arrow_clockwise
                            : Icons.update,
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      child: Text(
                        '${context.l10n.storeUpdate} v${ext.version}',
                      ),
                    )
                  else if (ext.isInstalled)
                    Row(
                      children: [
                        Expanded(
                          child: ExpressiveButton(
                            outlined: true,
                            onPressed: null,
                            icon: Icon(
                              context.isMornye
                                  ? CupertinoIcons.check_mark
                                  : Icons.check,
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 52),
                            ),
                            child: Text(context.l10n.storeInstalled),
                          ),
                        ),
                        const SizedBox(width: 12),
                        AppIconButton.filled(
                          onPressed: () => _uninstallExtension(ext),
                          icon: Icon(
                            context.isMornye
                                ? CupertinoIcons.trash
                                : Icons.delete_outline,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: colorScheme.errorContainer,
                            foregroundColor: colorScheme.onErrorContainer,
                            minimumSize: const Size(52, 52),
                          ),
                          tooltip: context.l10n.extensionsUninstall,
                        ),
                      ],
                    )
                  else
                    ExpressiveButton(
                      onPressed: () => _installExtension(ext),
                      icon: Icon(
                        context.isMornye
                            ? CupertinoIcons.arrow_down_circle
                            : Icons.download,
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      child: Text(context.l10n.storeInstall),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context,
    String title,
    IconData icon,
    ColorScheme colorScheme,
  ) {
    return SliverToBoxAdapter(
      child: Padding(
        padding:
            const EdgeInsets.fromLTRB(20, 8, 20, 8) +
            EdgeInsets.symmetric(horizontal: wideListInset(context)),
        child: Row(
          children: [
            Icon(
              context.adaptiveIcon(icon),
              size: 20,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDescription(
    BuildContext context,
    RepoExtension ext,
    ColorScheme colorScheme,
  ) {
    return SliverToBoxAdapter(
      child: Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: 24, vertical: 8) +
            EdgeInsets.symmetric(horizontal: wideListInset(context)),
        child: Text(
          ext.description,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            height: 1.5,
            color: colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildTags(
    BuildContext context,
    RepoExtension ext,
    ColorScheme colorScheme,
  ) {
    return SliverToBoxAdapter(
      child: Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: 24, vertical: 8) +
            EdgeInsets.symmetric(horizontal: wideListInset(context)),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ext.tags
              .map(
                (tag) => context.isMornye
                    ? ExtensionRepoCard(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text(
                            tag,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      )
                    : Chip(
                        label: Text(tag),
                        backgroundColor: colorScheme.surfaceContainer,
                        labelStyle: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _buildMetadataTable(
    BuildContext context,
    RepoExtension ext,
    ColorScheme colorScheme, {
    required bool showRepository,
    VoidCallback? onChangeRepository,
  }) {
    return SliverPadding(
      padding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 8) +
          EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverToBoxAdapter(
        child: ExtensionRepoCard(
          color: colorScheme.surfaceContainer,
          radius: 16,
          child: Column(
            children: [
              _MetadataRow(
                label: context.l10n.extensionUpdated,
                value: ext.updatedAt.isNotEmpty
                    ? _formatDate(context, ext.updatedAt)
                    : '-',
                colorScheme: colorScheme,
              ),
              _MetadataRow(
                label: context.l10n.extensionId,
                value: ext.id,
                colorScheme: colorScheme,
              ),
              _MetadataRow(
                label: context.l10n.extensionMinAppVersion,
                value: ext.minAppVersion ?? context.l10n.storeAnyVersion,
                colorScheme: colorScheme,
                isLast: !showRepository,
              ),
              if (showRepository)
                _MetadataRow(
                  key: const ValueKey('store-extension-repository'),
                  label: context.l10n.storeExtensionRepository,
                  value: ext.registryName.isEmpty
                      ? ext.registryUrl
                      : ext.registryName,
                  colorScheme: colorScheme,
                  isLast: true,
                  onTap: onChangeRepository,
                  tapLabel: context.l10n.storeChangeRepoTooltip,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCapabilities(
    BuildContext context,
    RepoExtension ext,
    ColorScheme colorScheme,
  ) {
    final isMetadataProvider =
        ext.category == 'metadata' || ext.category == 'integration';
    final isDownloadProvider = ext.category == 'download';
    final isLyricsProvider = ext.category == 'lyrics';
    final isUtility = ext.category == 'utility';

    return SliverPadding(
      padding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 8) +
          EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverToBoxAdapter(
        child: ExtensionRepoCard(
          color: colorScheme.surfaceContainer,
          radius: 16,
          child: Column(
            children: [
              _CapabilityRow(
                icon: Icons.search,
                label: context.l10n.extensionMetadataProvider,
                enabled: isMetadataProvider,
                colorScheme: colorScheme,
              ),
              _CapabilityRow(
                icon: Icons.download,
                label: context.l10n.extensionDownloadProvider,
                enabled: isDownloadProvider,
                colorScheme: colorScheme,
              ),
              _CapabilityRow(
                icon: Icons.lyrics,
                label: context.l10n.extensionLyricsProvider,
                enabled: isLyricsProvider,
                colorScheme: colorScheme,
              ),
              _CapabilityRow(
                icon: Icons.build,
                label: context.l10n.extensionUtilityFunctions,
                enabled: isUtility,
                colorScheme: colorScheme,
                isLast: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(BuildContext context, String dateStr) {
    try {
      final date = DateTime.parse(dateStr).toLocal();
      final now = DateTime.now();
      // Calendar days, so late yesterday is not today.
      final days = DateTime.utc(
        now.year,
        now.month,
        now.day,
      ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;

      if (days <= 0) {
        return context.l10n.dateToday;
      } else if (days == 1) {
        return context.l10n.dateYesterday;
      } else if (days < 7) {
        return context.l10n.dateDaysAgo(days);
      } else if (days < 30) {
        return context.l10n.dateWeeksAgo(days ~/ 7);
      } else if (days < 365) {
        return context.l10n.dateMonthsAgo(days ~/ 30);
      } else {
        return DateFormat.yMMMd(
          Localizations.localeOf(context).toLanguageTag(),
        ).format(date);
      }
    } catch (_) {
      return dateStr.split('T').first;
    }
  }

  IconData _getCategoryIcon(String category) {
    switch (category) {
      case 'metadata':
        return Icons.label_outline;
      case 'download':
        return Icons.download_outlined;
      case 'utility':
        return Icons.build_outlined;
      case 'lyrics':
        return Icons.lyrics_outlined;
      case 'integration':
        return Icons.link;
      default:
        return Icons.extension;
    }
  }

  String _getCategoryName(BuildContext context, String category) {
    switch (category) {
      case 'metadata':
        return context.l10n.storeCategoryMetadata;
      case 'download':
        return context.l10n.storeCategoryDownload;
      case 'utility':
        return context.l10n.storeCategoryUtility;
      case 'lyrics':
        return context.l10n.storeCategoryLyrics;
      case 'integration':
        return context.l10n.storeCategoryIntegration;
      default:
        return category;
    }
  }

  /// Picks another repository that lists the extension: an installed one
  /// moves its pin (nothing is reinstalled), one not installed installs
  /// from the picked repository.
  Future<void> _changeRepository(RepoExtension ext) async {
    await showAppChoiceSheet<String>(
      context: context,
      title: context.l10n.storeChangeRepoTooltip,
      subtitle: ext.displayName,
      selected: ext.registryUrl,
      choices: [
        for (final source in ext.sources)
          AppChoice(
            source.registryUrl,
            Icons.link,
            source.registryName.isEmpty
                ? source.registryUrl
                : source.registryName,
            subtitle: 'v${source.version}',
          ),
      ],
      onSelected: (url) async {
        if (url == ext.registryUrl) return;
        if (!ext.isInstalled) {
          setState(() => _installSource = url);
          return;
        }
        final l10n = context.l10n;
        await ref
            .read(repoProvider.notifier)
            .changeExtensionSource(ext.id, url);
        final name = ext.sourceEntry(url)?.registryName ?? url;
        if (mounted) {
          showAppSnackBar(
            context,
            content: Text(l10n.storeRepositoryChanged(ext.displayName, name)),
            behavior: SnackBarBehavior.floating,
          );
        }
      },
    );
  }

  Future<void> _installExtension(RepoExtension ext) async {
    final success = await ref
        .read(repoProvider.notifier)
        .installExtensionToDefaultPaths(
          ext.id,
          registryUrl: ext.registryUrl.isEmpty ? null : ext.registryUrl,
        );

    if (mounted) {
      showAppSnackBar(
        context,
        content: Text(
          success
              ? context.l10n.snackbarExtensionInstalled(ext.displayName)
              : _failureMessage(context.l10n.snackbarFailedToInstall),
        ),
        behavior: SnackBarBehavior.floating,
      );
    }
  }

  Future<void> _updateExtension(RepoExtension ext) async {
    final success = await ref
        .read(repoProvider.notifier)
        .updateExtensionToDefaultPaths(ext.id);

    if (mounted) {
      showAppSnackBar(
        context,
        content: Text(
          success
              ? context.l10n.snackbarExtensionUpdated(ext.displayName)
              : _failureMessage(context.l10n.snackbarFailedToUpdate),
        ),
        behavior: SnackBarBehavior.floating,
      );
    }
  }

  /// [failed] with the reason the store or the extension system kept.
  String _failureMessage(String failed) {
    final error =
        ref.read(repoProvider).error ?? ref.read(extensionProvider).error;
    if (error == null || error.trim().isEmpty) return failed;
    return context.l10n.storeActionFailedReason(
      failed,
      context.friendlyError(error),
    );
  }

  Future<void> _uninstallExtension(RepoExtension ext) async {
    final confirm = await showAppConfirmDialog(
      context,
      title: context.l10n.dialogUninstallExtension,
      message: context.l10n.dialogUninstallExtensionMessage(ext.displayName),
      confirmLabel: context.l10n.dialogUninstall,
      destructive: true,
      filled: false,
      cancelIsDefault: true,
      errorConfirm: true,
    );

    if (confirm) {
      final removed = await ref
          .read(extensionProvider.notifier)
          .removeExtension(ext.id);
      if (!mounted) return;
      if (!removed) {
        // Stay on the page: the extension is still installed.
        showAppSnackBar(
          context,
          content: Text(
            context.l10n.extensionRemoveFailed(
              ext.displayName,
              context.friendlyError(ref.read(extensionProvider).error),
            ),
          ),
          behavior: SnackBarBehavior.floating,
        );
        return;
      }
      await ref.read(repoProvider.notifier).refresh();
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.extensionRemoved(ext.displayName)),
          behavior: SnackBarBehavior.floating,
        );
        Navigator.pop(context);
      }
    }
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  final Color textColor;
  final IconData? icon;

  const _Badge({
    required this.label,
    required this.color,
    required this.textColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: textColor),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  final String label;
  final String value;
  final ColorScheme colorScheme;
  final bool isLast;

  /// Makes the row a button (with a chevron) announced as [tapLabel].
  final VoidCallback? onTap;
  final String? tapLabel;

  const _MetadataRow({
    super.key,
    required this.label,
    required this.value,
    required this.colorScheme,
    this.isLast = false,
    this.onTap,
    this.tapLabel,
  });

  @override
  Widget build(BuildContext context) {
    // A Material phone: a boxed Settings row, the label as its title and
    // the value as quiet trailing text.
    final phone = _plainDetails(context);
    final textTheme = Theme.of(context).textTheme;
    Widget row = Padding(
      padding: phone
          ? EdgeInsets.symmetric(
              horizontal: context.tokens.rowPaddingH,
              vertical: 14,
            )
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: phone
                ? textTheme.bodyLarge?.copyWith(color: colorScheme.onSurface)
                : TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 14),
          ),
          if (phone) SizedBox(width: context.tokens.gapLg),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: phone
                  ? textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    )
                  : TextStyle(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(
              context.isMornye ? CupertinoIcons.forward : Icons.chevron_right,
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    if (onTap != null) {
      row = Semantics(
        button: true,
        hint: tapLabel,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: context.tokens.minTouchTarget,
            ),
            child: row,
          ),
        ),
      );
    }
    return Column(
      children: [
        row,
        // Material groups rows by the card alone; dividers are Mornye's.
        if (!isLast && context.isMornye)
          Divider(
            height: 1,
            thickness: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
            indent: 16,
            endIndent: 16,
          ),
      ],
    );
  }
}

/// A fact of the desktop Information section: an 11 pt gray label over a
/// 13 pt value. With [onTap] the value is an accent link with a chevron.
class _DesktopInfoCell extends StatelessWidget {
  const _DesktopInfoCell({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.tapLabel,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final String? tapLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final onTap = this.onTap;
    final valueColor = onTap == null ? colors.onSurface : colors.primary;
    Widget cell = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 120, maxWidth: 280),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    color: valueColor,
                  ),
                ),
              ),
              if (onTap != null)
                Icon(CupertinoIcons.forward, size: 13, color: valueColor),
            ],
          ),
        ],
      ),
    );
    if (onTap != null) {
      cell = Semantics(
        button: true,
        hint: tapLabel,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: cell,
          ),
        ),
      );
    }
    return cell;
  }
}

/// A capability of the desktop page: a 13 pt name after an accent check, or
/// grayed after a dash, over a hairline.
class _DesktopCapabilityRow extends StatelessWidget {
  const _DesktopCapabilityRow({
    required this.label,
    required this.enabled,
    required this.showRule,
  });

  final String label;
  final bool enabled;
  final bool showRule;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      height: 32,
      decoration: showRule
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: colors.onSurface.withValues(alpha: 0.15),
                ),
              ),
            )
          : null,
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Icon(
              enabled ? CupertinoIcons.check_mark : CupertinoIcons.minus,
              size: 15,
              color: enabled ? colors.primary : colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                color: enabled ? colors.onSurface : colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CapabilityRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool enabled;
  final ColorScheme colorScheme;
  final bool isLast;

  const _CapabilityRow({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.colorScheme,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(
                context.adaptiveIcon(icon),
                size: 20,
                color: enabled ? colorScheme.primary : colorScheme.outline,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: colorScheme.onSurface, fontSize: 14),
                ),
              ),
              Icon(
                context.isMornye
                    ? (enabled
                          ? CupertinoIcons.check_mark_circled
                          : CupertinoIcons.clear_circled)
                    : (enabled ? Icons.check_circle : Icons.cancel_outlined),
                size: 20,
                color: enabled ? colorScheme.primary : colorScheme.outline,
              ),
            ],
          ),
        ),
        if (!isLast && context.isMornye)
          Divider(
            height: 1,
            thickness: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
            indent: 16,
            endIndent: 16,
          ),
      ],
    );
  }
}
