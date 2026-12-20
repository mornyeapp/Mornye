import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:mornye/controllers/library_re_enrich_all.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/library_scan_failure.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_album_artwork_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/link/link_source_names.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/duplicate_review_sheet.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/utils/reveal_in_file_manager.dart';
import 'package:mornye/widgets/desktop/reveal_action.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/ios_library_folder_sheet.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/queue_swipe.dart';

part 'library_settings_page_widgets.dart';

class LibrarySettingsPage extends ConsumerStatefulWidget {
  const LibrarySettingsPage({super.key});

  @override
  ConsumerState<LibrarySettingsPage> createState() =>
      _LibrarySettingsPageState();
}

class _LibrarySettingsPageState extends ConsumerState<LibrarySettingsPage> {
  int _androidSdkVersion = 0;
  bool _hasStoragePermission = false;
  bool _isCleaningMissingFiles = false;
  bool _isFindingMovedDownloads = false;
  bool _isLoadingReEnrich = false;

  String _getDisplayPath(String path) {
    if (!path.startsWith('content://')) return path;
    try {
      final uri = Uri.parse(path);
      final treePath = uri.pathSegments.last;
      final decoded = Uri.decodeComponent(treePath);
      if (decoded.startsWith('primary:')) {
        return '/storage/emulated/0/${decoded.substring('primary:'.length)}';
      }
      return decoded;
    } catch (_) {
      return path;
    }
  }

  @override
  void initState() {
    super.initState();
    _initDeviceInfo();
  }

  Future<void> _initDeviceInfo() async {
    if (Platform.isAndroid) {
      final deviceInfo = DeviceInfoPlugin();
      final androidInfo = await deviceInfo.androidInfo;
      final sdkVersion = androidInfo.version.sdkInt;

      if (mounted) {
        setState(() {
          _androidSdkVersion = sdkVersion;
          _hasStoragePermission = sdkVersion >= 29 ? true : false;
        });
        if (sdkVersion < 29) {
          final hasPermission = await Permission.storage.isGranted;
          if (mounted) {
            setState(() => _hasStoragePermission = hasPermission);
          }
        }
      }
    } else if (Platform.isIOS) {
      setState(() => _hasStoragePermission = true);
    } else {
      setState(() => _hasStoragePermission = true);
    }
  }

  Future<bool> _requestStoragePermission() async {
    if (!Platform.isAndroid) return true;
    if (_androidSdkVersion >= 29) return true;

    final status = await Permission.storage.request();

    if (status.isGranted) {
      setState(() => _hasStoragePermission = true);
      return true;
    } else if (status.isPermanentlyDenied && mounted) {
      final shouldOpen = await showAppConfirmDialog(
        context,
        title: context.l10n.libraryStorageAccessRequired,
        message: context.l10n.libraryStorageAccessMessage,
        confirmLabel: context.l10n.setupOpenSettings,
        confirmIsDefault: true,
      );
      if (shouldOpen) await openAppSettings();
    }
    return false;
  }

  Future<void> _pickLibraryFolder() async {
    if (Platform.isAndroid && _androidSdkVersion >= 29) {
      // Use SAF tree picker - no MANAGE_EXTERNAL_STORAGE needed
      final result = await PlatformBridge.pickSafTree();
      if (result != null) {
        final treeUri = result['tree_uri'] as String? ?? '';
        if (treeUri.isNotEmpty) {
          final source = await ref
              .read(localLibraryProvider.notifier)
              .addSource(
                path: treeUri,
                displayName:
                    result['display_name'] as String? ??
                    _getDisplayPath(treeUri),
                volumeId: result['volume_id'] as String?,
                isRemovable: result['is_removable'] == true,
              );
          await ref
              .read(localLibraryProvider.notifier)
              .startSourceScan(source.id);
        }
      }
    } else {
      // Older Android needs storage permission; iOS chooses internal or Files.
      if (!_hasStoragePermission) {
        final granted = await _requestStoragePermission();
        if (!granted) return;
      }
      if (Platform.isIOS) {
        if (!mounted) return;
        IosPickedDirectory? picked;
        try {
          picked = await showIosLibraryFolderSheet(context);
        } catch (e) {
          if (mounted) {
            showAppSnackBar(
              context,
              content: Text(
                context.l10n.snackbarFolderPickerFailed(
                  context.friendlyError(e),
                ),
              ),
            );
          }
          return;
        }
        if (picked != null && mounted) {
          final library = ref.read(localLibraryProvider.notifier);
          final source = await library.addSource(
            path: picked.path,
            displayName: picked.bookmark.isEmpty
                ? context.l10n.setupAppDocumentsFolder
                : picked.path,
            bookmark: picked.bookmark,
          );
          await library.startSourceScan(source.id);
        }
        return;
      }
      String? result;
      try {
        result = Platform.isAndroid
            // Android 9 and older scan by path; pickDirectory gives a tree URI.
            // ignore: deprecated_member_use
            ? await FilePicker.getDirectoryPath()
            : await pickDesktopDirectoryPath();
      } catch (e) {
        // Linux reaches the picker through the desktop portal, which a
        // session may not run.
        if (mounted) {
          showAppSnackBar(
            context,
            content: Text(
              context.l10n.snackbarFolderPickerFailed(context.friendlyError(e)),
            ),
          );
        }
        return;
      }
      if (result != null) {
        final source = await ref
            .read(localLibraryProvider.notifier)
            .addSource(path: result, displayName: result);
        await ref
            .read(localLibraryProvider.notifier)
            .startSourceScan(source.id);
      }
    }
  }

  Future<void> _startScan({bool forceFullScan = false}) async {
    final sources = ref.read(localLibraryProvider).sources;
    if (sources.isEmpty) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.libraryScanSelectFolderFirst),
      );
      return;
    }
    await ref
        .read(localLibraryProvider.notifier)
        .scanAllSources(forceFullScan: forceFullScan);
  }

  Future<void> _cancelScan() async {
    await ref.read(localLibraryProvider.notifier).cancelScan();
  }

  Future<void> _pauseScan() async {
    await ref.read(localLibraryProvider.notifier).pauseScan();
  }

  Future<void> _resumeScan() async {
    await ref.read(localLibraryProvider.notifier).resumeScan();
  }

  Future<void> _clearLibrary() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.libraryClearConfirmTitle,
      message: context.l10n.libraryClearConfirmMessage,
      confirmLabel: context.l10n.dialogClear,
      cancelIsDefault: true,
      destructive: true,
      errorConfirm: true,
    );

    if (confirmed) {
      await ref.read(localLibraryProvider.notifier).clearLibrary();
      if (mounted) {
        showAppSnackBar(context, content: Text(context.l10n.libraryCleared));
      }
    }
  }

  Future<void> _cleanupMissingFiles() async {
    if (_isCleaningMissingFiles ||
        _isFindingMovedDownloads ||
        ref.read(localLibraryProvider).isScanning) {
      return;
    }
    final library = ref.read(localLibraryProvider.notifier);
    final downloads = ref.read(downloadHistoryProvider.notifier);
    setState(() => _isCleaningMissingFiles = true);
    try {
      final missingLibraryEntries = await library.cleanupMissingFiles();
      final orphanedDownloads = await downloads.cleanupOrphanedDownloads();
      if (!mounted) return;
      final removed = missingLibraryEntries + orphanedDownloads;
      showAppSnackBar(
        context,
        content: Text(
          removed == 0
              ? context.l10n.cacheCleanupNothing
              : context.l10n.libraryRemovedMissingFiles(removed),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.snackbarError(context.friendlyError(error))),
      );
    } finally {
      if (mounted) setState(() => _isCleaningMissingFiles = false);
    }
  }

  Future<void> _reEnrichAll() async {
    if (_isLoadingReEnrich) return;
    setState(() => _isLoadingReEnrich = true);
    try {
      await reEnrichWholeLibrary(context, ref, isActive: () => mounted);
    } finally {
      if (mounted) setState(() => _isLoadingReEnrich = false);
    }
  }

  Future<void> _findArtwork() async {
    if (ref.read(libraryAlbumArtworkProvider).running) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (!ref.read(libraryAlbumArtworkProvider.notifier).canLookUp()) {
      showAppSnackBar(
        context,
        content: Text(l10n.libraryFindArtworkNoProvider),
      );
      return;
    }
    var motion = false;
    // Animated covers mean a lookup for every album, so they are a choice,
    // offered only where the players and album pages show them.
    if (context.isMornye && ref.read(settingsProvider).motionArtworkEnabled) {
      final choice = await showAppBottomSheet<bool>(
        context: context,
        useRootNavigator: true,
        title: l10n.libraryFindArtwork,
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetOption(
              leading: const AppIcon(Icons.image_outlined),
              title: Text(context.l10n.libraryFindArtworkCovers),
              subtitle: Text(context.l10n.libraryFindArtworkCoversSubtitle),
              onTap: () => Navigator.pop(context, false),
            ),
            AppSheetOption(
              leading: const AppIcon(Icons.motion_photos_on_outlined),
              title: Text(context.l10n.libraryFindArtworkMotion),
              subtitle: Text(context.l10n.libraryFindArtworkMotionSubtitle),
              onTap: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      motion = choice;
    }
    try {
      final summary = await ref
          .read(libraryAlbumArtworkProvider.notifier)
          .findMissing(covers: true, motion: motion);
      if (summary == null) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            summary.albums == 0
                ? l10n.libraryFindArtworkNothing
                : l10n.libraryFindArtworkResult(
                    summary.covers,
                    summary.motion,
                    summary.failed,
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(l10n.snackbarError(context.friendlyError(error))),
      );
    }
  }

  Future<void> _findMovedDownloads() async {
    if (_isFindingMovedDownloads || _isCleaningMissingFiles) return;
    setState(() => _isFindingMovedDownloads = true);
    try {
      final result = await ref
          .read(downloadHistoryProvider.notifier)
          .findMovedDownloads();
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(
          context.l10n.libraryFindMovedDownloadsResult(
            result.relinked,
            result.missing,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.snackbarError(context.friendlyError(error))),
      );
    } finally {
      if (mounted) setState(() => _isFindingMovedDownloads = false);
    }
  }

  Future<void> _removeSource(LocalLibrarySource source) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.libraryRemoveFolder,
      message: context.l10n.libraryRemoveFolderMessage,
      confirmLabel: context.l10n.dialogRemove,
      cancelIsDefault: true,
      destructive: true,
      errorConfirm: true,
    );
    if (!confirmed) return;
    await ref.read(localLibraryProvider.notifier).removeSource(source.id);
    final settings = ref.read(settingsProvider);
    if (settings.localLibraryPath == source.path) {
      ref
          .read(settingsProvider.notifier)
          .setLocalLibraryPathAndBookmark('', '');
    }
  }

  String _getAutoScanLabel(BuildContext context, String mode) {
    switch (mode) {
      case 'on_open':
        return context.l10n.libraryAutoScanOnOpen;
      case 'daily':
        return context.l10n.libraryAutoScanDaily;
      case 'weekly':
        return context.l10n.libraryAutoScanWeekly;
      default:
        return context.l10n.libraryAutoScanOff;
    }
  }

  List<AppChoice<String>> _autoScanChoices(BuildContext context) => [
    AppChoice('off', Icons.block, context.l10n.libraryAutoScanOff),
    AppChoice('on_open', Icons.open_in_new, context.l10n.libraryAutoScanOnOpen),
    AppChoice('daily', Icons.today, context.l10n.libraryAutoScanDaily),
    AppChoice('weekly', Icons.date_range, context.l10n.libraryAutoScanWeekly),
  ];

  String _getDefaultViewLabel(BuildContext context, String view) {
    switch (view) {
      case 'all':
        return context.l10n.searchSongs;
      case 'albums':
        return context.l10n.historyFilterAlbums;
      case 'singles':
        return context.l10n.historyFilterSingles;
      case 'artists':
        return context.l10n.searchArtists;
      case 'genres':
        return context.l10n.libraryGenres;
      case 'playlists':
        return context.l10n.searchPlaylists;
      case 'folders':
        return context.l10n.libraryFolders;
      default:
        return context.l10n.libraryDefaultViewLastUsed;
    }
  }

  List<AppChoice<String>> _defaultViewChoices(BuildContext context) => [
    for (final (value, icon) in const [
      ('last', Icons.history),
      ('all', Icons.music_note),
      ('albums', Icons.album),
      ('singles', Icons.audiotrack),
      ('artists', Icons.person),
      ('genres', Icons.category_outlined),
      ('playlists', Icons.queue_music),
      ('folders', Icons.folder_outlined),
    ])
      AppChoice(value, icon, _getDefaultViewLabel(context, value)),
  ];

  String _artistGroupingLabel(
    BuildContext context,
    LibraryArtistGrouping mode,
  ) => switch (mode) {
    LibraryArtistGrouping.album => context.l10n.trackAlbumArtist,
    LibraryArtistGrouping.track => context.l10n.libraryTrackArtist,
    LibraryArtistGrouping.all => context.l10n.libraryAllArtistCredits,
  };

  String _getQualityLabelModeLabel(BuildContext context, String mode) {
    if (mode == AppSettings.libraryQualityLabelFileFormat) {
      return context.l10n.libraryQualityLabelFileFormat;
    }
    if (mode == AppSettings.libraryQualityLabelSimple) {
      return context.l10n.libraryQualityLabelSimple;
    }
    if (mode == AppSettings.libraryQualityLabelBitDepthOnly) {
      return context.l10n.audioAnalysisBitDepth;
    }
    if (mode == AppSettings.libraryQualityLabelBitDepth) {
      return '${context.l10n.audioAnalysisBitDepth} & '
          '${context.l10n.audioAnalysisSampleRate}';
    }
    if (mode == AppSettings.libraryQualityLabelBitDepthBitrate) {
      return '${context.l10n.audioAnalysisBitDepth} & '
          '${context.l10n.trackConvertBitrate}';
    }
    return context.l10n.trackConvertBitrate;
  }

  List<AppChoice<String>> _qualityLabelModeChoices(BuildContext context) => [
    for (final (value, icon) in const [
      (AppSettings.libraryQualityLabelBitrate, Icons.speed_rounded),
      (AppSettings.libraryQualityLabelBitDepthOnly, Icons.tune_rounded),
      (AppSettings.libraryQualityLabelBitDepth, Icons.graphic_eq_rounded),
      (
        AppSettings.libraryQualityLabelBitDepthBitrate,
        Icons.multiline_chart_rounded,
      ),
      (AppSettings.libraryQualityLabelFileFormat, Icons.audio_file_rounded),
    ])
      AppChoice(value, icon, _getQualityLabelModeLabel(context, value)),
    AppChoice(
      AppSettings.libraryQualityLabelSimple,
      Icons.short_text_rounded,
      context.l10n.libraryQualityLabelSimple,
      subtitle: context.l10n.libraryQualityLabelSimpleSubtitle,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final librarySources = ref.watch(
      localLibraryProvider.select((state) => state.sources),
    );
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: context.l10n.libraryTitle),

          // Scan snapshots land ~2.5x/s; keep the per-snapshot rebuild scoped
          // to the widgets that actually display scan state instead of the
          // whole settings page.
          SliverToBoxAdapter(
            child: Consumer(
              builder: (context, ref, _) {
                final libraryState = ref.watch(localLibraryProvider);
                return _LibraryHeroCard(
                  itemCount: libraryState.totalCount,
                  excludedDownloadedCount: libraryState.excludedDownloadedCount,
                  isScanning: libraryState.isScanning,
                  scanIsFinalizing: libraryState.scanIsFinalizing,
                  scanIsPaused: libraryState.scanIsPaused,
                  scanProgress: libraryState.scanProgress,
                  scanCurrentFile: libraryState.scanCurrentFile,
                  scanTotalFiles: libraryState.scanTotalFiles,
                  scannedFiles: libraryState.scannedFiles,
                  lastScannedAt: libraryState.lastScannedAt,
                );
              },
            ),
          ),

          SliverToBoxAdapter(
            child: SettingsGroup(
              connected: true,
              children: [
                SettingsChoiceItem<String>(
                  icon: Icons.grid_view_rounded,
                  title: context.l10n.libraryDefaultView,
                  subtitle: _getDefaultViewLabel(
                    context,
                    settings.defaultLibraryView,
                  ),
                  selected: settings.defaultLibraryView,
                  choices: _defaultViewChoices(context),
                  onSelected: ref
                      .read(settingsProvider.notifier)
                      .setDefaultLibraryView,
                ),
                SettingsChoiceItem<String>(
                  icon: Icons.graphic_eq_rounded,
                  title: context.l10n.trackAudioQuality,
                  subtitle: _getQualityLabelModeLabel(
                    context,
                    settings.libraryQualityLabelMode,
                  ),
                  selected: settings.libraryQualityLabelMode,
                  choices: _qualityLabelModeChoices(context),
                  onSelected: ref
                      .read(settingsProvider.notifier)
                      .setLibraryQualityLabelMode,
                ),
                SettingsSwitchItem(
                  icon: Icons.audio_file_outlined,
                  title: context.l10n.albumTrackFormatSetting,
                  value: settings.showAlbumTrackFormat,
                  onChanged: ref
                      .read(settingsProvider.notifier)
                      .setShowAlbumTrackFormat,
                ),
                SettingsSegmentedRow(
                  icon: Icons.timer_outlined,
                  title: context.l10n.albumTrackDurationSetting,
                  labels: {
                    for (final mode in AlbumTrackTime.values)
                      mode.name: mode.label(226) ?? context.l10n.audioInfoOff,
                  },
                  selected: settings.albumTrackTime.name,
                  onChanged: (name) => ref
                      .read(settingsProvider.notifier)
                      .setAlbumTrackTime(AlbumTrackTime.values.byName(name)),
                  showDivider: true,
                ),
                SettingsChoiceItem<LibraryArtistGrouping>(
                  icon: Icons.groups_outlined,
                  title: context.l10n.libraryArtistGrouping,
                  subtitle: _artistGroupingLabel(
                    context,
                    settings.libraryArtistGrouping,
                  ),
                  selected: settings.libraryArtistGrouping,
                  choices: [
                    for (final (mode, icon) in const [
                      (LibraryArtistGrouping.album, Icons.album_outlined),
                      (LibraryArtistGrouping.track, Icons.music_note_outlined),
                      (LibraryArtistGrouping.all, Icons.groups_outlined),
                    ])
                      AppChoice(
                        mode,
                        icon,
                        _artistGroupingLabel(context, mode),
                      ),
                  ],
                  onSelected: ref
                      .read(settingsProvider.notifier)
                      .setLibraryArtistGrouping,
                ),
                SettingsSwitchItem(
                  icon: Icons.account_circle_outlined,
                  title: context.l10n.libraryArtistPictures,
                  subtitle: context.l10n.libraryArtistPicturesDescription,
                  value: settings.libraryArtistPictures,
                  onChanged: (value) => ref
                      .read(settingsProvider.notifier)
                      .setLibraryArtistPictures(value),
                ),
                if (queueSwipeOffered && settings.usesBuiltInPlayer)
                  SettingsSwitchItem(
                    icon: Icons.queue_music,
                    title: context.l10n.swipeToQueue,
                    subtitle: context.l10n.swipeToQueueSubtitle,
                    value: settings.swipeToQueue,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setSwipeToQueue(value),
                  ),
                _LibrarySongTapChoice(
                  mode: settings.librarySongTap,
                  onChanged: (mode) => ref
                      .read(settingsProvider.notifier)
                      .setLibrarySongTap(mode),
                ),
              ],
            ),
          ),

          SliverToBoxAdapter(
            child: SettingsSectionHeader(
              title: context.l10n.libraryScanSettings,
            ),
          ),
          SliverToBoxAdapter(
            child: Consumer(
              builder: (context, ref, _) {
                final status = ref.watch(
                  localLibraryProvider.select(
                    (state) =>
                        (loading: state.isLoading, failed: state.loadFailed),
                  ),
                );
                if (!status.loading && !status.failed) {
                  return const SizedBox.shrink();
                }
                if (MornyeSettingsForm.of(context)) {
                  return SettingsFormGroup(
                    closed: false,
                    children: [
                      if (status.loading)
                        SettingsFormTextRow(
                          title: context.l10n.libraryLoading,
                          titleTrailing: const AppLoadingIndicator(
                            size: 12,
                            strokeWidth: 1.5,
                          ),
                        )
                      else
                        SettingsFormButtonRow(
                          title: context.l10n.dialogRetry,
                          note: context.l10n.libraryLoadFailed,
                          onPressed: () => ref
                              .read(localLibraryProvider.notifier)
                              .reloadFromStorage(),
                        ),
                    ],
                  );
                }
                return ListTile(
                  leading: status.loading
                      ? const AppLoadingIndicator(size: 24, strokeWidth: 2)
                      : AppIcon(Icons.error_outline, color: colorScheme.error),
                  title: Text(
                    status.loading
                        ? context.l10n.libraryLoading
                        : context.l10n.libraryLoadFailed,
                  ),
                  trailing: status.loading
                      ? null
                      : ExpressiveButton(
                          text: true,
                          onPressed: () => ref
                              .read(localLibraryProvider.notifier)
                              .reloadFromStorage(),
                          child: Text(context.l10n.dialogRetry),
                        ),
                );
              },
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsGroup(
              connected: true,
              children: [
                SettingsSwitchItem(
                  icon: Icons.library_music_outlined,
                  title: context.l10n.libraryEnableLocalLibrary,
                  subtitle: settings.localLibraryEnabled
                      ? context.l10n.libraryEnableLocalLibrarySubtitle
                      : context.l10n.extensionsDisabled,
                  value: settings.localLibraryEnabled,
                  onChanged: (value) => ref
                      .read(settingsProvider.notifier)
                      .setLocalLibraryEnabled(value),
                ),
                for (final source in librarySources)
                  Consumer(
                    builder: (context, ref, _) {
                      final scan = ref.watch(
                        localLibraryProvider.select((state) {
                          final active = state.scanningSourceId == source.id;
                          return (
                            active: active,
                            finalizing: active && state.scanIsFinalizing,
                            paused: active && state.scanIsPaused,
                            scanned: active ? state.scannedFiles : 0,
                            total: active ? state.scanTotalFiles : 0,
                            progress: active ? state.scanProgress : 0.0,
                            failures: state.scanFailures[source.id],
                          );
                        }),
                      );
                      return _LibrarySourceSettingsItem(
                        source: source,
                        link:
                            linkSourceName(
                              ref.watch(linkSourceNamesProvider),
                              source.path,
                            ) !=
                            null,
                        failures: scan.failures,
                        isScanning: scan.active,
                        isFinalizing: scan.finalizing,
                        isPaused: scan.paused,
                        scannedFiles: scan.scanned,
                        totalFiles: scan.total,
                        progress: scan.progress,
                        enabled: settings.localLibraryEnabled,
                        onEnabledChanged: (value) => ref
                            .read(localLibraryProvider.notifier)
                            .setSourceEnabled(source.id, value),
                        onScan: () => ref
                            .read(localLibraryProvider.notifier)
                            .startSourceScan(source.id),
                        onFullScan: () => ref
                            .read(localLibraryProvider.notifier)
                            .startSourceScan(source.id, forceFullScan: true),
                        onRemove: () => _removeSource(source),
                      );
                    },
                  ),
                SettingsDimmed(
                  enabled: settings.localLibraryEnabled,
                  child: SettingsItem(
                    icon: Icons.create_new_folder_outlined,
                    title: context.l10n.libraryAddFolder,
                    subtitle: librarySources.isEmpty
                        ? context.l10n.libraryFolderHint
                        : context.l10n.libraryAddFolderSubtitle,
                    onTap: settings.localLibraryEnabled
                        ? _pickLibraryFolder
                        : null,
                  ),
                ),
                SettingsSwitchItem(
                  icon: Icons.content_copy_outlined,
                  title: context.l10n.libraryShowDuplicateIndicator,
                  subtitle: settings.localLibraryShowDuplicates
                      ? context.l10n.libraryShowDuplicateIndicatorSubtitle
                      : context.l10n.extensionsDisabled,
                  value: settings.localLibraryShowDuplicates,
                  enabled: settings.localLibraryEnabled,
                  onChanged: (value) => ref
                      .read(settingsProvider.notifier)
                      .setLocalLibraryShowDuplicates(value),
                ),
                SettingsItem(
                  icon: Icons.difference_outlined,
                  title: context.l10n.libraryReviewDuplicates,
                  subtitle: context.l10n.libraryReviewDuplicatesSubtitle,
                  onTap: () => DuplicateReviewSheet.show(context),
                ),
                SettingsDimmed(
                  enabled: settings.localLibraryEnabled,
                  child: SettingsChoiceItem<String>(
                    icon: Icons.autorenew_rounded,
                    title: context.l10n.libraryAutoScan,
                    description: context.l10n.libraryAutoScanSubtitle,
                    subtitle: _getAutoScanLabel(
                      context,
                      settings.localLibraryAutoScan,
                    ),
                    selected: settings.localLibraryAutoScan,
                    choices: _autoScanChoices(context),
                    enabled: settings.localLibraryEnabled,
                    onSelected: ref
                        .read(settingsProvider.notifier)
                        .setLocalLibraryAutoScan,
                    showDivider: false,
                  ),
                ),
              ],
            ),
          ),

          if (settings.localLibraryEnabled) ...[
            SliverToBoxAdapter(
              child: SettingsSectionHeader(title: context.l10n.libraryActions),
            ),
            if (ref.watch(
              localLibraryProvider.select((s) => s.scanWasCancelled),
            ))
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16 + wideListInset(context),
                    8,
                    16 + wideListInset(context),
                    4,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.tertiaryContainer.withValues(
                        alpha: 0.6,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        AppIcon(
                          Icons.warning_amber_outlined,
                          color: colorScheme.onTertiaryContainer,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.l10n.libraryScanCancelled,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.onTertiaryContainer,
                                    ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                context.l10n.libraryScanCancelledSubtitle,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: colorScheme.onTertiaryContainer
                                          .withValues(alpha: 0.8),
                                    ),
                              ),
                            ],
                          ),
                        ),
                        ExpressiveButton(
                          text: true,
                          onPressed: _startScan,
                          child: Text(context.l10n.dialogRetry),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Consumer(
                builder: (context, ref, _) {
                  final (:isScanning, :hasLibraryItems) = ref.watch(
                    localLibraryProvider.select(
                      (s) => (
                        isScanning: s.isScanning,
                        hasLibraryItems: s.totalCount > 0,
                      ),
                    ),
                  );
                  final hasDownloads = ref.watch(
                    downloadHistoryProvider.select(
                      (state) => state.totalCount > 0,
                    ),
                  );
                  final canFindMoved =
                      !_isFindingMovedDownloads &&
                      !_isCleaningMissingFiles &&
                      hasDownloads;
                  final canCleanup =
                      !_isCleaningMissingFiles &&
                      !_isFindingMovedDownloads &&
                      !isScanning &&
                      (hasLibraryItems ||
                          hasDownloads ||
                          librarySources.isNotEmpty);
                  final canReEnrich =
                      !_isLoadingReEnrich && (hasLibraryItems || hasDownloads);
                  final (:artworkRunning, :bulkArtworkRunning) = ref.watch(
                    libraryAlbumArtworkProvider.select(
                      (s) => (
                        artworkRunning: s.running,
                        bulkArtworkRunning: s.running && s.albumKey == null,
                      ),
                    ),
                  );
                  final canFindArtwork = !artworkRunning && hasLibraryItems;
                  return SettingsGroup(
                    connected: true,
                    children: [
                      if (isScanning)
                        Consumer(
                          builder: (context, ref, _) {
                            final scan = ref.watch(
                              localLibraryProvider.select(
                                (s) => (
                                  isFinalizing: s.scanIsFinalizing,
                                  isPaused: s.scanIsPaused,
                                  progress: s.scanProgress,
                                  currentFile: s.scanCurrentFile,
                                  scannedFiles: s.scannedFiles,
                                  totalFiles: s.scanTotalFiles,
                                ),
                              ),
                            );
                            return _ScanProgressTile(
                              isFinalizing: scan.isFinalizing,
                              isPaused: scan.isPaused,
                              progress: scan.progress,
                              currentFile: scan.currentFile,
                              scannedFiles: scan.scannedFiles,
                              totalFiles: scan.totalFiles,
                              onPause: _pauseScan,
                              onResume: _resumeScan,
                              onCancel: _cancelScan,
                            );
                          },
                        )
                      else ...[
                        SettingsDimmed(
                          enabled: librarySources.isNotEmpty,
                          child: SettingsItem(
                            icon: Icons.refresh,
                            title: context.l10n.libraryScan,
                            subtitle: librarySources.isEmpty
                                ? context.l10n.libraryScanSelectFolderFirst
                                : context.l10n.libraryScanSubtitle,
                            // Acts at once: no page arrow.
                            trailing: const SizedBox.shrink(),
                            onTap: librarySources.isNotEmpty
                                ? _startScan
                                : null,
                          ),
                        ),
                        SettingsDimmed(
                          enabled: librarySources.isNotEmpty,
                          child: SettingsItem(
                            icon: Icons.sync,
                            title: context.l10n.libraryForceFullScan,
                            subtitle: context.l10n.libraryForceFullScanSubtitle,
                            trailing: const SizedBox.shrink(),
                            onTap: librarySources.isNotEmpty
                                ? () => _startScan(forceFullScan: true)
                                : null,
                          ),
                        ),
                        SettingsDimmed(
                          enabled: canReEnrich || _isLoadingReEnrich,
                          child: SettingsItem(
                            icon: Icons.travel_explore,
                            title: context.l10n.libraryReEnrichAll,
                            subtitle: context.l10n.libraryReEnrichAllSubtitle,
                            trailing: _isLoadingReEnrich
                                ? const AppLoadingIndicator(
                                    size: 20,
                                    strokeWidth: 2,
                                  )
                                : null,
                            onTap: canReEnrich ? _reEnrichAll : null,
                          ),
                        ),
                        if (bulkArtworkRunning)
                          Consumer(
                            builder: (context, ref, _) {
                              final artwork = ref.watch(
                                libraryAlbumArtworkProvider.select(
                                  (s) => (
                                    done: s.done,
                                    total: s.total,
                                    cancelling: s.cancelling,
                                  ),
                                ),
                              );
                              return _ArtworkProgressTile(
                                done: artwork.done,
                                total: artwork.total,
                                stopping: artwork.cancelling,
                                onStop: ref
                                    .read(libraryAlbumArtworkProvider.notifier)
                                    .cancel,
                              );
                            },
                          )
                        else
                          SettingsDimmed(
                            enabled: canFindArtwork,
                            child: SettingsItem(
                              icon: Icons.image_search_outlined,
                              title: context.l10n.libraryFindArtwork,
                              subtitle: context.l10n.libraryFindArtworkSubtitle,
                              trailing: artworkRunning
                                  ? const AppLoadingIndicator(
                                      size: 20,
                                      strokeWidth: 2,
                                    )
                                  : null,
                              onTap: canFindArtwork ? _findArtwork : null,
                            ),
                          ),
                      ],
                      SettingsDimmed(
                        enabled: canFindMoved || _isFindingMovedDownloads,
                        child: SettingsItem(
                          icon: Icons.manage_search,
                          title: context.l10n.libraryFindMovedDownloads,
                          // Greyed out with no downloads: say why.
                          subtitle: hasDownloads
                              ? context.l10n.libraryFindMovedDownloadsSubtitle
                              : context.l10n.libraryFindMovedDownloadsNone,
                          trailing: _isFindingMovedDownloads
                              ? const AppLoadingIndicator(
                                  size: 20,
                                  strokeWidth: 2,
                                )
                              // The spinner's place, so the text keeps
                              // its lines when the spinner comes.
                              : const SizedBox(width: 20),
                          onTap: canFindMoved ? _findMovedDownloads : null,
                        ),
                      ),
                      SettingsDimmed(
                        enabled: canCleanup || _isCleaningMissingFiles,
                        child: SettingsItem(
                          icon: Icons.cleaning_services_outlined,
                          title: context.l10n.libraryCleanupMissingFiles,
                          subtitle:
                              context.l10n.libraryCleanupMissingFilesSubtitle,
                          trailing: _isCleaningMissingFiles
                              ? const AppLoadingIndicator(
                                  size: 20,
                                  strokeWidth: 2,
                                )
                              : const SizedBox(width: 20),
                          onTap: canCleanup ? _cleanupMissingFiles : null,
                        ),
                      ),
                      SettingsDimmed(
                        enabled: hasLibraryItems,
                        child: SettingsItem(
                          icon: Icons.delete_outline,
                          title: context.l10n.libraryClear,
                          subtitle: context.l10n.libraryClearSubtitle,
                          onTap: hasLibraryItems ? _clearLibrary : null,
                          showDivider: false,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],

          SliverToBoxAdapter(
            child: SettingsInfoCard(
              glass: true,
              icon: Icons.info_outline,
              title: context.l10n.libraryAbout,
              message: context.l10n.libraryAboutDescription,
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}

/// What a tap on a Library song row does ([AppSettings.librarySongTap]): a
/// two-way choice under its title and the current choice's description.
class _LibrarySongTapChoice extends StatelessWidget {
  const _LibrarySongTapChoice({required this.mode, required this.onChanged});

  final String mode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final title = l10n.librarySongTap;
    final details = mode != AppSettings.librarySongTapPlay;
    final selected = details
        ? AppSettings.librarySongTapDetails
        : AppSettings.librarySongTapPlay;
    // The default comes first. Each names what the tap does: a bare
    // "Details" or "Play" read as the button on the row, which holds the
    // other action.
    final labels = {
      AppSettings.librarySongTapDetails: l10n.librarySongTapOpenDetails,
      AppSettings.librarySongTapPlay: l10n.librarySongTapPlaySong,
    };
    final description = details
        ? l10n.librarySongTapDetailsDescription
        : l10n.librarySongTapPlayDescription;
    if (MornyeSettingsForm.of(context)) {
      return SettingsSearchTarget(
        label: title,
        child: SettingsFormChoiceRow(
          title: title,
          labels: labels.values.toList(),
          selectedIndex: labels.keys.toList().indexOf(selected),
          onChanged: (index) => onChanged(labels.keys.elementAt(index)),
          note: description,
        ),
      );
    }
    final choice = context.isMornye
        ? MornyeSegmentedControl(
            labels: labels.values.toList(),
            selectedIndex: labels.keys.toList().indexOf(selected),
            onChanged: (index) => onChanged(labels.keys.elementAt(index)),
            samplesBackdrop: false,
          )
        : SettingsSegmentedChoice<String>(
            selected: selected,
            onChanged: onChanged,
            semanticLabel: title,
            options: [
              for (final MapEntry(:key, :value) in labels.entries)
                SettingsSegmentOption(value: key, label: value),
            ],
          );
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.tokens.rowPaddingH,
        vertical: context.tokens.rowPaddingVCompact,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!context.isMornye) ...[
                AppIcon(
                  Icons.play_circle_outline,
                  color: colorScheme.onSurfaceVariant,
                  size: 24,
                ),
                SizedBox(width: context.tokens.rowIconGap),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: textTheme.bodyLarge),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          choice,
        ],
      ),
    );
    return SettingsSearchTarget(label: title, child: content);
  }
}
