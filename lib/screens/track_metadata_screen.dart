import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart'
    show ValueListenable, defaultTargetPlatform, listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/widgets/re_enrich_candidate_sheet.dart';
import 'package:mornye/widgets/re_enrich_review_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart'
    show SheetFlow, SheetPageHeader, SheetPageScope;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:mornye/services/file_access_check.dart';
import 'package:mornye/services/song_file_ahead.dart';
import 'package:mornye/services/network_file_editor.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/network_library_scanner.dart';
import 'package:mornye/services/metadata_cover_resources.dart';
import 'package:mornye/services/metadata_persistence_service.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/lyrics_sidecar.dart';
import 'package:mornye/services/cue_split_library_service.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/widgets/network_upload_actions.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/re_enrich_result.dart';
import 'package:mornye/utils/service_track_link.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/player_lyrics_persistence.dart';
import 'package:mornye/services/playback_metadata.dart'
    show readPlaybackFileMetadataWithRetry;
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/ffmpeg_conversion.dart';
import 'package:mornye/services/ffmpeg_metadata.dart';
import 'package:mornye/services/ffmpeg_models.dart';
import 'package:mornye/services/ffmpeg_probe.dart';
import 'package:mornye/services/replaygain_service.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/audio_conversion_utils.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_metadata_helper.dart';
import 'package:mornye/utils/mime_utils.dart';
import 'package:mornye/utils/image_cache_utils.dart';

import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/utils/user_facing_error.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/isrc_utils.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/re_enrich_release_policy.dart';
import 'package:mornye/utils/saf_display_path.dart';
import 'package:mornye/theme/cover_palette.dart' show HeaderPalette;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show
        AlbumDetailHeader,
        HeaderBeside,
        HeaderMetaRow,
        HeaderMetaItem,
        HeaderCircleButton,
        HeaderFilledButton,
        mornyeCenteredTitleOffset;
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/utils/conversion_size.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/desktop/desktop_link_transfer_actions.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopHairline;
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart'
    show DesktopSheetButtons;
import 'package:mornye/widgets/desktop/track_table.dart' show TrackTableLayout;
import 'package:mornye/widgets/settings_form.dart' show SettingsFormPushButton;
import 'package:mornye/utils/reveal_in_file_manager.dart';
import 'package:mornye/widgets/desktop/reveal_action.dart';
import 'package:mornye/widgets/desktop/detail_header.dart'
    show desktopDetailBottomInset, desktopDetailSubtitleStyle;
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/link_library_actions.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/link_library_jobs.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_metadata_row.dart';
import 'package:mornye/widgets/audio_analysis_widget.dart';
import 'package:mornye/widgets/audio_quality_badges.dart' show ExplicitBadge;
import 'package:mornye/widgets/hires_check_card.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/open_on_platform_sheet.dart';
import 'package:mornye/widgets/metadata_barcode.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart' show connectedRunTitleInset;
import 'package:mornye/constants/music_services.dart';
import 'package:mornye/controllers/batch_track_actions.dart'
    show convertLibraryTrack;
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart'
    show BatchReEnrichRunner;
import 'package:mornye/controllers/track_redownload.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/services/re_enrich_undo.dart'
    show ReEnrichUndo, ReEnrichUndoOutcome, ReEnrichUndoResult;
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/controllers/song_sound_check.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/utils/lyrics_parser.dart' show LyricLine;
import 'package:mornye/utils/retail_barcode.dart' show encodeRetailBarcode;
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_hero/hero_flight.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show CollectionColumns;
import 'package:mornye/widgets/collection_hero/hero_sliver.dart'
    show HeroMetrics, RenderHeroSliver;
import 'package:mornye/widgets/collection_scaffold.dart' show CollectionTint;
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/song_details/fact_run.dart';
import 'package:mornye/widgets/song_details/fact_tile.dart';
import 'package:mornye/widgets/song_details/song_pager.dart';
import 'package:mornye/widgets/song_details/song_sound.dart';
import 'package:mornye/widgets/song_details/song_verdict.dart';
import 'package:mornye/widgets/song_details/song_words.dart';
import 'package:mornye/widgets/track_detail_actions.dart'
    show formatLongReleaseDate;

part 'track_metadata_screen_cover.dart';
part 'track_metadata_screen_display.dart';
part 'track_metadata_screen_menu.dart';
part 'track_metadata_header.dart';
part 'track_metadata_page.dart';

part 'track_metadata_cards.dart';
part 'track_metadata_lyrics.dart';
part 'track_metadata_convert.dart';
part 'track_metadata_actions.dart';

final _log = AppLogger('TrackMetadata');

typedef _ReadFullTags = Future<Map<String, dynamic>> Function();

class _MetadataItem {
  final String label;
  final String value;
  final String rawValue;

  /// Whether a tap copies the value, for identifiers people paste elsewhere.
  final bool copyable;

  _MetadataItem(
    this.label,
    this.value, {
    String? rawValue,
    this.copyable = false,
  }) : rawValue = rawValue ?? value;
}

class _EmbeddedCoverPreviewCacheEntry {
  final String previewPath;
  final String? sourceValidationToken;
  final ({int width, int height})? dimensions;

  const _EmbeddedCoverPreviewCacheEntry({
    required this.previewPath,
    this.sourceValidationToken,
    this.dimensions,
  });
}

/// The file timestamp only matters on return. Start it beside the cover
/// lookup so a slow document provider cannot hold up the opening animation.
Future<void> openDownloadedTrackDetails(
  BuildContext context,
  DownloadHistoryItem item, {
  List<DownloadHistoryItem>? navigationItems,
  int? navigationIndex,
  String? coverHeroTag,
  VoidCallback? onCoverChanged,
  bool Function()? canOpen,
}) async {
  final navigator = Navigator.of(context);
  final tabPage = ShellNavigationService.visibleTabPage(navigator);
  final origin = tabPage ?? ModalRoute.of(context);
  final before = DownloadedEmbeddedCoverResolver.readFileModTimeMillis(
    item.filePath,
  );
  await prepareTrackDetailsCover(
    context,
    item.filePath,
    fallback: item.coverUrl,
    downloaded: true,
  );
  if (!context.mounted ||
      !(canOpen?.call() ?? true) ||
      (tabPage != null &&
          navigator != ShellNavigationService.activeTabNavigator()) ||
      !TickerMode.getValuesNotifier(context).value.enabled ||
      origin?.isCurrent == false) {
    return;
  }
  final route = slidePageRoute<bool>(
    page: TrackMetadataScreen(
      item: item,
      historyNavigationItems: navigationItems,
      navigationIndex: navigationIndex,
      coverHeroTag: coverHeroTag,
    ),
  );
  final edited = await navigator.push(route);
  if (route is TransitionRoute<bool>) await route.completed;
  if (!context.mounted) return;
  final previousTime = edited == true ? null : await before;
  if (!context.mounted) return;
  await DownloadedEmbeddedCoverResolver.scheduleRefreshForPath(
    item.filePath,
    beforeModTime: previousTime,
    force: edited == true,
    onChanged: onCoverChanged,
  );
}

class TrackMetadataScreen extends ConsumerStatefulWidget {
  final DownloadHistoryItem? item;
  final LocalLibraryItem? localItem;
  final List<DownloadHistoryItem>? historyNavigationItems;
  final List<LocalLibraryItem>? localNavigationItems;
  final int? navigationIndex;
  final String? coverHeroTag;

  const TrackMetadataScreen({
    super.key,
    this.item,
    this.localItem,
    this.historyNavigationItems,
    this.localNavigationItems,
    this.navigationIndex,
    this.coverHeroTag,
  }) : assert(
         item != null || localItem != null,
         'Either item or localItem must be provided',
       ),
       assert(
         historyNavigationItems == null || localNavigationItems == null,
         'Provide only one navigation list type',
       ),
       assert(
         navigationIndex == null ||
             ((historyNavigationItems != null &&
                     navigationIndex >= 0 &&
                     navigationIndex < historyNavigationItems.length) ||
                 (localNavigationItems != null &&
                     navigationIndex >= 0 &&
                     navigationIndex < localNavigationItems.length)),
         'navigationIndex must be within the provided navigation list',
       );

  @override
  ConsumerState<TrackMetadataScreen> createState() =>
      _TrackMetadataScreenState();
}

class _TrackMetadataScreenState extends ConsumerState<TrackMetadataScreen>
    with CollapsingHeaderScrollMixin<TrackMetadataScreen> {
  static const int _maxCoverPreviewCacheEntries = 96;
  static const _replayGainFields = [
    'replaygain_track_gain',
    'replaygain_track_peak',
    'replaygain_album_gain',
    'replaygain_album_peak',
  ];
  static final Map<String, _EmbeddedCoverPreviewCacheEntry>
  _embeddedCoverPreviewCache = {};

  FileAccessCheck? _fileAccess;
  bool get _fileExists => _fileAccess is FileAccessFound;
  bool get _isNetworkItem => cleanFilePath.startsWith('network://');
  bool _networkFileDeletable = false;
  bool get _canDeleteFile => !_isNetworkItem || _networkFileDeletable;
  bool get _canEditMetadataFile =>
      _fileExists && (!_isNetworkItem || _networkFileDeletable);

  /// Whether Edit is shown: a file nobody has looked for yet is taken to be
  /// there.
  bool get _offersEdit =>
      _fileAccess == null ? _canDeleteFile : _canEditMetadataFile;

  static String? _serverOf(String path) =>
      path.startsWith('network://') ? Uri.tryParse(path)?.host : null;

  /// Save Cover Art and Save Lyrics write beside the song, so a NAS song
  /// needs a connection that accepts writes (SMB or WebDAV).
  bool get _canSaveSidecarFiles => !_isNetworkItem || _networkFileDeletable;
  bool _isDeleting = false;
  int? get _fileSize => switch (_fileAccess) {
    FileAccessFound(:final stat) => stat.size,
    _ => null,
  };

  String? _fileAccessMessage(BuildContext context) => switch (_fileAccess) {
    FileAccessMissing() => context.l10n.trackFileNotFound,
    FileAccessUnavailable() => context.l10n.trackFileUnavailable,
    _ => null,
  };
  String? _lyrics;
  String? _rawLyrics;
  bool _lyricsLoading = false;
  String? _lyricsError;
  String? _lyricsSource;
  bool _lyricsEmbedded = false;
  bool _isEmbedding = false;
  bool _isInstrumental = false;
  bool _embeddedLyricsChecked = false;
  bool _isConverting = false;
  bool _hasMetadataChanges = false;

  /// The song has a state saved before its last re-enrich.
  bool _reEnrichUndoAvailable = false;
  bool _hasLoadedResolvedAudioMetadata = false;
  bool _isTrackSwipeNavigationInFlight = false;
  int _metadataLoadGeneration = 0;
  int _metadataTransitionDirection = 0;
  late final void Function() _unsubscribeMetadata;
  late final void Function() _unsubscribeDeletion;
  late DownloadHistoryItem? _currentDownloadItem;
  late LocalLibraryItem? _currentLocalLibraryItem;
  late int? _currentNavigationIndex;

  /// Songs whose gone file was downloaded again here, by their place.
  final _downloadedAgain = <int, DownloadHistoryItem>{};
  Map<String, dynamic>? _editedMetadata;
  String? _resolvedAudioFormat;
  String? _embeddedCoverPreviewPath;
  ({int width, int height})? _embeddedCoverDimensions;
  static final RegExp _invalidFileNameChars = RegExp(r'[<>:"/\\|?*\x00-\x1f]');
  static final RegExp _multiUnderscore = RegExp(r'_+');
  static final RegExp _leadingOrTrailingDots = RegExp(r'^\.+|\.+$');
  String get _coverCacheKey => _itemId;

  /// The picture of the list row the cover flew in from, and its song.
  Widget? _flownCover;
  String? _flownCoverItem;

  /// What the header's cover shows until its own picture is decoded.
  Widget? get _landedCover => _flownCoverItem == _itemId ? _flownCover : null;

  /// The header's backdrop, kept while its picture stays the same: a new
  /// widget would make the header blur it again, mid-flight on opening.
  Widget? _backdrop;
  Object? _backdropKey;

  /// File checks and lyrics can change independently of the song's facts.
  Object? _phoneFactsKey;
  Widget? _phoneFacts;

  /// The page's way in. What the file check finds waits for it to end: it
  /// rebuilds the whole page, frames the flying cover would miss.
  Animation<double>? _entrance;
  final _entered = Completer<void>();

  /// What was read of the file since the tap, until the page shows it.
  SongFileAhead? _ahead;
  bool _opened = false;

  /// Keeps in the library what the file said over it, once the page stands.
  Future<void> Function()? _keepFileMetadata;

  /// The files of the songs beside this one, read before the page turns.
  final _beside = <String, SongFileAhead>{};

  /// The file changed: the tags and the lyrics shown stay until it is read
  /// again, which then replaces them.
  bool _tagsChanged = false;
  bool _lyricsChanged = false;

  @override
  void initState() {
    super.initState();
    _currentDownloadItem = widget.item;
    _currentLocalLibraryItem = widget.localItem;
    _currentNavigationIndex = widget.navigationIndex;
    _unsubscribeMetadata = SourceMetadataEvents.instance.subscribe((
      source,
    ) async {
      _beside.remove(source);
      if (!mounted || source != cleanFilePath) return;
      setState(() {
        _metadataLoadGeneration++;
        _ahead = null;
        _keepFileMetadata = null;
        _hasLoadedResolvedAudioMetadata = false;
        _tagsChanged = true;
        _lyricsChanged = true;
        _lyricsLoading = false;
      });
      await _checkFile(refreshCover: true);
    });
    _unsubscribeDeletion = SourceDeletionEvents.instance.subscribe((
      source,
    ) async {
      _beside.remove(source);
      if (!mounted || source != cleanFilePath) return;
      setState(() {
        _metadataLoadGeneration++;
        _fileAccess = const FileAccessMissing();
      });
    });
    _ahead = SongFileAhead.take(cleanFilePath);
    unawaited(_checkFile());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    _showAhead();
  }

  /// Shows what the file said since the tap, if it has answered yet.
  void _showAhead() {
    final ahead = _ahead;
    final check = ahead?.found;
    if (check == null) return;
    _ahead = null;
    setState(() => _fileAccess = check);
    final said = ahead!.said;
    if (!_fileExists || said == null) return;
    _hasLoadedResolvedAudioMetadata = true;
    try {
      _keepFileMetadata = _showFileMetadata(said);
    } catch (e) {
      _log.w('Failed to show the audio metadata of the file: $e');
    }
  }

  /// Whether nobody has seen the page yet, so its words can still change.
  bool get _unseen =>
      !_entered.isCompleted && (_entrance == null || _entrance!.value < 0.15);

  void _watchEntrance(ModalRoute<Object?>? route) {
    if (!mounted || _entrance != null || _entered.isCompleted) return;
    final entrance = route?.animation;
    if (entrance == null || !entrance.isAnimating) {
      _endEntrance();
      return;
    }
    _entrance = entrance..addStatusListener(_entranceChanged);
  }

  void _entranceChanged(AnimationStatus status) {
    if (status.isAnimating) return;
    // A status listener runs before layout. Let the cover land before the
    // file result adds the analysis cards and starts the remaining reads.
    WidgetsBinding.instance.addPostFrameCallback((_) => _endEntrance());
  }

  void _endEntrance() {
    _entrance?.removeStatusListener(_entranceChanged);
    _entrance = null;
    if (!_entered.isCompleted) _entered.complete();
  }

  @override
  void dispose() {
    _endEntrance();
    _unsubscribeMetadata();
    _unsubscribeDeletion();
    unawaited(_cleanupTempFileAndParentIfNotCached(_embeddedCoverPreviewPath));
    super.dispose();
  }

  /// setState is @protected, so the extension part files route rebuilds
  /// through this forwarder.
  void _setState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  /// Whether the header shows the centered cover of a Mornye phone.
  bool _centeredCover = false;

  @override
  double get titleRevealOffset => _centeredCover
      ? mornyeCenteredTitleOffset(context)
      : super.titleRevealOffset;

  @override
  double calculateExpandedHeight(BuildContext context) {
    // The header of an album, plus the line that names the song's album.
    return collectionHeaderExpandedHeight(context) + 20;
  }

  bool _isCurrentSource(int generation, String path) =>
      mounted && generation == _metadataLoadGeneration && path == cleanFilePath;

  Future<void> _checkFile({bool refreshCover = false}) async {
    final generation = _metadataLoadGeneration;
    final filePath = cleanFilePath;

    final ahead = _ahead;
    if (ahead != null) {
      // A slow read holds nothing up once the page stands.
      await Future.any([ahead.done, _entered.future]);
      if (mounted && _unseen) _showAhead();
    }
    // Known on this device, unlike the file: Edit comes in with the page.
    final networkFileDeletable =
        filePath.startsWith('network://') &&
        await NetworkStorageService.instance.canDeleteFile(filePath);
    if (networkFileDeletable &&
        _isCurrentSource(generation, filePath) &&
        _unseen) {
      setState(() => _networkFileDeletable = true);
    }
    final check = ahead?.found ?? await checkFileAccess(filePath);
    if (!_entered.isCompleted) await _entered.future;
    if (!_isCurrentSource(generation, filePath)) return;
    if (check case FileAccessUnavailable(:final error, :final stack)) {
      _log.e('Unable to inspect track file: $filePath', error, stack);
    }
    _showAhead();
    if (_fileAccess case FileAccessFound(stat: final before)
        when check is FileAccessFound &&
            (before.size != check.stat.size ||
                before.modified != check.stat.modified)) {
      // The file was changed since it was read ahead.
      _keepFileMetadata = null;
      _hasLoadedResolvedAudioMetadata = false;
    }
    if (_fileAccess != check || _networkFileDeletable != networkFileDeletable) {
      setState(() {
        _fileAccess = check;
        _networkFileDeletable = networkFileDeletable;
      });
    }
    unawaited(_refreshReEnrichUndo());
    if (!_isNetworkItem &&
        (refreshCover ||
            (_fileExists && !_hasPath(_embeddedCoverPreviewPath)))) {
      unawaited(_refreshEmbeddedCoverPreview(force: refreshCover));
    }
    _readBeside();
    if (!_fileExists) return _dropChanged();

    // Either reader may need the full file. Share only this inspection so
    // a swipe or an edit always starts with fresh tags.
    late final tags = readPlaybackFileMetadataWithRetry(filePath);
    Future<Map<String, dynamic>> readTags() => tags;
    if ((_lyrics == null || _lyricsChanged) && !_lyricsLoading) {
      unawaited(_checkEmbeddedLyrics(readTags));
    }
    if (_keepFileMetadata case final keep?) {
      _keepFileMetadata = null;
      unawaited(_keep(keep));
    } else if (_isCueVirtualTrack) {
      _dropChanged(lyrics: false);
    } else if (!_hasLoadedResolvedAudioMetadata) {
      unawaited(_refreshResolvedAudioMetadataFromFile(readTags));
    }
  }

  /// Reads the songs beside this one, so the page turns to all they say.
  void _readBeside() {
    final songs = {
      for (final step in const [1, -1])
        if (_neighborIndex(step) case final index?)
          _filePathAt(index): SongFileAhead.fileOf(_filePathAt(index)),
    };
    _beside.removeWhere((file, _) => !songs.containsValue(file));
    for (final MapEntry(key: song, value: file) in songs.entries) {
      if (_beside.containsKey(file)) continue;
      if (SongFileAhead.of(song) case final ahead?) _beside[file] = ahead;
    }
  }

  /// The path of the song at a place in the list, as the library has it.
  String _filePathAt(int index) =>
      (_downloadedAgain[index] ?? widget.historyNavigationItems?[index])
          ?.filePath ??
      widget.localNavigationItems![index].filePath;

  /// Lets go of what the file said before it changed, where nothing newer can
  /// be read.
  void _dropChanged({bool lyrics = true}) {
    final words = lyrics && _lyricsChanged;
    if (!mounted || (!_tagsChanged && !words)) return;
    setState(() {
      if (_tagsChanged) _editedMetadata = null;
      _tagsChanged = false;
      if (!words) return;
      _lyricsChanged = false;
      _embeddedLyricsChecked = false;
      _lyrics = null;
      _rawLyrics = null;
      _lyricsError = null;
    });
  }

  bool _hasPath(String? path) => path != null && path.trim().isNotEmpty;

  Future<void> _cleanupTempFileAndParent(String? path) async {
    if (!_hasPath(path)) return;
    final file = File(path!);
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
    try {
      final dir = file.parent;
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<void> _cleanupTempFileAndParentIfNotCached(String? path) async {
    if (_isCacheTrackedPath(path)) return;
    await _cleanupTempFileAndParent(path);
  }

  Future<void> _refreshResolvedAudioMetadataFromFile([
    _ReadFullTags? readTags,
  ]) async {
    final generation = _metadataLoadGeneration;
    final sourcePath = cleanFilePath;
    if ((_localLibraryItem == null && _downloadItem == null) ||
        _isCueVirtualTrack ||
        _hasLoadedResolvedAudioMetadata) {
      return;
    }

    _hasLoadedResolvedAudioMetadata = true;

    try {
      final metadata = _isNetworkItem
          ? await (readTags?.call() ??
                readPlaybackFileMetadataWithRetry(sourcePath))
          : await PlatformBridge.readDisplayAudioMetadata(
              sourcePath,
              fallback: readTags,
            );
      if (!_isCurrentSource(generation, sourcePath)) return;
      final keep = _showFileMetadata(metadata);
      _dropChanged(lyrics: false);
      await keep?.call();
    } catch (e) {
      _log.w('Failed to resolve audio metadata from file: $e');
      if (_isCurrentSource(generation, sourcePath)) _dropChanged(lyrics: false);
    }
  }

  Future<void> _keep(Future<void> Function() keep) async {
    try {
      await keep();
    } catch (e) {
      _log.w('Failed to keep the audio metadata of the file: $e');
    }
  }

  /// Shows what the file at hand says over what the library knows, and returns
  /// the step that keeps it there.
  Future<void> Function()? _showFileMetadata(Map<String, dynamic> metadata) {
    final generation = _metadataLoadGeneration;
    final sourcePath = cleanFilePath;
    if (metadata['error'] != null || metadata['isVideo'] == true) {
      return null;
    }
    // A tag taken out of the file does not stay behind.
    final changed = _tagsChanged;
    if (changed) _editedMetadata = null;
    _tagsChanged = false;

    final resolvedBitDepth = readPositiveInt(metadata['bit_depth']);
    final resolvedSampleRate = readPositiveInt(metadata['sample_rate']);
    final resolvedFormat = detectedAudioFormatFromMetadata(metadata);
    final localItem = _localLibraryItem;
    final download = _downloadItem;
    final storedFormat = localItem?.format ?? download?.format;
    final formatChanged =
        resolvedFormat != null &&
        resolvedFormat != normalizeAudioFormatValue(storedFormat);
    final resolvedBitrate = audioMetadataBitrateKbps(metadata);
    final resolvedDuration = readPositiveInt(metadata['duration']);
    final resolvedCover = normalizeOptionalString(
      metadata['cover_path']?.toString(),
    );
    final resolveQuality =
        download != null &&
        (resolvedBitDepth != null ||
            resolvedSampleRate != null ||
            resolvedBitrate != null ||
            resolvedFormat != null ||
            isPlaceholderQualityLabel(download.quality));
    final resolvedQuality = resolveQuality
        ? _displayQualityForValues(
            format: resolvedFormat ?? _storedAudioFormat,
            bitDepth: resolvedBitDepth ?? bitDepth,
            sampleRate: resolvedSampleRate ?? sampleRate,
            bitrateKbps: resolvedBitrate ?? _audioBitrate,
            storedQuality: download.quality,
          )
        : null;

    final needsDuration =
        resolvedDuration != null &&
        resolvedDuration != duration &&
        (metadata['duration_estimated'] != true || (duration ?? 0) == 0);

    final resolvedTrackNumber = readPositiveInt(metadata['track_number']);
    final resolvedTotalTracks = readPositiveInt(metadata['total_tracks']);
    final resolvedDiscNumber = readPositiveInt(metadata['disc_number']);
    final resolvedTotalDiscs = readPositiveInt(metadata['total_discs']);
    final resolvedComposer = metadata['composer']?.toString();
    final resolvedExplicit = parseExplicitFlag(metadata['explicit']);
    final resolvedHasLyrics =
        metadata.containsKey('hasLyrics') || metadata.containsKey('lyrics')
        ? metadata['hasLyrics'] == true ||
              hasUsableLyricsContent(metadata['lyrics']?.toString() ?? '')
        : null;
    final needsExplicit =
        resolvedExplicit != null && resolvedExplicit != isExplicit;
    final needsLyricsAvailability =
        resolvedHasLyrics != null &&
        (resolvedHasLyrics != (localItem?.hasLyrics ?? download?.hasLyrics) ||
            (download != null && download.lyricsMetadataScanVersion < 1));
    final resolvedHasReplayGain = replayGainMetadataWasRead(metadata)
        ? metadataHasReplayGain(metadata)
        : null;
    final needsReplayGainAvailability =
        resolvedHasReplayGain != null &&
        (resolvedHasReplayGain !=
                (localItem?.hasReplayGain ?? download?.hasReplayGain) ||
            (download != null && download.replayGainMetadataScanVersion < 1));
    final needsTrackNumber = resolvedTrackNumber != null && trackNumber == null;
    final needsTotalTracks = resolvedTotalTracks != null && totalTracks == null;
    final needsDiscNumber = resolvedDiscNumber != null && discNumber == null;
    final needsTotalDiscs = resolvedTotalDiscs != null && totalDiscs == null;
    final needsComposer =
        resolvedComposer != null &&
        resolvedComposer.isNotEmpty &&
        (composer == null || composer!.isEmpty);

    // File edits can be newer than the cached item. Overlay only present
    // tags so a blank field never hides the stored value.
    String? textTag(Object? value) {
      final text = value?.toString();
      return text == null || text.trim().isEmpty ? null : text;
    }

    final displayTags = <String, Object?>{
      for (final key in _replayGainFields)
        key: normalizeOptionalString(metadata[key]?.toString()),
      'cover_path': ?resolvedCover,
      'explicit': ?resolvedExplicit,
      'bpm': ?readPositiveInt(metadata['bpm']),
      'mood': ?normalizeOptionalString(metadata['mood']?.toString()),
      'bit_depth': ?resolvedBitDepth,
      'sample_rate': ?resolvedSampleRate,
      'bitrate_kbps': ?resolvedBitrate,
      for (final key in const [
        'title',
        'artist',
        'album_artist',
        'album',
        'date',
        'genre',
        'composer',
        'isrc',
        'label',
        'copyright',
        'album_type',
        'comment',
      ])
        key: ?textTag(metadata[key]),
      'upc': ?textTag(metadata['upc'] ?? metadata['barcode']),
      if (needsDuration) 'duration': resolvedDuration,
      'track_number': ?resolvedTrackNumber,
      'total_tracks': ?resolvedTotalTracks,
      'disc_number': ?resolvedDiscNumber,
      'total_discs': ?resolvedTotalDiscs,
    };

    final audioChanged =
        (resolvedBitDepth != null &&
            resolvedBitDepth != (localItem?.bitDepth ?? download?.bitDepth)) ||
        (resolvedSampleRate != null &&
            resolvedSampleRate !=
                (localItem?.sampleRate ?? download?.sampleRate)) ||
        (resolvedBitrate != null &&
            resolvedBitrate != (localItem?.bitrate ?? download?.bitrate)) ||
        formatChanged ||
        needsDuration ||
        needsExplicit ||
        needsLyricsAvailability ||
        needsReplayGainAvailability;
    final updateDownload =
        download != null &&
        (audioChanged ||
            needsTrackNumber ||
            needsTotalTracks ||
            needsDiscNumber ||
            needsTotalDiscs ||
            (needsComposer && resolvedComposer != download.composer) ||
            (resolvedQuality != null && resolvedQuality != download.quality));

    if (changed ||
        resolvedFormat != _resolvedAudioFormat ||
        displayTags.entries.any(
          (entry) => _editedMetadata?[entry.key] != entry.value,
        )) {
      setState(() {
        _resolvedAudioFormat = resolvedFormat;
        _editedMetadata = {...?_editedMetadata, ...displayTags};
      });
    }

    return () async {
      if (updateDownload) {
        final updated = await ref
            .read(downloadHistoryProvider.notifier)
            .updateAudioMetadataForItem(
              id: download.id,
              inspectedItem: download,
              quality: resolvedQuality,
              bitDepth: resolvedBitDepth,
              sampleRate: resolvedSampleRate,
              bitrate: resolvedBitrate,
              format: resolvedFormat,
              trackNumber: needsTrackNumber ? resolvedTrackNumber : null,
              totalTracks: needsTotalTracks ? resolvedTotalTracks : null,
              discNumber: needsDiscNumber ? resolvedDiscNumber : null,
              totalDiscs: needsTotalDiscs ? resolvedTotalDiscs : null,
              duration: needsDuration ? resolvedDuration : null,
              composer: needsComposer ? resolvedComposer : null,
              explicit: needsExplicit ? resolvedExplicit : null,
              hasLyrics: resolvedHasLyrics,
              lyricsMetadataScanVersion: resolvedHasLyrics == null ? null : 1,
              hasReplayGain: resolvedHasReplayGain,
              replayGainMetadataScanVersion: resolvedHasReplayGain == null
                  ? null
                  : 1,
            );
        if (updated != null &&
            _isCurrentSource(generation, sourcePath) &&
            identical(download, _downloadItem)) {
          setState(() => _currentDownloadItem = updated);
        }
      } else if (localItem != null && audioChanged) {
        final library = ref.read(localLibraryProvider.notifier);
        await LibraryDatabase.instance.updateAudioMetadata(
          localItem.id,
          duration: needsDuration ? resolvedDuration : null,
          bitDepth: resolvedBitDepth,
          sampleRate: resolvedSampleRate,
          bitrate: resolvedBitrate,
          explicit: needsExplicit ? resolvedExplicit : null,
          hasLyrics: resolvedHasLyrics,
          hasReplayGain: resolvedHasReplayGain,
          format: formatChanged ? resolvedFormat : null,
        );
        if (_isCurrentSource(generation, sourcePath) &&
            identical(localItem, _localLibraryItem)) {
          setState(() {
            _currentLocalLibraryItem = localItem.withAudioMetadata(
              duration: needsDuration ? resolvedDuration : null,
              bitDepth: resolvedBitDepth,
              sampleRate: resolvedSampleRate,
              bitrate: resolvedBitrate,
              explicit: needsExplicit ? resolvedExplicit : null,
              hasLyrics: resolvedHasLyrics,
              hasReplayGain: resolvedHasReplayGain,
              format: resolvedFormat,
            );
          });
        }
        library.notifyTrackMetadataChanged();
      }
    };
  }

  void _markMetadataChanged() {
    _hasMetadataChanges = true;
  }

  void _popWithMetadataResult() {
    Navigator.pop(context, _hasMetadataChanges ? true : null);
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity;
    if (velocity == null || velocity.abs() < 350) return;
    if (velocity < 0) {
      unawaited(_navigateToAdjacentTrack(1));
    } else {
      unawaited(_navigateToAdjacentTrack(-1));
    }
  }

  Future<void> _navigateToAdjacentTrack(int offset) async {
    if (_isTrackSwipeNavigationInFlight || !_turnTo(offset)) return;
    _isTrackSwipeNavigationInFlight = true;
    try {
      if (scrollController.hasClients) scrollController.jumpTo(0);
      await _checkFile();
    } finally {
      if (mounted) {
        _isTrackSwipeNavigationInFlight = false;
      }
    }
  }

  /// The place in the list [offset] songs away, or null where it ends.
  int? _neighborIndex(int offset) {
    final current = _hasTrackSwipeNavigation ? _navigationIndex : null;
    if (current == null) return null;
    final target = current + offset;
    return target < 0 || target >= _navigationLength ? null : target;
  }

  /// Shows the song [offset] places away, or returns false where the list
  /// ends. Its file still has to be checked.
  bool _turnTo(int offset) {
    final target = _neighborIndex(offset);
    if (target == null) return false;
    _showSong(
      download:
          _downloadedAgain[target] ?? widget.historyNavigationItems?[target],
      local: widget.localNavigationItems?[target],
      index: target,
      direction: offset > 0 ? 1 : -1,
    );
    return true;
  }

  void _showSong({
    DownloadHistoryItem? download,
    LocalLibraryItem? local,
    int? index,
    int direction = 0,
  }) {
    final oldPreviewPath = _embeddedCoverPreviewPath;
    final oldServer = _serverOf(cleanFilePath);
    setState(() {
      _metadataLoadGeneration++;
      _metadataTransitionDirection = direction;
      _currentNavigationIndex = index;
      _currentDownloadItem = download;
      _currentLocalLibraryItem = download == null ? local : null;
      _fileAccess = null;
      _keepFileMetadata = null;
      _tagsChanged = false;
      _lyricsChanged = false;
      // The same server takes edits for this song too, until it says no.
      _networkFileDeletable =
          _networkFileDeletable && _serverOf(cleanFilePath) == oldServer;
      _lyrics = null;
      _rawLyrics = null;
      _lyricsLoading = false;
      _lyricsError = null;
      _lyricsSource = null;
      showTitleNotifier.value = false;
      _lyricsEmbedded = false;
      _isInstrumental = false;
      _embeddedLyricsChecked = false;
      _hasLoadedResolvedAudioMetadata = false;
      _editedMetadata = null;
      _resolvedAudioFormat = null;
      _embeddedCoverPreviewPath = null;
      _embeddedCoverDimensions = null;
      _reEnrichUndoAvailable = false;
      final ahead = _beside.remove(cleanFilePath);
      _ahead = ahead != null && ahead.isDone ? ahead : null;
    });
    _showAhead();
    if (oldPreviewPath != null) {
      unawaited(_cleanupTempFileAndParentIfNotCached(oldPreviewPath));
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = collectionFormOf(context) == null
        ? _buildCompactPage(context)
        : _SongPage(song: this);
    // Only this builder needs the route. Opening a menu or an editor
    // changes isCurrent and must not rebuild the whole song underneath.
    return Builder(
      builder: (context) {
        if (!_entered.isCompleted && _entrance == null) {
          final route = ModalRoute.of(context);
          // Hero first lays the page out offstage, where the entrance
          // appears complete. Check the animation after that frame.
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _watchEntrance(route),
          );
        }
        return page;
      },
    );
  }

  /// The page with a small cover: the Mornye style, a television and a phone
  /// on its side.
  Widget _buildCompactPage(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Only the header's cover flies. Skip the walk through all the facts,
    // lyrics and analysis controls at the start of a push or pop.
    final content = HeroMode(
      enabled: false,
      child: _buildAnimatedTrackContent(context, ref, colorScheme),
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: _handleHorizontalDragEnd,
      child: Scaffold(
        body: CustomScrollView(
          controller: scrollController,
          slivers: [
            ..._buildHeader(context, colorScheme),
            SliverToBoxAdapter(
              child: desktopInfoLayout(context)
                  // Lined up with the header's cover, as the album pages'
                  // song lists are.
                  ? Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal:
                            wideListInset(context) +
                            TrackTableLayout.albumListInset,
                      ),
                      child: content,
                    )
                  : Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: _trackMetadataContentMaxWidth(
                            MediaQuery.sizeOf(context).width,
                          ),
                        ),
                        child: content,
                      ),
                    ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  Future<void> _enqueueThis(WidgetRef ref, {required bool playNext}) async {
    final controller = ref.read(musicPlayerControllerProvider);
    // The song on screen, which a swipe may have changed.
    final item = _downloadItem;
    final localItem = _localLibraryItem;
    if (item != null) {
      if (playNext) {
        await controller.playNextHistory(item);
      } else {
        await controller.addToQueueHistory(item);
      }
    } else if (localItem != null) {
      if (playNext) {
        await controller.playNextLocal(localItem);
      } else {
        await controller.addToQueueLocal(localItem);
      }
    }
    if (!mounted) return;
    showAppSnackBar(
      context,
      content: Text(
        playNext
            ? context.l10n.snackbarPlayingNext
            : context.l10n.snackbarAddedToQueueGeneric,
      ),
    );
  }
}

/// The kinds of More items, in the order a Material phone's menu groups them.
enum _MenuGroup { play, send, go, copy, tags, files, share, remove }

class _MetadataOption {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;
  final bool dividerAbove;

  /// The connected group of a Material phone's menu that holds this item.
  final _MenuGroup group;

  /// Its place on a Material phone's menu.
  final MenuKind? kind;

  /// See [ContextMenuAction.hosted].
  final bool? hosted;

  const _MetadataOption({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.group,
    this.kind,
    this.hosted,
    this.destructive = false,
    this.dividerAbove = false,
  });
}
