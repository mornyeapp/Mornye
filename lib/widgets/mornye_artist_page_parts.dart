import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/screens/mornye_library_screen.dart'
    show LibraryBrowseArtwork;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_touch_ink.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/library_mix_cover.dart' show LibraryItemArtwork;
import 'package:mornye/widgets/motion/mornye_glyph_replace.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';

/// The measures of Mornye's page of one Library artist. A wide page has one
/// set beside the list of artists and one alone in the pane, and passes
/// through all between them.
@immutable
class ArtistMeasures {
  const ArtistMeasures._({
    required this.margin,
    required this.hero,
    required this.picture,
    required this.name,
    required this.play,
    required this.button,
    required this.buttonGap,
    required this.cardWidth,
    required this.cardHeight,
    required this.cardGap,
    required this.heading,
    required this.songHeight,
    required this.songCover,
    required this.songGap,
    required this.songTitle,
    required this.songDetail,
    required this.songWidth,
    required this.columnGap,
    required this.albumWidth,
    required this.albumGap,
    required this.albumCover,
  });

  /// A phone's, for a page of [size].
  factory ArtistMeasures.phone(Size size) {
    final hero = math.min(
      1.2165 * size.width,
      math.max(0.62 * size.height, 260.0),
    );
    return ArtistMeasures._(
      margin: 20,
      hero: hero,
      picture: math.max(size.width, hero),
      name: 36,
      play: 74,
      button: 50,
      buttonGap: 26,
      cardWidth: size.width - 40,
      cardHeight: 118,
      cardGap: 0,
      heading: 22,
      songHeight: 62,
      songCover: 46,
      songGap: 14,
      songTitle: 17,
      songDetail: 15,
      songWidth: size.width - 40,
      columnGap: 0,
      albumWidth: size.width < 600 ? 150 : 180,
      albumGap: 18,
      albumCover: 0,
    );
  }

  /// A page beside the list in a pane [viewport] high, or [full], alone.
  factory ArtistMeasures.wide(
    double width,
    double viewport, {
    required bool full,
  }) {
    if (isDesktopPlatform) {
      return ArtistMeasures._(
        margin: 24,
        hero: math.min(
          full ? 420.0 : 340.0,
          math.max(240.0, viewport * (full ? 0.56 : 0.46)),
        ),
        picture: math.min(full ? 650.0 : 480.0, width * 0.9),
        name: full ? 56 : 42,
        play: 56,
        button: 38,
        buttonGap: 12,
        cardWidth: 270,
        cardHeight: 156,
        cardGap: 26,
        heading: 17,
        songHeight: 52,
        songCover: 38,
        songGap: 11,
        songTitle: 13,
        songDetail: 12,
        songWidth: 220,
        columnGap: 28,
        albumWidth: 160,
        albumGap: 18,
        albumCover: math.min(full ? 208.0 : 168.0, width * 0.34),
      );
    }
    return ArtistMeasures._(
      // Alone, it shares the edges of every other page of a tablet.
      margin: full ? 34 : 24,
      hero: viewport * (full ? 0.59 : 0.54),
      picture: width * (full ? 0.59 : 0.62),
      name: full ? 54 : 44,
      play: 60,
      button: 44,
      buttonGap: 12,
      cardWidth: 272,
      cardHeight: 158,
      cardGap: 28,
      heading: 20,
      songHeight: 54,
      songCover: 40,
      songGap: 12,
      songTitle: 15,
      songDetail: 13,
      songWidth: 190,
      columnGap: 24,
      albumWidth: full ? 148 : 128,
      albumGap: 18,
      albumCover: 0,
    );
  }

  static ArtistMeasures lerp(ArtistMeasures a, ArtistMeasures b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    double at(double Function(ArtistMeasures m) of) =>
        lerpDouble(of(a), of(b), t)!;
    return ArtistMeasures._(
      margin: at((m) => m.margin),
      hero: at((m) => m.hero),
      picture: at((m) => m.picture),
      name: at((m) => m.name),
      play: at((m) => m.play),
      button: at((m) => m.button),
      buttonGap: at((m) => m.buttonGap),
      cardWidth: at((m) => m.cardWidth),
      cardHeight: at((m) => m.cardHeight),
      cardGap: at((m) => m.cardGap),
      heading: at((m) => m.heading),
      songHeight: at((m) => m.songHeight),
      songCover: at((m) => m.songCover),
      songGap: at((m) => m.songGap),
      songTitle: at((m) => m.songTitle),
      songDetail: at((m) => m.songDetail),
      songWidth: at((m) => m.songWidth),
      columnGap: at((m) => m.columnGap),
      albumWidth: at((m) => m.albumWidth),
      albumGap: at((m) => m.albumGap),
      albumCover: at((m) => m.albumCover),
    );
  }

  final double margin;

  /// The height of the picture's part of the page, and the picture's width.
  final double hero;
  final double picture;
  final double name;
  final double play;
  final double button;
  final double buttonGap;
  final double cardWidth;
  final double cardHeight;
  final double cardGap;
  final double heading;
  final double songHeight;
  final double songCover;
  final double songGap;
  final double songTitle;
  final double songDetail;

  /// The least a column of songs and an album in the grid take.
  final double songWidth;
  final double columnGap;
  final double albumWidth;
  final double albumGap;

  /// The cover beside an album's songs, on a computer.
  final double albumCover;

  /// How many of [least] wide fit into [width], [gap] apart.
  static int columnsIn(double width, double least, double gap) =>
      math.max(1, ((width + gap) / (least + gap)).floor());
}

/// Brings [child] up in its turn as the page arrives: [clock] runs from 0
/// to [seconds].
class ArtistArrival extends StatelessWidget {
  const ArtistArrival({
    super.key,
    required this.clock,
    required this.turn,
    required this.child,
  });

  static const double seconds = 1.2;

  static double _startOf(int turn) => 0.06 + 0.028 * turn;

  /// The fade alone, for a sliver.
  static Animatable<double> fade(int turn) => CurveTween(
    curve: Interval(
      _startOf(turn) / seconds,
      (_startOf(turn) + 0.3) / seconds,
      curve: Curves.easeOut,
    ),
  );

  final Animation<double> clock;
  final int turn;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rise = MornyeMotion.slow;
    final riseSeconds =
        rise.duration.inMicroseconds / Duration.microsecondsPerSecond;
    return AnimatedBuilder(
      animation: clock,
      child: child,
      builder: (context, child) {
        final since = clock.value * seconds - _startOf(turn);
        final risen = rise.curve.transform((since / riseSeconds).clamp(0, 1));
        return Opacity(
          opacity: Curves.easeOut.transform((since / 0.3).clamp(0, 1)),
          child: Transform.translate(
            offset: Offset(0, 22 * (1 - risen)),
            child: child,
          ),
        );
      },
    );
  }
}

/// A section's name, with a chevron where it opens the whole section.
class ArtistHeading extends StatelessWidget {
  const ArtistHeading(this.title, {super.key, required this.size, this.onOpen});

  final String title;
  final double size;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: size,
              height: 1.25,
              letterSpacing: -0.02 * size,
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
        ),
        if (onOpen != null) ...[
          const SizedBox(width: 4),
          Icon(
            CupertinoIcons.chevron_forward,
            size: size * 0.8,
            color: colors.onSurfaceVariant,
          ),
        ],
      ],
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: onOpen == null
          ? Semantics(header: true, child: heading)
          : Semantics(
              button: true,
              header: true,
              label: title,
              onTap: onOpen,
              excludeSemantics: true,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpen,
                  child: heading,
                ),
              ),
            ),
    );
  }
}

/// A round button on the page itself: plain fill, no glass, for it moves
/// with the content.
class ArtistDisc extends StatelessWidget {
  const ArtistDisc({
    super.key,
    required this.size,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconSize,
    this.fill,
    this.color,
  });

  final double size;
  final IconData icon;
  final double? iconSize;
  final String tooltip;
  final VoidCallback? onPressed;

  /// White 14% and white by default.
  final Color? fill;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final ground = fill ?? onSurface.withValues(alpha: 0.14);
    final change = MornyeMotion.effects;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: tooltip,
        excludeSemantics: true,
        onTap: onPressed,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.square(size),
          borderRadius: BorderRadius.circular(size / 2),
          onPressed: onPressed,
          child: AnimatedContainer(
            duration: change.duration,
            curve: change.curve,
            width: size,
            height: size,
            decoration: BoxDecoration(shape: BoxShape.circle, color: ground),
            child: Center(
              child: MornyeGlyphReplace(
                child: Icon(
                  icon,
                  key: ValueKey(icon),
                  size: iconSize ?? size * 0.48,
                  color: color ?? onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The artist's newest album, or their only one: the cover, what it is, and
/// Play.
class NewestAlbumCard extends StatelessWidget {
  const NewestAlbumCard({
    super.key,
    required this.section,
    required this.onOpen,
    required this.onPlay,
    required this.onMenu,
    this.label,
    this.wide = false,
  });

  final ArtistAlbumSection section;
  final VoidCallback onOpen;
  final VoidCallback onPlay;
  final ValueChanged<Offset> onMenu;

  /// What the card shows, over the album's name; a wide page has it as the
  /// heading.
  final String? label;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final album = section.album;
    final desktop = isDesktopPlatform;
    final coverSide = wide ? 132.0 : 96.0;
    final radius = BorderRadius.circular(
      desktop
          ? 18
          : wide
          ? 24
          : 26,
    );
    final play = ArtistDisc(
      size: desktop ? 34 : 40,
      iconSize: desktop ? 15 : 18,
      icon: CupertinoIcons.play_fill,
      tooltip: l10n.tooltipPlay,
      onPressed: onPlay,
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(
            label!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 3),
        ],
        Flexible(
          child: Text(
            album.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: desktop
                  ? 15
                  : wide
                  ? 16
                  : 18,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 1),
        Text(
          artistAlbumDetails(l10n, section),
          maxLines: wide ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: desktop
                ? 12
                : wide
                ? 13
                : 15,
            height: 1.25,
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(
        desktop
            ? 9
            : wide
            ? 14
            : 15,
      ),
      child: SizedBox.square(
        dimension: coverSide,
        child: LibraryBrowseArtwork(
          entry: album,
          cacheWidth: (coverSide * MediaQuery.devicePixelRatioOf(context))
              .round(),
        ),
      ),
    );
    return MornyeZoomSource(
      radius: radius.topLeft.x,
      child: DesktopContextMenuRegion(
        touch: true,
        onContextMenu: onMenu,
        child: Material(
          color: colors.onSurface.withValues(alpha: 0.08),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpen,
            splashColor: rowSplash(context, Colors.transparent),
            highlightColor: rowHighlight(context, Colors.transparent),
            hoverColor: Colors.transparent,
            splashFactory: desktop ? NoSplash.splashFactory : null,
            child: Padding(
              padding: EdgeInsets.all(wide ? 12 : 11),
              child: Row(
                crossAxisAlignment: wide
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  cover,
                  const SizedBox(width: 14),
                  Expanded(
                    child: wide
                        ? SizedBox(
                            height: coverSide,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 4),
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.topStart,
                                    child: text,
                                  ),
                                ),
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: play,
                                ),
                              ],
                            ),
                          )
                        : text,
                  ),
                  if (!wide) ...[
                    const SizedBox(width: 10),
                    play,
                    const SizedBox(width: 5),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "2026 · 10 songs".
String artistAlbumDetails(AppLocalizations l10n, ArtistAlbumSection section) =>
    [
      ?section.year?.toString(),
      l10n.queueTrackCount(section.items.length),
    ].join(' · ');

/// One of the artist's songs with its album. A tap plays it; on a computer a
/// double click does, or a click on its cover.
class ArtistSongRow extends ConsumerStatefulWidget {
  const ArtistSongRow({
    super.key,
    required this.song,
    required this.year,
    required this.measures,
    required this.onPlay,
    required this.onMenu,
    required this.last,
    this.bleed = 0,
  });

  final UnifiedLibraryItem song;
  final int? year;
  final ArtistMeasures measures;
  final VoidCallback onPlay;
  final void Function(BuildContext context, Offset position) onMenu;

  /// Ends its column, so no line follows it.
  final bool last;

  /// How far the light under a finger reaches past the row on either side.
  final double bleed;

  static double heightOf(BuildContext context, ArtistMeasures measures) {
    final scaler = MediaQuery.textScalerOf(context);
    return math.max(
      measures.songHeight,
      (scaler.scale(measures.songTitle) * 1.25 +
              scaler.scale(measures.songDetail) * 1.3 +
              14)
          .ceilToDouble(),
    );
  }

  @override
  ConsumerState<ArtistSongRow> createState() => _ArtistSongRowState();
}

class _ArtistSongRowState extends ConsumerState<ArtistSongRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final measures = widget.measures;
    final colors = Theme.of(context).colorScheme;
    final desktop = isDesktopPlatform;
    final playback = ref.watch(
      mediaItemPlaybackUiProvider((
        id: song.localItem?.id ?? song.historyItem?.id ?? song.id,
        path: song.filePath,
      )),
    );
    final album = song.albumName.trim();
    final detailStyle = TextStyle(
      fontSize: measures.songDetail,
      height: 1.3,
      color: colors.onSurfaceVariant,
    );
    void play() => playback.isCurrent
        ? ref
              .read(musicPlayerControllerProvider)
              .togglePlayPause(playback.isPlaying)
        : widget.onPlay();
    final cover = SizedBox.square(
      dimension: measures.songCover,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(desktop ? 5 : 7),
        child: Stack(
          fit: StackFit.expand,
          children: [
            LibraryItemArtwork(item: song, size: measures.songCover),
            if (desktop && _hovered)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.45),
                child: Icon(
                  playback.isPlaying
                      ? CupertinoIcons.pause_fill
                      : CupertinoIcons.play_fill,
                  size: 16,
                  color: Colors.white,
                ),
              ),
          ],
        ),
      ),
    );
    final dots = Builder(
      builder: (button) => IconButton(
        tooltip: MaterialLocalizations.of(context).showMenuTooltip,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          minimumSize: Size(desktop ? 30 : 40, desktop ? 30 : 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: colors.onSurface,
        ),
        icon: Icon(CupertinoIcons.ellipsis, size: desktop ? 16 : 19),
        onPressed: () => widget.onMenu(
          button,
          contextMenuPositionBelow(button) ?? Offset.zero,
        ),
      ),
    );
    final start = measures.songCover + measures.songGap;
    final row = Stack(
      children: [
        if (!widget.last)
          PositionedDirectional(
            start: start,
            end: 0,
            bottom: 0,
            height: 1 / MediaQuery.devicePixelRatioOf(context),
            child: ColoredBox(color: colors.onSurface.withValues(alpha: 0.16)),
          ),
        // The light under a finger takes the whole row, over the margin.
        Positioned(
          left: -widget.bleed,
          right: -widget.bleed,
          top: 0,
          bottom: 0,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: desktop ? () {} : play,
              onDoubleTap: desktop ? play : null,
              splashColor: rowSplash(context, Colors.transparent),
              highlightColor: rowHighlight(context, Colors.transparent),
              hoverColor: Colors.transparent,
              splashFactory: desktop ? NoSplash.splashFactory : null,
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Positioned.fill(
          child: Row(
            children: [
              if (desktop)
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(onTap: play, child: cover),
                )
              else
                IgnorePointer(child: cover),
              SizedBox(width: measures.songGap),
              Expanded(
                child: IgnorePointer(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.trackName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: measures.songTitle,
                          height: 1.25,
                          fontWeight: desktop
                              ? FontWeight.w500
                              : FontWeight.w400,
                          color: playback.isCurrent
                              ? colors.primary
                              : colors.onSurface,
                        ),
                      ),
                      // A year without room beside the album wraps out of
                      // sight, so it is never cut.
                      if (album.isNotEmpty || widget.year != null)
                        SizedBox(
                          height:
                              MediaQuery.textScalerOf(
                                context,
                              ).scale(measures.songDetail) *
                              1.3,
                          child: Wrap(
                            clipBehavior: Clip.hardEdge,
                            children: [
                              if (album.isNotEmpty)
                                Text(
                                  album,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: detailStyle,
                                ),
                              if (widget.year case final year?)
                                Text(
                                  album.isEmpty ? '$year' : ' · $year',
                                  style: detailStyle,
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!desktop || _hovered)
                Transform.translate(
                  offset: Offset(desktop ? 0 : 10, 0),
                  child: dots,
                ),
            ],
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      label: [
        song.trackName,
        if (album.isNotEmpty) album,
        ?widget.year?.toString(),
      ].join(', '),
      child: DesktopContextMenuRegion(
        touch: true,
        onContextMenu: (position) => widget.onMenu(context, position),
        child: desktop
            ? MouseRegion(
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: row,
              )
            : row,
      ),
    );
  }
}

/// The artist's first songs in columns of [rows], read from top to bottom.
class ArtistSongColumns extends StatelessWidget {
  const ArtistSongColumns({
    super.key,
    required this.songs,
    required this.rows,
    required this.columns,
    required this.width,
    required this.gap,
    required this.rowHeight,
    required this.clips,
    required this.row,
  });

  final List<UnifiedLibraryItem> songs;
  final int rows;

  /// How many columns there are, each [width] wide; [clips] cuts one off
  /// that has not all of its room yet.
  final int columns;
  final double width;
  final double gap;
  final double rowHeight;
  final bool clips;
  final Widget Function(UnifiedLibraryItem song, {required bool last}) row;

  @override
  Widget build(BuildContext context) {
    final shown = songs.take(rows * columns).toList();
    return SizedBox(
      height: math.min(rows, shown.length) * rowHeight,
      child: Stack(
        clipBehavior: clips ? Clip.hardEdge : Clip.none,
        children: [
          for (final (index, song) in shown.indexed)
            PositionedDirectional(
              key: ValueKey(song.id),
              start: (index ~/ rows) * (width + gap),
              top: (index % rows) * rowHeight,
              width: width,
              height: rowHeight,
              child: row(
                song,
                last: index % rows == rows - 1 || index == shown.length - 1,
              ),
            ),
        ],
      ),
    );
  }
}

/// One album of a grid or a shelf: its cover, its name and [detail].
class ArtistAlbumTile extends StatelessWidget {
  const ArtistAlbumTile({
    super.key,
    required this.album,
    required this.detail,
    required this.side,
    required this.onOpen,
    required this.onMenu,
  });

  final LibraryBrowseEntry album;
  final String? detail;
  final double side;
  final VoidCallback onOpen;
  final ValueChanged<Offset> onMenu;

  static double get _title => isDesktopPlatform ? 13 : 15;
  static double get _detail => isDesktopPlatform ? 12 : 14;

  /// The room its two lines take under the cover.
  static double captionOf(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return 8 +
        (scaler.scale(_title) * 1.25 + scaler.scale(_detail) * 1.3 + 2)
            .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const radius = BorderRadius.all(Radius.circular(10));
    // One decode for all the widths a cover passes on its way.
    final cacheWidth =
        ((side * MediaQuery.devicePixelRatioOf(context) + 127) ~/ 128) * 128;
    return MornyeZoomSource(
      radius: 10,
      child: DesktopContextMenuRegion(
        touch: true,
        onContextMenu: onMenu,
        child: ShelfTileInk(
          onTap: onOpen,
          borderRadius: radius,
          child: SizedBox(
            width: side,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: radius,
                  child: SizedBox.square(
                    dimension: side,
                    child: LibraryBrowseArtwork(
                      entry: album,
                      cacheWidth: cacheWidth,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  album.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _title,
                    height: 1.25,
                    color: colors.onSurface,
                  ),
                ),
                Text(
                  detail ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _detail,
                    height: 1.3,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The artist's albums in [columns]. Another order, or more room, moves each
/// cover to its new place.
class ArtistAlbumWall extends StatefulWidget {
  const ArtistAlbumWall({
    super.key,
    required this.sections,
    required this.columns,
    required this.gap,
    required this.tile,
  });

  /// More albums than this go into a plain grid that builds as it scrolls.
  static const int most = 60;
  static const double rowGap = 20;

  final List<ArtistAlbumSection> sections;
  final int columns;
  final double gap;
  final Widget Function(ArtistAlbumSection section, double side) tile;

  @override
  State<ArtistAlbumWall> createState() => _ArtistAlbumWallState();
}

class _ArtistAlbumWallState extends State<ArtistAlbumWall>
    with SingleTickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    value: 1,
  );

  /// Where each cover is now, and where it was when the last move began.
  Map<String, Rect> _now = {};
  Map<String, Rect> _from = {};

  static String _keyOf(ArtistAlbumSection section) =>
      '${section.album.source}:${section.album.key}';

  @override
  void didUpdateWidget(ArtistAlbumWall oldWidget) {
    super.didUpdateWidget(oldWidget);
    final moved =
        widget.columns != oldWidget.columns ||
        widget.sections.length != oldWidget.sections.length ||
        [
          for (final (index, section) in widget.sections.indexed)
            _keyOf(section) != _keyOf(oldWidget.sections[index]),
        ].contains(true);
    if (!moved || _now.isEmpty || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _from = _now;
    final slow = MornyeMotion.slow;
    _move
      ..value = 0
      ..animateTo(1, duration: slow.duration, curve: slow.curve);
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = ArtistAlbumTile.captionOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: _move,
        builder: (context, _) {
          final width = constraints.maxWidth;
          final columns = widget.columns;
          final side = (width - widget.gap * (columns - 1)) / columns;
          final pitch = side + caption + ArtistAlbumWall.rowGap;
          final t = _move.value;
          final places = <String, Rect>{};
          var bottom = 0.0;
          for (final (index, section) in widget.sections.indexed) {
            final key = _keyOf(section);
            final place = Rect.fromLTWH(
              (index % columns) * (side + widget.gap),
              (index ~/ columns) * pitch,
              side,
              side + caption,
            );
            final from = t < 1 ? _from[key] : null;
            final now = from == null ? place : Rect.lerp(from, place, t)!;
            places[key] = now;
            bottom = math.max(bottom, now.bottom);
          }
          _now = places;
          return SizedBox(
            height: math.max(0, bottom),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final section in widget.sections)
                  if (places[_keyOf(section)] case final place?)
                    PositionedDirectional(
                      key: ValueKey(_keyOf(section)),
                      start: place.left,
                      top: place.top,
                      width: place.width,
                      height: place.height,
                      child: widget.tile(section, place.width),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Albums side by side, such as those of others the artist appears on.
class ArtistAlbumRow extends StatelessWidget {
  const ArtistAlbumRow({
    super.key,
    required this.sections,
    required this.margin,
    required this.tile,
  });

  static double get side => isDesktopPlatform ? 160 : 150;

  final List<ArtistAlbumSection> sections;
  final double margin;
  final Widget Function(ArtistAlbumSection section, double side) tile;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: side + ArtistAlbumTile.captionOf(context),
    child: DesktopScrollArrows(
      builder: (context, controller) => ListView.separated(
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: margin),
        itemCount: sections.length,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (context, index) => tile(sections[index], side),
      ),
    ),
  );
}

/// One album on a computer: a line, the cover, and beside it the name with
/// Play and More over [songs], a sliver.
class ArtistAlbumBlock extends StatelessWidget {
  const ArtistAlbumBlock({
    super.key,
    required this.section,
    required this.margin,
    required this.cover,
    required this.songs,
    required this.onOpen,
    required this.onPlay,
    required this.onMenu,
  });

  final ArtistAlbumSection section;
  final double margin;

  /// The cover's side.
  final double cover;
  final Widget songs;
  final VoidCallback onOpen;
  final VoidCallback onPlay;
  final void Function(BuildContext button, Offset? position) onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final album = section.album;
    Widget opens(Widget child) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onOpen, child: child),
    );
    final picture = Semantics(
      button: true,
      label: l10n.a11yOpenAlbum(album.name),
      child: opens(
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: SizedBox.square(
            dimension: cover,
            child: LibraryBrowseArtwork(
              entry: album,
              cacheWidth: (208 * MediaQuery.devicePixelRatioOf(context))
                  .round(),
            ),
          ),
        ),
      ),
    );
    final heading = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                opens(
                  Text(
                    album.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  artistAlbumDetails(l10n, section),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ArtistDisc(
            size: 30,
            iconSize: 13,
            icon: CupertinoIcons.play_fill,
            color: colors.primary,
            tooltip: l10n.tooltipPlay,
            onPressed: onPlay,
          ),
          const SizedBox(width: 6),
          Builder(
            builder: (button) => ArtistDisc(
              size: 30,
              iconSize: 15,
              icon: CupertinoIcons.ellipsis,
              color: colors.primary,
              tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              onPressed: () => onMenu(button, null),
            ),
          ),
        ],
      ),
    );
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: 1,
              child: ColoredBox(
                color: colors.onSurface.withValues(alpha: 0.13),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            sliver: SliverCrossAxisGroup(
              slivers: [
                SliverConstrainedCrossAxis(
                  maxExtent: cover + 24,
                  sliver: SliverToBoxAdapter(
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: DesktopContextMenuRegion(
                        onContextMenu: (position) => onMenu(context, position),
                        child: picture,
                      ),
                    ),
                  ),
                ),
                SliverCrossAxisExpanded(
                  flex: 1,
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(child: heading),
                      songs,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
