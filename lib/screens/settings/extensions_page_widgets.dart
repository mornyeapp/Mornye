part of 'extensions_page.dart';

class _ExtensionItem extends StatelessWidget {
  final Extension extension;
  final ExtensionHealthStatus? healthStatus;
  final bool showDivider;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  const _ExtensionItem({
    required this.extension,
    this.healthStatus,
    required this.showDivider,
    required this.onTap,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasError = extension.status == 'error';
    final serviceHealthStatus = extension.hasServiceHealth
        ? healthStatus?.status
        : null;
    final serviceHealthColor = serviceHealthStatus == null
        ? null
        : extensionHealthColor(context, serviceHealthStatus);
    // A Material phone keeps the accent off the tiles; errors keep theirs.
    final neutral = materialPhoneLayout(context) && !hasError;

    return ExtensionRow(
      showDivider: showDivider,
      onTap: onTap,
      avatar: context.isMornye
          ? null
          : ExtensionAvatar(
              filePath: extension.iconPath,
              fallbackIcon: hasError ? Icons.error_outline : Icons.extension,
              background: hasError
                  ? colorScheme.errorContainer
                  : neutral
                  ? colorScheme.surfaceContainerHigh
                  : colorScheme.primaryContainer,
              foreground: hasError
                  ? colorScheme.error
                  : neutral
                  ? colorScheme.onSurfaceVariant
                  : colorScheme.onPrimaryContainer,
            ),
      title: Text(extension.displayName),
      subtitle: Text.rich(
        hasError
            ? TextSpan(
                text: context.friendlyError(
                  extension.errorMessage,
                  fallback: context.l10n.extensionsErrorLoading,
                ),
              )
            : TextSpan(
                text: 'v${extension.version}',
                children: [
                  if (serviceHealthStatus != null) ...[
                    const TextSpan(text: ' · '),
                    TextSpan(
                      text: _extensionHealthLabel(context, serviceHealthStatus),
                      style: TextStyle(color: serviceHealthColor),
                    ),
                  ],
                ],
              ),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: hasError ? colorScheme.error : colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: AppSwitch(
        value: extension.enabled,
        semanticLabel: extension.displayName,
        onChanged: hasError ? null : onToggle,
      ),
    );
  }
}

String _extensionHealthLabel(BuildContext context, String status) {
  switch (status) {
    case 'online':
      return context.l10n.extensionHealthOnline;
    case 'degraded':
      return context.l10n.extensionHealthDegraded;
    case 'offline':
      return context.l10n.extensionHealthOffline;
    default:
      return context.l10n.extensionHealthUnknown;
  }
}

enum _PriorityLink { download, fallback, metadata }

// Health and settings updates keep the installed list. Read its capabilities
// once per list, in install order, for the links and both pickers.
final _extensionChoices = Provider.autoDispose((ref) {
  final installed = ref.watch(extensionProvider.select((s) => s.extensions));
  final search = <Extension>[];
  final feed = <Extension>[];
  var download = false;
  var metadata = false;
  for (final ext in installed) {
    if (!ext.enabled) continue;
    if (ext.hasCustomSearch) search.add(ext);
    if (ext.hasHomeFeed) feed.add(ext);
    download |= ext.hasDownloadProvider;
    metadata |= ext.hasMetadataProvider;
  }
  return (search: search, feed: feed, download: download, metadata: metadata);
});

class _ExtensionPriorityLink extends ConsumerWidget {
  const _ExtensionPriorityLink(this.kind);

  final _PriorityLink kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final metadata = kind == _PriorityLink.metadata;
    final enabled = ref.watch(
      _extensionChoices.select(
        (choices) => metadata ? choices.metadata : choices.download,
      ),
    );
    final autoFallbackOff =
        kind == _PriorityLink.fallback &&
        !ref.watch(settingsProvider.select((s) => s.autoFallback));
    final (icon, title, subtitle, page) = switch (kind) {
      _PriorityLink.download => (
        Icons.download,
        l10n.extensionsDownloadPriority,
        l10n.extensionsDownloadPrioritySubtitle,
        const ProviderPriorityPage(),
      ),
      _PriorityLink.fallback => (
        Icons.alt_route,
        l10n.extensionsFallbackTitle,
        l10n.extensionsFallbackSubtitle,
        const DownloadFallbackExtensionsPage(),
      ),
      _PriorityLink.metadata => (
        Icons.search,
        l10n.extensionsMetadataPriority,
        l10n.extensionsMetadataPrioritySubtitle,
        const MetadataProviderPriorityPage(),
      ),
    };

    // The standard row keeps these links in line with the other settings
    // rows of the group in both styles.
    return SettingsDimmed(
      enabled: enabled,
      child: SettingsItem(
        icon: icon,
        title: title,
        subtitle: enabled
            ? [
                subtitle,
                if (autoFallbackOff) l10n.downloadFallbackNeedsAutoFallback,
              ].join('\n\n')
            : metadata
            ? l10n.extensionsNoMetadataProvider
            : l10n.extensionsNoDownloadProvider,
        onTap: enabled ? () => pushPage<void>(context, (_) => page) : null,
      ),
    );
  }
}

class _ExtensionSelector extends ConsumerWidget {
  const _ExtensionSelector.search() : search = true;
  const _ExtensionSelector.feed() : search = false;

  final bool search;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final saved = ref.watch(
      settingsProvider.select(
        (s) => search ? s.searchProvider : s.homeFeedProvider,
      ),
    );
    final title = search
        ? l10n.extensionsSearchProvider
        : l10n.extensionsHomeFeedProvider;
    // A new choice may leave the visible row unchanged. Read the full list
    // on tap so the sheet still offers it.
    final (id, subtitle, enabled) = ref.watch(
      _extensionChoices.select((choices) {
        if (search) {
          final selected = resolveSearchExtension(choices.search, saved);
          if (selected == null) {
            return (null, l10n.extensionsNoCustomSearch, false);
          }
          if (selected.id == saved) return (saved, selected.displayName, true);
          return (
            null,
            '${l10n.extensionsHomeFeedAuto} (${selected.displayName})',
            true,
          );
        }
        final id = saved == '' ? null : saved;
        final label = switch (id) {
          AppSettings.homeFeedProviderOff => l10n.extensionsHomeFeedOff,
          _ when choices.feed.isEmpty => l10n.extensionsNoHomeFeedExtensions,
          null => l10n.extensionsHomeFeedAuto,
          _ =>
            choices.feed.where((e) => e.id == id).firstOrNull?.displayName ??
                id,
        };
        // Off and Auto stay available even with no installed feed.
        return (id, label, true);
      }),
    );
    final row = SettingsItem(
      icon: search ? Icons.manage_search : Icons.explore_outlined,
      title: title,
      subtitle: subtitle,
      showDivider: search,
      onTap: enabled ? () => _showPicker(context, ref, title, id) : null,
    );
    return search ? SettingsDimmed(enabled: enabled, child: row) : row;
  }

  void _showPicker(
    BuildContext context,
    WidgetRef ref,
    String title,
    String? selectedId,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final choices = ref.read(_extensionChoices);
    final extensions = search ? choices.search : choices.feed;
    final automatic = search
        ? resolveSearchExtension(extensions)?.displayName
        : null;

    void choose(String? id) {
      final settings = ref.read(settingsProvider.notifier);
      if (search) {
        settings.setSearchProvider(id);
      } else {
        settings.setHomeFeedProvider(id);
        final feed = ref.read(exploreProvider.notifier);
        if (id == AppSettings.homeFeedProviderOff) {
          feed.clear();
        } else {
          feed.refresh();
        }
      }
    }

    showAppScrollableBottomSheet<void>(
      context: context,
      title: title,
      subtitle: search
          ? context.l10n.extensionsSearchProviderDescription
          : context.l10n.extensionsHomeFeedDescription,
      builder: (ctx, controller) {
        final l10n = ctx.l10n;
        AppSheetOption option({
          required String? id,
          required String title,
          required String subtitle,
          required IconData icon,
          required Color color,
        }) {
          final checked = id == selectedId;
          return AppSheetOption(
            leading: AppIcon(icon, color: color),
            title: Text(title),
            subtitle: Text(subtitle),
            selected: !search && id == null ? null : checked,
            trailing: AppIcon(
              checked ? Icons.check_circle : Icons.circle_outlined,
              color: checked ? colorScheme.primary : colorScheme.outline,
            ),
            onTap: () {
              choose(id);
              Navigator.pop(ctx);
            },
          );
        }

        return SingleChildScrollView(
          controller: controller,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSheetOptions(
                children: [
                  option(
                    id: null,
                    icon: Icons.auto_awesome,
                    color: colorScheme.primary,
                    title: l10n.extensionsHomeFeedAuto,
                    subtitle: automatic ?? l10n.extensionsHomeFeedAutoSubtitle,
                  ),
                  if (!search)
                    option(
                      id: AppSettings.homeFeedProviderOff,
                      icon: Icons.block,
                      color: colorScheme.error,
                      title: l10n.extensionsHomeFeedOff,
                      subtitle: l10n.extensionsHomeFeedOffSubtitle,
                    ),
                  if (!search && extensions.isEmpty)
                    AppSheetOption(
                      enabled: false,
                      leading: AppIcon(
                        Icons.extension_off,
                        color: colorScheme.outline,
                      ),
                      title: Text(l10n.extensionsNoHomeFeedExtensions),
                    ),
                  for (final ext in extensions)
                    option(
                      id: ext.id,
                      icon: Icons.extension,
                      color: colorScheme.secondary,
                      title: ext.displayName,
                      subtitle: search
                          ? ext.searchBehavior?.placeholder ??
                                l10n.extensionsCustomSearch
                          : l10n.extensionsHomeFeedUse(ext.displayName),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }
}
