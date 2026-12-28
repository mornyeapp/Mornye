import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/link_source_names.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/network_stream_quality.dart';
import 'package:mornye/services/network_storage_error.dart';
import 'package:mornye/services/network_certificate.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/link/link_transfer_tile.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/motion/fold_away.dart' show foldedPart;
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/network_upload_actions.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show MediaRowColumns, mediaRowColumns, mediaSearchRowWidth;
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart'
    show SettingsFormPopUp;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';

class NetworkStorageScreen extends ConsumerStatefulWidget {
  const NetworkStorageScreen({
    super.key,
    this.connection,
    this.path = '',
    this.service,
    this.displayName,
    this.pickUploadFolder = false,
  });
  final NetworkConnection? connection;
  final String path;
  final NetworkStorageService? service;
  final String? displayName;

  /// Browses folders only and pops with the source of the folder chosen to
  /// upload into ([browseNetworkUploadFolder]).
  final bool pickUploadFolder;

  @override
  ConsumerState<NetworkStorageScreen> createState() =>
      _NetworkStorageScreenState();
}

/// One result from the server. Playback and rebuilds share the same file
/// classification and order until another folder or search replaces it.
class _NetworkListing {
  _NetworkListing(List<NetworkEntry> entries) {
    for (final entry in entries) {
      if (entry.directory) {
        folders.add(entry);
      } else if (!entry.audio) {
        if (cover == null &&
            const {
              'cover.jpg',
              'folder.jpg',
              'front.jpg',
              'cover.png',
              'folder.png',
            }.contains(entry.name.toLowerCase())) {
          cover = entry;
        }
        continue;
      }
      visible.add(entry);
    }
  }

  final visible = <NetworkEntry>[];
  final folders = <NetworkEntry>[];
  NetworkEntry? cover;
  late final tracks = folders.isEmpty
      ? visible
      : [
          for (final entry in visible)
            if (!entry.directory) entry,
        ];
  late final withArtist = visible.any((e) => e.song != null);
  late final withSize = visible.any((e) => e.size != null);
}

class _NetworkStorageScreenState extends ConsumerState<NetworkStorageScreen> {
  NetworkStorageService get service =>
      widget.service ?? NetworkStorageService.instance;
  List<NetworkConnection> _connections = [];
  var _listing = _NetworkListing(const []);
  bool _loading = true;

  /// Whether this place was read, so reading it again keeps its rows and
  /// only the Refresh button shows it.
  bool _loaded = false;
  bool _failed = false;
  NetworkStorageError _failure = NetworkStorageError.unknown;
  bool _starting = false;

  /// The place is read again, or a song is about to play.
  bool get _busy => _loading && _loaded || _starting;
  bool _adding = false;
  bool _added = false;
  bool _selectingDestination = false;
  int _loadGeneration = 0;
  final _search = TextEditingController();

  /// Whether [_listing] contains search results.
  bool _searched = false;
  bool get _subsonic => widget.connection?.protocol == NetworkProtocol.subsonic;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _entryName(NetworkEntry entry) => switch (entry.path) {
    'subsonic/artists/' when _subsonic => context.l10n.searchArtists,
    'subsonic/albums/' when _subsonic => context.l10n.searchAlbums,
    _ when _subsonic && entry.path.startsWith('subsonic/albums/') =>
      context.l10n.subsonicMoreAlbums,
    _ => entry.song?.title ?? entry.name,
  };

  Future<void> _useForDownloads() async {
    final connection = widget.connection;
    if (connection == null || _selectingDestination) return;
    setState(() => _selectingDestination = true);
    try {
      final source = NetworkStorageService.source(connection.id, widget.path);
      await service.checkUploadAccess(source);
      if (!mounted) return;
      await ref
          .read(settingsProvider.notifier)
          .setNetworkDownloadFolder(
            source,
            _networkFolderLabel(connection.name, widget.path),
          );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(
            '${context.l10n.networkDownloadAccessFailed} ${_networkErrorMessage(context, classifyNetworkStorageError(error), protocol: connection.protocol)}',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _selectingDestination = false);
    }
  }

  Future<void> _chooseUploadFolder() async {
    final connection = widget.connection;
    if (connection == null || _selectingDestination) return;
    setState(() => _selectingDestination = true);
    try {
      final source = NetworkStorageService.source(connection.id, widget.path);
      await service.checkUploadAccess(source);
      if (mounted) Navigator.of(context).pop(source);
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(
            '${context.l10n.networkDownloadAccessFailed} ${_networkErrorMessage(context, classifyNetworkStorageError(error), protocol: connection.protocol)}',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _selectingDestination = false);
    }
  }

  Future<void> _addToLibrary() async {
    final connection = widget.connection;
    if (connection == null || _adding) return;
    setState(() => _adding = true);
    try {
      final library = ref.read(localLibraryProvider.notifier);
      if (ref.read(localLibraryProvider).isScanning) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.networkAddWhileScanning),
        );
        return;
      }
      final folder = widget.path
          .split('/')
          .where((s) => s.isNotEmpty)
          .lastOrNull;
      final source = await library.addSource(
        path: NetworkStorageService.source(connection.id, widget.path),
        displayName: folder == null
            ? connection.name
            : '${connection.name} / $folder',
      );
      if (!mounted) return;
      ref.read(settingsProvider.notifier).setLocalLibraryEnabled(true);
      setState(() => _added = true);
      await library.startSourceScan(source.id);
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(
            _networkErrorMessage(
              context,
              classifyNetworkStorageError(error),
              protocol: connection.protocol,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  void initState() {
    super.initState();
    final known = widget.connection == null ? service.knownConnections : null;
    if (known != null) {
      _connections = known;
      _loading = false;
      _loaded = true;
      return;
    }
    _load();
  }

  @override
  void didUpdateWidget(covariant NetworkStorageScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connection != widget.connection ||
        oldWidget.path != widget.path ||
        oldWidget.service != widget.service) {
      _added = false;
      _loaded = false;
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    bool isCurrent() => mounted && generation == _loadGeneration;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final connection = widget.connection;
      if (connection == null) {
        final connections = await service.connections();
        if (isCurrent()) {
          _connections = connections;
          _loaded = true;
        }
      } else {
        final searching = _subsonic && _search.text.trim().isNotEmpty;
        final entries = searching
            ? await service.searchSubsonic(connection, _search.text)
            : await service.list(connection, widget.path);
        if (isCurrent()) {
          _listing = _NetworkListing(entries);
          _searched = searching;
          _loaded = true;
        }
      }
    } catch (error) {
      if (isCurrent()) {
        _failed = true;
        _loaded = false;
        _failure = classifyNetworkStorageError(error);
      }
    } finally {
      if (isCurrent()) setState(() => _loading = false);
    }
  }

  Future<void> _edit([NetworkConnection? connection]) async {
    await Navigator.of(context).push(
      SteadyPageRoute<void>(
        builder: (_) =>
            _NetworkConnectionForm(service: service, connection: connection),
      ),
    );
    if (!mounted) return;
    ref.invalidate(networkUploadConnectionsProvider);
    await _load();
  }

  Future<void> _editQuality(NetworkConnection connection) async {
    await Navigator.of(context).push(
      SteadyPageRoute<void>(
        builder: (_) =>
            _LinkStreamQualityPage(service: service, connection: connection),
      ),
    );
    if (!mounted) return;
    await _load();
  }

  Future<void> _open(
    NetworkConnection connection, [
    String path = '',
    String? displayName,
  ]) async {
    // The rows keep their look while a song is about to play.
    if (_starting) return;
    final picked = await Navigator.of(context).push(
      SteadyPageRoute<String>(
        builder: (_) => NetworkStorageScreen(
          connection: connection,
          path: path,
          service: service,
          displayName: displayName,
          pickUploadFolder: widget.pickUploadFolder,
        ),
      ),
    );
    if (picked != null && mounted) Navigator.of(context).pop(picked);
  }

  Future<void> _play(NetworkEntry selected) async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      final connection = widget.connection!;
      final tracks = _listing.tracks;
      final cover = _listing.cover;
      final folder = widget.path;
      late final album =
          folder.split('/').where((p) => p.isNotEmpty).lastOrNull ?? '';
      late final artwork = cover == null
          ? null
          : NetworkStorageService.source(connection.id, cover.path);
      late final extension = RegExp(r'\.[^.]+$');

      PlayableMedia media(NetworkEntry entry) {
        final source = NetworkStorageService.source(connection.id, entry.path);
        final song = entry.song;
        final metadata = song?.metadata;
        final duration = metadata?['duration'];
        final image = song?.coverPath;
        return PlayableMedia(
          id: source,
          source: source,
          title: song?.title ?? entry.name.replaceFirst(extension, ''),
          artist: song?.artist ?? connection.name,
          album: song?.album ?? album,
          networkArtworkSource: image == null
              ? artwork
              : NetworkStorageService.source(connection.id, image),
          format: entry.extension,
          duration: duration is int ? Duration(seconds: duration) : null,
          bitDepth: metadata?['bit_depth'] as int?,
          sampleRate: metadata?['sample_rate'] as int?,
          bitrate: metadata?['bitrate'] as int?,
          explicit: metadata?['explicit'] == true,
        );
      }

      await ref
          .read(playbackProvider.notifier)
          .playMappedQueue(
            tracks,
            media,
            startIndex: tracks.indexOf(selected),
            externalPath: NetworkStorageService.source(
              connection.id,
              selected.path,
            ),
          );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(
            _networkErrorMessage(
              context,
              classifyNetworkStorageError(error),
              protocol: widget.connection?.protocol,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final folder = connection == null
        ? null
        : NetworkStorageService.source(connection.id, widget.path);
    final isDownloadDestination =
        folder != null &&
        ref.watch(settingsProvider.select((s) => s.networkDownloadFolder)) ==
            folder;
    // A folder added before, on an earlier visit, reads as added too.
    final added =
        _added ||
        folder != null &&
            ref.watch(
              localLibraryProvider.select(
                (s) => s.sources.any(
                  (source) => source.enabled && source.path == folder,
                ),
              ),
            );
    final title = connection == null
        ? context.l10n.networkStorage
        : widget.path.isEmpty
        ? connection.name
        : widget.displayName ??
              widget.path.split('/').where((p) => p.isNotEmpty).last;
    // Paired computers are served over Subsonic but are Mornye Link, which
    // manages them: they show as that, and only their quality is edited here.
    final links = ref.watch(linkSourceNamesProvider);
    final visible = widget.pickUploadFolder
        ? _listing.folders
        : _listing.visible;
    if (SettingsPartScope.maybeOf(context) != null) {
      return _buildPart(context, links);
    }
    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktop(
        context,
        connection: connection,
        title: title,
        links: links,
        visible: visible,
        added: added,
        isDownloadDestination: isDownloadDestination,
      );
    }
    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(
              title: title,
              actions: [
                if (connection == null)
                  _NetworkIconAction(
                    tooltip: context.l10n.networkAddConnection,
                    onPressed: () => _edit(),
                    icon: Icons.add,
                    cupertinoIcon: CupertinoIcons.add,
                    onBar: true,
                  ),
                _NetworkIconAction(
                  tooltip: context.l10n.networkRefresh,
                  onPressed: _loading ? null : _load,
                  icon: Icons.refresh,
                  cupertinoIcon: CupertinoIcons.refresh,
                  onBar: true,
                  busy: _busy,
                ),
              ],
            ),
            // Centered at the reading width on tablets, under the title. The
            // form's groups find their column themselves.
            WideListSliverPadding(
              padding: EdgeInsets.symmetric(
                horizontal: MornyeSettingsForm.of(context)
                    ? 0
                    : wideListInset(context),
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (_subsonic && widget.path.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: context.isMornye && isDesktopPlatform
                            ? const EdgeInsets.fromLTRB(
                                networkDesktopInset,
                                4,
                                networkDesktopInset,
                                10,
                              )
                            : EdgeInsets.all(context.tokens.gapLg),
                        // A Mornye computer keeps the search a short field;
                        // a wide Material pane, the width of the media pages'.
                        child: mediaSearchRowWidth(
                          context,
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: context.isMornye && isDesktopPlatform
                                    ? 320
                                    : double.infinity,
                              ),
                              child: AppSearchField(
                                controller: _search,
                                hintText: context.l10n.subsonicSearch,
                                clearTooltip: context.l10n.dialogClear,
                                samplesBackdrop: false,
                                compact: context.isMornye && isDesktopPlatform,
                                onClear: _load,
                                onSubmitted: (_) => _load(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (connection == null && !widget.pickUploadFolder)
                    const SliverToBoxAdapter(child: _NetworkUploadStatus()),
                  ...fadeLoadedState(
                    context,
                    loading: _loading && !_loaded,
                    key: const ValueKey('network-state'),
                    delayLoading: true,
                    [
                      if (_loading && !_loaded)
                        SliverToBoxAdapter(child: _NetworkProgress()),
                      if (_loaded &&
                          !_failed &&
                          widget.pickUploadFolder &&
                          connection != null &&
                          connection.writable)
                        SliverToBoxAdapter(
                          child: _readingWidth(
                            context,
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AppActionButton(
                                    onPressed: _selectingDestination
                                        ? null
                                        : _chooseUploadFolder,
                                    icon: const AppIcon.adaptive(
                                      Icons.cloud_upload_outlined,
                                    ),
                                    label: Text(context.l10n.networkUploadHere),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    context.l10n.networkUploadDescription,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  if (_selectingDestination)
                                    const AppProgressIndicator.linear(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (_loaded &&
                          !_failed &&
                          !widget.pickUploadFolder &&
                          connection != null &&
                          connection.protocol != NetworkProtocol.http &&
                          (!_subsonic || widget.path.isEmpty))
                        SliverToBoxAdapter(
                          child: materialRefreshedLayout(context)
                              ? _readingWidth(
                                  context,
                                  _buildPhoneFolderActions(
                                    context,
                                    connection,
                                    added: added,
                                    isDownloadDestination:
                                        isDownloadDestination,
                                  ),
                                )
                              : Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    8,
                                    16,
                                    16,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      AppActionButton(
                                        onPressed: _adding || added
                                            ? null
                                            : _addToLibrary,
                                        icon: Icon(
                                          added
                                              ? Icons.check
                                              : Icons.library_add_outlined,
                                        ),
                                        label: Text(
                                          added
                                              ? (_subsonic
                                                    ? context
                                                          .l10n
                                                          .subsonicLibraryAdded
                                                    : context
                                                          .l10n
                                                          .networkLibraryAdded)
                                              : (_subsonic
                                                    ? context
                                                          .l10n
                                                          .subsonicAddToLibrary
                                                    : context
                                                          .l10n
                                                          .networkAddToLibrary),
                                        ),
                                        tonal: true,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _subsonic
                                            ? context
                                                  .l10n
                                                  .subsonicLibraryDescription
                                            : context
                                                  .l10n
                                                  .networkLibraryDescription,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                      if (connection.writable) ...[
                                        const SizedBox(height: 12),
                                        AppActionButton(
                                          onPressed:
                                              _selectingDestination ||
                                                  isDownloadDestination
                                              ? null
                                              : _useForDownloads,
                                          icon: Icon(
                                            isDownloadDestination
                                                ? Icons.check
                                                : Icons.download_outlined,
                                          ),
                                          label: Text(
                                            isDownloadDestination
                                                ? context
                                                      .l10n
                                                      .networkDownloadSelected
                                                : context
                                                      .l10n
                                                      .networkUseForDownloads,
                                          ),
                                          tonal: true,
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          context
                                              .l10n
                                              .networkDownloadDescription,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                        if (_selectingDestination)
                                          const AppProgressIndicator.linear(),
                                      ],
                                      if (_adding)
                                        const Padding(
                                          padding: EdgeInsets.only(top: 8),
                                          child: AppProgressIndicator.linear(),
                                        ),
                                    ],
                                  ),
                                ),
                        ),
                      // Material says an open folder's failure where its rows
                      // would be: what failed, why, and Retry.
                      if (_failed &&
                          connection != null &&
                          materialRefreshedLayout(context))
                        SliverToBoxAdapter(
                          child: EmptyState(
                            icon: Icons.cloud_off_outlined,
                            title: context.l10n.audiobookNetworkLoadFailed,
                            message: _networkErrorMessage(
                              context,
                              _failure,
                              protocol: connection.protocol,
                            ),
                            action: AppActionButton(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh),
                              label: Text(context.l10n.dialogRetry),
                              tonal: true,
                            ),
                          ),
                        )
                      else if (_failed)
                        SliverToBoxAdapter(
                          child: _NetworkMessage(
                            icon: context.isMornye
                                ? CupertinoIcons.wifi_exclamationmark
                                : Icons.wifi_off_rounded,
                            message: _networkErrorMessage(
                              context,
                              _failure,
                              protocol: connection?.protocol,
                            ),
                            action: AppActionButton(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh),
                              label: Text(context.l10n.dialogRetry),
                              tonal: true,
                            ),
                          ),
                        ),
                      if (_loaded && !_failed && connection == null) ...[
                        SliverToBoxAdapter(
                          child: _NetworkMessage(
                            icon: context.isMornye
                                ? CupertinoIcons.cloud
                                : Icons.dns_outlined,
                            message: context.l10n.networkStorageDescription,
                            action: AppActionButton(
                              onPressed: () => _edit(),
                              icon: const Icon(Icons.add),
                              label: Text(context.l10n.networkAddConnection),
                            ),
                          ),
                        ),
                        if (_connections.isNotEmpty)
                          SliverToBoxAdapter(
                            child: SettingsSectionHeader(
                              title: context.l10n.networkConnections,
                            ),
                          ),
                        if (_connections.isNotEmpty)
                          SliverToBoxAdapter(
                            child: _connectionGroups(context, links),
                          ),
                      ],
                      if (_loaded && !_failed && connection != null) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            // Material lines the place up with the section labels.
                            padding: materialRefreshedLayout(context)
                                ? const EdgeInsets.fromLTRB(32, 12, 32, 12)
                                : const EdgeInsets.fromLTRB(24, 4, 24, 20),
                            child: Text(
                              '${_kindLabel(connection, links)} · ${connection.root.host}'
                              '${_subsonic ? '' : '\n/${widget.path}'}',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        ),
                        if (visible.isEmpty && materialRefreshedLayout(context))
                          SliverToBoxAdapter(
                            child: EmptyState(
                              icon: _searched
                                  ? Icons.search_off_rounded
                                  : Icons.folder_open_rounded,
                              title: _searched
                                  ? context.l10n.searchNoResults
                                  : widget.pickUploadFolder
                                  ? context.l10n.networkUploadNoFolders
                                  : context.l10n.networkNoFiles,
                            ),
                          )
                        else if (visible.isEmpty)
                          SliverToBoxAdapter(
                            child: _NetworkMessage(
                              icon: switch ((_searched, context.isMornye)) {
                                (true, true) => CupertinoIcons.search,
                                (true, false) => Icons.search_off_rounded,
                                (false, true) => CupertinoIcons.folder,
                                (false, false) => Icons.folder_open_rounded,
                              },
                              message: _searched
                                  ? context.l10n.searchNoResults
                                  : widget.pickUploadFolder
                                  ? context.l10n.networkUploadNoFolders
                                  : context.l10n.networkNoFiles,
                            ),
                          ),
                        SliverList.builder(
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final entry = visible[index];
                            final row = SettingsItem(
                              icon: entry.directory
                                  ? Icons.folder_outlined
                                  : Icons.music_note,
                              showIconInMornye: true,
                              title: _entryName(entry),
                              subtitle: entry.directory
                                  ? null
                                  : [
                                      if (entry.song != null)
                                        entry.song!.artist,
                                      entry.extension.toUpperCase(),
                                    ].join(' · '),
                              showDivider: index != visible.length - 1,
                              trailing: entry.directory
                                  ? null
                                  : _NetworkIconAction(
                                      tooltip: context.l10n.tooltipPlay,
                                      icon: Icons.play_arrow_rounded,
                                      cupertinoIcon: CupertinoIcons.play_fill,
                                      onPressed: () => _play(entry),
                                    ),
                              onTap: () => entry.directory
                                  ? _open(
                                      connection,
                                      entry.path,
                                      _entryName(entry),
                                    )
                                  : _play(entry),
                            );
                            // A Material folder is a connected run of boxed rows.
                            if (materialRefreshedLayout(context)) {
                              return ConnectedGroupRow(
                                index: index,
                                count: visible.length,
                                child: row,
                              );
                            }
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Material(
                                color: settingsGroupColor(context),
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(
                                    index == 0
                                        ? (context.isMornye
                                              ? 28
                                              : context.tokens.radiusCard)
                                        : 0,
                                  ),
                                  bottom: Radius.circular(
                                    index == visible.length - 1
                                        ? (context.isMornye
                                              ? 28
                                              : context.tokens.radiusCard)
                                        : 0,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: row,
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// The saved connections as a part of Settings: every one, then the row
  /// that adds one, with what a connection is for under it.
  Widget _buildPart(BuildContext context, Map<String, String> links) {
    final l10n = context.l10n;
    return SliverMainAxisGroup(
      slivers: [
        const SliverToBoxAdapter(child: _NetworkUploadStatus()),
        // The row that adds one stands under them, so it waits for them.
        ...fadeLoadedState(
          context,
          loading: _loading && !_loaded,
          key: const ValueKey('network-part-state'),
          [
            if (_failed)
              SliverToBoxAdapter(
                child: _NetworkMessage(
                  icon: Icons.wifi_off_rounded,
                  message: _networkErrorMessage(context, _failure),
                  action: AppActionButton(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.dialogRetry),
                    tonal: true,
                  ),
                ),
              )
            else if (_loaded) ...[
              if (_connections.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: SettingsSectionHeader(title: l10n.networkConnections),
                ),
                SliverToBoxAdapter(child: _connectionGroups(context, links)),
                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ],
              SliverToBoxAdapter(
                child: SettingsGroup(
                  connected: true,
                  children: [
                    SettingsItem(
                      key: const ValueKey('network-add'),
                      icon: Icons.add,
                      title: l10n.networkAddConnection,
                      subtitle: l10n.networkStorageDescription,
                      onTap: _edit,
                      showDivider: false,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  /// The saved connections, one group as on the settings pages; a wide
  /// Material pane splits several into two columns that read down.
  Widget _connectionGroups(BuildContext context, Map<String, String> links) {
    final phones = ref.watch(linkPhoneSourcesProvider);
    Widget group(List<NetworkConnection> connections) => SettingsGroup(
      children: [
        for (final (index, c) in connections.indexed)
          SettingsItem(
            key: ValueKey('network-connection:${c.id}'),
            icon: switch ((links.containsKey(c.id), context.isMornye)) {
              (true, true) =>
                phones.contains(c.id)
                    ? CupertinoIcons.device_phone_portrait
                    : CupertinoIcons.desktopcomputer,
              (true, false) =>
                phones.contains(c.id) ? Icons.phone_android : Icons.computer,
              (false, true) => CupertinoIcons.cloud,
              (false, false) => Icons.dns_outlined,
            },
            showIconInMornye: true,
            title: c.name,
            subtitle: '${_kindLabel(c, links)} · ${c.root.host}',
            onTap: () => _open(c),
            showDivider: index < connections.length - 1,
            // Link manages a paired computer: only its streaming quality is
            // chosen here.
            trailing: links.containsKey(c.id)
                ? _NetworkIconAction(
                    tooltip: context.l10n.networkStreamQuality,
                    onPressed: () => _editQuality(c),
                    icon: Icons.edit_outlined,
                    cupertinoIcon: CupertinoIcons.pencil,
                  )
                : _NetworkIconAction(
                    tooltip: context.l10n.networkEditConnection,
                    onPressed: () => _edit(c),
                    icon: Icons.edit_outlined,
                    cupertinoIcon: CupertinoIcons.pencil,
                  ),
          ),
      ],
    );
    if (!materialWideLayout(context) || _connections.length < 3) {
      return group(_connections);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (mediaRowColumns(context, width) < 2) return group(_connections);
        final split = (_connections.length + 1) ~/ 2;
        return MediaRowColumns.halves(width, [
          group(_connections.sublist(0, split)),
          group(_connections.sublist(split)),
        ]);
      },
    );
  }

  /// A Material phone's folder actions: rows of one group, each note kept
  /// as its row's subtitle.
  Widget _buildPhoneFolderActions(
    BuildContext context,
    NetworkConnection connection, {
    required bool added,
    required bool isDownloadDestination,
  }) {
    final l10n = context.l10n;
    // A done action shows its check in the accent.
    final done = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SettingsGroup(
        connected: true,
        children: [
          SettingsItem(
            icon: added ? Icons.check : Icons.library_add_outlined,
            iconColor: added ? done : null,
            title: added
                ? (_subsonic
                      ? l10n.subsonicLibraryAdded
                      : l10n.networkLibraryAdded)
                : (_subsonic
                      ? l10n.subsonicAddToLibrary
                      : l10n.networkAddToLibrary),
            subtitle: _subsonic
                ? l10n.subsonicLibraryDescription
                : l10n.networkLibraryDescription,
            showChevron: false,
            showDivider: false,
            onTap: _adding || added ? null : _addToLibrary,
            footer: _adding ? const AppProgressIndicator.linear() : null,
          ),
          if (connection.writable)
            SettingsItem(
              icon: isDownloadDestination
                  ? Icons.check
                  : Icons.download_outlined,
              iconColor: isDownloadDestination ? done : null,
              title: isDownloadDestination
                  ? l10n.networkDownloadSelected
                  : l10n.networkUseForDownloads,
              subtitle: l10n.networkDownloadDescription,
              showChevron: false,
              showDivider: false,
              onTap: _selectingDestination || isDownloadDestination
                  ? null
                  : _useForDownloads,
              footer: _selectingDestination
                  ? const AppProgressIndicator.linear()
                  : null,
            ),
        ],
      ),
    );
  }

  /// Mornye on a computer: a file list on the window background, a large
  /// title with small capsules, and the toolbar's discs.
  Widget _buildDesktop(
    BuildContext context, {
    required NetworkConnection? connection,
    required String title,
    required Map<String, String> links,
    required List<NetworkEntry> visible,
    required bool added,
    required bool isDownloadDestination,
  }) {
    final l10n = context.l10n;
    final ready = _loaded && !_failed;
    final busy = _adding || _selectingDestination;
    final spinner = busy ? const CupertinoActivityIndicator(radius: 8) : null;
    // The descriptions become the capsules' help tags.
    final List<Widget> actions;
    if (connection == null) {
      actions = [
        NetworkDesktopCapsule(
          prominent: true,
          label: l10n.networkAddConnection,
          onPressed: () => _edit(),
        ),
      ];
    } else if (!ready) {
      actions = const [];
    } else if (widget.pickUploadFolder) {
      actions = [
        if (connection.writable)
          Tooltip(
            message: l10n.networkUploadDescription,
            child: NetworkDesktopCapsule(
              prominent: true,
              label: l10n.networkUploadHere,
              onPressed: _selectingDestination ? null : _chooseUploadFolder,
            ),
          ),
        ?spinner,
      ];
    } else if (connection.protocol != NetworkProtocol.http &&
        (!_subsonic || widget.path.isEmpty)) {
      actions = [
        Tooltip(
          message: _subsonic
              ? l10n.subsonicLibraryDescription
              : l10n.networkLibraryDescription,
          child: NetworkDesktopCapsule(
            prominent: true,
            label: added
                ? (_subsonic
                      ? l10n.subsonicLibraryAdded
                      : l10n.networkLibraryAdded)
                : (_subsonic
                      ? l10n.subsonicAddToLibrary
                      : l10n.networkAddToLibrary),
            onPressed: _adding || added ? null : _addToLibrary,
          ),
        ),
        if (connection.writable)
          Tooltip(
            message: l10n.networkDownloadDescription,
            child: NetworkDesktopCapsule(
              label: isDownloadDestination
                  ? l10n.networkDownloadSelected
                  : l10n.networkUseForDownloads,
              onPressed: _selectingDestination || isDownloadDestination
                  ? null
                  : _useForDownloads,
            ),
          ),
        ?spinner,
      ];
    } else {
      actions = const [];
    }
    final scheme = Theme.of(context).colorScheme;
    final chevron = SizedBox(
      width: NetworkDesktopGlyphButton.size,
      child: Icon(
        CupertinoIcons.chevron_forward,
        size: 12,
        color: scheme.onSurfaceVariant,
      ),
    );
    final withArtist = widget.pickUploadFolder
        ? visible.any((e) => e.song != null)
        : _listing.withArtist;
    final withSize = widget.pickUploadFolder
        ? visible.any((e) => e.size != null)
        : _listing.withSize;
    List<NetworkDesktopColumn> fileColumns(NetworkEntry entry) => [
      if (withArtist)
        NetworkDesktopColumn(
          entry.directory ? '' : entry.song?.artist ?? '',
          200,
        ),
      NetworkDesktopColumn(
        entry.directory ? '' : entry.extension.toUpperCase(),
        64,
      ),
      if (withSize)
        NetworkDesktopColumn(
          entry.directory || entry.size == null ? '' : formatBytes(entry.size!),
          84,
          end: true,
        ),
    ];
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: title,
            actions: [
              if (_subsonic && widget.path.isEmpty)
                SizedBox(
                  width: 220,
                  child: AppSearchField(
                    controller: _search,
                    compact: true,
                    hintText: l10n.subsonicSearch,
                    clearTooltip: l10n.dialogClear,
                    samplesBackdrop: false,
                    onClear: _load,
                    onSubmitted: (_) => _load(),
                  ),
                ),
              if (connection == null)
                IconButton(
                  tooltip: l10n.networkAddConnection,
                  onPressed: () => _edit(),
                  icon: const Icon(CupertinoIcons.add),
                ),
              IconButton(
                tooltip: l10n.networkRefresh,
                onPressed: _loading ? null : _load,
                icon: _busy
                    ? const AppLoadingIndicator(size: 16)
                    : const Icon(CupertinoIcons.refresh),
              ),
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              networkDesktopInset,
              14,
              networkDesktopInset,
              32,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: NetworkDesktopHeader(
                    details: connection == null
                        ? l10n.networkStorageDescription
                        : '${_kindLabel(connection, links)} · '
                              '${connection.root.host}'
                              '${_subsonic ? '' : ' · /${widget.path}'}',
                    actions: actions,
                  ),
                ),
                if (connection == null && !widget.pickUploadFolder)
                  const SliverToBoxAdapter(child: _NetworkUploadStatus()),
                if (_loading && !_loaded)
                  SliverToBoxAdapter(child: _NetworkProgress()),
                if (_failed)
                  SliverToBoxAdapter(
                    child: NetworkDesktopNote(
                      message: _networkErrorMessage(
                        context,
                        _failure,
                        protocol: connection?.protocol,
                      ),
                      action: NetworkDesktopCapsule(
                        label: l10n.dialogRetry,
                        onPressed: _load,
                      ),
                    ),
                  ),
                if (ready && connection == null && _connections.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: NetworkDesktopHeading(l10n.networkConnections),
                  ),
                  SliverList.builder(
                    itemCount: _connections.length,
                    itemBuilder: (context, index) {
                      final c = _connections[index];
                      final link = links.containsKey(c.id);
                      return NetworkDesktopRow(
                        key: ValueKey('network-connection:${c.id}'),
                        icon: link
                            ? CupertinoIcons.desktopcomputer
                            : CupertinoIcons.cloud,
                        title: c.name,
                        columns: [
                          NetworkDesktopColumn(_kindLabel(c, links), 130),
                          NetworkDesktopColumn(c.root.host, 240),
                        ],
                        trailing: [
                          // Link manages a paired computer: only its
                          // streaming quality is chosen here.
                          if (link)
                            NetworkDesktopGlyphButton(
                              tooltip: l10n.networkStreamQuality,
                              icon: CupertinoIcons.pencil,
                              onPressed: () => _editQuality(c),
                            )
                          else
                            NetworkDesktopGlyphButton(
                              tooltip: l10n.networkEditConnection,
                              icon: CupertinoIcons.pencil,
                              onPressed: () => _edit(c),
                            ),
                          chevron,
                        ],
                        rule: index < _connections.length - 1,
                        onTap: () => _open(c),
                      );
                    },
                  ),
                ],
                if (ready && connection != null) ...[
                  if (visible.isEmpty)
                    SliverToBoxAdapter(
                      child: NetworkDesktopNote(
                        message: _searched
                            ? l10n.searchNoResults
                            : widget.pickUploadFolder
                            ? l10n.networkUploadNoFolders
                            : l10n.networkNoFiles,
                      ),
                    )
                  else
                    const SliverToBoxAdapter(child: SizedBox(height: 22)),
                  SliverList.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final entry = visible[index];
                      final name = _entryName(entry);
                      return NetworkDesktopRow(
                        icon: entry.directory
                            ? CupertinoIcons.folder
                            : CupertinoIcons.music_note,
                        title: name,
                        columns: fileColumns(entry),
                        hoverTrailing: entry.directory
                            ? null
                            : NetworkDesktopGlyphButton(
                                tooltip: l10n.tooltipPlay,
                                icon: CupertinoIcons.play_fill,
                                onPressed: () => _play(entry),
                              ),
                        trailing: [if (entry.directory) chevron],
                        rule: index < visible.length - 1,
                        onTap: () => entry.directory
                            ? _open(connection, entry.path, name)
                            : _play(entry),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}

String _networkFolderLabel(String connection, String path) =>
    path.isEmpty ? connection : '$connection / $path';

class _NetworkConnectionForm extends ConsumerStatefulWidget {
  const _NetworkConnectionForm({required this.service, this.connection});
  final NetworkStorageService service;
  final NetworkConnection? connection;
  @override
  ConsumerState<_NetworkConnectionForm> createState() =>
      _NetworkConnectionFormState();
}

class _NetworkConnectionFormState
    extends ConsumerState<_NetworkConnectionForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.connection?.name);
  late final _address = TextEditingController(text: widget.connection?.address);
  late final _user = TextEditingController(text: widget.connection?.username);
  late final _password = TextEditingController(
    text: widget.connection?.password,
  );
  late final _domain = TextEditingController(text: widget.connection?.domain);
  late final _apiKey = TextEditingController(text: widget.connection?.apiKey);
  late var _auth = widget.connection?.subsonicAuth ?? SubsonicAuth.saltedToken;
  late var _protocol = widget.connection?.protocol ?? NetworkProtocol.smb;
  late var _smbEncrypt = widget.connection?.smbEncrypt ?? false;
  late var _wifiKbps = widget.connection?.streamWifiKbps ?? 0;
  late var _mobileKbps = widget.connection?.streamMobileKbps ?? 0;
  late String? _trustedCertificate =
      widget.connection?.trustedCertificateSha256;
  late String? _trustedOrigin = widget.connection?.root.scheme == 'https'
      ? widget.connection!.root.origin
      : null;
  NetworkCertificateException? _pendingCertificate;
  bool _busy = false;
  bool _failed = false;
  NetworkStorageError _failure = NetworkStorageError.unknown;

  /// The form as it opened, so a back press can ask before losing edits.
  late final String _initial;
  bool _changedShown = false;

  List<TextEditingController> get _controllers => [
    _name,
    _address,
    _user,
    _password,
    _domain,
    _apiKey,
  ];

  String _snapshot() => [
    for (final controller in _controllers) controller.text,
    _protocol.name,
    _auth.name,
    _smbEncrypt,
    _wifiKbps,
    _mobileKbps,
  ].join('\u0000');

  bool get _changed => _snapshot() != _initial;

  void _onEdited() {
    if (_changed != _changedShown) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _initial = _snapshot();
    for (final controller in _controllers) {
      controller.addListener(_onEdited);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _failed = false;
      _pendingCertificate = null;
    });
    var saving = false;
    try {
      final c = NetworkConnection(
        id: widget.connection?.id ?? NetworkStorageService.newId(),
        name: _name.text.trim(),
        address: _address.text.trim(),
        protocol: _protocol,
        username:
            _protocol == NetworkProtocol.subsonic &&
                _auth == SubsonicAuth.apiKey
            ? ''
            : _user.text,
        password:
            _protocol == NetworkProtocol.subsonic &&
                _auth == SubsonicAuth.apiKey
            ? ''
            : _password.text,
        domain: _domain.text.trim(),
        smbEncrypt: _protocol == NetworkProtocol.smb && _smbEncrypt,
        subsonicAuth: _auth,
        streamWifiKbps: _protocol == NetworkProtocol.subsonic ? _wifiKbps : 0,
        streamMobileKbps: _protocol == NetworkProtocol.subsonic
            ? _mobileKbps
            : 0,
        apiKey:
            _protocol == NetworkProtocol.subsonic &&
                _auth == SubsonicAuth.apiKey
            ? _apiKey.text.trim()
            : '',
        trustedCertificateSha256:
            Uri.tryParse(_address.text.trim())?.scheme == 'https' &&
                Uri.parse(_address.text.trim()).origin == _trustedOrigin
            ? _trustedCertificate
            : null,
        onlyTrustedCertificate:
            widget.connection?.onlyTrustedCertificate ?? false,
      );
      c.validate();
      await widget.service.verify(c);
      // Left with Discard while it connected: keep nothing.
      if (!mounted) return;
      saving = true;
      await widget.service.save(c);
      if (!mounted) return;
      if (_downloadPath case final path?) {
        await ref
            .read(settingsProvider.notifier)
            .setNetworkDownloadFolder(
              ref.read(settingsProvider).networkDownloadFolder,
              _networkFolderLabel(c.name, path),
            );
      }
      if (mounted) Navigator.pop(context);
    } catch (error) {
      AppLogger('NetworkConnection').w(
        'Connection failed: protocol=${_protocol.name}, stage=${saving ? 'save' : 'verify'}, type=${error.runtimeType}',
      );
      if (mounted) {
        setState(() {
          _failed = true;
          _failure = saving
              ? NetworkStorageError.storage
              : classifyNetworkStorageError(error);
          _pendingCertificate = error is NetworkCertificateException
              ? error
              : null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The folder on this connection that downloads are saved to, if any.
  String? get _downloadPath {
    final folder = Uri.tryParse(
      ref.read(settingsProvider).networkDownloadFolder,
    );
    if (folder == null || folder.host != widget.connection?.id) return null;
    return folder.pathSegments.join('/');
  }

  Future<void> _remove() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.networkRemoveConnection,
      message: context.l10n.networkRemoveConnectionMessage,
      confirmLabel: context.l10n.dialogRemove,
      cancelIsDefault: true,
      destructive: true,
      errorConfirm: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.remove(widget.connection!.id);
      if (!mounted) return;
      if (_downloadPath != null) {
        // Every download would fail on a server that is gone.
        await ref
            .read(settingsProvider.notifier)
            .setNetworkDownloadFolder('', '');
        if (!mounted) return;
        showAppSnackBar(
          context,
          content: Text(context.l10n.networkDownloadsLocalAgain),
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
          _failure = classifyNetworkStorageError(error);
        });
      }
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    bool secret = false,
    String? hint,
  }) {
    String? validate(String? value) =>
        required && (value == null || value.trim().isEmpty)
        ? context.l10n.extensionAccountRequiredValue
        : null;
    if (desktopInfoLayout(context)) {
      // A right-aligned label beside a thin-rimmed field.
      return _desktopRow(
        label,
        Semantics(
          label: label,
          child: TextFormField(
            key: ValueKey(label),
            controller: controller,
            enabled: !_busy,
            obscureText: secret,
            autocorrect: false,
            enableSuggestions: false,
            cursorColor: Theme.of(context).colorScheme.primary,
            style: desktopInfoValueStyle(context),
            decoration: desktopInfoFieldDecoration(context, hintText: hint)
                .copyWith(
                  errorStyle: desktopInfoNoteStyle(
                    context,
                  ).copyWith(fontSize: 11, color: _desktopRed(context)),
                ),
            validator: validate,
            textInputAction: TextInputAction.next,
          ),
        ),
        labelTop: 1,
      );
    }
    if (context.isMornye) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            CupertinoTextFormFieldRow(
              key: ValueKey(label),
              controller: controller,
              enabled: !_busy,
              obscureText: secret,
              autocorrect: false,
              enableSuggestions: false,
              placeholder: hint,
              padding: const EdgeInsets.symmetric(vertical: 10),
              style: Theme.of(context).textTheme.bodyLarge,
              validator: validate,
              textInputAction: TextInputAction.next,
            ),
            const Divider(height: 0.5),
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
              ),
            ),
          ),
          Semantics(
            label: label,
            // Built inside the group, so the fill is one that shows on it.
            child: Builder(
              builder: (context) => TextFormField(
                key: ValueKey(label),
                controller: controller,
                enabled: !_busy,
                obscureText: secret,
                autocorrect: false,
                enableSuggestions: false,
                cursorColor: colors.primary,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: hint,
                  filled: true,
                  fillColor: restingFieldFill(context, strong: true),
                  isDense: true,
                  border: border,
                  enabledBorder: border,
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.primary, width: 1.5),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 15,
                  ),
                ),
                validator: validate,
                textInputAction: TextInputAction.next,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// System red, as destructive and error text on a computer.
  Color _desktopRed(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? CupertinoColors.systemRed.darkColor
      : CupertinoColors.systemRed.highContrastColor;

  /// A form row on a Mornye computer: the gray [label] right-aligned in the
  /// label column, then [control]. An empty label leaves the column blank.
  /// [labelTop] centers the 12pt label on a 22pt pop-up; fields pass less.
  Widget _desktopRow(String label, Widget control, {double labelTop = 3.5}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: desktopInfoLabelWidth,
              child: Padding(
                padding: EdgeInsets.only(top: labelTop),
                child: Text(
                  label,
                  textAlign: TextAlign.end,
                  style: desktopInfoNoteStyle(context),
                ),
              ),
            ),
            const SizedBox(width: desktopInfoLabelGap),
            Expanded(child: control),
          ],
        ),
      );

  String _kbpsLabel(BuildContext context, int kbps) =>
      _streamKbpsLabel(context, kbps);

  /// Wi-Fi and mobile data qualities of a Subsonic connection, as chips.
  List<Widget> _streamQualityChips(BuildContext context) =>
      _streamQualityChipList(
        context,
        wifiKbps: _wifiKbps,
        mobileKbps: _mobileKbps,
        busy: _busy,
        onWifi: (kbps) => setState(() => _wifiKbps = kbps),
        onMobile: (kbps) => setState(() => _mobileKbps = kbps),
      );

  Widget _desktopChoice(
    String label,
    List<String> labels,
    int selected,
    ValueChanged<int> onChanged,
  ) => _desktopRow(
    label,
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: SettingsFormPopUp(
        labels: labels,
        selectedIndex: selected,
        enabled: !_busy,
        semanticLabel: label.isEmpty ? null : label,
        onChanged: onChanged,
      ),
    ),
  );

  /// Mornye on a computer: a labeled form on the window background, as the
  /// song info editor, with Cancel and Save at the bottom right.
  Widget _buildDesktopPage(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final subsonic = _protocol == NetworkProtocol.subsonic;
    final certificate = _pendingCertificate;
    final apiKey = subsonic && _auth == SubsonicAuth.apiKey;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: widget.connection == null
                ? l10n.networkAddConnection
                : l10n.networkEditConnection,
            onBack: _changedShown ? _leave : null,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              networkDesktopInset,
              14,
              networkDesktopInset,
              32,
            ),
            sliver: SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NetworkDesktopHeader(
                          details: l10n.networkStorageDescription,
                        ),
                        const SizedBox(height: 18),
                        DesktopInfoSection(
                          title: l10n.networkServer,
                          children: [
                            _desktopChoice(
                              l10n.networkProtocol,
                              [
                                for (final protocol in NetworkProtocol.values)
                                  protocol == NetworkProtocol.http
                                      ? 'HTTP(S)'
                                      : _protocolLabel(protocol),
                              ],
                              _protocol.index,
                              (index) => setState(
                                () => _protocol = NetworkProtocol.values[index],
                              ),
                            ),
                            _field(
                              _name,
                              l10n.networkConnectionName,
                              required: true,
                            ),
                            _field(
                              _address,
                              l10n.networkAddress,
                              required: true,
                              hint: _protocol == NetworkProtocol.smb
                                  ? 'smb://server/Music/'
                                  : subsonic
                                  ? 'https://server/navidrome/'
                                  : 'https://server/music/',
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        DesktopInfoSection(
                          title: subsonic
                              ? l10n.subsonicAuthentication
                              : l10n.networkCredentials,
                          children: [
                            if (subsonic)
                              _desktopChoice(
                                '',
                                [
                                  for (final auth in SubsonicAuth.values)
                                    switch (auth) {
                                      SubsonicAuth.saltedToken =>
                                        l10n.subsonicToken,
                                      SubsonicAuth.password =>
                                        l10n.subsonicPasswordAuth,
                                      SubsonicAuth.apiKey =>
                                        l10n.subsonicApiKey,
                                    },
                                ],
                                _auth.index,
                                (index) => setState(
                                  () => _auth = SubsonicAuth.values[index],
                                ),
                              ),
                            if (apiKey)
                              _field(
                                _apiKey,
                                l10n.subsonicApiKey,
                                required: true,
                                secret: true,
                              )
                            else ...[
                              _field(
                                _user,
                                subsonic
                                    ? l10n.subsonicUsername
                                    : l10n.networkUsername,
                                required: subsonic,
                              ),
                              _field(
                                _password,
                                subsonic
                                    ? l10n.subsonicPassword
                                    : l10n.networkPassword,
                                secret: true,
                                required: subsonic,
                              ),
                            ],
                            if (_protocol == NetworkProtocol.smb) ...[
                              _field(_domain, l10n.networkDomain),
                              _desktopRow(
                                '',
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SettingsFormCheckRow(
                                      title: l10n.networkSmbEncrypt,
                                      value: _smbEncrypt,
                                      onChanged: _busy
                                          ? null
                                          : (value) => setState(
                                              () => _smbEncrypt = value,
                                            ),
                                    ),
                                    Padding(
                                      // Under the checkbox's title.
                                      padding: const EdgeInsetsDirectional.only(
                                        start:
                                            SettingsFormMetrics.box +
                                            SettingsFormMetrics.boxGap,
                                      ),
                                      child: Text(
                                        l10n.networkSmbEncryptDescription,
                                        style: desktopInfoNoteStyle(
                                          context,
                                        ).copyWith(fontSize: 11),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (subsonic) ...[
                          const SizedBox(height: 14),
                          DesktopInfoSection(
                            title: l10n.networkStreamQuality,
                            children: [
                              for (final (label, value, set) in [
                                (
                                  l10n.networkStreamOnWifi,
                                  _wifiKbps,
                                  (int kbps) => _wifiKbps = kbps,
                                ),
                                (
                                  l10n.networkStreamOnMobile,
                                  _mobileKbps,
                                  (int kbps) => _mobileKbps = kbps,
                                ),
                              ])
                                _desktopChoice(
                                  label,
                                  [
                                    for (final kbps in networkStreamBitrates)
                                      _kbpsLabel(context, kbps),
                                  ],
                                  networkStreamBitrates.indexOf(value),
                                  (index) => setState(
                                    () => set(networkStreamBitrates[index]),
                                  ),
                                ),
                              _desktopRow(
                                '',
                                Text(
                                  l10n.networkStreamQualityDescription,
                                  style: desktopInfoNoteStyle(
                                    context,
                                  ).copyWith(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (_failed) ...[
                          const SizedBox(height: 10),
                          _desktopRow(
                            '',
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 1),
                                  child: Icon(
                                    CupertinoIcons.exclamationmark_circle_fill,
                                    size: 14,
                                    color: _desktopRed(context),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    switch (certificate) {
                                      final certificate? =>
                                        '${l10n.networkCertificatePrompt}\n\n'
                                            '${certificate.origin}\nSHA-256:\n'
                                            '${certificate.fingerprint}',
                                      null => _networkErrorMessage(
                                        context,
                                        _failure,
                                        protocol: _protocol,
                                      ),
                                    },
                                    style: desktopInfoNoteStyle(
                                      context,
                                    ).copyWith(color: colors.onSurface),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (certificate != null)
                            _desktopRow(
                              '',
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: DesktopPushButton(
                                  label: l10n.networkTrustCertificate,
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          _trustedCertificate =
                                              certificate.fingerprint;
                                          _trustedOrigin = certificate.origin;
                                          _save();
                                        },
                                ),
                              ),
                            ),
                        ],
                        const SizedBox(height: 14),
                        Container(
                          height: 1,
                          color: MornyeTheme.metadataDividerColor(context),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            if (widget.connection != null)
                              DesktopPushButton(
                                label: l10n.networkRemoveConnection,
                                destructive: true,
                                onPressed: _busy ? null : _remove,
                              ),
                            const Spacer(),
                            DesktopPushButton(
                              label: l10n.dialogCancel,
                              onPressed: () => Navigator.maybePop(context),
                            ),
                            const SizedBox(width: 12),
                            DesktopPushButton(
                              label: l10n.networkConnectSave,
                              accent: true,
                              busy: _busy,
                              onPressed: _busy ? null : _save,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  Future<void> _leave() async {
    if (await showDiscardChangesDialog(context) && mounted) {
      Navigator.pop(context);
    }
  }

  /// Lets the sign-in fields of another protocol take their room gradually.
  Widget _glides(Widget fields) {
    final room = AppMotion.surface(context);
    return !materialRefreshedLayout(context) || room.duration == Duration.zero
        ? fields
        : AnimatedSize(
            alignment: Alignment.topCenter,
            duration: room.duration,
            curve: room.curve,
            child: fields,
          );
  }

  @override
  Widget build(BuildContext context) {
    _changedShown = _changed;
    return PopScope(
      canPop: !_changedShown,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) => desktopInfoLayout(context)
      ? _buildDesktopPage(context)
      : Scaffold(
          body: CustomScrollView(
            slivers: [
              AppSliverHeader.page(
                title: widget.connection == null
                    ? context.l10n.networkAddConnection
                    : context.l10n.networkEditConnection,
                // The arrow asks like the system back does.
                onBack: _changedShown ? _leave : null,
              ),
              // Centered at the reading width on tablets, under the title.
              WideListSliverPadding(
                sliver: SliverToBoxAdapter(
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SettingsSectionHeader(
                          title: context.l10n.networkProtocol,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: AbsorbPointer(
                            absorbing: _busy,
                            child: SettingsChoiceGrid(
                              children: [
                                for (final protocol in NetworkProtocol.values)
                                  SettingsChoiceChip(
                                    label: protocol == NetworkProtocol.http
                                        ? 'HTTP(S)'
                                        : _protocolLabel(protocol),
                                    isSelected: _protocol == protocol,
                                    onTap: () =>
                                        setState(() => _protocol = protocol),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        SettingsSectionHeader(
                          title: context.l10n.networkServer,
                        ),
                        SettingsGroup(
                          children: [
                            _field(
                              _name,
                              context.l10n.networkConnectionName,
                              required: true,
                            ),
                            _field(
                              _address,
                              context.l10n.networkAddress,
                              required: true,
                              hint: _protocol == NetworkProtocol.smb
                                  ? 'smb://server/Music/'
                                  : _protocol == NetworkProtocol.subsonic
                                  ? 'https://server/navidrome/'
                                  : 'https://server/music/',
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                        SettingsSectionHeader(
                          title: _protocol == NetworkProtocol.subsonic
                              ? context.l10n.subsonicAuthentication
                              : context.l10n.networkCredentials,
                        ),
                        ...foldedPart(
                          context,
                          shown: _protocol == NetworkProtocol.subsonic,
                          part: () => Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: context.tokens.gapLg,
                            ),
                            child: AbsorbPointer(
                              absorbing: _busy,
                              child: SettingsChoiceGrid(
                                children: [
                                  for (final auth in SubsonicAuth.values)
                                    SettingsChoiceChip(
                                      label: switch (auth) {
                                        SubsonicAuth.saltedToken =>
                                          context.l10n.subsonicToken,
                                        SubsonicAuth.password =>
                                          context.l10n.subsonicPasswordAuth,
                                        SubsonicAuth.apiKey =>
                                          context.l10n.subsonicApiKey,
                                      },
                                      isSelected: auth == _auth,
                                      onTap: () => setState(() => _auth = auth),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        _glides(
                          SettingsGroup(
                            children: [
                              if (_protocol == NetworkProtocol.subsonic &&
                                  _auth == SubsonicAuth.apiKey)
                                _field(
                                  _apiKey,
                                  context.l10n.subsonicApiKey,
                                  required: true,
                                  secret: true,
                                )
                              else ...[
                                _field(
                                  _user,
                                  _protocol == NetworkProtocol.subsonic
                                      ? context.l10n.subsonicUsername
                                      : context.l10n.networkUsername,
                                  required:
                                      _protocol == NetworkProtocol.subsonic,
                                ),
                                _field(
                                  _password,
                                  _protocol == NetworkProtocol.subsonic
                                      ? context.l10n.subsonicPassword
                                      : context.l10n.networkPassword,
                                  secret: true,
                                  required:
                                      _protocol == NetworkProtocol.subsonic,
                                ),
                              ],
                              if (_protocol == NetworkProtocol.smb)
                                _field(_domain, context.l10n.networkDomain),
                              const SizedBox(height: 12),
                              if (_protocol == NetworkProtocol.smb)
                                SettingsSwitchItem(
                                  title: context.l10n.networkSmbEncrypt,
                                  subtitle:
                                      context.l10n.networkSmbEncryptDescription,
                                  value: _smbEncrypt,
                                  enabled: !_busy,
                                  showDivider: false,
                                  onChanged: (value) =>
                                      setState(() => _smbEncrypt = value),
                                ),
                            ],
                          ),
                        ),
                        ...foldedPart(
                          context,
                          shown: _protocol == NetworkProtocol.subsonic,
                          part: () => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _streamQualityChips(context),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            context.l10n.networkStorageDescription,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                        ...foldedPart(
                          context,
                          shown: _failed,
                          part: () => _NetworkMessage(
                            inForm: true,
                            icon: context.isMornye
                                ? CupertinoIcons.exclamationmark_circle
                                : Icons.error_outline,
                            message: switch (_pendingCertificate) {
                              final certificate? =>
                                '${context.l10n.networkCertificatePrompt}\n\n'
                                    '${certificate.origin}\nSHA-256:\n'
                                    '${certificate.fingerprint}',
                              null => _networkErrorMessage(
                                context,
                                _failure,
                                protocol: _protocol,
                              ),
                            },
                          ),
                        ),
                        ...foldedPart(
                          context,
                          shown: _pendingCertificate != null,
                          part: () => Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                            child: AppActionButton(
                              onPressed: _busy
                                  ? null
                                  : () {
                                      final certificate = _pendingCertificate!;
                                      _trustedCertificate =
                                          certificate.fingerprint;
                                      _trustedOrigin = certificate.origin;
                                      _save();
                                    },
                              icon: const Icon(Icons.verified_user_outlined),
                              label: Text(context.l10n.networkTrustCertificate),
                            ),
                          ),
                        ),
                        ...foldedPart(
                          context,
                          shown: _busy,
                          part: _NetworkProgress.new,
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                          child: AppActionButton(
                            onPressed: _busy ? null : _save,
                            icon: const Icon(Icons.check),
                            label: Text(context.l10n.networkConnectSave),
                          ),
                        ),
                        if (widget.connection != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                            child: context.isMornye
                                ? CupertinoButton(
                                    onPressed: _busy ? null : _remove,
                                    child: Text(
                                      context.l10n.networkRemoveConnection,
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                  )
                                : ExpressiveButton(
                                    text: true,
                                    onPressed: _busy ? null : _remove,
                                    icon: const Icon(Icons.link_off),
                                    style: TextButton.styleFrom(
                                      foregroundColor: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                    ),
                                    child: Text(
                                      context.l10n.networkRemoveConnection,
                                    ),
                                  ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const NavBarSliverSpacer(),
            ],
          ),
        );
}

/// Browses [connection] for a folder to upload into: the folder's
/// `network://` source, or null when the person goes back.
Future<String?> browseNetworkUploadFolder(
  BuildContext context,
  NetworkConnection connection, {
  NetworkStorageService? service,
}) => Navigator.of(context).push(
  SteadyPageRoute<String>(
    builder: (_) => NetworkStorageScreen(
      connection: connection,
      service: service,
      pickUploadFolder: true,
    ),
  ),
);

String _protocolLabel(NetworkProtocol protocol) => switch (protocol) {
  NetworkProtocol.smb => 'SMB',
  NetworkProtocol.webdav => 'WebDAV',
  NetworkProtocol.http => 'HTTP / HTTPS',
  NetworkProtocol.subsonic => 'Subsonic',
};

/// What [connection] is: Mornye Link for a paired computer ([links]), else
/// its protocol.
String _kindLabel(NetworkConnection connection, Map<String, String> links) =>
    links.containsKey(connection.id)
    ? 'Mornye Link'
    : _protocolLabel(connection.protocol);

/// Why a network folder could not be listed, in plain words, for pages
/// outside this screen.
String networkStorageErrorMessage(
  BuildContext context,
  Object error, {
  NetworkProtocol? protocol,
}) => _networkErrorMessage(
  context,
  classifyNetworkStorageError(error),
  protocol: protocol,
);

/// Why [error] happened. Only SMB has a domain, so only its sign-in error
/// mentions one.
String _networkErrorMessage(
  BuildContext context,
  NetworkStorageError error, {
  NetworkProtocol? protocol,
}) => switch (error) {
  NetworkStorageError.unreachable => context.l10n.networkErrorUnreachable,
  NetworkStorageError.timeout => context.l10n.networkErrorTimeout,
  NetworkStorageError.authentication =>
    protocol == null || protocol == NetworkProtocol.smb
        ? context.l10n.networkErrorAuthentication
        : context.l10n.networkErrorAuthenticationNoDomain,
  NetworkStorageError.permission => context.l10n.networkErrorPermission,
  NetworkStorageError.localNetworkPermission =>
    context.l10n.networkErrorLocalPermission,
  NetworkStorageError.missingShare => context.l10n.networkErrorShare,
  NetworkStorageError.incompatible => context.l10n.networkErrorProtocol,
  NetworkStorageError.invalidAddress => context.l10n.networkErrorAddress,
  NetworkStorageError.certificate => context.l10n.networkErrorCertificate,
  NetworkStorageError.serverApi => context.l10n.subsonicErrorApi,
  NetworkStorageError.listing => context.l10n.networkErrorListing,
  NetworkStorageError.storage => context.l10n.networkErrorStorage,
  NetworkStorageError.unknown => context.l10n.networkConnectionError,
};

class _NetworkIconAction extends StatelessWidget {
  const _NetworkIconAction({
    required this.tooltip,
    required this.icon,
    required this.cupertinoIcon,
    required this.onPressed,
    this.onBar = false,
    this.busy = false,
  });
  final String tooltip;
  final IconData icon;
  final IconData cupertinoIcon;
  final VoidCallback? onPressed;

  /// Turns in the place of its glyph while the page's rows stay as they
  /// are.
  final bool busy;

  /// Sits on a toolbar's glass, where its glyph takes the text color.
  final bool onBar;

  @override
  Widget build(BuildContext context) => MornyeSettingsForm.of(context)
      // The form's 22 pt glyph button, sized by its button theme.
      ? AppIconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: busy
              ? const AppLoadingIndicator(size: 14)
              : AppIcon.adaptive(icon),
        )
      : context.isMornye
      ? Tooltip(
          message: tooltip,
          child: CupertinoButton(
            onPressed: onPressed,
            padding: const EdgeInsets.all(12),
            child: busy
                ? const SizedBox.square(
                    dimension: 24,
                    child: Center(child: AppLoadingIndicator(size: 20)),
                  )
                : Icon(
                    cupertinoIcon,
                    size: 24,
                    semanticLabel: tooltip,
                    color: onPressed == null
                        ? Theme.of(context).disabledColor
                        : onBar
                        ? Theme.of(context).colorScheme.onSurface
                        : Theme.of(context).colorScheme.primary,
                  ),
          ),
        )
      : onBar
      // Takes the bar's tonal circle.
      ? AppIconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: GlyphSwap(
            value: busy,
            child: busy ? const AppLoadingIndicator(size: 24) : AppIcon(icon),
          ),
        )
      : ExpressiveIconButton(
          icon: Icon(icon),
          tooltip: tooltip,
          onPressed: onPressed,
        );
}

/// The running upload of Library songs with its progress, which opens the
/// progress sheet again, or how the last one ended until it is cleared.
class _NetworkUploadStatus extends ConsumerWidget {
  const _NetworkUploadStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(networkUploadProvider);
    if (status == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final progress = status.progress;
    final result = status.result;
    final failed = !status.running && (result == null || result.failed > 0);
    if (context.isMornye && isDesktopPlatform) {
      return _desktop(context, ref, status, failed: failed);
    }
    return SettingsGroup(
      children: [
        SettingsItem(
          key: const ValueKey('network-upload-status'),
          icon: status.running || (result?.cancelled ?? false)
              ? Icons.cloud_upload_outlined
              : failed
              ? Icons.error_outline
              : Icons.check_circle_outline,
          iconColor: failed ? Theme.of(context).colorScheme.error : null,
          showIconInMornye: true,
          title: status.running
              ? l10n.networkUploading
              : l10n.networkUploadLast,
          subtitle: status.running
              ? [
                  '${progress.done} / ${progress.total}',
                  if (progress.title.isNotEmpty) progress.title,
                ].join(' · ')
              : networkUploadOutcome(l10n, result: result, error: status.error),
          footer: status.running
              ? LinkTransferProgressBar(value: progress.fraction)
              : null,
          onTap: status.running
              ? () => showNetworkUploadProgress(context)
              : null,
          trailing: status.running
              ? null
              : _NetworkIconAction(
                  tooltip: l10n.dialogClear,
                  onPressed: ref.read(networkUploadProvider.notifier).clear,
                  icon: Icons.close,
                  cupertinoIcon: CupertinoIcons.xmark,
                ),
          showDivider: false,
        ),
      ],
    );
  }

  /// A compact row under the page heading on a Mornye computer, with a
  /// hairline under it.
  Widget _desktop(
    BuildContext context,
    WidgetRef ref,
    NetworkUploadStatus status, {
    required bool failed,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = status.progress;
    final running = status.running;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Icon(
                running || (status.result?.cancelled ?? false)
                    ? CupertinoIcons.cloud_upload
                    : failed
                    ? CupertinoIcons.exclamationmark_circle
                    : CupertinoIcons.check_mark_circled,
                size: 16,
                color: failed ? scheme.error : scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  running ? l10n.networkUploading : l10n.networkUploadLast,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    height: 16 / 13,
                    color: scheme.onSurface,
                  ),
                ),
                Text(
                  running
                      ? [
                          '${progress.done} / ${progress.total}',
                          if (progress.title.isNotEmpty) progress.title,
                        ].join(' · ')
                      : networkUploadOutcome(
                          l10n,
                          result: status.result,
                          error: status.error,
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    height: 14 / 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (running)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: LinkTransferProgressBar(value: progress.fraction),
                    ),
                  ),
              ],
            ),
          ),
          if (!running)
            NetworkDesktopGlyphButton(
              tooltip: l10n.dialogClear,
              icon: CupertinoIcons.xmark,
              onPressed: ref.read(networkUploadProvider.notifier).clear,
            ),
        ],
      ),
    );
    return Padding(
      key: const ValueKey('network-upload-status'),
      padding: const EdgeInsets.only(top: 18),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: networkDesktopRule(scheme)),
            bottom: BorderSide(color: networkDesktopRule(scheme)),
          ),
        ),
        child: running
            ? Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showNetworkUploadProgress(context),
                  child: row,
                ),
              )
            : row,
      ),
    );
  }
}

/// A block you read on a wide Material pane: the first column once the
/// pane's rows split in two, so its lines stay short; elsewhere as it is.
Widget _readingWidth(BuildContext context, Widget child) {
  if (!materialWideLayout(context)) return child;
  return LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      if (mediaRowColumns(context, width) < 2) return child;
      return MediaRowColumns.halves(width, [child, const SizedBox.shrink()]);
    },
  );
}

class _NetworkProgress extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(16),
    child: Center(child: AppLoadingIndicator()),
  );
}

class _NetworkMessage extends StatelessWidget {
  const _NetworkMessage({
    required this.icon,
    required this.message,
    this.action,
    this.inForm = false,
  });
  final IconData icon;
  final String message;
  final Widget? action;

  /// Between the fields of a form, not alone on a page.
  final bool inForm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final action = this.action;
    // The form shows the message as a note with its button, no glyph tile.
    if (MornyeSettingsForm.of(context)) {
      return SettingsGroup(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message, style: Theme.of(context).textTheme.bodyMedium),
                if (action != null) ...[const SizedBox(height: 8), action],
              ],
            ),
          ),
        ],
      );
    }
    if (context.isMornye && !isDesktopPlatform && !inForm) {
      final tokens = context.tokens;
      // Centered, as the other empty pages of Mornye are.
      return _readingWidth(
        context,
        Padding(
          padding: EdgeInsets.all(tokens.gapXl),
          child: Column(
            children: [
              AppIcon.adaptive(icon, size: 52, color: scheme.onSurfaceVariant),
              SizedBox(height: tokens.gapLg),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (action != null) ...[
                SizedBox(height: tokens.gapXl),
                MornyePlainActionScope(child: action),
              ],
            ],
          ),
        ),
      );
    }
    final group = SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.isMornye
                        ? MornyeTheme.controlFill(context)
                        : scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(
                      context.isMornye ? 16 : 24,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Icon(
                      context.adaptiveIcon(icon),
                      size: 32,
                      color: context.isMornye
                          ? scheme.primary
                          : scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 24), action],
            ],
          ),
        ),
      ],
    );
    return _readingWidth(context, group);
  }
}

String _streamKbpsLabel(BuildContext context, int kbps) => kbps <= 0
    ? context.l10n.networkStreamOriginal
    : context.l10n.networkStreamKbps(kbps);

/// Wi-Fi and mobile data qualities of a Subsonic connection, as chips.
List<Widget> _streamQualityChipList(
  BuildContext context, {
  required int wifiKbps,
  required int mobileKbps,
  required ValueChanged<int> onWifi,
  required ValueChanged<int> onMobile,
  bool busy = false,
}) => [
  for (final (title, value, set) in [
    (context.l10n.networkStreamOnWifi, wifiKbps, onWifi),
    (context.l10n.networkStreamOnMobile, mobileKbps, onMobile),
  ]) ...[
    SettingsSectionHeader(title: title),
    Padding(
      padding: EdgeInsets.symmetric(horizontal: context.tokens.gapLg),
      child: AbsorbPointer(
        absorbing: busy,
        child: SettingsChoiceGrid(
          children: [
            for (final kbps in networkStreamBitrates)
              SettingsChoiceChip(
                label: _streamKbpsLabel(context, kbps),
                isSelected: kbps == value,
                onTap: () => set(kbps),
              ),
          ],
        ),
      ),
    ),
  ],
  Padding(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
    child: Text(
      context.l10n.networkStreamQualityDescription,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  ),
];

/// The streaming quality of a computer paired over Mornye Link. Link
/// manages its address and key, so only the quality is chosen here; each
/// choice is saved at once.
class _LinkStreamQualityPage extends StatefulWidget {
  const _LinkStreamQualityPage({
    required this.service,
    required this.connection,
  });
  final NetworkStorageService service;
  final NetworkConnection connection;
  @override
  State<_LinkStreamQualityPage> createState() => _LinkStreamQualityPageState();
}

class _LinkStreamQualityPageState extends State<_LinkStreamQualityPage> {
  late var _wifiKbps = widget.connection.streamWifiKbps;
  late var _mobileKbps = widget.connection.streamMobileKbps;
  bool _busy = false;

  Future<void> _set({int? wifi, int? mobile}) async {
    final (previousWifi, previousMobile) = (_wifiKbps, _mobileKbps);
    setState(() {
      _busy = true;
      _wifiKbps = wifi ?? _wifiKbps;
      _mobileKbps = mobile ?? _mobileKbps;
    });
    try {
      // Read again: Link may have saved a new address or certificate since
      // the page opened.
      final current = await widget.service.connection(widget.connection.id);
      await widget.service.save(
        current.copyWith(
          streamWifiKbps: _wifiKbps,
          streamMobileKbps: _mobileKbps,
        ),
      );
    } catch (error) {
      AppLogger(
        'NetworkConnection',
      ).w('Stream quality not saved: type=${error.runtimeType}');
      if (!mounted) return;
      // The chips show what is stored.
      setState(() {
        _wifiKbps = previousWifi;
        _mobileKbps = previousMobile;
      });
      showAppSnackBar(context, content: Text(context.l10n.networkErrorStorage));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => MornyeSettingsTheme(
    child: Scaffold(
      body: CustomScrollView(
        slivers: [
          // The page title names the setting, so On Wi-Fi is the first header.
          AppSliverHeader.page(title: context.l10n.networkStreamQuality),
          WideListSliverPadding(
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._streamQualityChipList(
                    context,
                    wifiKbps: _wifiKbps,
                    mobileKbps: _mobileKbps,
                    busy: _busy,
                    onWifi: (kbps) => _set(wifi: kbps),
                    onMobile: (kbps) => _set(mobile: kbps),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
