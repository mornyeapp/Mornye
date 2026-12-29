import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/local_playback.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/string_utils.dart' show formatClock;
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/collection_hero/song_columns.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/preview_button.dart';
import 'package:mornye/widgets/song_menu/lifted_cover.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';

/// Track row shared by the album and playlist screens. Tap offers another
/// download when quality variants are enabled, otherwise it plays the local
/// copy when one exists and falls back to [onDownload]. Long-press opens the
/// track options sheet. Callers supply [leading] (track number, cover art,
/// ...) and choose whether the artist name links to the artist screen.
class TrackListTile extends ConsumerWidget {
  final Track track;
  final ProviderListenable<bool> history;
  final void Function({bool forceQualityPicker}) onDownload;
  final Widget leading;
  final bool clickableArtist;
  final bool showQualityBadges;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback? onToggleSelection;

  /// A long press, which selects the row; called in selection mode too.
  final VoidCallback? onEnterSelectionMode;

  /// [leading] is cover art. See [TrackCard.leadingArtwork].
  final bool leadingArtwork;

  /// See [TrackCard.leadingWidth].
  final double? leadingWidth;

  /// The album or playlist holding [track] at [queueIndex]; a local tap plays
  /// on through it. See [playLocalIfAvailable].
  final List<Track>? queue;
  final int queueIndex;

  /// The artist of the album listing [track]. See [albumRowOmitsArtist].
  final String? albumArtist;

  const TrackListTile({
    super.key,
    required this.track,
    required this.history,
    required this.onDownload,
    required this.leading,
    this.clickableArtist = false,
    this.showQualityBadges = true,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onToggleSelection,
    this.onEnterSelectionMode,
    this.leadingArtwork = false,
    this.leadingWidth,
    this.queue,
    this.queueIndex = 0,
    this.albumArtist,
  }) : assert(!isSelectionMode || onToggleSelection != null);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final isInHistory = ref.watch(history);
    final playback = ref.watch(
      catalogTrackPlaybackUiProvider(catalogTrackKey(track)),
    );

    final isQueued = ref.watch(
      downloadQueueLookupProvider.select(
        (lookup) => lookup.byTrackId.containsKey(track.id),
      ),
    );

    final showLocalLibraryIndicator = ref.watch(
      settingsProvider.select(
        (s) => s.localLibraryEnabled && s.localLibraryShowDuplicates,
      ),
    );
    final isInLocalLibrary = showLocalLibraryIndicator
        ? ref.watch(
            localLibraryProvider.select(
              (state) => state.existsInLibrary(
                isrc: track.isrc,
                trackName: track.name,
                artistName: track.artistName,
              ),
            ),
          )
        : false;
    final hasLocalPlaybackCandidate = isInHistory || isInLocalLibrary;
    final badges = [
      ...buildQualityBadges(
        audioQuality: showQualityBadges ? track.audioQuality : null,
        audioModes: showQualityBadges ? track.audioModes : null,
        colorScheme: colorScheme,
        explicit: track.isExplicit,
      ),
      if (hasLocalPlaybackCandidate) const InLibraryBadge(),
    ];
    // A Material phone, too, names only artists other than the album's own.
    final omitArtist =
        albumRowOmitsArtist(context, track.artistName, albumArtist) ||
        (!context.isMornye &&
            !isDesktopPlatform &&
            albumArtist != null &&
            track.artistName.trim().toLowerCase() ==
                albumArtist!.trim().toLowerCase());

    return TrackCard(
      style: collectionTrackCardStyle(context),
      isSelectionMode: isSelectionMode,
      isSelected: isSelected,
      isCurrent: playback.isCurrent,
      isPlaying: playback.isPlaying,
      leadingArtwork: leadingArtwork,
      leadingWidth: leadingWidth,
      leading: leading,
      title: track.name,
      titleBadges: omitArtist ? badges : const [],
      subtitle: omitArtist
          ? null
          : TrackMetadataBadgesLine(
              primary: clickableArtist && !isSelectionMode
                  ? ClickableArtistName(
                      artistName: track.artistName,
                      artistId: track.artistId,
                      coverUrl: track.coverUrl,
                      extensionId: track.source,
                    )
                  : Text(
                      track.artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              badges: badges,
            ),
      columns: SongColumns.of(
        context,
        // An album's own rows leave its name out.
        album: albumArtist == null ? track.albumName : null,
        time: track.duration > 0 ? formatClock(track.duration) : null,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PreviewButton(track: track),
          TrackCollectionQuickActions(
            track: track,
            hasLocalPlaybackCandidate: hasLocalPlaybackCandidate,
          ),
        ],
      ),
      onTap: isSelectionMode
          ? onToggleSelection
          : () => _handleTap(
              context,
              ref,
              isQueued: isQueued,
              hasLocalPlaybackCandidate: hasLocalPlaybackCandidate,
            ),
      onLongPress:
          onEnterSelectionMode ??
          (isSelectionMode
              ? null
              : () => TrackCollectionQuickActions.showTrackOptionsSheet(
                  context,
                  ref,
                  track,
                  held: true,
                  hasLocalPlaybackCandidate: hasLocalPlaybackCandidate,
                )),
    );
  }

  void _handleTap(
    BuildContext context,
    WidgetRef ref, {
    required bool isQueued,
    required bool hasLocalPlaybackCandidate,
  }) async {
    if (isQueued) return;

    void download({bool another = false}) => LiftedCover.opening(
      context,
      () => onDownload(forceQualityPicker: another),
    );

    final settings = ref.read(settingsProvider);
    if (settings.allowQualityVariants && hasLocalPlaybackCandidate) {
      download(another: true);
      return;
    }

    final playedLocal = await playLocalIfAvailable(
      context,
      ref,
      track,
      queue: queue,
      queueIndex: queueIndex,
    );
    if (playedLocal) {
      return;
    }

    download();
  }

  /// What a tap on the row does, for the desktop song table: offers another
  /// quality, plays the local copy, or downloads [track].
  static Future<void> activate(
    BuildContext context,
    WidgetRef ref,
    Track track, {
    required bool isInHistory,
    required void Function({bool forceQualityPicker}) onDownload,
    List<Track>? queue,
    int queueIndex = 0,
  }) async {
    if (ref.read(downloadQueueLookupProvider).byTrackId.containsKey(track.id)) {
      return;
    }
    final settings = ref.read(settingsProvider);
    final isInLocalLibrary =
        settings.localLibraryEnabled &&
        settings.localLibraryShowDuplicates &&
        ref
            .read(localLibraryProvider)
            .existsInLibrary(
              isrc: track.isrc,
              trackName: track.name,
              artistName: track.artistName,
            );
    if (settings.allowQualityVariants && (isInHistory || isInLocalLibrary)) {
      onDownload(forceQualityPicker: true);
      return;
    }
    if (await playLocalIfAvailable(
      context,
      ref,
      track,
      queue: queue,
      queueIndex: queueIndex,
    )) {
      return;
    }
    onDownload();
  }
}

/// Explicit, Dolby Atmos and In Library badges of a [TrackListTile], for the
/// title cell of the desktop song table. Quality has its own column there.
class TrackListTileBadges extends ConsumerWidget {
  const TrackListTileBadges({
    super.key,
    required this.track,
    required this.isInHistory,
  });

  final Track track;
  final bool isInHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final showLocalLibraryIndicator = ref.watch(
      settingsProvider.select(
        (s) => s.localLibraryEnabled && s.localLibraryShowDuplicates,
      ),
    );
    final isInLocalLibrary =
        showLocalLibraryIndicator &&
        ref.watch(
          localLibraryProvider.select(
            (state) => state.existsInLibrary(
              isrc: track.isrc,
              trackName: track.name,
              artistName: track.artistName,
            ),
          ),
        );
    final badges = [
      ...buildQualityBadges(
        audioQuality: null,
        audioModes: track.audioModes,
        colorScheme: colorScheme,
        explicit: track.isExplicit,
      ),
      if (isInLocalLibrary || isInHistory) const InLibraryBadge(),
    ];
    if (badges.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, badge) in badges.indexed) ...[
          if (index > 0) const SizedBox(width: 4),
          badge,
        ],
      ],
    );
  }
}
