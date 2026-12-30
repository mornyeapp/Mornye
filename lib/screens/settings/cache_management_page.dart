import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_album_artwork_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/audio_analysis_cache.dart';
import 'package:mornye/services/cache_maintenance_service.dart';
import 'package:mornye/services/cache_overview.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/csv_import_service.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/explore_cache_store.dart';
import 'package:mornye/services/library_cleanup.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';
import 'package:mornye/widgets/settings_previews_library.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';

class CacheManagementPage extends ConsumerStatefulWidget {
  const CacheManagementPage({super.key});

  @override
  ConsumerState<CacheManagementPage> createState() =>
      _CacheManagementPageState();
}

class _CacheManagementPageState extends ConsumerState<CacheManagementPage> {
  /// The sizes measured last stand until the new ones are in.
  late CacheOverview? _overview = ref.read(cacheOverviewProvider);
  late bool _isLoading = _overview == null;
  String? _busyAction;

  /// Why the first read failed, shown in place of the rows.
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _refreshOverview(quiet: true);
  }

  bool get _isBusy => _busyAction != null;

  /// A [quiet] one over known sizes shows no sign of it.
  Future<void> _refreshOverview({bool quiet = false}) async {
    if (!mounted) return;
    if (!quiet) setState(() => _isLoading = true);

    try {
      final overview = await ref.read(cacheOverviewProvider.notifier).measure();
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _isLoading = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e;
      });
      // Without rows the page itself says it; a later refresh keeps them.
      if (_overview == null) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.snackbarError(context.friendlyError(e))),
      );
    }
  }

  Future<void> _clearAppCache() async {
    await DownloadedEmbeddedCoverResolver.clearPersistentCache();
    final cacheDir = await getApplicationCacheDirectory();
    await CacheMaintenanceService.clearDirectoryContents(cacheDir.path);
    // Covers on the pages under this one still point at the deleted files.
    DownloadedEmbeddedCoverResolver.announcePreviewsCleared();
  }

  Future<void> _clearTempCache() async {
    final tempDir = await getTemporaryDirectory();
    await CacheMaintenanceService.clearDirectoryContents(tempDir.path);
  }

  Future<void> _clearCoverCache() async {
    await CoverCacheManager.clearCache();
  }

  Future<void> _clearMotionArtwork() async {
    // Copies of folder covers live in the same directory.
    await ref.read(motionArtworkStoreProvider).clear();
    ref.read(motionArtworkFolderProvider).forget();
    if (mounted) ref.invalidate(playerMotionArtworkProvider);
  }

  Future<void> _clearLibraryCoverCache() async {
    final appSupportDir = await getApplicationSupportDirectory();
    final libraryCoverDir = Directory('${appSupportDir.path}/library_covers');
    await clearLibraryCoverFiles(
      libraryCoverDir,
      await LibraryDatabase.instance.database,
    );
    // Covers found online for albums come back from their saved addresses
    // without a scan or a new search.
    if (mounted) {
      unawaited(
        ref.read(libraryAlbumArtworkProvider.notifier).restoreMissing(),
      );
    }
  }

  Future<void> _clearAudioAnalysisCache() async {
    final appSupportDir = await getApplicationSupportDirectory();
    final analysisDir = AudioAnalysisDiskCache.directoryIn(appSupportDir.path);
    await CacheMaintenanceService.clearDirectoryContents(analysisDir.path);
  }

  Future<void> _clearExploreCache() async {
    final prefs = await SharedPreferences.getInstance();
    await ExploreCacheStore(prefs).clear();
  }

  Future<void> _clearTrackCache() async {
    await PlatformBridge.clearTrackCache();
  }

  Future<void> _clearAllCaches() async {
    final currentOverview = _overview;
    await _clearAppCache();
    if (currentOverview != null && !currentOverview.tempIsSameAsAppCache) {
      await _clearTempCache();
    }
    await _clearCoverCache();
    await _clearLibraryCoverCache();
    await _clearAudioAnalysisCache();
    await _clearExploreCache();
    await _clearTrackCache();
  }

  Future<bool> _confirmClear(String title, String message) =>
      showAppConfirmDialog(
        context,
        title: title,
        message: message,
        confirmLabel: context.l10n.dialogClear,
        cancelIsDefault: true,
        destructive: true,
      );

  Future<void> _runAction(
    String actionKey,
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    if (_isBusy || !mounted) return;
    final sizes = ref.read(cacheOverviewProvider.notifier);
    setState(() => _busyAction = actionKey);

    try {
      await action();
      if (!mounted) return;
      if (successMessage != null && successMessage.isNotEmpty) {
        showAppSnackBar(context, content: Text(successMessage));
      }
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.snackbarError(context.friendlyError(e))),
      );
    } finally {
      sizes.filesChanged();
      if (mounted) {
        setState(() => _busyAction = null);
        await _refreshOverview();
      }
    }
  }

  Future<void> _confirmAndRunAction({
    required String actionKey,
    required String targetLabel,
    required Future<void> Function() action,
  }) async {
    final confirmed = await _confirmClear(
      context.l10n.cacheClearConfirmTitle,
      context.l10n.cacheClearConfirmMessage(targetLabel),
    );
    if (!confirmed) return;

    if (!mounted) return;
    await _runAction(
      actionKey,
      action,
      successMessage: context.l10n.cacheClearSuccess(targetLabel),
    );
  }

  Future<void> _cleanupUnusedData() async {
    await _runAction('cleanup_unused', () async {
      final orphanedDownloads = await ref
          .read(downloadHistoryProvider.notifier)
          .cleanupOrphanedDownloads();
      final iosBookmark = ref.read(settingsProvider).localLibraryBookmark;
      final missingLibraryEntries = await ref
          .read(localLibraryProvider.notifier)
          .cleanupMissingFiles(
            iosBookmark: iosBookmark.isNotEmpty ? iosBookmark : null,
          );

      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(
          orphanedDownloads == 0 && missingLibraryEntries == 0
              ? context.l10n.cacheCleanupNothing
              : context.l10n.cacheCleanupResult(
                  orphanedDownloads,
                  missingLibraryEntries,
                ),
        ),
      );
    });
  }

  Future<void> _repairArtwork() async {
    final l10n = context.l10n;
    final useCsv = await showAppDialog<bool>(
      context: context,
      builder: (context) {
        // Material says what each choice reads and keeps Cancel the only
        // bare label; Mornye and TV keep the plain alert.
        final material = materialRefreshedLayout(context);
        return AppAlertDialog(
          icon: material ? const AppIcon(Icons.image_search_outlined) : null,
          title: Text(l10n.cacheRepairArtwork),
          content: material
              ? const _RepairArtworkSources()
              : Text(l10n.cacheRepairArtworkDesc),
          actions: [
            AppDialogAction(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.dialogCancel),
            ),
            AppDialogAction(
              outlined: material,
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.cacheRepairArtworkCsv),
            ),
            AppDialogAction(
              filled: true,
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.cacheRepairArtworkLocal),
            ),
          ],
        );
      },
    );
    if (!mounted || useCsv == null) return;
    await _runAction('repair_artwork', () async {
      final history = ref.read(downloadHistoryProvider.notifier);
      var csv = const <Track>[];
      if (useCsv) {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['csv'],
        );
        if (file == null) return;
        csv = await CsvImportService.parsePlaylistInBackground(
          await file.readAsBytes(),
          format: 'csv',
        );
        if (!csv.any((track) => track.coverUrl != null)) {
          if (mounted) {
            showAppSnackBar(
              context,
              content: Text(l10n.cacheRepairArtworkNoImages),
            );
          }
          return;
        }
      }
      final result = await history.repairMissingArtwork(csv);
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(
          l10n.cacheRepairArtworkResult(result.downloads, result.entries),
        ),
      );
    });
  }

  String _sizeLabel(int fileCount, int totalSizeBytes) {
    if (fileCount == 0 || totalSizeBytes == 0) return context.l10n.cacheNoData;
    return context.l10n.cacheSizeWithFiles(
      formatBytes(totalSizeBytes),
      fileCount,
    );
  }

  /// A cache row whose clear button confirms with [title] as the target.
  /// [footer] carries a phone's share line.
  Widget _clearRow(
    IconData icon,
    String title,
    String description,
    String sizeInfo,
    String actionKey,
    Future<void> Function() action, {
    bool showDivider = true,
    Widget? footer,
  }) => SettingsItem(
    icon: icon,
    title: title,
    subtitle: '$description\n$sizeInfo',
    footer: footer,
    trailing: _buildClearTrailing(
      actionKey,
      () => _confirmAndRunAction(
        actionKey: actionKey,
        targetLabel: title,
        action: action,
      ),
    ),
    showDivider: showDivider,
  );

  /// Every cached kind in row order, with the bytes it holds on disk; track
  /// lookups count entries, so they hold none here.
  List<_CacheKind> _kinds(CacheOverview overview) {
    final l10n = context.l10n;
    final temp = overview.tempIsSameAsAppCache ? null : overview.tempStats;
    return [
      (
        icon: Icons.folder_outlined,
        title: l10n.cacheAppDirectory,
        description: l10n.cacheAppDirectoryDesc,
        size: _sizeLabel(
          overview.appCacheStats.fileCount,
          overview.appCacheStats.totalSizeBytes,
        ),
        key: 'clear_app_cache',
        action: _clearAppCache,
        bytes: overview.appCacheStats.totalSizeBytes,
      ),
      if (temp != null)
        (
          icon: Icons.timer_outlined,
          title: l10n.cacheTempDirectory,
          description: l10n.cacheTempDirectoryDesc,
          size: _sizeLabel(temp.fileCount, temp.totalSizeBytes),
          key: 'clear_temp_cache',
          action: _clearTempCache,
          bytes: temp.totalSizeBytes,
        ),
      (
        icon: Icons.image_outlined,
        title: l10n.cacheCoverImage,
        description: l10n.cacheCoverImageDesc,
        size: _sizeLabel(
          overview.coverStats.fileCount,
          overview.coverStats.totalSizeBytes,
        ),
        key: 'clear_cover_cache',
        action: _clearCoverCache,
        bytes: overview.coverStats.totalSizeBytes,
      ),
      (
        icon: Icons.library_music_outlined,
        title: l10n.cacheLibraryCover,
        description: l10n.cacheLibraryCoverDesc,
        size: _sizeLabel(
          overview.libraryCoverStats.fileCount,
          overview.libraryCoverStats.totalSizeBytes,
        ),
        key: 'clear_library_cover_cache',
        action: _clearLibraryCoverCache,
        bytes: overview.libraryCoverStats.totalSizeBytes,
      ),
      (
        icon: Icons.graphic_eq_outlined,
        title: l10n.cacheAudioAnalysis,
        description: l10n.cacheAudioAnalysisDesc,
        size: _sizeLabel(
          overview.audioAnalysisStats.fileCount,
          overview.audioAnalysisStats.totalSizeBytes,
        ),
        key: 'clear_audio_analysis_cache',
        action: _clearAudioAnalysisCache,
        bytes: overview.audioAnalysisStats.totalSizeBytes,
      ),
      (
        icon: Icons.video_library_outlined,
        title: l10n.cacheMotionArtwork,
        description: l10n.cacheMotionArtworkDesc,
        size: overview.motionStats.totalSizeBytes > 0
            ? formatBytes(overview.motionStats.totalSizeBytes)
            : l10n.cacheNoData,
        key: 'clear_motion_artwork',
        action: _clearMotionArtwork,
        bytes: overview.motionStats.totalSizeBytes,
      ),
      (
        icon: Icons.explore_outlined,
        title: l10n.cacheExploreFeed,
        description: l10n.cacheExploreFeedDesc,
        size: overview.hasExploreCache
            ? l10n.cacheSizeOnly(formatBytes(overview.exploreCacheBytes))
            : l10n.cacheNoData,
        key: 'clear_explore_cache',
        action: _clearExploreCache,
        bytes: overview.exploreCacheBytes,
      ),
      (
        icon: Icons.memory_outlined,
        title: l10n.cacheTrackLookup,
        description: l10n.cacheTrackLookupDesc,
        size: overview.trackCacheEntries > 0
            ? l10n.cacheEntries(overview.trackCacheEntries)
            : l10n.cacheNoData,
        key: 'clear_track_cache',
        action: _clearTrackCache,
        bytes: 0,
      ),
    ];
  }

  /// Each kind's share of the total, in row order.
  List<double> _shares(CacheOverview overview) {
    final total = overview.totalKnownDiskCacheBytes;
    return [
      for (final kind in _kinds(overview)) total > 0 ? kind.bytes / total : 0.0,
    ];
  }

  /// Material's summary: the total over one bar split by kind, then Clear
  /// all in the error colour.
  Widget _partOverview(CacheOverview overview) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final total = overview.totalKnownDiskCacheBytes;
    final motion = AppMotion.surface(context);
    return SettingsGroup(
      connected: true,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.rowPaddingH,
            vertical: tokens.gapLg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      container: true,
                      label: context.l10n.cacheEstimatedTotal(
                        formatBytes(total),
                      ),
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.l10n.cacheSummaryTitle,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          // The total rolls to its new size after a clear.
                          TweenAnimationBuilder<double>(
                            tween: Tween(
                              begin: total.toDouble(),
                              end: total.toDouble(),
                            ),
                            duration: motion.duration,
                            curve: motion.curve,
                            builder: (context, value, _) => Text(
                              formatBytes(value.round()),
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _refreshButton(),
                ],
              ),
              const SizedBox(height: 12),
              StorageShareBar(shares: _shares(overview)),
            ],
          ),
        ),
        SettingsItem(
          icon: Icons.delete_sweep_outlined,
          iconColor: colorScheme.error,
          title: context.l10n.cacheClearAll,
          titleColor: colorScheme.error,
          subtitle: context.l10n.cacheSummarySubtitle,
          trailing: _busyAction == 'clear_all'
              ? const AppLoadingIndicator(size: 18, strokeWidth: 2)
              : null,
          showChevron: false,
          onTap: _isBusy ? null : _confirmClearAll,
          showDivider: false,
        ),
      ],
    );
  }

  /// A Mornye phone's or tablet's summary: the total, then Clear all as a red
  /// row. The page's bar has the refresh.
  Widget _mornyeOverview(CacheOverview overview) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    return SettingsGroup(
      children: [
        Container(
          // Without a width the group would center a short text.
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: tokens.rowPaddingH,
            vertical: tokens.gapMd,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.cacheEstimatedTotal(
                  formatBytes(overview.totalKnownDiskCacheBytes),
                ),
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 2),
              Text(
                context.l10n.cacheSummarySubtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          indent: tokens.rowPaddingH,
          endIndent: tokens.rowPaddingH,
          color: colorScheme.outlineVariant,
        ),
        SettingsItem(
          title: context.l10n.cacheClearAll,
          titleColor: colorScheme.error,
          trailing: _busyAction == 'clear_all'
              ? const AppLoadingIndicator(size: 18, strokeWidth: 2)
              : null,
          showChevron: false,
          onTap: _isBusy ? null : _confirmClearAll,
          showDivider: false,
        ),
      ],
    );
  }

  Widget _buildClearTrailing(String actionKey, VoidCallback onPressed) {
    final form = MornyeSettingsForm.of(context);
    if (_busyAction == actionKey) {
      return AppLoadingIndicator(size: form ? 14 : 18, strokeWidth: 2);
    }
    if (form) {
      return SettingsFormPushButton(
        title: context.l10n.dialogClear,
        onPressed: _isBusy ? null : onPressed,
      );
    }

    return ExpressiveButton(
      text: true,
      onPressed: _isBusy ? null : onPressed,
      child: Text(context.l10n.dialogClear),
    );
  }

  Future<void> _confirmClearAll() async {
    final l10n = context.l10n;
    final confirmed = await _confirmClear(
      l10n.cacheClearAllConfirmTitle,
      l10n.cacheClearAllExceptMotionMessage,
    );
    if (!confirmed || !mounted) return;
    await _runAction(
      'clear_all',
      _clearAllCaches,
      successMessage: l10n.cacheClearSuccess(l10n.cacheClearAll),
    );
  }

  /// The desktop form's summary: the estimate as a plain row and its two
  /// actions as push buttons, in place of the tinted card.
  List<Widget> _formOverview(CacheOverview overview) => settingsSectionSlivers(
    title: context.l10n.cacheSummaryTitle,
    children: [
      SettingsFormTextRow(
        title: context.l10n.cacheEstimatedTotal(
          formatBytes(overview.totalKnownDiskCacheBytes),
        ),
        note: context.l10n.cacheSummarySubtitle,
      ),
      SettingsSearchTarget(
        label: context.l10n.cacheClearAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SettingsFormPushButton(
                title: context.l10n.cacheClearAll,
                onPressed: _isBusy ? null : _confirmClearAll,
              ),
              SettingsFormPushButton(
                title: context.l10n.cacheRefreshStats,
                onPressed: _isBusy || _isLoading ? null : _refreshOverview,
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _overviewSurface({required Widget child}) {
    final scheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    if (MornyeSettingsTheme.desktopList(context)) {
      // A computer states the estimate as text at the top of the column.
      final edge =
          MornyeSettingsTheme.desktopColumnEdge + context.tokens.rowPaddingH;
      return Padding(
        padding: EdgeInsets.fromLTRB(edge, 14, edge, 4),
        child: child,
      );
    }
    final content = Padding(padding: const EdgeInsets.all(16), child: child);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: mornye
              ? scheme.surfaceContainer
              : scheme.primaryContainer.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(mornye ? 28 : 18),
        ),
        child: content,
      ),
    );
  }

  /// Measures anew. A later refresh keeps the rows in place and spins here.
  Widget _refreshButton() {
    final form = MornyeSettingsForm.of(context);
    if (_isLoading && _overview != null) {
      return SizedBox.square(
        dimension: form ? 22 : 48,
        child: Center(
          child: AppLoadingIndicator(size: form ? 14 : 18, strokeWidth: 2),
        ),
      );
    }
    return AppIconButton(
      tooltip: context.l10n.cacheRefresh,
      onPressed: _isBusy ? null : _refreshOverview,
      icon: const AppIcon(Icons.refresh),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final form = MornyeSettingsForm.of(context);
    final overview = _overview;
    // Material has the refresh in its own summary.
    final part = materialRefreshedLayout(context);
    final kinds = overview == null ? const <_CacheKind>[] : _kinds(overview);
    final shares = overview == null ? const <double>[] : _shares(overview);

    return MornyeSettingsTheme(
      child: SettingsPageFrame(
        title: context.l10n.cacheTitle,
        actions: [if (!part) _refreshButton()],
        slivers: [
          LoadedSliverFadeIn(
            key: const ValueKey('cache-sizes'),
            loading: overview == null && _isLoading,
            sliver: SliverMainAxisGroup(
              slivers: [
                if (overview == null &&
                    !_isLoading &&
                    _loadError != null &&
                    form)
                  SliverToBoxAdapter(
                    child: SettingsInfoCard(
                      tone: SettingsInfoTone.error,
                      icon: Icons.error_outline,
                      message: context.l10n.cacheLoadFailed(
                        context.friendlyError(_loadError),
                      ),
                      action: SettingsFormPushButton(
                        title: context.l10n.dialogRetry,
                        onPressed: _refreshOverview,
                      ),
                    ),
                  )
                else if (overview == null && !_isLoading && _loadError != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      // Material says the failure first and keeps the cause under it.
                      child: part
                          ? ErrorCard(
                              title: context.l10n.cacheLoadFailedTitle,
                              error: context.friendlyError(_loadError),
                              colorScheme: colorScheme,
                              onRetry: _refreshOverview,
                            )
                          : ErrorCard(
                              error: context.l10n.cacheLoadFailed(
                                context.friendlyError(_loadError),
                              ),
                              colorScheme: colorScheme,
                              onRetry: _refreshOverview,
                            ),
                    ),
                  )
                else if (overview == null && part)
                  const SliverToBoxAdapter(
                    child: SizedBox(
                      height: 200,
                      child: Center(child: AppLoadingIndicator()),
                    ),
                  )
                else if (overview == null)
                  const SliverFillRemaining(
                    child: Center(child: AppLoadingIndicator()),
                  )
                else ...[
                  if (form)
                    ..._formOverview(overview)
                  else if (part)
                    SliverToBoxAdapter(child: _partOverview(overview))
                  else if (mornye && !isDesktopPlatform)
                    SliverToBoxAdapter(child: _mornyeOverview(overview))
                  else
                    SliverToBoxAdapter(
                      child: _overviewSurface(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.l10n.cacheSummaryTitle,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: mornye
                                        ? colorScheme.onSurface
                                        : colorScheme.onPrimaryContainer,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              context.l10n.cacheEstimatedTotal(
                                formatBytes(overview.totalKnownDiskCacheBytes),
                              ),
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(
                                    color: mornye
                                        ? colorScheme.onSurface
                                        : colorScheme.onPrimaryContainer,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              context.l10n.cacheSummarySubtitle,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: mornye
                                        ? colorScheme.onSurfaceVariant
                                        : colorScheme.onPrimaryContainer
                                              .withValues(alpha: 0.85),
                                  ),
                            ),
                            const SizedBox(height: 12),
                            SettingsSearchTarget(
                              label: context.l10n.cacheClearAll,
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  AppActionButton(
                                    isDestructive: true,
                                    style: FilledButton.styleFrom(
                                      backgroundColor:
                                          colorScheme.secondaryContainer,
                                      foregroundColor:
                                          colorScheme.onSecondaryContainer,
                                    ),
                                    onPressed: _isBusy
                                        ? null
                                        : _confirmClearAll,
                                    icon: const AppIcon(
                                      Icons.delete_sweep_outlined,
                                    ),
                                    label: Text(context.l10n.cacheClearAll),
                                  ),
                                  AppActionButton(
                                    outlined: true,
                                    glass: false,
                                    onPressed: _isBusy || _isLoading
                                        ? null
                                        : _refreshOverview,
                                    icon: const AppIcon(Icons.refresh),
                                    label: Text(context.l10n.cacheRefreshStats),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  ...settingsSectionSlivers(
                    title: context.l10n.cacheSectionStorage,
                    children: [
                      for (final (index, kind) in kinds.indexed)
                        _clearRow(
                          kind.icon,
                          kind.title,
                          kind.description,
                          kind.size,
                          kind.key,
                          kind.action,
                          showDivider: index < kinds.length - 1,
                          // Material shows each kind's part of the bar above.
                          footer: part && shares[index] > 0
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: StorageShareLine(
                                    share: shares[index],
                                    index: index,
                                  ),
                                )
                              : null,
                        ),
                    ],
                  ),

                  ...settingsSectionSlivers(
                    title: context.l10n.cacheSectionMaintenance,
                    children: [
                      SettingsItem(
                        icon: Icons.image_search_outlined,
                        title: context.l10n.cacheRepairArtwork,
                        subtitle: context.l10n.cacheRepairArtworkDesc,
                        onTap: _isBusy ? null : _repairArtwork,
                        trailing: _busyAction == 'repair_artwork'
                            ? const AppLoadingIndicator(
                                size: 18,
                                strokeWidth: 2,
                              )
                            : null,
                      ),
                      SettingsItem(
                        icon: Icons.cleaning_services_outlined,
                        title: context.l10n.cacheCleanupUnused,
                        subtitle: context.l10n.cacheCleanupUnusedDesc,
                        trailing: _buildClearTrailing(
                          'cleanup_unused',
                          _cleanupUnusedData,
                        ),
                        showDivider: false,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The Repair artwork prompt on Material: each choice by its button's
/// label with what it takes covers from, then what stays untouched.
class _RepairArtworkSources extends StatelessWidget {
  const _RepairArtworkSources();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final label = TextStyle(
      color: Theme.of(context).colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    );
    Widget source(String name, String hint) => Text.rich(
      TextSpan(
        text: '$name\n',
        style: label,
        children: [
          TextSpan(text: hint, style: DefaultTextStyle.of(context).style),
        ],
      ),
    );
    // Scrolls above the pinned actions where a large text size fills it.
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          source(
            l10n.cacheRepairArtworkLocal,
            l10n.cacheRepairArtworkLocalHint,
          ),
          SizedBox(height: tokens.gapMd),
          source(l10n.cacheRepairArtworkCsv, l10n.cacheRepairArtworkCsvHint),
          SizedBox(height: tokens.gapMd),
          Text(l10n.cacheRepairArtworkKeeps),
        ],
      ),
    );
  }
}

typedef _CacheKind = ({
  IconData icon,
  String title,
  String description,
  String size,
  String key,
  Future<void> Function() action,
  int bytes,
});
