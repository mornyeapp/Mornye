import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/screens/repo/repo_desktop_catalog.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/extension_row.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderCircleButton;
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/screens/repo/extension_details_screen.dart';
import 'package:mornye/screens/repo/repositories_screen.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';

class RepoTab extends ConsumerStatefulWidget implements WideContentPage {
  const RepoTab({super.key});

  @override
  ConsumerState<RepoTab> createState() => _RepoTabState();
}

class _RepoTabState extends ConsumerState<RepoTab> {
  final _searchController = TextEditingController();
  final _repoUrlController = TextEditingController();
  Timer? _searchDebounce;
  bool _isInitialized = false;
  List<RepoExtension>? _cachedRawExtensions;
  String? _cachedCategory;
  String? _cachedSearchQuery;
  List<RepoExtension>? _cachedFilteredExtensions;

  /// Why the first repository could not be added.
  String? _setupError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;

    final cacheDir = await getApplicationCacheDirectory();

    if (!mounted) return;

    final repo = ref.read(repoProvider);
    // A background check may have initialized the store while offline.
    if (repo.isInitialized && repo.hasRegistryUrls && repo.error != null) {
      await ref.read(repoProvider.notifier).refresh();
      return;
    }
    await ref.read(repoProvider.notifier).initialize(cacheDir.path);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _repoUrlController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      ref.read(repoProvider.notifier).setSearchQuery(value);
    });
  }

  void _onSearchCleared() {
    _searchDebounce?.cancel();
    ref.read(repoProvider.notifier).setSearchQuery('');
  }

  @override
  Widget build(BuildContext context) {
    final storeFilterState = ref.watch(
      repoProvider.select(
        (s) => (s.extensions, s.selectedCategory, s.searchQuery),
      ),
    );
    final extensions = storeFilterState.$1;
    final selectedCategory = storeFilterState.$2;
    final searchQuery = storeFilterState.$3;
    final isLoading = ref.watch(repoProvider.select((s) => s.isLoading));
    final error = ref.watch(repoProvider.select((s) => s.error));
    final busyIds = ref.watch(repoProvider.select((s) => s.busyIds));
    final hasRegistryUrl = ref.watch(
      repoProvider.select((s) => s.hasRegistryUrls),
    );
    final showRepository = ref.watch(
      repoProvider.select((s) => s.hasMultipleRepositories),
    );
    final List<RepoExtension> filteredExtensions;
    if (identical(_cachedRawExtensions, extensions) &&
        _cachedCategory == selectedCategory &&
        _cachedSearchQuery == searchQuery &&
        _cachedFilteredExtensions != null) {
      filteredExtensions = _cachedFilteredExtensions!;
    } else {
      filteredExtensions = RepoState(
        extensions: extensions,
        selectedCategory: selectedCategory,
        searchQuery: searchQuery,
      ).filteredExtensions;
      _cachedRawExtensions = extensions;
      _cachedCategory = selectedCategory;
      _cachedSearchQuery = searchQuery;
      _cachedFilteredExtensions = filteredExtensions;
    }
    if (_searchDebounce?.isActive != true &&
        _searchController.text != searchQuery) {
      _searchController.value = TextEditingValue(
        text: searchQuery,
        selection: TextSelection.collapsed(offset: searchQuery.length),
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    // A Mornye computer lists the store under category headings, with Home's
    // edges and the search field in the toolbar.
    final mornyeDesktop = context.isMornye && isDesktopPlatform;
    // Every computer keeps the search short, in the toolbar.
    final toolbarSearch = isDesktopPlatform && hasRegistryUrl;
    // Controls share the centered column of the extension list on tablets.
    // Desktop fills the pane with a grid instead, with the same edges as the
    // other tabs.
    final edge =
        16 +
        (mornyeDesktop ? homeContentInset(context) : wideListInset(context));
    final desktopColumns = isDesktopPlatform && !mornyeDesktop
        ? _desktopGridColumns(MediaQuery.sizeOf(context).width - edge * 2)
        : 1;
    final categories = [
      (null, l10n.storeFilterAll),
      (RepoCategory.metadata, l10n.storeFilterMetadata),
      (RepoCategory.download, l10n.storeFilterDownload),
      (RepoCategory.utility, l10n.storeFilterUtility),
      (RepoCategory.lyrics, l10n.storeFilterLyrics),
      (RepoCategory.integration, l10n.storeFilterIntegration),
    ];

    final repositories = hasRegistryUrl
        ? AppIconButton(
            icon: Icon(context.isMornye ? CupertinoIcons.link : Icons.link),
            tooltip: context.l10n.storeRepositoriesTitle,
            onPressed: () => pushPage<void>(
              context,
              (context) => const RepositoriesScreen(),
            ),
          )
        : null;
    final onTitleLine = context.isMornye && !isDesktopPlatform;
    // The profile ends the title's line on every Mornye tab, so it is found
    // in the same place whichever tab is open.
    final titleTrailing = !onTitleLine
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasRegistryUrl) ...[
                HeaderCircleButton(
                  icon: Icons.link,
                  tooltip: context.l10n.storeRepositoriesTitle,
                  onPressed: () => pushPage<void>(
                    context,
                    (context) => const RepositoriesScreen(),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              const HomeProfileButton(),
            ],
          );

    return Scaffold(
      body: AppRefreshIndicator(
        onRefresh: _refreshStore,
        child: CustomScrollView(
          keyboardDismissBehavior: searchedListKeyboard,
          slivers: [
            AppSliverHeader.tabRoot(
              alignToContent: true,
              contentInset: mornyeDesktop ? homeContentInset(context) : null,
              title: context.l10n.storeTitle,
              // On a Mornye phone the buttons end the title's line, so the
              // title needs no toolbar row above it.
              titleTrailing: titleTrailing,
              // A 48 pt button, a 6 pt gap and the 56 pt avatar.
              titleTrailingWidth: onTitleLine && hasRegistryUrl ? 110 : null,
              actions: [
                if (!onTitleLine) ?repositories,
                // Ready to type in, as Library's toolbar field.
                if (toolbarSearch)
                  SizedBox(
                    width: 220,
                    child: AppSearchField(
                      key: const ValueKey('store-toolbar-search'),
                      controller: _searchController,
                      compact: true,
                      hintText: l10n.libraryFindIn(l10n.storeTitle),
                      clearTooltip: l10n.dialogClear,
                      samplesBackdrop: false,
                      onChanged: _onSearchChanged,
                      onClear: _onSearchCleared,
                    ),
                  ),
              ],
            ),
            AppRefreshIndicator.sliver(),

            if (!hasRegistryUrl)
              SliverLayoutBuilder(
                builder: (context, constraints) {
                  // The form gets its real width here: its height is measured
                  // before its own limit applies, and a long error would not
                  // fit a low window.
                  final width = context.isMornye && isDesktopPlatform
                      ? 424.0
                      : 624.0;
                  final side = (constraints.crossAxisExtent - width) / 2;
                  return SliverPadding(
                    padding: EdgeInsets.symmetric(
                      horizontal: side > 0 ? side : 0,
                    ),
                    sliver: SliverFillRemaining(
                      hasScrollBody: false,
                      child: _buildSetupRepoState(
                        context,
                        colorScheme,
                        _setupError ?? error,
                      ),
                    ),
                  );
                },
              )
            else ...[
              if (!toolbarSearch)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(edge, 8, edge, 8),
                    // Full width like the Home and Library search fields.
                    child: AppSearchField(
                      controller: _searchController,
                      hintText: context.l10n.storeSearch,
                      clearTooltip: context.l10n.dialogClear,
                      samplesBackdrop: false,
                      onChanged: _onSearchChanged,
                      onClear: _onSearchCleared,
                    ),
                  ),
                ),

              if (mornyeDesktop)
                SliverToBoxAdapter(
                  child: _DesktopCategoryControl(
                    edge: edge,
                    labels: [for (final (_, label) in categories) label],
                    selectedIndex: categories
                        .indexWhere((c) => c.$1 == selectedCategory)
                        .clamp(0, categories.length - 1),
                    onChanged: (index) => ref
                        .read(repoProvider.notifier)
                        .setCategory(categories[index].$1),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: _CategoryChipRow(
                    edge: edge,
                    children: [
                      for (final (category, label) in categories)
                        _CategoryChip(
                          label: label,
                          // Material phones set label-only pills.
                          icon: _plainStoreRows(context)
                              ? null
                              : category == null
                              ? Icons.apps
                              : _getCategoryIcon(category),
                          isSelected: selectedCategory == category,
                          onTap: () => ref
                              .read(repoProvider.notifier)
                              .setCategory(category),
                        ),
                    ],
                  ),
                ),

              ..._fadeStoreState(
                context,
                loading: isLoading && extensions.isEmpty,
                [
                  if (isLoading && extensions.isEmpty)
                    SliverToBoxAdapter(child: _RepoListSkeleton(edge: edge))
                  else if (error != null && extensions.isEmpty)
                    SliverFillRemaining(
                      child: _buildErrorState(error, colorScheme),
                    )
                  else if (filteredExtensions.isEmpty)
                    SliverFillRemaining(
                      child: _buildEmptyState(
                        hasFilters:
                            searchQuery.isNotEmpty || selectedCategory != null,
                        colorScheme: colorScheme,
                      ),
                    )
                  else if (mornyeDesktop)
                    ...repoDesktopCatalogSlivers(
                      context,
                      extensions: filteredExtensions,
                      edge: edge,
                      busyIds: busyIds,
                      showRepository: showRepository,
                      showCategory: selectedCategory == null,
                      categoryIcon: (category) =>
                          mornyeIconFor(_getCategoryIcon(category)),
                      onInstall: _installExtension,
                      onUpdate: _updateExtension,
                      onOpen: _showExtensionDetails,
                    )
                  else ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(edge, 8, edge, 8),
                        child: RollingCountText(
                          context.l10n.storeExtensionsCount(
                            filteredExtensions.length,
                          ),
                          // Quiet supporting text over the phone's boxed rows.
                          style:
                              (_plainStoreRows(context)
                                      ? Theme.of(context).textTheme.bodySmall
                                      : Theme.of(context).textTheme.bodyMedium)
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                        ),
                      ),
                    ),

                    if (desktopColumns > 1)
                      _desktopExtensionGrid(
                        filteredExtensions,
                        columns: desktopColumns,
                        edge: edge,
                        busyIds: busyIds,
                        showRepository: showRepository,
                      )
                    else
                      _extensionList(
                        context,
                        filteredExtensions,
                        edge: edge,
                        busyIds: busyIds,
                        showRepository: showRepository,
                      ),

                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                  ],
                ],
              ),
            ],
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// The skeleton, failure, empty state or list, which a Material Store
  /// fades between as the other pages do; elsewhere [slivers] as they are.
  List<Widget> _fadeStoreState(
    BuildContext context,
    List<Widget> slivers, {
    required bool loading,
  }) => materialRefreshedLayout(context)
      ? [
          LoadedSliverFadeIn(
            key: const ValueKey('store-state'),
            loading: loading,
            sliver: SliverMainAxisGroup(slivers: slivers),
          ),
        ]
      : slivers;

  Widget _extensionList(
    BuildContext context,
    List<RepoExtension> extensions, {
    required double edge,
    required Set<String> busyIds,
    required bool showRepository,
  }) {
    final buttonWidth = _storeButtonWidth(context);
    final plain = _plainStoreRows(context);
    Widget row(BuildContext context, int index) {
      final ext = extensions[index];
      return _ExtensionItem(
        extension: ext,
        // Boxed phone rows separate by their 2 dp gaps alone.
        showDivider: !plain && index < extensions.length - 1,
        showRepository: showRepository,
        isDownloading: busyIds.contains(ext.id),
        trailingWidth: buttonWidth,
        onInstall: () => _installExtension(ext),
        onUpdate: () => _updateExtension(ext),
        onTap: () => _showExtensionDetails(ext),
      );
    }

    // Material phones and tablets box the rows in one connected run.
    if (context.isMornye) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: edge - context.tokens.gapLg),
        sliver: SliverList.builder(
          itemCount: extensions.length,
          itemBuilder: row,
        ),
      );
    }
    return SliverLayoutInfoBuilder<double>(
      select: (constraints) => constraints.crossAxisExtent,
      builder: (context, width) {
        final side = settingsHorizontalInset(context, width);
        if (_storeTwoRuns(context, width - side * 2)) {
          // The first half down the left run, the rest down the right.
          final half = (extensions.length + 1) ~/ 2;
          const gap = _desktopGridGap / 2;
          return SliverCrossAxisGroup(
            slivers: [
              SliverSettingsGroup(
                itemCount: half,
                itemBuilder: row,
                margin: EdgeInsets.fromLTRB(side, 4, gap, 4),
              ),
              SliverSettingsGroup(
                itemCount: extensions.length - half,
                itemBuilder: (context, index) => row(context, half + index),
                margin: EdgeInsets.fromLTRB(gap, 4, side, 4),
              ),
            ],
          );
        }
        return SliverSettingsGroup(
          itemCount: extensions.length,
          itemBuilder: row,
          margin: EdgeInsets.symmetric(horizontal: side, vertical: 4),
        );
      },
    );
  }

  /// Columns of the desktop store grid for [width] of content: one per
  /// 360dp, up to four.
  static int _desktopGridColumns(double width) =>
      ((width + _desktopGridGap) / (360 + _desktopGridGap)).floor().clamp(1, 4);

  static const double _desktopGridGap = 12;

  Widget _desktopExtensionGrid(
    List<RepoExtension> extensions, {
    required int columns,
    required double edge,
    required Set<String> busyIds,
    required bool showRepository,
  }) {
    Widget tile(RepoExtension ext) {
      final item = _ExtensionItem(
        extension: ext,
        showDivider: false,
        showRepository: showRepository,
        isDownloading: busyIds.contains(ext.id),
        onInstall: () => _installExtension(ext),
        onUpdate: () => _updateExtension(ext),
        onTap: () => _showExtensionDetails(ext),
      );
      // Mornye computers list the store with headings instead.
      return SettingsGroup(
        connected: true,
        margin: EdgeInsets.zero,
        children: [item],
      );
    }

    final rows = (extensions.length / columns).ceil();
    return SliverPadding(
      key: const ValueKey('store-desktop-grid'),
      padding: EdgeInsets.fromLTRB(edge, 4, edge, 0),
      sliver: SliverList.builder(
        itemCount: rows,
        itemBuilder: (context, row) => Padding(
          padding: const EdgeInsets.only(bottom: _desktopGridGap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var column = 0; column < columns; column++) ...[
                if (column > 0) const SizedBox(width: _desktopGridGap),
                Expanded(
                  child: row * columns + column < extensions.length
                      ? tile(extensions[row * columns + column])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSetupRepoState(
    BuildContext context,
    ColorScheme colorScheme,
    String? error,
  ) {
    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktopSetupRepoState(context, colorScheme, error);
    }
    // Bottom padding keeps the content optically centered in the area
    // visible above the translucent nav bar.
    return Padding(
      padding: EdgeInsets.fromLTRB(32, 32, 32, 32 + context.navBarBottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.extension_outlined,
                size: 72,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 24),
              Text(
                context.l10n.storeAddRepoTitle,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              AppTextField(
                controller: _repoUrlController,
                // The error was about the address as it was.
                onChanged: (_) {
                  if (_setupError != null) setState(() => _setupError = null);
                },
                outlined: true,
                label: context.l10n.storeRepoUrlLabel,
                hint: context.l10n.storeRepoUrlHint,
                leading: const Icon(Icons.link),
                decoration: InputDecoration(
                  hintText: context.l10n.storeRepoUrlHint,
                  labelText: context.l10n.storeRepoUrlLabel,
                  // Mornye draws no outline for a raised label to sit on.
                  floatingLabelBehavior: context.isMornye
                      ? FloatingLabelBehavior.never
                      : null,
                  prefixIcon: const Icon(Icons.link),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide(color: colorScheme.outlineVariant),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide(color: colorScheme.outlineVariant),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide(
                      color: colorScheme.primary,
                      width: 2,
                    ),
                  ),
                  filled: true,
                  fillColor: colorScheme.surfaceContainerHighest,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                ),
                keyboardType: TextInputType.url,
                autocorrect: false,
                // Reveal the submit button below the field when the keyboard
                // auto-scrolls to the focused input.
                scrollPadding: const EdgeInsets.only(bottom: 120),
                onSubmitted: (_) => _submitRepoUrl(),
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 20,
                        color: colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.friendlyError(error),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onErrorContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: Consumer(
                  builder: (context, ref, _) {
                    final adding = ref.watch(
                      repoProvider.select((s) => s.isAddingRepository),
                    );
                    return ExpressiveButton(
                      onPressed: adding ? null : _submitRepoUrl,
                      icon: adding
                          ? const AppLoadingIndicator(size: 18)
                          : const Icon(Icons.add),
                      child: Text(context.l10n.storeAddRepoButton),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The first repository form on a Mornye computer: a small gray glyph, a
  /// 17 pt title, a compact field, the reason in red and one accent capsule.
  Widget _buildDesktopSetupRepoState(
    BuildContext context,
    ColorScheme colorScheme,
    String? error,
  ) {
    final theme = Theme.of(context);
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: BorderSide(
        color: colorScheme.onSurface.withValues(alpha: 0.15),
      ),
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon.adaptive(
                Icons.extension_outlined,
                size: 40,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                context.l10n.storeAddRepoTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              // A 13 pt field, as the desktop's other text fields.
              Theme(
                data: theme.copyWith(
                  textTheme: theme.textTheme.copyWith(
                    bodyLarge: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 13,
                    ),
                  ),
                ),
                child: AppTextField(
                  controller: _repoUrlController,
                  // The error was about the address as it was.
                  onChanged: (_) {
                    if (_setupError != null) setState(() => _setupError = null);
                  },
                  label: context.l10n.storeRepoUrlLabel,
                  hint: context.l10n.storeRepoUrlHint,
                  decoration: InputDecoration(
                    hintText: context.l10n.storeRepoUrlLabel,
                    hintStyle: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: colorScheme.onSurface.withValues(alpha: 0.05),
                    border: fieldBorder,
                    enabledBorder: fieldBorder,
                    focusedBorder: fieldBorder.copyWith(
                      borderSide: BorderSide(
                        color: colorScheme.primary,
                        width: 2,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onSubmitted: (_) => _submitRepoUrl(),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  context.friendlyError(error),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Consumer(
                builder: (context, ref, _) {
                  final adding = ref.watch(
                    repoProvider.select((s) => s.isAddingRepository),
                  );
                  return CupertinoButton(
                    onPressed: adding ? null : _submitRepoUrl,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    minimumSize: const Size(0, 28),
                    borderRadius: BorderRadius.circular(14),
                    color: colorScheme.primary,
                    disabledColor: colorScheme.primary.withValues(alpha: 0.4),
                    pressedOpacity: 0.6,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (adding) ...[
                          const AppLoadingIndicator(
                            size: 13,
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 6),
                        ],
                        // White on the accent in both themes, as a default
                        // push button.
                        Text(
                          context.l10n.storeAddRepoButton,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submitRepoUrl() async {
    final url = _repoUrlController.text.trim();
    if (ref.read(repoProvider).isAddingRepository) return;
    if (url.isEmpty) {
      setState(() => _setupError = context.l10n.storeRepoUrlEmpty);
      return;
    }
    setState(() => _setupError = null);
    final result = await ref.read(repoProvider.notifier).addRegistryUrl(url);
    if (!mounted) return;
    setState(() {
      _setupError = switch (result.status) {
        RepoAddStatus.added => null,
        RepoAddStatus.duplicate => context.l10n.storeRepoAlreadyAdded,
        RepoAddStatus.failed => repoAddFailureMessage(context, result.error),
      };
    });
  }

  /// A Mornye computer's quiet state: a short centered gray [message], a
  /// smaller [detail] and one small capsule for [action].
  Widget _buildDesktopQuietState({
    required String message,
    String? detail,
    String? action,
    VoidCallback? onAction,
  }) {
    final theme = Theme.of(context);
    final gray = theme.colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  color: gray,
                ),
              ),
              if (detail != null) ...[
                const SizedBox(height: 4),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: gray,
                  ),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: 12),
                RepoStoreCapsule(label: action, onPressed: onAction),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(String error, ColorScheme colorScheme) {
    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktopQuietState(
        message: context.l10n.storeLoadError,
        detail: context.friendlyError(error),
        action: context.l10n.dialogRetry,
        onAction: () =>
            ref.read(repoProvider.notifier).refresh(forceRefresh: true),
      );
    }
    if (materialPhoneLayout(context)) {
      return ErrorCard(
        title: context.l10n.storeLoadError,
        error: error,
        colorScheme: colorScheme,
        onRetry: () =>
            ref.read(repoProvider.notifier).refresh(forceRefresh: true),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 64, color: colorScheme.error),
            const SizedBox(height: 16),
            Text(
              context.l10n.storeLoadError,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.friendlyError(error),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ExpressiveButton(
              onPressed: () =>
                  ref.read(repoProvider.notifier).refresh(forceRefresh: true),
              icon: const Icon(Icons.refresh),
              child: Text(context.l10n.dialogRetry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState({
    required bool hasFilters,
    required ColorScheme colorScheme,
  }) {
    void clearFilters() {
      _searchController.clear();
      ref.read(repoProvider.notifier).clearSearch();
    }

    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktopQuietState(
        message: hasFilters
            ? context.l10n.storeEmptyNoResults
            : context.l10n.storeEmptyNoExtensions,
        action: hasFilters ? context.l10n.storeClearFilters : null,
        onAction: clearFilters,
      );
    }
    if (materialPhoneLayout(context)) {
      // Filters that hide everything clear in one tap; an empty repository
      // is changed on the Repositories page.
      return EmptyState(
        icon: hasFilters ? Icons.search_off : Icons.extension_off,
        title: hasFilters
            ? context.l10n.storeEmptyNoResults
            : context.l10n.storeEmptyNoExtensions,
        action: hasFilters
            ? ExpressiveButton(
                tonal: true,
                onPressed: clearFilters,
                child: Text(context.l10n.storeClearFilters),
              )
            : ExpressiveButton(
                tonal: true,
                onPressed: () => pushPage<void>(
                  context,
                  (context) => const RepositoriesScreen(),
                ),
                icon: const Icon(Icons.link),
                child: Text(context.l10n.storeRepositoriesTitle),
              ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            hasFilters ? Icons.search_off : Icons.extension_off,
            size: 64,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            hasFilters
                ? context.l10n.storeEmptyNoResults
                : context.l10n.storeEmptyNoExtensions,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (hasFilters) ...[
            const SizedBox(height: 8),
            ExpressiveButton(
              text: true,
              onPressed: clearFilters,
              child: Text(context.l10n.storeClearFilters),
            ),
          ],
        ],
      ),
    );
  }

  void _showExtensionDetails(RepoExtension ext) {
    pushPage<void>(
      context,
      (context) => ExtensionDetailsScreen(extension: ext),
    );
  }

  Future<void> _installExtension(RepoExtension ext) async {
    final success = await ref
        .read(repoProvider.notifier)
        .installExtensionToDefaultPaths(ext.id);

    if (mounted) {
      showAppSnackBar(
        context,
        content: Text(
          success
              ? context.l10n.snackbarExtensionInstalled(ext.displayName)
              : _failureMessage(
                  context.l10n.snackbarFailedToInstallNamed(ext.displayName),
                ),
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
              ? context.l10n.snackbarExtensionUpdatedVersion(
                  ext.displayName,
                  ext.version,
                )
              : _failureMessage(
                  context.l10n.snackbarFailedToUpdateNamed(ext.displayName),
                ),
        ),
        behavior: SnackBarBehavior.floating,
      );
    }
  }

  /// Pull to refresh. A failure with the old list still on screen would
  /// otherwise change nothing visible, so it says so.
  Future<void> _refreshStore() async {
    await ref.read(repoProvider.notifier).refresh(forceRefresh: true);
    final state = ref.read(repoProvider);
    final error = state.error;
    if (!mounted || error == null || state.extensions.isEmpty) return;
    showAppSnackBar(
      context,
      content: Text(
        context.l10n.storeActionFailedReason(
          context.l10n.storeLoadError,
          context.friendlyError(error),
        ),
      ),
      behavior: SnackBarBehavior.floating,
    );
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
}

/// Category filters scroll sideways on phones. A mouse cannot swipe a clipped
/// row, so desktop windows wrap every category onto view.
class _CategoryChipRow extends StatelessWidget {
  const _CategoryChipRow({required this.edge, required this.children});

  final double edge;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final padding = EdgeInsets.symmetric(horizontal: edge, vertical: 8);
    if (isDesktopPlatform) {
      return Padding(
        padding: padding,
        child: Wrap(spacing: 8, runSpacing: 8, children: children),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(spacing: 8, children: children),
    );
  }
}

/// The categories of a Mornye computer: a pointer-sized segmented control as
/// wide as its labels, centered as Radio's page switcher.
class _DesktopCategoryControl extends StatelessWidget {
  const _DesktopCategoryControl({
    required this.edge,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });

  final double edge;
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    final wanted = labels.length * (widest + 28) + 6;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 8, edge, 4),
      child: LayoutBuilder(
        builder: (context, constraints) => Center(
          child: SizedBox(
            width: wanted < constraints.maxWidth
                ? wanted
                : constraints.maxWidth,
            child: MornyeSegmentedControl(
              labels: labels,
              selectedIndex: selectedIndex,
              compact: true,
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends ConsumerWidget {
  final String label;
  final IconData? icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _CategoryChip({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (context.isMornye) {
      // Label only, as the filter rows of the other Mornye pages.
      return MornyeFilterChip(label: label, selected: isSelected, onTap: onTap);
    }
    return AppChoiceChip(
      label: Text(label),
      icon: icon == null ? null : Icon(icon, size: 18),
      singleChoice: true,
      selected: isSelected,
      onSelected: (_) => onTap(),
    );
  }
}

/// The store list while the registry loads: real extension rows inside the
/// same grouped surface, with only their contents shimmering.
class _RepoListSkeleton extends StatelessWidget {
  const _RepoListSkeleton({required this.edge});

  /// Horizontal edge of the centered column, as the loaded list uses.
  final double edge;

  static const _count = 6;

  /// The desktop store's rows while loading, at their own height.
  Widget _buildDesktop(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(edge, 24, edge, 4),
    child: ShimmerLoading(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var index = 0; index < _count; index++)
            SizedBox(
              height: RepoDesktopRow.height,
              child: Row(
                children: [
                  const SkeletonBox(
                    width: ExtensionAvatar.size,
                    height: ExtensionAvatar.size,
                    borderRadius: 10,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(
                          width: 110 + (index % 3) * 30,
                          height: 11,
                          borderRadius: 3,
                        ),
                        const SizedBox(height: 5),
                        const FractionallySizedBox(
                          widthFactor: 0.5,
                          child: SkeletonBox(
                            width: double.infinity,
                            height: 9,
                            borderRadius: 3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (context.isMornye && isDesktopPlatform) return _buildDesktop(context);
    final tokens = context.tokens;
    final plain = _plainStoreRows(context);
    final mornye = context.isMornye;
    // Wide rows keep their action beside the text, so the placeholders take
    // its compact pill and the version beside the name.
    final besideName = plain && materialWideLayout(context);
    // Placeholders keep their contrast on the Material group surface.
    final surface = context.isMornye ? null : settingsGroupColor(context);
    final buttonWidth = _storeButtonWidth(context);
    final rows = [
      for (var index = 0; index < _count; index++)
        ExtensionRow(
          showDivider: !plain && index < _count - 1,
          avatar: ShimmerLoading(
            surface: surface,
            child: const SkeletonBox(
              width: ExtensionAvatar.size,
              height: ExtensionAvatar.size,
              borderRadius: 12,
            ),
          ),
          title: ShimmerLoading(
            surface: surface,
            child: Row(
              children: [
                // The plain version follows the name, as the loaded row's.
                if (plain)
                  Flexible(
                    child: SkeletonBox(
                      width: 110 + (index % 3) * 30,
                      height: 16,
                      borderRadius: 4,
                    ),
                  )
                else
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SkeletonBox(
                        width: 110 + (index % 3) * 30,
                        height: 16,
                        borderRadius: 4,
                      ),
                    ),
                  ),
                // Mornye sets the version under the row's button.
                if (!mornye) ...[
                  SizedBox(width: tokens.gapSm),
                  // The plain version is short text, not a pill.
                  plain
                      ? const SkeletonBox(
                          width: 36,
                          height: 12,
                          borderRadius: 4,
                        )
                      : const SkeletonBox(
                          width: 44,
                          height: 18,
                          borderRadius: 6,
                        ),
                ],
              ],
            ),
          ),
          subtitle: ShimmerLoading(
            surface: surface,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: 4),
                SkeletonBox(
                  width: double.infinity,
                  height: 12,
                  borderRadius: 4,
                ),
                SizedBox(height: 6),
                FractionallySizedBox(
                  widthFactor: 0.6,
                  child: SkeletonBox(
                    width: double.infinity,
                    height: 12,
                    borderRadius: 4,
                  ),
                ),
              ],
            ),
          ),
          trailingWidth: buttonWidth,
          trailing: ShimmerLoading(
            surface: surface,
            child: besideName
                // The compact tonal Install: 36 dp to see in a 48 dp target.
                ? SizedBox(
                    height: tokens.minTouchTarget,
                    child: const Center(
                      child: SkeletonBox(
                        width: 76,
                        height: 36,
                        borderRadius: 18,
                      ),
                    ),
                  )
                : plain
                // The same pill, set under the text at the start.
                ? SizedBox(
                    height: tokens.minTouchTarget,
                    child: const Align(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: 1,
                      child: SkeletonBox(
                        width: 76,
                        height: 36,
                        borderRadius: 18,
                      ),
                    ),
                  )
                : mornye
                // Mornye's small capsule with the version under it.
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SkeletonBox(width: 72, height: 30, borderRadius: 15),
                      SizedBox(height: 3),
                      SkeletonBox(width: 36, height: 10, borderRadius: 3),
                    ],
                  )
                : SkeletonBox(
                    width: 108,
                    height: tokens.minTouchTarget,
                    borderRadius: tokens.minTouchTarget / 2,
                  ),
          ),
        ),
    ];
    if (context.isMornye) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          edge - tokens.gapLg,
          12,
          edge - tokens.gapLg,
          4,
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: rows),
      );
    }
    // Material boxes the placeholders in a connected run, as the rows.
    if (!materialWideLayout(context)) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SettingsGroup(connected: true, children: rows),
      );
    }
    // A wide pane matches the loaded layout: a computer's grid of boxed
    // tiles, or a tablet's two runs.
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - edge * 2;
        final columns = isDesktopPlatform
            ? _RepoTabState._desktopGridColumns(width)
            : _storeTwoRuns(context, width)
            ? 2
            : 1;
        if (columns == 1) {
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SettingsGroup(connected: true, children: rows),
          );
        }
        const gap = _RepoTabState._desktopGridGap;
        if (!isDesktopPlatform) {
          final half = (rows.length + 1) ~/ 2;
          return Padding(
            padding: EdgeInsets.fromLTRB(edge, 8, edge, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: gap,
              children: [
                for (final run in [rows.sublist(0, half), rows.sublist(half)])
                  Expanded(
                    child: SettingsGroup(
                      connected: true,
                      margin: EdgeInsets.zero,
                      children: run,
                    ),
                  ),
              ],
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.fromLTRB(edge, 4, edge, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: [
              for (var start = 0; start < rows.length; start += columns)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: gap,
                  children: [
                    for (var column = 0; column < columns; column++)
                      Expanded(
                        child: start + column < rows.length
                            ? SettingsGroup(
                                connected: true,
                                margin: EdgeInsets.zero,
                                children: [rows[start + column]],
                              )
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Whether the store takes the refreshed Material rows: boxed rows with
/// short version text, a compact tonal Install and a quiet Installed, on
/// phones, tablets and computers. Mornye and TV (directional navigation)
/// keep theirs.
bool _plainStoreRows(BuildContext context) =>
    materialRefreshedLayout(context) &&
    MediaQuery.navigationModeOf(context) != NavigationMode.directional;

/// Whether a Material tablet's store pane of [width] sets two runs side by
/// side; a computer lays out its own grid.
bool _storeTwoRuns(BuildContext context, double width) =>
    !isDesktopPlatform &&
    _plainStoreRows(context) &&
    width >= expandedLayoutBreakpoint;

/// The widest store button in the current language and text size: the
/// longest of the Install, Update and Installed labels, the last with its
/// check icon, plus the buttons' side padding. Store rows and their
/// skeleton share it, so every row puts its button in the same place.
double _storeButtonWidth(BuildContext context) {
  final l10n = context.l10n;
  final style = Theme.of(context).textTheme.labelLarge;
  final textScaler = MediaQuery.textScalerOf(context);
  final textDirection = Directionality.of(context);
  double labelWidth(String label) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  final widest = [
    labelWidth(l10n.storeInstall),
    labelWidth(l10n.storeUpdate),
    // The check icon and its gap.
    labelWidth(l10n.storeInstalled) + 24,
  ].reduce((a, b) => a > b ? a : b);
  return widest + 32;
}

IconData _getCategoryIcon(String category) {
  switch (category) {
    case RepoCategory.metadata:
      return Icons.label_outline;
    case RepoCategory.download:
      return Icons.download_outlined;
    case RepoCategory.utility:
      return Icons.build_outlined;
    case RepoCategory.lyrics:
      return Icons.lyrics_outlined;
    case RepoCategory.integration:
      return Icons.link;
    default:
      return Icons.extension;
  }
}

class _ExtensionItem extends StatelessWidget {
  final RepoExtension extension;
  final bool showDivider;

  /// Names the row's repository, when more than one is configured.
  final bool showRepository;
  final bool isDownloading;
  final double? trailingWidth;
  final VoidCallback onInstall;
  final VoidCallback onUpdate;
  final VoidCallback? onTap;

  const _ExtensionItem({
    required this.extension,
    required this.showDivider,
    this.showRepository = false,
    required this.isDownloading,
    this.trailingWidth,
    required this.onInstall,
    required this.onUpdate,
    this.onTap,
  });

  /// [details] with the repository's name under it when rows name their
  /// repository; a pin to a repository that dropped the extension says so.
  Widget _withRepository(BuildContext context, Widget details) {
    if (!showRepository && !extension.sourceMissing) return details;
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        details,
        SizedBox(height: context.tokens.gapXs),
        Text(
          extension.sourceMissing
              ? context.l10n.storeSourceMissingShort
              : extension.registryName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: extension.sourceMissing
                ? colorScheme.error
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    if (_plainStoreRows(context)) return _buildPlain(context);

    return ExtensionRow(
      showDivider: showDivider,
      onTap: onTap,
      avatar: ExtensionAvatar(
        imageUrl: extension.iconUrl,
        fallbackIcon: context.isMornye
            ? mornyeIconFor(_getCategoryIcon(extension.category))
            : _getCategoryIcon(extension.category),
        background: extension.isInstalled
            ? colorScheme.primaryContainer
            : colorScheme.surfaceContainerHighest,
        foreground: extension.isInstalled
            ? colorScheme.onPrimaryContainer
            : colorScheme.onSurfaceVariant,
      ),
      title: Row(
        children: [
          Expanded(child: Text(extension.displayName)),
          // Mornye sets the version under the row's button.
          if (!context.isMornye)
            Container(
              padding: tokens.badgePadding,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: tokens.borderRadiusBadge,
              ),
              child: Text(
                'v${extension.version}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
      subtitle: _withRepository(
        context,
        extension.requiresNewerApp
            ? Container(
                padding: tokens.badgePadding,
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: tokens.borderRadiusBadge,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 12,
                      color: colorScheme.onErrorContainer,
                    ),
                    SizedBox(width: tokens.gapXs),
                    Text(
                      context.l10n.storeRequiresVersion(
                        extension.minAppVersion ?? '',
                      ),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              )
            : Text(
                extension.description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
      ),
      trailingWidth: trailingWidth ?? _storeButtonWidth(context),
      trailing: isDownloading
          ? const AppLoadingIndicator(size: 24)
          : !context.isMornye
          ? ExpressiveButton(
              onPressed: extension.hasUpdate
                  ? onUpdate
                  : extension.isInstalled
                  ? null
                  : onInstall,
              outlined: extension.isInstalled && !extension.hasUpdate,
              tonal: extension.hasUpdate,
              icon: extension.isInstalled && !extension.hasUpdate
                  ? const Icon(Icons.check, size: 16)
                  : null,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              child: Text(
                extension.hasUpdate
                    ? context.l10n.storeUpdate
                    : extension.isInstalled
                    ? context.l10n.storeInstalled
                    : context.l10n.storeInstall,
              ),
            )
          : _mornyeAction(context),
    );
  }

  /// The Material phone row, boxed by its connected run: a neutral icon
  /// tile, the name with its version as plain text, and one action, a tonal
  /// Install or Update or a quiet Installed.
  Widget _buildPlain(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final settled = extension.isInstalled && !extension.hasUpdate;
    final supporting = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return ExtensionRow(
      showDivider: showDivider,
      onTap: onTap,
      avatar: ExtensionAvatar(
        imageUrl: extension.iconUrl,
        fallbackIcon: _getCategoryIcon(extension.category),
        background: colorScheme.surfaceContainerHigh,
        foreground: colorScheme.onSurfaceVariant,
      ),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(
            child: Text(
              extension.displayName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          SizedBox(width: tokens.gapSm),
          Text('v${extension.version}', style: supporting),
        ],
      ),
      subtitle: _withRepository(
        context,
        extension.requiresNewerApp
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 14,
                    color: colorScheme.error,
                  ),
                  SizedBox(width: tokens.gapXs),
                  Flexible(
                    child: Text(
                      context.l10n.storeRequiresVersion(
                        extension.minAppVersion ?? '',
                      ),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ),
                ],
              )
            : Text(
                extension.description,
                style: supporting,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
      ),
      trailingWidth: trailingWidth ?? _storeButtonWidth(context),
      trailing: isDownloading
          ? const AppLoadingIndicator(size: 24)
          : settled
          ? Semantics(
              label: context.l10n.storeInstalled,
              excludeSemantics: true,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    SizedBox(width: tokens.gapXs),
                    Text(
                      context.l10n.storeInstalled,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          // A compact tonal pill: 36 dp to see, 48 dp to touch. It gives
          // under the finger, as the chips do.
          : PhonePressGive(
              child: FilledButton.tonal(
                onPressed: extension.hasUpdate ? onUpdate : onInstall,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  minimumSize: const Size(64, 36),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  extension.hasUpdate
                      ? context.l10n.storeUpdate
                      : context.l10n.storeInstall,
                ),
              ),
            ),
    );
  }

  /// Mornye's end of a row: a small capsule that installs or updates, or a
  /// quiet Installed, and the version as a caption under it.
  Widget _mornyeAction(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final settled = extension.isInstalled && !extension.hasUpdate;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (settled)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.check_mark,
                size: 13,
                color: colorScheme.onSurfaceVariant,
              ),
              SizedBox(width: context.tokens.gapXs),
              Text(
                l10n.storeInstalled,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          )
        else
          FilledButton(
            onPressed: extension.hasUpdate ? onUpdate : onInstall,
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              backgroundColor: MornyeTheme.controlFill(context),
              foregroundColor: colorScheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(72, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(
              extension.hasUpdate ? l10n.storeUpdate : l10n.storeInstall,
            ),
          ),
        const SizedBox(height: 3),
        Text(
          'v${extension.version}',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
