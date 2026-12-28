import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_order.dart';
import 'package:mornye/models/settings.dart' show AppSettings;
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show collectionListInset, collectionSongsTopGap;
import 'package:mornye/widgets/collection_hero/song_columns.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/disc_separator_chip.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';

/// One lazy list for the entire album. A separate sliver per disc would
/// lay out every disc's first song even when the disc is far off screen.
Widget buildLibraryAlbumTrackList<T>(
  BuildContext context, {
  required AlbumTrackOrder<T> order,
  required String Function(T) id,
  required int? Function(T) discNumber,
  required Widget Function(BuildContext, T, int) itemBuilder,
  bool animate = true,
}) {
  final tracks = order.tracks;
  // A custom or ranked order is one run, even across disc boundaries.
  final grouped = order.discGroups.length > 1;
  int? discAt(int index) => grouped ? discNumber(tracks[index]) ?? 1 : null;
  return SliverPadding(
    padding: EdgeInsets.symmetric(
      horizontal: collectionListInset(context),
    ).copyWith(top: grouped ? 0 : collectionSongsTopGap(context)),
    sliver: SliverList.builder(
      itemCount: tracks.length,
      itemBuilder: (context, index) {
        final track = tracks[index];
        final disc = discAt(index);
        final first = index == 0 || discAt(index - 1) != disc;
        final row = TrackCardSegment(
          key: ValueKey(id(track)),
          first: first,
          last: index == tracks.length - 1 || discAt(index + 1) != disc,
          child: StaggeredListItem(
            index: index,
            animate: animate,
            child: itemBuilder(context, track, index),
          ),
        );
        if (!first || disc == null) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DiscSeparatorChip(discNumber: disc),
            row,
          ],
        );
      },
    ),
  );
}

/// Album-style track row: track number, title/subtitle, and a trailing play
/// button that's hidden once selection mode is active. The Library song tap
/// setting can swap the tap and the button (see [songRowTap]). A Mornye phone
/// or tablet given [onMore] shows a More glyph there instead, as the reference
/// phone's album rows do; the tap keeps the setting.
///
/// A thin arrangement over [TrackCard]; the container, selection tick, padding
/// and typography all come from there.
class AlbumTrackTile extends ConsumerWidget {
  const AlbumTrackTile({
    super.key,
    required this.trackNumber,
    required this.trackName,
    required this.artist,
    required this.filePath,
    this.fileName,
    this.format,
    this.durationSeconds,
    required this.isSelectionMode,
    required this.isSelected,
    required this.onToggleSelection,
    required this.onOpen,
    required this.onEnterSelectionMode,
    required this.onPlay,
    this.isCurrent = false,
    this.isPlaying = false,
    this.queueSwipe,
    this.albumArtist,
    this.onMore,
    this.quality,
  });

  /// The song's quality for a tablet's columns, by the label mode of the
  /// settings; see [SongColumns].
  final String? Function(String mode)? quality;

  /// The album's artist: a row with [onMore] names only other artists.
  final String? albumArtist;

  /// Opens the song's menu from its More glyph.
  final void Function(BuildContext button)? onMore;

  final int? trackNumber;
  final String trackName;

  final String artist;
  final String filePath;
  final String? fileName;
  final String? format;
  final int? durationSeconds;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onToggleSelection;
  final VoidCallback onOpen;
  final VoidCallback onEnterSelectionMode;
  final VoidCallback onPlay;

  /// The row is the player's current track. See [TrackCard.isCurrent].
  final bool isCurrent;

  /// The current track is playing: the button offers pause.
  final bool isPlaying;

  /// See [TrackCard.queueSwipe].
  final QueueSwipeActions? queueSwipe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (showFormat, time, mode) = ref.watch(
      settingsProvider.select(
        (s) => (
          s.showAlbumTrackFormat,
          s.albumTrackTime,
          s.libraryQualityLabelMode,
        ),
      ),
    );
    final wide = songColumnsWidth(context) != null;
    final length = time.label(durationSeconds);
    final onMore = context.isMornye && !isDesktopPlatform ? this.onMore : null;
    // A Material phone also names only artists other than the album's own.
    final omitArtist = onMore != null
        ? albumRowOmitsArtist(context, artist, albumArtist)
        : !context.isMornye &&
              !isDesktopPlatform &&
              albumArtist != null &&
              artist.trim().toLowerCase() == albumArtist!.trim().toLowerCase();
    final credit = albumTrackCredit(
      omitArtist ? '' : artist,
      showFormat
          ? libraryTrackFileFormat(format, filePath, fileName: fileName)
          : null,
    );
    return TrackCard(
      style: collectionTrackCardStyle(context),
      queueSwipe: queueSwipe,
      isSelectionMode: isSelectionMode,
      isSelected: isSelected,
      isCurrent: isCurrent,
      isPlaying: isPlaying,
      onTap: isSelectionMode
          ? onToggleSelection
          : songRowTap(ref, openDetails: onOpen, play: onPlay),
      onLongPress: onEnterSelectionMode,
      leadingWidth: 24,
      leading: SizedBox(
        width: 24,
        // Takes the row's supporting colour, which follows a current fill.
        child: Text(
          (trackNumber ?? 0) > 0 ? '$trackNumber' : '-',
          // Material phone numbers take even widths; Mornye keeps its own.
          style: TextStyle(
            fontWeight: FontWeight.w500,
            fontFeatures: !context.isMornye && !isDesktopPlatform
                ? const [FontFeature.tabularFigures()]
                : null,
          ),
          textAlign: TextAlign.center,
        ),
      ),
      title: trackName,
      durationLabel: wide ? null : length,
      columns: wide
          ? SongColumns.of(
              context,
              quality: mode == AppSettings.libraryQualityLabelFileFormat
                  ? null
                  : quality?.call(mode),
              time: length,
            )
          : null,
      subtitle: credit.isEmpty
          ? null
          : Text(credit, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: onMore != null
          ? AlbumRowMoreButton(onPressed: onMore)
          : SongRowButton(
              playButton: AlbumTrackPlayButton(
                isPlaying: isPlaying,
                onPlay: onPlay,
              ),
              onOpenDetails: onOpen,
            ),
    );
  }
}

/// The plain More glyph at the end of a Mornye song row. [onPressed] gets the
/// button's own context, which [showAlbumRowMenu] opens under.
class AlbumRowMoreButton extends StatelessWidget {
  const AlbumRowMoreButton({super.key, required this.onPressed});

  final void Function(BuildContext button) onPressed;

  @override
  Widget build(BuildContext context) => AppIconButton(
    tooltip: MaterialLocalizations.of(context).showMenuTooltip,
    icon: Icon(
      CupertinoIcons.ellipsis,
      size: 18,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    onPressed: () => onPressed(context),
  );
}

/// Opens a row's More menu under [button]: [groups] with Play, or Pause
/// while the row plays, first.
void showAlbumRowMenu(
  BuildContext button, {
  required bool isPlaying,
  required VoidCallback onPlay,
  required List<List<ContextMenuAction>> groups,
  MenuSubject? subject,
}) {
  final position = contextMenuPositionBelow(button);
  if (position == null) return;
  final play = ContextMenuAction(
    icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
    label: isPlaying ? button.l10n.actionPause : button.l10n.trackMetadataPlay,
    kind: MenuKind.play,
    onSelected: onPlay,
  );
  showContextMenu(
    button,
    position: position,
    origin: contextMenuOriginOf(button),
    subject: subject,
    groups: [
      [play, if (groups.isNotEmpty) ...groups.first],
      ...groups.skip(1),
    ],
  );
}

/// The play or pause button at the end of an album track row.
class AlbumTrackPlayButton extends StatelessWidget {
  const AlbumTrackPlayButton({
    super.key,
    required this.isPlaying,
    required this.onPlay,
    this.dense = false,
  });

  final bool isPlaying;
  final VoidCallback? onPlay;

  /// A 32dp pointer target for desktop table rows.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // A television row ends in a plain icon; the Material style elsewhere
    // keeps the tonal circle.
    if (!context.isMornye &&
        !isDesktopPlatform &&
        !materialRefreshedLayout(context) &&
        !dense) {
      return AppIconButton(
        tooltip: isPlaying
            ? context.l10n.actionPause
            : context.l10n.tooltipPlay,
        onPressed: onPlay,
        icon: Icon(
          isPlaying ? Icons.pause : Icons.play_arrow,
          color: colorScheme.onSurfaceVariant,
        ),
        style: IconButton.styleFrom(
          minimumSize: Size.square(context.tokens.minTouchTarget),
        ),
      );
    }
    // Material draws a filled tonal icon button: a solid role pair rather
    // than a faded primary container. After a tablet's columns it is plain.
    final plain = context.isMornye || songColumnsWidth(context) != null;
    final glyph = Icon(
      context.isMornye
          ? (isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill)
          : (isPlaying ? Icons.pause : Icons.play_arrow),
      color: context.isMornye
          ? colorScheme.primary
          : plain
          ? colorScheme.onSurfaceVariant
          : colorScheme.onSecondaryContainer,
      size: dense ? 18 : null,
    );
    return AppIconButton(
      tooltip: isPlaying ? context.l10n.actionPause : context.l10n.tooltipPlay,
      onPressed: onPlay,
      icon: materialRefreshedLayout(context)
          ? GlyphSwap(value: isPlaying, child: symbolIconWidget(glyph))
          : glyph,
      style: IconButton.styleFrom(
        minimumSize: Size.square(dense ? 32 : context.tokens.minTouchTarget),
        padding: dense ? EdgeInsets.zero : null,
        tapTargetSize: dense ? MaterialTapTargetSize.shrinkWrap : null,
        // The glyph has its own colour: a fade of the button's theme would
        // show nothing, and build every row on each frame of it.
        animationDuration: Duration.zero,
        backgroundColor: plain
            ? Colors.transparent
            : colorScheme.secondaryContainer,
      ),
    );
  }
}
