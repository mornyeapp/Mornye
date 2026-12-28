part of 'download_settings_page.dart';

class _RegionPickerSheet extends StatefulWidget {
  const _RegionPickerSheet({
    required this.regions,
    required this.selected,
    required this.countryNameOf,
    required this.onSelected,
    required this.scrollController,
  });

  final List<String> regions;
  final String selected;
  final String Function(BuildContext context, String code) countryNameOf;
  final ValueChanged<String> onSelected;
  final ScrollController scrollController;

  @override
  State<_RegionPickerSheet> createState() => _RegionPickerSheetState();
}

class _RegionPickerSheetState extends State<_RegionPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final query = _query.trim().toLowerCase();
    final matches = query.isEmpty
        ? widget.regions
        : widget.regions.where((code) {
            if (code.toLowerCase().contains(query)) return true;
            return widget
                .countryNameOf(context, code)
                .toLowerCase()
                .contains(query);
          }).toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: AppSearchField(
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
            hintText: MaterialLocalizations.of(context).searchFieldLabel,
            clearTooltip: context.l10n.dialogClear,
            onClear: () => setState(() => _query = ''),
          ),
        ),
        Flexible(
          child: matches.isEmpty
              ? ListView(
                  controller: widget.scrollController,
                  shrinkWrap: true,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        context.l10n.searchEmptyResultSubtitle,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                )
              : ListView.builder(
                  controller: widget.scrollController,
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: matches.length,
                  itemBuilder: (context, index) {
                    final code = matches[index];
                    final isSelected = code == widget.selected;
                    final countryName = widget.countryNameOf(context, code);
                    return ConnectedGroupRow(
                      index: index,
                      count: matches.length,
                      child: AppSheetOption.choice(
                        title: Text(countryName != code ? countryName : code),
                        subtitle: countryName != code ? Text(code) : null,
                        selected: isSelected,
                        onTap: () => widget.onSelected(code),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _QualityOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;
  final bool showDivider;

  const _QualityOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    required this.onTap,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    return SettingsItem(
      icon: icon,
      title: title,
      subtitle: subtitle,
      selected: isSelected,
      trailing: SettingsChoiceMark(selected: isSelected),
      onTap: onTap,
      showDivider: showDivider,
    );
  }
}

/// Material sets the hand-built rows on the standard row's padding and
/// type, so they line up with the rows around them.
EdgeInsetsGeometry _choiceRowPadding(
  BuildContext context,
  EdgeInsetsGeometry elsewhere,
) => materialRefreshedLayout(context)
    ? EdgeInsets.symmetric(
        horizontal: context.tokens.rowPaddingH,
        vertical: context.tokens.rowPaddingV,
      )
    : settingsRowPadding(context, elsewhere);

TextStyle? _choiceRowTitle(BuildContext context) {
  final textTheme = Theme.of(context).textTheme;
  return materialRefreshedLayout(context)
      ? textTheme.bodyLarge
      : textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500);
}

TextStyle? _choiceRowNote(BuildContext context, Color color) {
  final textTheme = Theme.of(context).textTheme;
  return (materialRefreshedLayout(context)
          ? textTheme.bodySmall
          : textTheme.bodyMedium)
      ?.copyWith(color: color);
}

class _ServiceSelector extends ConsumerWidget {
  final String currentService;
  final ValueChanged<String> onChanged;
  const _ServiceSelector({
    required this.currentService,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final extState = ref.watch(extensionProvider);

    final extensionProviders = extState.downloadProviders();
    final effectiveService = currentService.isEmpty
        ? ''
        : resolveEffectiveDownloadService(currentService, extState);

    // The desktop form: a note on its column, or a pop-up of the services
    // that reads Not set until one is chosen.
    if (MornyeSettingsForm.of(context)) {
      if (extensionProviders.isEmpty) {
        return SettingsInfoCard(
          icon: Icons.info_outline,
          message: context.l10n.extensionsNoDownloadProvider,
        );
      }
      final unset = effectiveService.isEmpty;
      final offset = unset ? 1 : 0;
      return SettingsSearchTarget(
        label: context.l10n.sectionService,
        child: SettingsFormChoiceRow(
          title: context.l10n.sectionService,
          labels: [
            if (unset) context.l10n.extensionSettingNotSet,
            for (final extension in extensionProviders) extension.displayName,
          ],
          selectedIndex: unset
              ? 0
              : extensionProviders.indexWhere((e) => e.id == effectiveService),
          onChanged: (index) {
            if (index < offset) return;
            onChanged(extensionProviders[index - offset].id);
          },
        ),
      );
    }

    // In Material the note sits where a row's icon and title do.
    final phone = materialRefreshedLayout(context);
    return Padding(
      padding: _choiceRowPadding(
        context,
        context.isMornye
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
            : const EdgeInsets.all(12),
      ),
      child: extensionProviders.isEmpty
          ? Row(
              children: [
                AppIcon(
                  Icons.info_outline,
                  size: phone ? 24 : 18,
                  color: colorScheme.onSurfaceVariant,
                ),
                SizedBox(width: phone ? context.tokens.rowIconGap : 12),
                Expanded(
                  child: Text(
                    context.l10n.extensionsNoDownloadProvider,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                const spacing = 8.0;
                if (MornyeSettingsTheme.desktopList(context)) {
                  // A computer's capsules wrap from the row's leading edge.
                  return SizedBox(
                    width: constraints.maxWidth,
                    child: Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: [
                        for (final extension in extensionProviders)
                          SettingsChoiceChip(
                            label: extension.displayName,
                            isSelected: effectiveService == extension.id,
                            onTap: () => onChanged(extension.id),
                          ),
                      ],
                    ),
                  );
                }
                final columns = (constraints.maxWidth / 320).floor().clamp(
                  2,
                  4,
                );
                final chipWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final extension in extensionProviders)
                      SizedBox(
                        width: chipWidth,
                        child: SettingsChoiceChip(
                          layout: SettingsChipLayout.column,
                          icon: Icons.extension,
                          label: extension.displayName,
                          isSelected: effectiveService == extension.id,
                          onTap: () => onChanged(extension.id),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

class _MetadataSourceSelector extends ConsumerWidget {
  const _MetadataSourceSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final settings = ref.watch(settingsProvider);
    final extState = ref.watch(extensionProvider);

    final rawSearchProvider = settings.searchProvider?.trim() ?? '';
    final primarySearchExtension = resolveSearchExtension(extState.extensions);
    // With no search extension the reason goes under the description: it
    // is too long for the chip.
    final defaultProviderLabel = primarySearchExtension == null
        ? context.l10n.extensionsHomeFeedAuto
        : '${context.l10n.extensionsHomeFeedAuto} '
              '(${primarySearchExtension.displayName})';
    final searchProvider =
        extState.extensions.any(
          (e) => e.enabled && e.hasCustomSearch && e.id == rawSearchProvider,
        )
        ? rawSearchProvider
        : '';

    Extension? activeExtension;
    if (searchProvider.isNotEmpty) {
      activeExtension = extState.extensions
          .where((e) => e.id == searchProvider && e.enabled)
          .firstOrNull;
    }
    final hasNonDefaultProvider = activeExtension != null;

    String subtitle;
    if (activeExtension != null) {
      subtitle = context.l10n.optionsUsingExtension(
        activeExtension.displayName,
      );
    } else {
      subtitle = [
        context.l10n.optionsPrimaryProviderSubtitle,
        if (primarySearchExtension == null)
          context.l10n.extensionsNoCustomSearch,
      ].join('\n\n');
    }

    if (MornyeSettingsForm.of(context)) {
      final choices = {
        '': defaultProviderLabel,
        for (final ext in extState.extensions.where(
          (e) => e.enabled && e.hasCustomSearch,
        ))
          ext.id: ext.displayName,
      };
      return SettingsSearchTarget(
        label: context.l10n.optionsPrimaryProvider,
        child: SettingsFormChoiceRow(
          title: context.l10n.optionsPrimaryProvider,
          labels: choices.values.toList(),
          selectedIndex: choices.keys.toList().indexOf(searchProvider),
          onChanged: (index) => ref
              .read(settingsProvider.notifier)
              .setSearchProvider(choices.keys.elementAt(index)),
          // The form's notes are tight; a blank line reads as a gap.
          note: subtitle.replaceAll('\n\n', '\n'),
        ),
      );
    }

    if (context.isMornye && !isDesktopPlatform) {
      final enabled = primarySearchExtension != null;
      return SettingsDimmed(
        enabled: enabled,
        child: SettingsChoiceItem<String>(
          icon: Icons.travel_explore,
          title: context.l10n.optionsPrimaryProvider,
          description: context.l10n.optionsPrimaryProviderSubtitle,
          // With nothing to pick from, the reason, as the Extensions page.
          subtitle: enabled ? null : context.l10n.extensionsNoCustomSearch,
          enabled: enabled,
          selected: searchProvider,
          choices: [
            AppChoice('', Icons.auto_awesome, defaultProviderLabel),
            for (final ext in extState.extensions.where(
              (e) => e.enabled && e.hasCustomSearch,
            ))
              AppChoice(ext.id, Icons.extension, ext.displayName),
          ],
          onSelected: (id) =>
              ref.read(settingsProvider.notifier).setSearchProvider(id),
        ),
      );
    }

    final content = Padding(
      padding: _choiceRowPadding(context, const EdgeInsets.all(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.optionsPrimaryProvider,
            style: _choiceRowTitle(context),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: _choiceRowNote(
              context,
              hasNonDefaultProvider
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          SettingsChoiceGrid(
            children: [
              SettingsChoiceChip(
                icon: Icons.auto_awesome,
                label: defaultProviderLabel,
                isSelected: searchProvider.isEmpty,
                onTap: () =>
                    ref.read(settingsProvider.notifier).setSearchProvider(''),
              ),
              for (final ext in extState.extensions.where(
                (e) => e.enabled && e.hasCustomSearch,
              ))
                SettingsChoiceChip(
                  icon: Icons.extension,
                  label: ext.displayName,
                  isSelected: searchProvider == ext.id,
                  onTap: () => ref
                      .read(settingsProvider.notifier)
                      .setSearchProvider(ext.id),
                ),
            ],
          ),
        ],
      ),
    );
    return SettingsSearchTarget(
      label: context.l10n.optionsPrimaryProvider,
      child: content,
    );
  }
}

class _DefaultSearchTabSelector extends ConsumerWidget {
  const _DefaultSearchTabSelector();

  String _labelForTab(BuildContext context, String tab) {
    return switch (tab) {
      'track' => context.l10n.searchTracks,
      'artist' => context.l10n.searchArtists,
      'album' => context.l10n.searchAlbums,
      'playlist' => context.l10n.searchPlaylists,
      _ => context.l10n.historyFilterAll,
    };
  }

  static IconData _iconForTab(String tab) => switch (tab) {
    'track' => Icons.music_note,
    'artist' => Icons.person,
    'album' => Icons.album,
    'playlist' => Icons.queue_music,
    _ => Icons.grid_view,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final current = settings.defaultSearchTab;
    const tabs = ['all', 'track', 'artist', 'album', 'playlist'];

    if (MornyeSettingsForm.of(context)) {
      return SettingsSearchTarget(
        label: context.l10n.optionsDefaultSearchTab,
        child: SettingsFormChoiceRow(
          title: context.l10n.optionsDefaultSearchTab,
          labels: [for (final tab in tabs) _labelForTab(context, tab)],
          // An unknown stored tab reads as the first, as the chips show none.
          selectedIndex: tabs.contains(current) ? tabs.indexOf(current) : 0,
          onChanged: (index) => ref
              .read(settingsProvider.notifier)
              .setDefaultSearchTab(tabs[index]),
          note: context.l10n.optionsDefaultSearchTabSubtitle,
        ),
      );
    }

    if (context.isMornye && !isDesktopPlatform) {
      return SettingsChoiceItem<String>(
        icon: Icons.manage_search,
        title: context.l10n.optionsDefaultSearchTab,
        description: context.l10n.optionsDefaultSearchTabSubtitle,
        selected: tabs.contains(current) ? current : tabs.first,
        choices: [
          for (final tab in tabs)
            AppChoice(tab, _iconForTab(tab), _labelForTab(context, tab)),
        ],
        onSelected: ref.read(settingsProvider.notifier).setDefaultSearchTab,
      );
    }

    final content = Padding(
      padding: _choiceRowPadding(
        context,
        const EdgeInsets.fromLTRB(16, 16, 16, 20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.optionsDefaultSearchTab,
            style: _choiceRowTitle(context),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.optionsDefaultSearchTabSubtitle,
            style: _choiceRowNote(
              context,
              Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          SettingsChoiceGrid(
            children: [
              for (final tab in tabs)
                SettingsChoiceChip(
                  icon: _iconForTab(tab),
                  label: _labelForTab(context, tab),
                  isSelected: current == tab,
                  onTap: () => ref
                      .read(settingsProvider.notifier)
                      .setDefaultSearchTab(tab),
                ),
            ],
          ),
        ],
      ),
    );
    return SettingsSearchTarget(
      label: context.l10n.optionsDefaultSearchTab,
      child: content,
    );
  }
}
