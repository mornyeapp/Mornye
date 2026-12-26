import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/audio_quality_badges.dart'
    show ExplicitTrackTitle;
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_button.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';
import 'package:mornye/widgets/home_feed/feed_preview.dart';
import 'package:mornye/widgets/home_feed/feed_snap.dart';
import 'package:mornye/widgets/home_feed/feed_tone.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/preview_button.dart' show SongPreview;
import 'package:mornye/widgets/search_sleeves/sleeve_button.dart'
    show SleeveAction, SleeveFill;
import 'package:mornye/widgets/settings_group.dart';

const double _rowGap = 2;
const double _columnGap = 12;

/// The height of a song's row, with room for two lines of larger text.
double feedSongHeight(BuildContext context) =>
    math.max(64, MediaQuery.textScalerOf(context).scale(38) + 20);

/// Songs in columns that a finger pages through. In a chart the first one is
/// as large as its place.
class FeedSongs extends StatelessWidget {
  const FeedSongs({
    super.key,
    required this.block,
    required this.host,
    required this.edge,
  });

  final FeedBlock block;
  final FeedHost host;

  /// Space beside the page's content.
  final double edge;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final songs = block.items;
      final wide = width >= 640;
      final ranked = block.section.isRanked && songs.length > 3;
      final row = feedSongHeight(context);
      return wide
          ? _wide(context, width, songs, ranked, row)
          : _narrow(context, width, songs, ranked, row);
    },
  );

  Widget _narrow(
    BuildContext context,
    double width,
    List<ExploreItem> songs,
    bool ranked,
    double row,
  ) {
    const perColumn = 5;
    final many = songs.length > perColumn;
    // The next column shows at the edge.
    final column = width - edge * 2 - (many ? 22 : 0);
    final lead = ranked ? row * 1.8 : 0.0;
    final rows = math.min(perColumn, songs.length);
    final height = ranked
        ? lead + (rows - 1) * (row + _rowGap)
        : rows * row + (rows - 1) * _rowGap;
    final later = ranked && rows == perColumn
        ? (height - (perColumn - 1) * _rowGap) / perColumn
        : row;
    return SizedBox(
      height: height,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsetsDirectional.only(
          start: edge,
          end: math.max(0, edge - _columnGap),
        ),
        physics: FeedSnapPhysics(extent: column + _columnGap),
        itemExtent: column + _columnGap,
        itemCount: (songs.length / perColumn).ceil(),
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsetsDirectional.only(end: _columnGap),
          child: _column(
            index * perColumn,
            math.min(perColumn, songs.length - index * perColumn),
            row: index == 0 ? row : later,
            lead: index == 0 && ranked ? lead : null,
          ),
        ),
      ),
    );
  }

  Widget _wide(
    BuildContext context,
    double width,
    List<ExploreItem> songs,
    bool ranked,
    double row,
  ) {
    const perColumn = 4;
    final height = perColumn * row + (perColumn - 1) * _rowGap;
    final from = ranked ? 1 : 0;
    final columns = ((songs.length - from) / perColumn).ceil();
    final lead = ranked ? height * 1.08 : 0.0;
    final room = width - edge * 2 - (ranked ? lead + _columnGap : 0);
    final shown = math.min(columns, room >= 660 ? 2 : 1);
    final column =
        (room - _columnGap * (shown - 1) - (columns > shown ? 34 : 0)) / shown;
    final list = DesktopScrollArrows(
      pageOf: (_) => (column + _columnGap) * shown,
      builder: (context, controller) => ListView.builder(
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsetsDirectional.only(
          start: ranked ? 0 : edge,
          end: math.max(0, edge - _columnGap),
        ),
        physics: isDesktopPlatform
            ? null
            : FeedSnapPhysics(extent: column + _columnGap),
        itemExtent: column + _columnGap,
        itemCount: columns,
        itemBuilder: (context, index) {
          final start = from + index * perColumn;
          return Padding(
            padding: const EdgeInsetsDirectional.only(end: _columnGap),
            child: _column(
              start,
              math.min(perColumn, songs.length - start),
              row: row,
            ),
          );
        },
      ),
    );
    return SizedBox(
      height: height,
      child: !ranked
          ? list
          : Row(
              children: [
                SizedBox(width: edge),
                SizedBox(
                  width: lead,
                  child: FeedLeadSong(
                    host: host,
                    section: block.section,
                    song: songs.first,
                    among: songs,
                  ),
                ),
                const SizedBox(width: _columnGap),
                Expanded(
                  child: ClipRRect(
                    borderRadius: const BorderRadiusDirectional.horizontal(
                      start: Radius.circular(20),
                    ),
                    child: list,
                  ),
                ),
              ],
            ),
    );
  }

  /// [count] songs from [start], under each other. With [lead] the first of
  /// them is the number one, that tall.
  Widget _column(int start, int count, {required double row, double? lead}) {
    final songs = block.items;
    return Column(
      spacing: _rowGap,
      children: [
        for (var i = start; i < start + count; i++)
          if (i == start && lead != null)
            SizedBox(
              height: lead,
              child: FeedLeadSong(
                host: host,
                section: block.section,
                song: songs[i],
                among: songs,
                flat: true,
                joined: count > 1,
              ),
            )
          else
            SizedBox(
              height: row,
              child: FeedSongRow(
                key: ValueKey(songs[i].id),
                host: host,
                section: block.section,
                song: songs[i],
                among: songs,
                rank: block.section.isRanked ? i + 1 : null,
                first: i == start,
                last: i == start + count - 1,
              ),
            ),
      ],
    );
  }
}

/// Follows a song and gives its row or picture what it needs.
class _Followed extends ConsumerWidget {
  const _Followed({
    required this.host,
    required this.song,
    required this.among,
    required this.builder,
  });

  final FeedHost host;
  final ExploreItem song;
  final List<ExploreItem> among;
  final Widget Function(BuildContext context, FeedSong state) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = host.watchSong(context, ref, song, among);
    return DesktopContextMenuRegion(
      onContextMenu: (position) => host.menu(context, song, position: position),
      child: builder(context, state),
    );
  }
}

/// Builds with how far a song's download is, following it only while it runs.
class _Progress extends StatelessWidget {
  const _Progress({
    required this.host,
    required this.song,
    required this.state,
    required this.builder,
  });

  final FeedHost host;
  final ExploreItem song;
  final FeedSong state;
  final Widget Function(BuildContext context, double? progress) builder;

  @override
  Widget build(BuildContext context) => state.action.busy
      ? Consumer(
          builder: (context, ref, _) =>
              builder(context, host.watchProgress(ref, song)),
        )
      : builder(context, null);
}

/// A song as one row of a connected list. The row fills while the song comes
/// in.
class FeedSongRow extends StatelessWidget {
  const FeedSongRow({
    super.key,
    required this.host,
    required this.section,
    required this.song,
    required this.among,
    required this.first,
    required this.last,
    this.rank,
    this.corners,
  });

  final FeedHost host;
  final ExploreSection section;
  final ExploreItem song;
  final List<ExploreItem> among;
  final int? rank;
  final bool first;
  final bool last;

  /// For a row in several columns, in place of [first] and [last].
  final BorderRadius? corners;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _Followed(
      host: host,
      song: song,
      among: among,
      builder: (context, state) {
        final on = state.current;
        final heard = state.heard && !on;
        final preview = on ? null : state.preview;
        final lit = on
            ? scheme.onPrimaryContainer
            : heard
            ? scheme.onSecondaryContainer
            : null;
        final ink = lit ?? scheme.onSurface;
        final quiet = lit != null
            ? lit.withValues(alpha: 0.8)
            : scheme.onSurfaceVariant;
        final motion = AppMotion.surface(context);
        return LayoutBuilder(
          builder: (context, box) {
            final cover = math.min(52.0, box.maxHeight - 12);
            return ExpressivePressable.builder(
              builder: (context, onPress) => AnimatedContainer(
                duration: motion.duration,
                curve: Curves.easeOutCubic,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: on
                      ? scheme.primaryContainer
                      : heard
                      ? scheme.secondaryContainer
                      : settingsGroupColor(context),
                  borderRadius: lit != null
                      ? BorderRadius.circular(box.maxHeight / 2.4)
                      : corners ??
                            connectedRowRadius(
                              context,
                              first: first,
                              last: last,
                            ),
                ),
                child: Stack(
                  children: [
                    if (state.action.busy)
                      Positioned.fill(
                        child: _Progress(
                          host: host,
                          song: song,
                          state: state,
                          builder: (context, progress) => SleeveFill(
                            value: progress ?? 0,
                            child: ColoredBox(
                              color: scheme.primaryContainer.withValues(
                                alpha: 0.8,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onHighlightChanged: onPress,
                        onTap: state.tap ?? () => host.menu(context, song),
                        onLongPress: () => host.menu(context, song),
                        child: Row(
                          children: [
                            if (rank case final rank?)
                              SizedBox(
                                width: 46,
                                child: Center(
                                  child: on
                                      ? NowPlayingIndicator(
                                          playing: state.playing,
                                          size: 18,
                                          color: ink,
                                        )
                                      : Text(
                                          '$rank',
                                          maxLines: 1,
                                          textScaler: TextScaler.noScaling,
                                          style: theme.textTheme.titleLarge
                                              ?.copyWith(
                                                fontSize: rank > 99 ? 17 : 21,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -0.5,
                                                color: ink,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                        ),
                                ),
                              )
                            else
                              const SizedBox(width: 6),
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                FeedCover(
                                  section: section,
                                  item: song,
                                  side: cover,
                                  radius: 12,
                                ),
                                if (preview != null)
                                  FeedCoverPreview(
                                    preview: preview,
                                    heard: heard,
                                    side: cover,
                                  ),
                                if (on && rank == null)
                                  SizedBox.square(
                                    dimension: cover,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Center(
                                        child: NowPlayingIndicator(
                                          playing: state.playing,
                                          size: 20,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ExplicitTrackTitle(
                                    title: song.name,
                                    explicit: song.explicit == true,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      height: 1.25,
                                      color: ink,
                                    ),
                                  ),
                                  Text(
                                    song.artists,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      height: 1.25,
                                      color: quiet,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _RowButton(
                              host: host,
                              song: song,
                              state: state,
                              ink: quiet,
                            ),
                            const SizedBox(width: 4),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _RowButton extends StatelessWidget {
  const _RowButton({
    required this.host,
    required this.song,
    required this.state,
    required this.ink,
  });

  final FeedHost host;
  final ExploreItem song;
  final FeedSong state;
  final Color ink;

  @override
  Widget build(BuildContext context) => AppIconButton(
    tooltip: feedActionLabel(context, state.action),
    onPressed: state.press,
    icon: GlyphSwap(
      value: state.action,
      child: state.action == SleeveAction.loading
          ? SizedBox.square(
              dimension: 28,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _Progress(
                    host: host,
                    song: song,
                    state: state,
                    builder: (context, progress) => SizedBox.square(
                      dimension: 27,
                      child: CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 2.6,
                        color: ink,
                        backgroundColor: ink.withValues(alpha: 0.24),
                      ),
                    ),
                  ),
                  AppIcon(state.action.icon, size: 15, color: ink),
                ],
              ),
            )
          : AppIcon(state.action.icon, color: ink),
    ),
  );
}

/// A large song: its picture, its own button, and its place in large or, for
/// one without a place, what lets it be heard.
class FeedLeadSong extends StatelessWidget {
  const FeedLeadSong({
    super.key,
    required this.host,
    required this.section,
    required this.song,
    required this.among,
    this.place = 1,
    this.flat = false,
    this.joined = false,
    this.corners,
  });

  final FeedHost host;
  final ExploreSection section;
  final ExploreItem song;
  final List<ExploreItem> among;

  /// Null for a song outside a chart.
  final int? place;

  /// As wide as the rows under it rather than a square beside them.
  final bool flat;

  /// Rows go on under it.
  final bool joined;

  /// In place of the corners [flat] and [joined] give it.
  final BorderRadius? corners;

  /// A square this small has smaller words.
  static bool _small(Size size) => size.width < 240 || size.height < 210;

  @override
  Widget build(BuildContext context) {
    final radius =
        corners ??
        (flat
            ? connectedRowRadius(context, first: true, last: !joined)
            : BorderRadius.circular(24));
    return FeedTravel(
      section: section,
      item: song,
      corners: radius,
      child: _tile(radius),
    );
  }

  Widget _tile(BorderRadius radius) => _Followed(
    host: host,
    song: song,
    among: among,
    builder: (context, state) => FeedToneBuilder(
      item: song,
      builder: (context, tone) => LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          return ExpressivePressable.builder(
            builder: (context, onPress) => ClipRRect(
              borderRadius: radius,
              child: ColoredBox(
                color: tone.fill,
                child: Stack(
                  children: [
                    ..._picture(size, tone),
                    Positioned.fill(
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onHighlightChanged: onPress,
                          onTap: state.tap ?? () => host.menu(context, song),
                          onLongPress: () => host.menu(context, song),
                          child: Semantics(
                            label: [?place, song.name, song.artists].join(', '),
                            onTapHint: state.preview == null
                                ? null
                                : FeedPreviewMark.hint(context, state.preview!),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: _words(context, size, tone, state.preview),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      end: flat ? 10 : 14,
                      bottom: flat ? 10 : 14,
                      child: _Progress(
                        host: host,
                        song: song,
                        state: state,
                        builder: (context, progress) => FeedFlowerButton(
                          icon: state.action.icon,
                          label: feedActionLabel(context, state.action),
                          color: tone.button,
                          ink: tone.onButton,
                          size: flat
                              ? 48
                              : _small(size)
                              ? 44
                              : 54,
                          progress: progress,
                          onPressed: state.press,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  List<Widget> _picture(Size size, FeedTone tone) {
    // How much of a flat one the picture takes. A cover fills its height
    // however narrow that is.
    final wide = math.min(size.height * 1.2, size.width * 0.5);
    final side = flat
        ? math.max(wide, size.height)
        : math.max(size.width, size.height * 0.92);
    final cover = FeedArt(item: song, width: side, fill: tone.fill);
    return flat
        ? [
            PositionedDirectional(
              end: (wide - side) / 2,
              top: (size.height - side) / 2,
              child: cover,
            ),
            PositionedDirectional(
              end: wide * 0.42,
              top: 0,
              bottom: 0,
              width: (wide + side) / 2 - wide * 0.42 + 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: feedFade(
                    tone.fill,
                    begin: AlignmentDirectional.centerEnd,
                    end: AlignmentDirectional.centerStart,
                  ),
                ),
              ),
            ),
          ]
        : [
            Positioned(left: (size.width - side) / 2, top: 0, child: cover),
            // The number reads on any picture.
            if (place != null)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: feedFade(
                      tone.fill.withValues(alpha: 0.7),
                      begin: const AlignmentDirectional(0.3, -0.1),
                      end: AlignmentDirectional.topStart,
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: feedFade(
                    tone.fill,
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    from: 0.34,
                    to: 0.92,
                  ),
                ),
              ),
            ),
          ];
  }

  Widget _words(
    BuildContext context,
    Size size,
    FeedTone tone,
    SongPreview? preview,
  ) {
    final text = Theme.of(context).textTheme;
    final small = !flat && _small(size);
    final one = switch (place) {
      final place? => Text(
        '$place',
        textScaler: TextScaler.noScaling,
        style: text.displayLarge!.copyWith(
          fontSize: flat
              ? math.min(size.height > 180 ? 100 : 82, size.height * 0.7)
              : small
              ? 58
              : 92,
          height: 1,
          fontWeight: FontWeight.w800,
          letterSpacing: -3,
          color: tone.ink,
        ),
      ),
      null when preview != null => FeedPreviewMark(
        preview: preview,
        side: small ? 36 : 44,
        // On the tile's own colour, or on the picture.
        color: Color.alphaBlend(
          tone.ink.withValues(alpha: flat ? 0.14 : 0),
          tone.fill.withValues(alpha: flat ? 1 : 0.86),
        ),
        ink: tone.ink,
      ),
      null => const SizedBox.shrink(),
    };
    final lines = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          song.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.titleLarge!.copyWith(
            fontSize: small
                ? 17
                : flat
                ? 20
                : 23,
            height: 1.15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: tone.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          song.artists,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.bodyMedium!.copyWith(
            fontWeight: FontWeight.w500,
            color: tone.quiet,
          ),
        ),
      ],
    );
    // Up to where the picture is clear.
    final clear = math.max(
      66.0,
      math.min(size.height * 1.2, size.width * .5) * .74,
    );
    return flat && place != null
        ? Padding(
            padding: EdgeInsetsDirectional.only(start: 18, end: clear),
            child: Row(
              children: [
                one,
                const SizedBox(width: 14),
                Expanded(child: lines),
              ],
            ),
          )
        : Padding(
            padding: flat
                ? EdgeInsetsDirectional.fromSTEB(16, 14, clear, 15)
                : place == null
                ? EdgeInsetsDirectional.fromSTEB(14, 12, small ? 62 : 78, 14)
                : small
                ? const EdgeInsetsDirectional.fromSTEB(16, 10, 62, 14)
                : const EdgeInsetsDirectional.fromSTEB(20, 14, 78, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [one, const Spacer(), lines],
            ),
          );
  }
}

/// What a song's type is called, for people who hear the page.
String feedTypeLabel(BuildContext context, String type) => switch (type) {
  'track' => context.l10n.recentTypeSong,
  'album' => context.l10n.recentTypeAlbum,
  'playlist' => context.l10n.recentTypePlaylist,
  'artist' => context.l10n.recentTypeArtist,
  _ => type,
};
