import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/theme/mornye_icons.dart' show mornyeArrowForward;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/network_storage_screen.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show playbackResumeProvider;
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/folder_path_template.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/saf_download_tree.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_files.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';

part 'files_settings_page_widgets.dart';
part 'files_settings_page_reorganize.dart';

/// Shows the Android rows on any host with this SDK level, for tests.
@visibleForTesting
int? debugFilesAndroidSdkOverride;

/// A part of Files & Folders that a phone shows as a page of its own.
enum FilesSettingsSection { names, folders }

/// The phone part holding the row a Settings search result names by
/// [label], or null for a row on the Files & Folders list itself.
FilesSettingsSection? filesSectionFor(AppLocalizations l10n, String label) {
  const names = FilesSettingsSection.names;
  const folders = FilesSettingsSection.folders;
  return <String, FilesSettingsSection>{
    l10n.downloadFilenameFormat: names,
    l10n.downloadSingleFilenameFormat: names,
    l10n.downloadSeparateSinglesFolder: folders,
    l10n.downloadAlbumFolderStructure: folders,
    l10n.downloadFolderOrganization: folders,
    l10n.downloadFolderTemplate: folders,
    l10n.downloadCreatePlaylistSourceFolder: folders,
    l10n.downloadSaveFolderCover: folders,
    l10n.downloadFolderCoverSize: folders,
    l10n.downloadSaveMotionArtwork: folders,
    l10n.downloadUseAlbumArtistForFolders: folders,
    l10n.downloadArtistNameFilters: folders,
    l10n.downloadUsePrimaryArtistOnly: folders,
    l10n.downloadFilterContributing: folders,
  }[label];
}

class FilesSettingsPage extends ConsumerStatefulWidget {
  const FilesSettingsPage({super.key, this.section});

  /// The part a phone opens directly; null shows the whole page.
  final FilesSettingsSection? section;

  @override
  ConsumerState<FilesSettingsPage> createState() => _FilesSettingsPageState();
}

class _FilesSettingsPageState extends ConsumerState<FilesSettingsPage> {
  int _androidSdkVersion = 0;
  bool _hasAllFilesAccess = false;
  bool _artistFolderFiltersExpanded = false;
  bool _safAccessLost = false;

  /// The settings of the current build, read by the rows and their callbacks.
  late AppSettings _settings;
  AppSettings get settings => _settings;

  bool get _android =>
      debugFilesAndroidSdkOverride != null || Platform.isAndroid;

  /// The part a Settings search result lives in on a phone.
  FilesSettingsSection? _searchSection;
  bool _searchResolved = false;

  @override
  void initState() {
    super.initState();
    _initDeviceInfo();
    _checkSafAccess();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_searchResolved) return;
    _searchResolved = true;
    final target = settingsSearchTargetOf(context);
    if (widget.section == null && target != null) {
      _searchSection = filesSectionFor(context.l10n, target);
    }
  }

  Future<void> _checkSafAccess() async {
    if (!Platform.isAndroid) return;
    final settings = ref.read(settingsProvider);
    if (settings.storageMode != 'saf' || settings.downloadTreeUri.isEmpty) {
      if (mounted && _safAccessLost) setState(() => _safAccessLost = false);
      return;
    }
    final accessible = await PlatformBridge.isSafTreeAccessible(
      settings.downloadTreeUri,
    );
    if (mounted) setState(() => _safAccessLost = !accessible);
  }

  Future<void> _pickSafTreeAndSave() async {
    await pickAndStoreSafDownloadTree(ref);
  }

  Future<void> _initDeviceInfo() async {
    if (debugFilesAndroidSdkOverride case final sdk?) {
      _androidSdkVersion = sdk;
      return;
    }
    if (Platform.isAndroid) {
      final deviceInfo = DeviceInfoPlugin();
      final androidInfo = await deviceInfo.androidInfo;
      final sdkVersion = androidInfo.version.sdkInt;
      final hasAccess = await Permission.manageExternalStorage.isGranted;
      if (mounted) {
        setState(() {
          _androidSdkVersion = sdkVersion;
          _hasAllFilesAccess = hasAccess;
        });
      }
    }
  }

  Future<void> _requestAllFilesAccess() async {
    final status = await Permission.manageExternalStorage.request();
    if (status.isGranted) {
      ref.read(settingsProvider.notifier).setUseAllFilesAccess(true);
      if (mounted) setState(() => _hasAllFilesAccess = true);
    } else if (status.isPermanentlyDenied && mounted) {
      final shouldOpen = await showAppConfirmDialog(
        context,
        title: context.l10n.setupStorageAccessRequired,
        message: context.l10n.allFilesAccessDeniedMessage,
        confirmLabel: context.l10n.setupOpenSettings,
        confirmIsDefault: true,
      );
      if (shouldOpen) await openAppSettings();
    }
  }

  Future<void> _disableAllFilesAccess() async {
    ref.read(settingsProvider.notifier).setUseAllFilesAccess(false);
    if (mounted) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.allFilesAccessDisabledMessage),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _settings = ref.watch(settingsProvider);
    // A phone splits the page into a short list of smaller pages.
    if (materialPhoneLayout(context)) return _buildPhone(context);
    return PopScope(
      canPop: true,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.settingsFiles),
            ..._allSlivers(),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  Widget _downloadDirectoryRow() => SettingsItem(
    icon: Icons.folder_outlined,
    title: context.l10n.downloadDirectory,
    subtitle: settings.downloadDirectory.isEmpty
        ? (Platform.isIOS
              ? context.l10n.setupAppDocumentsFolder
              : isDesktopPlatform
              ? 'Music/$desktopOutputFolderName'
              : 'Download/Mornye')
        : settings.downloadDirectory,
    onTap: () => _pickDirectory(context, ref),
  );

  Widget _networkDestinationRow() => SettingsItem(
    icon: Icons.dns_outlined,
    title: context.l10n.networkDownloadDestination,
    subtitle: settings.networkDownloadFolder.isEmpty
        ? context.l10n.networkDownloadDestinationUnset
        : settings.networkDownloadLabel,
    onTap: () => pushPage<void>(context, (_) => const NetworkStorageScreen()),
    showDivider: settings.networkDownloadFolder.isNotEmpty,
  );

  Widget _useLocalDownloadsRow() => SettingsItem(
    icon: Icons.phone_android_outlined,
    title: context.l10n.networkUseLocalDownloads,
    // Acts at once: no page arrow.
    trailing: const SizedBox.shrink(),
    onTap: () =>
        ref.read(settingsProvider.notifier).setNetworkDownloadFolder('', ''),
    showDivider: false,
  );

  bool get _safAccessLostShown =>
      _android &&
      _safAccessLost &&
      settings.storageMode == 'saf' &&
      settings.downloadTreeUri.isNotEmpty;

  Widget _safAccessLostCard() => SettingsInfoCard(
    icon: Icons.warning_amber_outlined,
    tone: SettingsInfoTone.error,
    title: context.l10n.downloadFolderAccessLostTitle,
    message: context.l10n.downloadFolderAccessLostSubtitle,
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    action: ExpressiveButton(
      tonal: true,
      onPressed: () async {
        await _pickSafTreeAndSave();
        await _checkSafAccess();
      },
      child: Text(context.l10n.downloadFolderReselect),
    ),
  );

  Widget _filenameFormatRow() => SettingsItem(
    icon: Icons.text_fields,
    title: context.l10n.downloadFilenameFormat,
    subtitle: settings.filenameFormat,
    onTap: () => _showFormatEditor(context, ref, settings.filenameFormat),
  );

  Widget _singleFilenameFormatRow() => SettingsItem(
    icon: Icons.music_note_outlined,
    title: context.l10n.downloadSingleFilenameFormat,
    subtitle: settings.singleFilenameFormat,
    onTap: () => _showFormatEditor(
      context,
      ref,
      settings.singleFilenameFormat,
      onSave: ref.read(settingsProvider.notifier).setSingleFilenameFormat,
      title: context.l10n.downloadSingleFilenameFormat,
      description: context.l10n.downloadSingleFilenameFormatDescription,
    ),
  );

  Widget _saveFolderCoverRow() => SettingsSwitchItem(
    icon: Icons.image_outlined,
    title: context.l10n.downloadSaveFolderCover,
    subtitle: context.l10n.downloadSaveFolderCoverSubtitle,
    value: settings.saveFolderCover,
    onChanged: ref.read(settingsProvider.notifier).setSaveFolderCover,
  );

  Widget _folderCoverSizeRow() => SettingsChoiceItem<int>(
    icon: Icons.photo_size_select_large_outlined,
    title: context.l10n.downloadFolderCoverSize,
    description: context.l10n.downloadFolderCoverSizeDescription,
    subtitle: _folderCoverSizeLabel(context, settings.folderCoverMaxDimension),
    selected: settings.folderCoverMaxDimension,
    choices: [
      for (final maxDimension in const [0, 500, 1000, 1500, 2000])
        AppChoice(
          maxDimension,
          maxDimension == 0 ? Icons.image_outlined : Icons.compress_outlined,
          _folderCoverSizeLabel(context, maxDimension),
        ),
    ],
    onSelected: ref.read(settingsProvider.notifier).setFolderCoverMaxDimension,
  );

  Widget _saveMotionArtworkRow() => SettingsSwitchItem(
    icon: Icons.motion_photos_on_outlined,
    title: context.l10n.downloadSaveMotionArtwork,
    subtitle: context.l10n.downloadSaveMotionArtworkSubtitle,
    value: settings.saveMotionArtworkFile,
    onChanged: ref.read(settingsProvider.notifier).setSaveMotionArtworkFile,
    showDivider: false,
  );

  /// Every part in one list, as on a tablet, a computer and in Mornye.
  List<Widget> _allSlivers() {
    final colorScheme = Theme.of(context).colorScheme;
    return [
      ...settingsSectionSlivers(
        title: context.l10n.setupDownloadLocationTitle,
        children: [
          _downloadDirectoryRow(),
          _networkDestinationRow(),
          if (settings.networkDownloadFolder.isNotEmpty)
            _useLocalDownloadsRow(),
        ],
      ),
      if (_safAccessLostShown) SliverToBoxAdapter(child: _safAccessLostCard()),

      ...settingsSectionSlivers(
        title: context.l10n.sectionFileSettings,
        children: [
          _filenameFormatRow(),
          _singleFilenameFormatRow(),
          _saveFolderCoverRow(),
          if (settings.saveFolderCover) _folderCoverSizeRow(),
          _saveMotionArtworkRow(),
        ],
      ),

      ...settingsSectionSlivers(
        title: context.l10n.downloadFolderOrganization,
        children: [
          _separateSinglesRow(),
          _folderTemplateRow(),
          if (settings.separateSingles) _albumFolderStructureRow(),
          if (!settings.separateSingles) _folderOrganizationRow(),
          _playlistFolderRow(),
          _albumArtistFoldersRow(),
          // The desktop form shows both filters as checkboxes, with no
          // row to fold them away.
          if (!MornyeSettingsForm.of(context)) _artistFiltersFoldRow(),
          if (_artistFolderFiltersExpanded ||
              MornyeSettingsForm.of(context)) ...[
            _primaryArtistOnlyRow(),
            _filterContributingRow(),
          ],
        ],
      ),

      ...settingsSectionSlivers(
        title: context.l10n.sectionExistingDownloads,
        children: [_reorganizeRow(), _removeEmptyFoldersRow()],
      ),

      if (_android && _androidSdkVersion >= 33) ...[
        ...settingsSectionSlivers(
          title: context.l10n.sectionStorageAccess,
          children: [_allFilesAccessRow()],
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16 + wideListInset(context),
              8,
              16 + wideListInset(context),
              0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(
                  Icons.info_outline,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.allFilesAccessDescription,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  Widget _separateSinglesRow() => SettingsSwitchItem(
    icon: Icons.library_music_outlined,
    title: context.l10n.downloadSeparateSinglesFolder,
    subtitle: settings.separateSingles
        ? context.l10n.downloadSeparateSinglesEnabled
        : context.l10n.downloadSeparateSinglesDisabled,
    value: settings.separateSingles,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setSeparateSingles(value),
  );

  Widget _folderTemplateRow() => SettingsItem(
    icon: Icons.folder_copy_outlined,
    title: context.l10n.downloadFolderTemplate,
    subtitle:
        !settings.separateSingles && settings.folderOrganization == 'custom'
        ? settings.folderPathTemplate
        : context.l10n.downloadFolderTemplateDescription,
    onTap: () => _showFolderTemplateEditor(context, ref),
  );

  Widget _albumFolderStructureRow() => SettingsChoiceItem<String>(
    icon: Icons.folder_outlined,
    title: context.l10n.downloadAlbumFolderStructure,
    description: context.l10n.albumFolderStructureDescription,
    subtitle: _getAlbumFolderStructureLabel(
      context,
      settings.albumFolderStructure,
    ),
    selected: settings.albumFolderStructure,
    choices: _albumFolderStructureChoices(context),
    bottomSpacing: 0,
    onSelected: ref.read(settingsProvider.notifier).setAlbumFolderStructure,
  );

  Widget _folderOrganizationRow() => MornyeSettingsForm.of(context)
      ? _folderOrganizationFormRow(context, settings)
      : SettingsItem(
          icon: Icons.create_new_folder_outlined,
          title: context.l10n.downloadFolderOrganization,
          subtitle: _getFolderOrganizationLabel(
            context,
            settings.folderOrganization,
          ),
          onTap: () => _showFolderOrganizationPicker(
            context,
            ref,
            settings.folderOrganization,
          ),
        );

  Widget _playlistFolderRow() => SettingsSwitchItem(
    icon: Icons.playlist_play_outlined,
    title: context.l10n.downloadCreatePlaylistSourceFolder,
    subtitle: _getPlaylistFolderSubtitle(settings),
    value: settings.createPlaylistFolder,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setCreatePlaylistFolder(value),
  );

  Widget _albumArtistFoldersRow() => SettingsSwitchItem(
    icon: Icons.person_search_outlined,
    title: context.l10n.downloadUseAlbumArtistForFolders,
    subtitle: settings.useAlbumArtistForFolders
        ? context.l10n.downloadUseAlbumArtistForFoldersAlbumSubtitle
        : context.l10n.downloadUseAlbumArtistForFoldersTrackSubtitle,
    value: settings.useAlbumArtistForFolders,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setUseAlbumArtistForFolders(value),
  );

  Widget _artistFiltersFoldRow() => SettingsItem(
    icon: Icons.filter_alt_outlined,
    title: context.l10n.downloadArtistNameFilters,
    subtitle: _getArtistFolderFilterSubtitle(
      context,
      usePrimaryArtistOnly: settings.usePrimaryArtistOnly,
      filterAlbumArtistContributors:
          settings.filterContributingArtistsInAlbumArtist,
    ),
    trailing: AppIcon(
      _artistFolderFiltersExpanded ? Icons.expand_less : Icons.expand_more,
    ),
    onTap: () => setState(() {
      _artistFolderFiltersExpanded = !_artistFolderFiltersExpanded;
    }),
    showDivider: !_artistFolderFiltersExpanded,
  );

  Widget _primaryArtistOnlyRow() => SettingsSwitchItem(
    icon: Icons.person_outline,
    title: context.l10n.downloadUsePrimaryArtistOnly,
    subtitle: settings.usePrimaryArtistOnly
        ? context.l10n.downloadUsePrimaryArtistOnlyEnabled
        : context.l10n.downloadUsePrimaryArtistOnlyDisabled,
    value: settings.usePrimaryArtistOnly,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setUsePrimaryArtistOnly(value),
  );

  Widget _filterContributingRow() => SettingsSwitchItem(
    icon: Icons.group_remove_outlined,
    title: context.l10n.downloadFilterContributing,
    subtitle: settings.filterContributingArtistsInAlbumArtist
        ? context.l10n.downloadFilterContributingEnabled
        : context.l10n.downloadFilterContributingDisabled,
    value: settings.filterContributingArtistsInAlbumArtist,
    onChanged: (value) => ref
        .read(settingsProvider.notifier)
        .setFilterContributingArtistsInAlbumArtist(value),
    showDivider: false,
  );

  Widget _reorganizeRow({String? subtitle}) => SettingsItem(
    icon: Icons.drive_file_move_outlined,
    title: context.l10n.reorganizeLibraryTitle,
    subtitle: subtitle ?? context.l10n.reorganizeLibrarySubtitle,
    onTap: () => _reorganizeExistingDownloads(context, ref),
  );

  Widget _removeEmptyFoldersRow() => SettingsSwitchItem(
    key: const ValueKey('remove-empty-folders'),
    icon: Icons.folder_delete_outlined,
    title: context.l10n.removeEmptyFoldersTitle,
    subtitle: context.l10n.removeEmptyFoldersSubtitle,
    value: settings.removeEmptyFolders,
    onChanged: ref.read(settingsProvider.notifier).setRemoveEmptyFolders,
    showDivider: false,
  );

  Widget _allFilesAccessRow({bool withNote = false}) {
    final state = _hasAllFilesAccess
        ? context.l10n.allFilesAccessEnabledSubtitle
        : context.l10n.allFilesAccessDisabledSubtitle;
    return SettingsSwitchItem(
      icon: Icons.folder_special_outlined,
      title: context.l10n.allFilesAccess,
      subtitle: withNote
          ? '$state\n${context.l10n.allFilesAccessDescription}'
          : state,
      value: _hasAllFilesAccess && settings.useAllFilesAccess,
      onChanged: (value) {
        if (value) {
          _requestAllFilesAccess();
        } else {
          _disableAllFilesAccess();
        }
      },
      showDivider: false,
    );
  }

  /// A phone's page: the short list, or one part with its own title.
  Widget _buildPhone(BuildContext context) {
    final section = widget.section ?? _searchSection;
    final l10n = context.l10n;
    return PopScope(
      canPop: true,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(
              title: switch (section) {
                null => l10n.settingsFiles,
                FilesSettingsSection.names => l10n.filesNamesTitle,
                FilesSettingsSection.folders => l10n.downloadFolderOrganization,
              },
            ),
            ...switch (section) {
              null => _landingSlivers(),
              FilesSettingsSection.names => _namesSlivers(),
              FilesSettingsSection.folders => _folderSlivers(),
            },
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  void _openSection(FilesSettingsSection section) => pushPage<void>(
    context,
    (_) => MornyeSettingsTheme(child: FilesSettingsPage(section: section)),
  );

  /// Where folders go now, in the words of the row that sets it.
  String _folderSummary() {
    if (settings.separateSingles) {
      return _getAlbumFolderStructureLabel(
        context,
        settings.albumFolderStructure,
      );
    }
    if (settings.folderOrganization == 'custom') {
      return settings.folderPathTemplate;
    }
    return _getFolderOrganizationLabel(context, settings.folderOrganization);
  }

  List<Widget> _landingSlivers() {
    final l10n = context.l10n;
    return [
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.setupDownloadLocationTitle),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          advanced: [
            if (_android && _androidSdkVersion >= 33)
              _allFilesAccessRow(withNote: true),
          ],
          children: [
            _downloadDirectoryRow(),
            _networkDestinationRow(),
            SettingsReveal(
              visible: settings.networkDownloadFolder.isNotEmpty,
              child: _useLocalDownloadsRow(),
            ),
          ],
        ),
      ),
      if (_safAccessLostShown) SliverToBoxAdapter(child: _safAccessLostCard()),
      SliverToBoxAdapter(
        child: SettingsGroup(
          connected: true,
          children: [
            SettingsCategoryRow(
              icon: Icons.text_fields,
              title: l10n.filesNamesTitle,
              description: settings.filenameFormat,
              onTap: () => _openSection(FilesSettingsSection.names),
            ),
            SettingsCategoryRow(
              icon: Icons.folder_copy_outlined,
              title: l10n.downloadFolderOrganization,
              description: _folderSummary(),
              onTap: () => _openSection(FilesSettingsSection.folders),
            ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.sectionExistingDownloads),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            _reorganizeRow(subtitle: l10n.filesReorganizeHint),
            _removeEmptyFoldersRow(),
          ],
        ),
      ),
    ];
  }

  // The sample songs the previews show, named by the app's own formatter.
  ({
    String song,
    String single,
    List<String>? songFolders,
    List<String>? singleFolders,
    List<String>? markedFolders,
  })?
  _samples;

  // Stands in for the album name to find the folder that names it.
  static const _albumMarker = 'mornyealbumfolder';
  String? _samplesKey;

  String get _samplePlaylist => context.l10n.folderExamplePlaylistName;

  Track get _sampleSong {
    final l10n = context.l10n;
    return Track(
      id: 'preview-song',
      name: l10n.folderExampleTrack,
      artistName: l10n.folderExampleArtistName,
      albumName: l10n.folderExampleAlbumName,
      duration: 200,
      trackNumber: 3,
      discNumber: 1,
      releaseDate: '2026-05-04',
      albumType: 'album',
      totalTracks: 10,
    );
  }

  Track get _sampleSingle {
    final l10n = context.l10n;
    return Track(
      id: 'preview-single',
      name: l10n.filesPreviewSingle,
      artistName: l10n.folderExampleArtistName,
      albumName: l10n.filesPreviewSingle,
      duration: 200,
      trackNumber: 1,
      discNumber: 1,
      releaseDate: '2026-02-14',
      albumType: 'single',
      totalTracks: 1,
    );
  }

  Map<String, dynamic> _sampleTags(Track track) => {
    'title': track.name,
    'artist': track.artistName,
    'album': track.albumName,
    'track': track.trackNumber ?? 0,
    'disc': track.discNumber ?? 0,
    'year': track.releaseDate?.substring(0, 4) ?? '',
    'date': track.releaseDate ?? '',
    'isrc': 'EXABC2600001',
    'provider': 'example',
    'provider_id': '123',
    'playlist_position': 5,
    'playlistPosition': 5,
    'quality': 'LOSSLESS',
    'quality_variant': '',
  };

  bool get _customFolders =>
      !settings.separateSingles && settings.folderOrganization == 'custom';

  /// Names the samples with the formats in use, as a download would, once
  /// for each change of the formats or the custom folder template.
  void _resolveSamples() {
    final custom = _customFolders ? settings.folderPathTemplate : '';
    final key = [
      settings.filenameFormat,
      settings.singleFilenameFormat,
      custom,
      settings.createPlaylistFolder,
      settings.useAlbumArtistForFolders,
      settings.usePrimaryArtistOnly,
      settings.filterContributingArtistsInAlbumArtist,
      Localizations.localeOf(context),
    ].join('\n');
    if (key == _samplesKey) return;
    _samplesKey = key;
    final song = _sampleSong;
    final single = _sampleSingle;
    final current = settings;
    final playlist = _samplePlaylist;
    Future<String> name(String format, Track track) async {
      try {
        final base = await PlatformBridge.buildFilename(
          format,
          _sampleTags(track),
        );
        return '${await PlatformBridge.sanitizeFilename(base)}.flac';
      } catch (_) {
        // Without the formatter the format itself is the honest answer.
        return '$format.flac';
      }
    }

    Future<List<String>?> folders(Track track) async {
      if (custom.isEmpty) return null;
      String path;
      try {
        path = await FolderPathTemplate.expand(custom, {
          ..._sampleTags(track),
          'artist': filesPreviewFolderArtist(track, current),
          'album_artist': track.albumArtist ?? track.artistName,
          'playlist': playlist,
        });
      } catch (_) {
        path = custom;
      }
      return [
        if (current.createPlaylistFolder) playlist,
        ...path.split('/').where((part) => part.isNotEmpty),
      ];
    }

    () async {
      final result = (
        song: await name(current.filenameFormat, song),
        single: await name(current.singleFilenameFormat, single),
        songFolders: await folders(song),
        singleFolders: await folders(single),
        markedFolders: await folders(song.copyWith(albumName: _albumMarker)),
      );
      if (mounted && _samplesKey == key) setState(() => _samples = result);
    }();
  }

  List<Widget> _namesSlivers() {
    _resolveSamples();
    final samples = _samples;
    return [
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: 56,
              child: FolderTreePreview(
                maxLine: 24,
                files: [
                  if (samples != null) ...[
                    FolderTreeFile(id: 'song', name: samples.song),
                    FolderTreeFile(id: 'single', name: samples.single),
                  ],
                ],
              ),
            ),
            _filenameFormatRow(),
            _singleFilenameFormatRow(),
          ],
        ),
      ),
    ];
  }

  /// The download folder's own name, the top of the tree.
  String get _downloadFolderName {
    final parts = settings.downloadDirectory
        .split(RegExp(r'[/\\:]'))
        .where((part) => part.trim().isNotEmpty);
    return parts.isEmpty ? 'Mornye' : parts.last;
  }

  /// The samples where the current rules save them, with the album's cover
  /// files beside the song when its album has a folder of its own.
  List<FolderTreeFile> _treeFiles() {
    final samples = _samples;
    if (samples == null) return const [];
    final song = _sampleSong;
    final single = _sampleSingle;
    final root = [_downloadFolderName];
    final List<String> songFolders;
    final List<String> singleFolders;
    final List<String> marked;
    if (_customFolders) {
      songFolders = samples.songFolders ?? const [];
      singleFolders = samples.singleFolders ?? const [];
      marked = samples.markedFolders ?? const [];
    } else {
      List<String> plan(Track track) =>
          filesPreviewFolders(track, settings, playlistName: _samplePlaylist);
      songFolders = plan(song);
      singleFolders = plan(single);
      marked = plan(song.copyWith(albumName: _albumMarker));
    }
    // The download rule: the album names the last folder and nothing else
    // in the path moves with it.
    bool named(String part) => part.toLowerCase().contains(_albumMarker);
    final albumFolder =
        marked.isNotEmpty &&
        marked.length == songFolders.length &&
        named(marked.last) &&
        [
          for (var i = 0; i < marked.length; i++)
            named(marked[i]) || marked[i] == songFolders[i],
        ].every((same) => same);
    final album = [...root, ...songFolders];
    return [
      if (albumFolder && settings.saveFolderCover)
        FolderTreeFile(
          id: 'cover',
          name: 'folder.jpg',
          folders: album,
          kind: FolderTreeKind.image,
        ),
      if (albumFolder && settings.saveMotionArtworkFile)
        FolderTreeFile(
          id: 'motion',
          name: 'cover.mp4',
          folders: album,
          kind: FolderTreeKind.video,
        ),
      FolderTreeFile(id: 'song', name: samples.song, folders: album),
      FolderTreeFile(
        id: 'single',
        name: samples.single,
        folders: [...root, ...singleFolders],
      ),
    ];
  }

  List<Widget> _folderSlivers() {
    _resolveSamples();
    final l10n = context.l10n;
    final separate = settings.separateSingles;
    final guested =
        '${l10n.folderExampleArtistName}, ${l10n.filesPreviewGuest}';
    final featuring = Track(
      id: 'preview-guest',
      name: l10n.folderExampleTrack,
      artistName: guested,
      albumArtist: guested,
      albumName: l10n.folderExampleAlbumName,
      duration: 200,
    );
    return [
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: 132,
              child: FolderTreePreview(files: _treeFiles(), maxLine: 20),
            ),
            _separateSinglesRow(),
            SettingsReveal(
              visible: separate,
              label: l10n.downloadAlbumFolderStructure,
              child: _albumFolderStructureRow(),
            ),
            SettingsReveal(visible: !separate, child: _folderOrganizationRow()),
            _folderTemplateRow(),
            _playlistFolderRow(),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            _saveFolderCoverRow(),
            SettingsReveal(
              visible: settings.saveFolderCover,
              label: l10n.downloadFolderCoverSize,
              child: _folderCoverSizeRow(),
            ),
            _saveMotionArtworkRow(),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSearchTarget(
          label: l10n.downloadArtistNameFilters,
          child: SettingsSectionHeader(title: l10n.downloadArtistNameFilters),
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: 56,
              child: ArtistFolderPreview(
                tag: guested,
                folder: filesPreviewFolderArtist(featuring, settings),
              ),
            ),
            _albumArtistFoldersRow(),
            _primaryArtistOnlyRow(),
            _filterContributingRow(),
          ],
        ),
      ),
    ];
  }

  String _getAlbumFolderStructureLabel(BuildContext context, String structure) {
    switch (structure) {
      case 'album_only':
        return context.l10n.albumFolderAlbumOnlySubtitle;
      case 'artist_year_album':
        return context.l10n.albumFolderArtistYearAlbumSubtitle;
      case 'year_album':
        return context.l10n.albumFolderYearAlbumSubtitle;
      case 'artist_album_singles':
        return context.l10n.albumFolderArtistAlbumSinglesSubtitle;
      case 'artist_album_flat':
        return context.l10n.albumFolderArtistAlbumFlatSubtitle;
      default:
        return context.l10n.albumFolderArtistAlbumSubtitle;
    }
  }

  String _getFolderOrganizationLabel(BuildContext context, String value) {
    switch (value) {
      case 'custom':
        return context.l10n.folderOrganizationCustom;
      case 'playlist':
        return context.l10n.folderOrganizationByPlaylist;
      case 'artist':
        return context.l10n.folderOrganizationByArtist;
      case 'album':
        return context.l10n.folderOrganizationByAlbum;
      case 'artist_album':
        return context.l10n.folderOrganizationByArtistAlbum;
      default:
        return context.l10n.folderOrganizationNone;
    }
  }

  String _getPlaylistFolderSubtitle(AppSettings settings) {
    if (settings.folderOrganization == 'playlist') {
      return context.l10n.downloadCreatePlaylistSourceFolderRedundant;
    }
    if (settings.createPlaylistFolder) {
      return context.l10n.downloadCreatePlaylistSourceFolderEnabled;
    }
    return context.l10n.downloadCreatePlaylistSourceFolderDisabled;
  }

  String _getArtistFolderFilterSubtitle(
    BuildContext context, {
    required bool usePrimaryArtistOnly,
    required bool filterAlbumArtistContributors,
  }) {
    final l10n = context.l10n;
    final statuses = <String>[
      usePrimaryArtistOnly
          ? l10n.downloadPrimaryArtistOnlyOn
          : l10n.downloadPrimaryArtistOnlyOff,
      filterAlbumArtistContributors
          ? l10n.downloadAlbumArtistMetadataPrimaryOnly
          : l10n.downloadAlbumArtistMetadataFull,
    ];
    return statuses.join(' | ');
  }

  Future<void> _pickDirectory(BuildContext context, WidgetRef ref) async {
    if (isDesktopPlatform) {
      await _pickDesktopDirectory(context, ref);
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      _showIOSDirectoryOptions(context, ref);
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      _showAndroidDirectoryOptions(context, ref);
    }
  }

  /// Desktop folders are plain paths: no SAF tree and no iOS bookmark.
  Future<void> _pickDesktopDirectory(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final title = context.l10n.setupDownloadLocationTitle;
    final current = ref.read(settingsProvider).downloadDirectory;
    String? picked;
    try {
      picked = await pickDesktopDirectoryPath(
        dialogTitle: title,
        initialDirectory: await resolveDesktopPickerInitialDirectory(current),
      );
    } catch (e) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(
            context.l10n.snackbarFolderPickerFailed(context.friendlyError(e)),
          ),
        );
      }
      return;
    }
    if (picked == null || picked.isEmpty) return;
    await ref.read(settingsProvider.notifier).useAppFolderStorage(picked);
  }

  Future<String> _getDefaultAndroidDirectory() async {
    const directDownloadPath = '/storage/emulated/0/Download/Mornye';
    try {
      final downloadDir = Directory(directDownloadPath);
      if (!await downloadDir.exists()) {
        await downloadDir.create(recursive: true);
      }
      return downloadDir.path;
    } catch (_) {}
    try {
      final externalDir = await getExternalStorageDirectory();
      if (externalDir != null) {
        final downloadDir = Directory(
          '${externalDir.parent.parent.parent.parent.path}/Download/Mornye',
        );
        if (!await downloadDir.exists()) {
          await downloadDir.create(recursive: true);
        }
        return downloadDir.path;
      }
    } catch (_) {}
    final appDir = await getApplicationDocumentsDirectory();
    final fallbackDir = Directory('${appDir.path}/Mornye');
    if (!await fallbackDir.exists()) await fallbackDir.create(recursive: true);
    return fallbackDir.path;
  }

  void _showAndroidDirectoryOptions(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final settings = ref.read(settingsProvider);
    final isSafMode =
        settings.storageMode == 'saf' && settings.downloadTreeUri.isNotEmpty;
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.setupDownloadLocationTitle,
      subtitle: context.l10n.downloadLocationSubtitle,
      builder: (ctx, controller) => SingleChildScrollView(
        controller: controller,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSheetOptions(
              children: [
                AppSheetOption.choice(
                  leading: AppIcon(
                    Icons.folder_special,
                    color: colorScheme.primary,
                  ),
                  title: Text(context.l10n.storageAutomaticFolder),
                  subtitle: Text(context.l10n.storageAutomaticDownloadFolder),
                  selected: !isSafMode,
                  onTap: () async {
                    Navigator.pop(ctx);
                    final defaultDir = await _getDefaultAndroidDirectory();
                    final notifier = ref.read(settingsProvider.notifier);
                    notifier.setStorageMode('app');
                    notifier.setDownloadDirectory(defaultDir);
                    notifier.setDownloadTreeUri('');
                  },
                ),
                AppSheetOption.choice(
                  leading: AppIcon(
                    Icons.folder_open,
                    color: colorScheme.primary,
                  ),
                  title: Text(context.l10n.storageSafRecommended),
                  subtitle: Text(context.l10n.storageDownloadFolderHint),
                  selected: isSafMode,
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _pickSafTreeAndSave();
                    await _checkSafAccess();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showIOSDirectoryOptions(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    // A folder picked in Files is saved with its access bookmark.
    final usesFilesFolder = ref
        .read(settingsProvider)
        .downloadDirectoryBookmark
        .isNotEmpty;
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.setupDownloadLocationTitle,
      subtitle: context.l10n.setupDownloadLocationIosMessage,
      builder: (ctx, controller) => SingleChildScrollView(
        controller: controller,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSheetOptions(
              children: [
                AppSheetOption.choice(
                  leading: AppIcon(
                    Icons.folder_special,
                    color: colorScheme.primary,
                  ),
                  title: Text(context.l10n.setupAppDocumentsFolder),
                  subtitle: Text(context.l10n.setupAppDocumentsFolderSubtitle),
                  selected: !usesFilesFolder,
                  onTap: () async {
                    final dir = await getApplicationDocumentsDirectory();
                    ref
                        .read(settingsProvider.notifier)
                        .setDownloadDirectory(dir.path);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
                AppSheetOption.choice(
                  leading: AppIcon(
                    Icons.cloud,
                    color: context.isMornye
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  title: Text(context.l10n.setupChooseFromFiles),
                  subtitle: Text(context.l10n.setupChooseFromFilesSubtitle),
                  selected: usesFilesFolder,
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Future<void>.delayed(
                      const Duration(milliseconds: 250),
                    );
                    IosPickedDirectory? picked;
                    try {
                      picked = await PlatformBridge.pickIosDirectory();
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              context.l10n.snackbarFolderPickerFailed(
                                context.friendlyError(e),
                              ),
                            ),
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                            duration: const Duration(seconds: 4),
                          ),
                        );
                      }
                      return;
                    }
                    if (picked == null || !context.mounted) return;

                    final validation = validateIosPath(
                      picked.path,
                      bookmark: picked.bookmark,
                    );
                    if (!validation.isValid) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              validation.errorReason ??
                                  context.l10n.setupIcloudNotSupported,
                            ),
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                            duration: const Duration(seconds: 4),
                          ),
                        );
                      }
                      return;
                    }

                    ref
                        .read(settingsProvider.notifier)
                        .setDownloadDirectory(
                          picked.path,
                          iosBookmark: picked.bookmark,
                        );
                  },
                ),
              ],
            ),
            SettingsInfoCard(
              icon: Icons.info_outline,
              tone: SettingsInfoTone.warning,
              message: context.l10n.setupIosEmptyFolderWarning,
              margin: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showFormatEditor(
    BuildContext context,
    WidgetRef ref,
    String current, {
    void Function(String)? onSave,
    String? title,
    String? description,
  }) {
    final save =
        onSave ?? ref.read(settingsProvider.notifier).setFilenameFormat;

    showAppScrollableBottomSheet<void>(
      context: context,
      title: title ?? context.l10n.filenameFormat,
      subtitle:
          description ??
          context.l10n.downloadFilenameDescription(
            '{album}',
            '{artist}',
            '{date}',
            '{disc}',
            '{title}',
            '{track}',
            '{year}',
          ),
      builder: (context, controller) => _FilenameFormatEditorSheet(
        initialText: current,
        onSave: save,
        scrollController: controller,
      ),
    );
  }

  void _showFolderTemplateEditor(BuildContext context, WidgetRef ref) {
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.downloadFolderTemplate,
      subtitle: context.l10n.downloadFolderTemplateDescription,
      builder: (context, controller) => _FilenameFormatEditorSheet(
        initialText: ref.read(settingsProvider).folderPathTemplate,
        onSave: ref.read(settingsProvider.notifier).setFolderPathTemplate,
        scrollController: controller,
        folderTemplate: true,
      ),
    );
  }

  String _folderCoverSizeLabel(BuildContext context, int maxDimension) =>
      maxDimension <= 0
      ? context.l10n.optionsEmbeddedCoverSizeOriginal
      : '$maxDimension × $maxDimension px';

  List<AppChoice<String>> _albumFolderStructureChoices(BuildContext context) =>
      [
        AppChoice(
          'artist_album',
          Icons.folder_outlined,
          context.l10n.albumFolderArtistAlbum,
          subtitle: context.l10n.albumFolderArtistAlbumSubtitle,
        ),
        AppChoice(
          'artist_year_album',
          Icons.calendar_today_outlined,
          context.l10n.albumFolderArtistYearAlbum,
          subtitle: context.l10n.albumFolderArtistYearAlbumSubtitle,
        ),
        AppChoice(
          'album_only',
          Icons.album_outlined,
          context.l10n.albumFolderAlbumOnly,
          subtitle: context.l10n.albumFolderAlbumOnlySubtitle,
        ),
        AppChoice(
          'year_album',
          Icons.event_outlined,
          context.l10n.albumFolderYearAlbum,
          subtitle: context.l10n.albumFolderYearAlbumSubtitle,
        ),
        AppChoice(
          'artist_album_singles',
          Icons.person_outlined,
          context.l10n.albumFolderArtistAlbumSingles,
          subtitle: context.l10n.albumFolderArtistAlbumSinglesSubtitle,
        ),
        AppChoice(
          'artist_album_flat',
          Icons.person_outline_outlined,
          context.l10n.albumFolderArtistAlbumFlat,
          subtitle: context.l10n.albumFolderArtistAlbumFlatSubtitle,
        ),
      ];

  /// Folder Organization as a pop-up in the desktop Settings form; its last
  /// item opens the custom folder template editor.
  Widget _folderOrganizationFormRow(
    BuildContext context,
    AppSettings settings,
  ) {
    final l10n = context.l10n;
    const values = ['none', 'playlist', 'artist', 'album', 'artist_album'];
    final labels = [
      l10n.folderOrganizationNone,
      l10n.folderOrganizationByPlaylist,
      l10n.folderOrganizationByArtist,
      l10n.folderOrganizationByAlbum,
      l10n.folderOrganizationByArtistAlbum,
      l10n.folderOrganizationCustom,
    ];
    final custom = settings.folderOrganization == 'custom';
    return SettingsSearchTarget(
      label: l10n.downloadFolderOrganization,
      child: SettingsFormChoiceRow(
        title: l10n.downloadFolderOrganization,
        labels: labels,
        selectedIndex: custom
            ? values.length
            : values.indexOf(settings.folderOrganization),
        onChanged: (index) => index == values.length
            ? _showFolderTemplateEditor(context, ref)
            : ref
                  .read(settingsProvider.notifier)
                  .setFolderOrganization(values[index]),
        note: l10n.folderOrganizationDescription,
      ),
    );
  }

  void _showFolderOrganizationPicker(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) {
    final l10n = context.l10n;
    final track = '${l10n.folderExampleTrack}.flac';
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.downloadFolderOrganization,
      subtitle: context.l10n.folderOrganizationDescription,
      builder: (context, controller) => SingleChildScrollView(
        controller: controller,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSheetOptions(
              children: [
                for (final option in [
                  (
                    'none',
                    context.l10n.folderOrganizationNone,
                    context.l10n.folderOrganizationNoneSubtitle,
                    'Mornye/$track',
                  ),
                  (
                    'playlist',
                    context.l10n.folderOrganizationByPlaylist,
                    context.l10n.folderOrganizationByPlaylistSubtitle,
                    'Mornye/${l10n.folderExamplePlaylistName}/$track',
                  ),
                  (
                    'artist',
                    context.l10n.folderOrganizationByArtist,
                    context.l10n.folderOrganizationByArtistSubtitle,
                    'Mornye/${l10n.folderExampleArtistName}/$track',
                  ),
                  (
                    'album',
                    context.l10n.folderOrganizationByAlbum,
                    context.l10n.folderOrganizationByAlbumSubtitle,
                    'Mornye/${l10n.folderExampleAlbumName}/$track',
                  ),
                  (
                    'artist_album',
                    context.l10n.folderOrganizationByArtistAlbum,
                    context.l10n.folderOrganizationByArtistAlbumSubtitle,
                    'Mornye/${l10n.trackArtist}/${l10n.trackAlbum}/$track',
                  ),
                  (
                    'custom',
                    context.l10n.folderOrganizationCustom,
                    context.l10n.downloadFolderTemplateDescription,
                    ref.read(settingsProvider).folderPathTemplate,
                  ),
                ])
                  _FolderOption(
                    title: option.$2,
                    subtitle: option.$3,
                    example: option.$4,
                    isSelected: current == option.$1,
                    onTap: () {
                      if (option.$1 == 'custom') {
                        Navigator.pop(context);
                        _showFolderTemplateEditor(this.context, ref);
                        return;
                      }
                      ref
                          .read(settingsProvider.notifier)
                          .setFolderOrganization(option.$1);
                      Navigator.pop(context);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
