import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/selection_shift.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/row_player.dart';
import 'package:mornye/widgets/settings_group.dart';

export 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialRefreshedLayout, materialWideLayout;

/// How a [TrackCard] paints its container.
enum TrackCardStyle {
  /// Filled card surface: the Library, the download queue, history, and the
  /// song lists of the Material style.
  filled,

  /// Transparent container: Mornye song lists and rows inside a surface
  /// that is already filled.
  flat,
}

/// The style of a song row under a collection's header (album, playlist,
/// mix): filled in the Material style at any size, where a
/// [TrackCardSegment] joins the rows as in the Library, and flat elsewhere.
TrackCardStyle collectionTrackCardStyle(BuildContext context) =>
    materialRefreshedLayout(context)
    ? TrackCardStyle.filled
    : TrackCardStyle.flat;

/// The page arrow at the end of a Material row that opens a page (artist,
/// genre, playlist, folder), quiet as in Settings.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    // Mornye draws one small, faint arrow on every list.
    final faint = context.isMornye && !isDesktopPlatform;
    return AppIcon(
      Icons.chevron_right,
      size: faint ? 18 : size,
      color: faint ? color.withValues(alpha: 0.6) : color,
    );
  }
}

/// Side of a song row's cover on a Material phone.
const double materialRowCoverSize = 52;

/// Corner radius of that cover.
const double materialRowCoverRadius = 10;

/// Corner radius of a grid tile's cover on a Material phone.
const double materialTileCoverRadius = 16;

/// Whether an album's song row leaves [artist] out: Mornye names the
/// album's own artist once, in the header, and keeps such rows to one line.
bool albumRowOmitsArtist(
  BuildContext context,
  String artist,
  String? albumArtist,
) =>
    context.isMornye &&
    albumArtist != null &&
    artist.trim().toLowerCase() == albumArtist.trim().toLowerCase();

/// Space between a Material collection header and the rows under it. Mornye's
/// plain header needs none.
double collectionRunTopGap(BuildContext context) =>
    context.isMornye ? 0 : context.tokens.gapMd;

/// Start inset of a title set above a Material run of rows: a step inside
/// the run's edge, where the Library's date and letter headers sit.
const double connectedRunTitleInset = 20;

/// End inset of a control beside such a title, which puts it in line with
/// the trailing controls of the rows.
const double connectedRunTrailingInset = 28;

/// Marks a filled [TrackCard] as one row of a run of cards, so the Material
/// theme draws the run as an expressive connected list: 2dp apart, large
/// corners at the ends of the run and small corners between rows.
class TrackCardSegment extends InheritedWidget {
  const TrackCardSegment({
    super.key,
    required this.first,
    required this.last,
    required super.child,
  });

  /// Positions row [index] of a run of [count] rows.
  const TrackCardSegment.at({
    Key? key,
    required int index,
    required int count,
    required Widget child,
  }) : this(
         key: key,
         first: index == 0,
         last: index == count - 1,
         child: child,
       );

  final bool first;
  final bool last;

  static TrackCardSegment? _of(BuildContext context) {
    if (context.isMornye) return null;
    return context.dependOnInheritedWidgetOfExactType<TrackCardSegment>();
  }

  /// Corners of the enclosing segment, or null outside a connected run.
  static BorderRadius? radiusOf(BuildContext context) {
    final segment = _of(context);
    if (segment == null) return null;
    return connectedRowRadius(
      context,
      first: segment.first,
      last: segment.last,
    );
  }

  /// Outer margin of the enclosing segment, or null outside a connected run.
  static EdgeInsets? marginOf(BuildContext context) {
    final segment = _of(context);
    if (segment == null) return null;
    final tokens = context.tokens;
    return EdgeInsets.fromLTRB(
      tokens.gapLg,
      segment.first ? tokens.gapXs : 1,
      tokens.gapLg,
      segment.last ? tokens.gapXs : 1,
    );
  }

  @override
  bool updateShouldNotify(TrackCardSegment oldWidget) =>
      first != oldWidget.first || last != oldWidget.last;
}

/// The one track row in the app.
///
/// Screens provide [leading], [subtitle], [trailing], and an optional
/// [background] layer. Download progress lives in the cover and subtitle.
class TrackCard extends StatelessWidget {
  const TrackCard({
    super.key,
    required this.leading,
    required this.title,
    this.titleBadges = const [],
    this.durationLabel,
    this.subtitle,
    this.columns,
    this.trailing,
    this.background,
    this.style = TrackCardStyle.filled,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onTap,
    this.onLongPress,
    this.onContextMenu,
    this.margin,
    this.isCurrent = false,
    this.isPlaying = false,
    this.leadingArtwork = false,
    this.leadingWidth,
    this.queueSwipe,
    this.dense = false,
    this.leadingRadius,
  });

  /// Track number, cover art, or anything else that identifies the row.
  /// `Text` without a colour takes the row's supporting colour, like
  /// [subtitle].
  final Widget leading;

  final String title;

  /// Small badges after the title, for a row without a [subtitle] to
  /// carry them.
  final List<Widget> titleBadges;

  /// Optional duration beside the title, in the row's supporting colour.
  final String? durationLabel;

  /// Secondary line. A widget rather than a string because callers mix in
  /// clickable artist names, quality badges and status text. `Text` without
  /// a colour takes the row's supporting colour: `onSurfaceVariant`, or the
  /// content colour of a filled current or selected row, so leave text
  /// uncoloured rather than reading a colour from outside the row.
  final Widget? subtitle;

  /// Fixed-width information after the text, ahead of the now-playing mark,
  /// so the columns of a list line up on every row. One `bodyMedium` line.
  final Widget? columns;

  /// Hidden while [isSelectionMode] is active, so the row cannot be acted on
  /// while the user is picking items. On a filled Material row it reads a
  /// scheme whose `primary`, `onSurface` and `onSurfaceVariant` are the
  /// fill's content colour, so build its colours inside it.
  final Widget? trailing;

  /// Painted behind the content, clipped to the card.
  final Widget? background;

  final TrackCardStyle style;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Desktop right-click, with the global pointer position. See
  /// [DesktopContextMenuRegion].
  final ValueChanged<Offset>? onContextMenu;

  /// Overrides the default outer margin. Prefer the default so track lists stay
  /// aligned with each other.
  final EdgeInsetsGeometry? margin;

  /// The row is the player's current track. The Material style fills it with
  /// `primaryContainer` of the track's artwork scheme ([PlayerArtworkTheme]),
  /// rounds its ends into a pill and shows a [NowPlayingIndicator] before
  /// [trailing]. Mornye keeps the row plain and shows the title in its
  /// accent.
  final bool isCurrent;

  /// The current track is playing, so the indicator moves.
  final bool isPlaying;

  /// [leading] is square artwork, which the Material style rounds toward a
  /// circle while the row is current.
  final bool leadingArtwork;

  /// The width of a [leading] that is not a list cover, such as a track
  /// number. The Mornye separator then starts under the title.
  final double? leadingWidth;

  /// A sideways swipe that plays the song next or adds it to the queue
  /// ([QueueSwipe]). Pass the same actions the row's menu offers, or null
  /// where the menu has none. Selection mode turns it off.
  final QueueSwipeActions? queueSwipe;

  /// Content 8dp from the top and bottom of the row instead of 12: the
  /// Library rows of a Material phone.
  final bool dense;

  /// Corners of a square [leading] artwork, which the current row rounds
  /// toward a circle. Defaults to the thumbnail radius.
  final BorderRadius? leadingRadius;

  static EdgeInsets _filledMargin(BuildContext context, AppTokens tokens) =>
      TrackCardSegment.marginOf(context) ??
      EdgeInsets.symmetric(horizontal: tokens.gapLg, vertical: tokens.gapXs);

  /// Mornye and computers keep the flat row they always had.
  static bool _classicFlat(BuildContext context) =>
      context.isMornye || isDesktopPlatform;

  /// Flat Material rows keep their content on the 16dp page margin, so the
  /// current or selected fill reaches 12dp past it on either side.
  static EdgeInsets _flatMargin(BuildContext context, AppTokens tokens) =>
      EdgeInsets.symmetric(
        horizontal: _classicFlat(context) ? tokens.gapSm : tokens.gapXs,
        vertical: 2,
      );

  static EdgeInsetsDirectional _contentPadding(
    BuildContext context,
    AppTokens tokens,
    TrackCardStyle style, {
    required bool singleLine,
    required bool dense,
  }) {
    if (style == TrackCardStyle.filled) {
      return EdgeInsetsDirectional.symmetric(
        horizontal: tokens.gapMd,
        vertical: dense ? tokens.gapSm : tokens.gapMd,
      );
    }
    final vertical = singleLine
        ? 0.0
        : dense
        ? tokens.gapSm
        : tokens.gapMd;
    return EdgeInsetsDirectional.fromSTEB(
      tokens.gapMd,
      vertical,
      _classicFlat(context) ? 6 : tokens.gapMd,
      vertical,
    );
  }

  static const _subtitleGap = SizedBox(height: 2);

  static Text _title(
    String title,
    TextTheme theme, {
    bool current = false,
    Color? color,
  }) => Text(
    title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: theme.bodyLarge?.copyWith(
      fontWeight: current ? FontWeight.w700 : FontWeight.w500,
      color: color,
    ),
  );

  /// Measures a Library row that will be discarded during layout. Keep the
  /// actual text and its available width, without mounting a card, artwork,
  /// controls or a player subscription for every skipped song. Pass the
  /// row's own [style], [dense] and [leadingSize] (default the list cover).
  static Widget measureLibraryRow({
    required String title,
    required Widget subtitle,
    TrackCardStyle style = TrackCardStyle.filled,
    bool dense = false,
    double? leadingSize,
  }) => Builder(
    builder: (context) {
      final tokens = context.tokens;
      final margin = style == TrackCardStyle.filled
          ? _filledMargin(context, tokens)
          : _flatMargin(context, tokens);
      final padding = _contentPadding(
        context,
        tokens,
        style,
        singleLine: false,
        dense: dense,
      );
      final cover = leadingSize ?? tokens.coverList;
      final button = tokens.minTouchTarget;
      final divider = context.isMornye
          ? DividerTheme.of(context).space ?? 16
          : 0.0;
      return Padding(
        // Only the sum across matters for the text width, so the
        // directional insets need not be resolved.
        padding: EdgeInsets.fromLTRB(
          margin.left + padding.start + cover + tokens.gapMd,
          margin.top + padding.top,
          margin.right + padding.end + button + tokens.gapSm,
          margin.bottom + padding.bottom + divider,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: cover > button ? cover : button,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(title, Theme.of(context).textTheme),
              _subtitleGap,
              subtitle,
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) return _buildCard(context);
    // A selected current row keeps the app's selection fill, so a
    // selection reads as one colour.
    return CurrentTrackArtworkTheme(
      current: isCurrent && !isSelected,
      child: Builder(builder: _buildCard),
    );
  }

  Widget _buildCard(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final material = !context.isMornye;
    final current = material && isCurrent;
    // A page tinted by its cover sets Mornye's accent to white, the colour
    // of every title, so the bars mark the current track there.
    final bars =
        current ||
        isCurrent && HSVColor.fromColor(colorScheme.primary).saturation < 0.1;
    final filled = style == TrackCardStyle.filled;
    final borderRadius =
        (filled ? TrackCardSegment.radiusOf(context) : null) ??
        tokens.borderRadiusCover;
    // The two styles carry their own outer margin so no call site has to
    // repeat it: flat rows sit tight inside a Mornye list and keep their
    // content on the page margin in Material, filled cards get the Material
    // list margin.
    final cardMargin =
        margin ??
        (filled
            ? _filledMargin(context, tokens)
            : _flatMargin(context, tokens));
    // A Mornye row of one line is as tall as its trailing control.
    final singleLine = !material && subtitle == null;
    final contentPadding = _contentPadding(
      context,
      tokens,
      style,
      singleLine: singleLine,
      dense: dense,
    );

    // Material selection and the current track use solid roles. A selected
    // current row keeps the selection fill and shows its state through the
    // shape, the glyph and the title weight.
    final Color cardColor;
    final Color? contentColor;
    if (isSelected) {
      cardColor = material
          ? colorScheme.secondaryContainer
          : colorScheme.primaryContainer.withValues(alpha: 0.3);
      contentColor = material ? colorScheme.onSecondaryContainer : null;
    } else if (current) {
      cardColor = colorScheme.primaryContainer;
      contentColor = colorScheme.onPrimaryContainer;
    } else if (context.isMornye) {
      cardColor = Colors.transparent;
      contentColor = null;
    } else if (style == TrackCardStyle.flat) {
      // Rest on the fill the row may take, at zero alpha, so becoming
      // current or selected only fades it in instead of passing through
      // the dark tint between transparent black and the fill.
      cardColor =
          (isSelectionMode
                  ? colorScheme.secondaryContainer
                  : colorScheme.primaryContainer)
              .withValues(alpha: 0);
      contentColor = null;
    } else {
      // The fill of every connected list, so a run of rows reads the same
      // whether it holds songs, folders, artists or settings.
      cardColor = settingsGroupColor(context);
      contentColor = null;
    }
    // Text without a colour of its own in the leading slot or the subtitle
    // takes the row's supporting colour, so it stays readable on any fill.
    final supportingStyle = TextStyle(
      color: contentColor ?? colorScheme.onSurfaceVariant,
    );
    // Trailing controls sit directly on the fill: their content roles take
    // its content colour, and a filled control inverts against it.
    final trailingTheme = contentColor == null
        ? theme
        : theme.copyWith(
            colorScheme: colorScheme.copyWith(
              primary: contentColor,
              onPrimary: cardColor,
              onSurface: contentColor,
              onSurfaceVariant: contentColor,
            ),
          );

    // The current row's shapes morph on the spatial spring; reduced motion
    // switches them in place. Non-current rows allocate no AnimationController
    // or Ticker while keeping ClipPath in place so ink ripples never remount.
    final shapeMotion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final textDirection = Directionality.of(context);
    Widget morph(
      Widget child, {
      required ShapeBorder from,
      required ShapeBorder to,
      EdgeInsets inset = EdgeInsets.zero,
    }) => _LazyShapeMorph(
      active: current,
      motion: shapeMotion,
      from: from,
      to: to,
      inset: inset,
      textDirection: textDirection,
      child: child,
    );

    final rowLeading = material && leadingArtwork
        ? morph(
            leading,
            from: RoundedRectangleBorder(
              borderRadius: leadingRadius ?? tokens.borderRadiusThumb,
            ),
            to: const CircleBorder(),
          )
        : leading;

    final titleText = _title(
      title,
      theme.textTheme,
      current: current,
      // Mornye marks the current track with its accent.
      color: isCurrent && !material ? colorScheme.primary : contentColor,
    );

    final check = isSelectionMode
        ? AnimatedSelectionCheckbox(
            selected: isSelected,
            colorScheme: colorScheme,
            size: 24,
          )
        : null;
    // Mornye rows never fill with a content colour and keep their ambient
    // theme.
    final rowEnd = trailing == null || isSelectionMode
        ? null
        : material
        ? Theme(data: trailingTheme, child: trailing!)
        : trailing!;

    final card = AppContentCard(
      elevation: 0,
      mornyeSurface: false,
      expressiveSurface: false,
      margin: cardMargin,
      color: cardColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: borderRadius),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        children: [
          if (background != null) Positioned.fill(child: background!),
          // Inside the card, so the swipe's actions join the row's node.
          if (queueSwipe != null)
            const Positioned.fill(child: QueueSwipeSemantics()),
          Container(
            padding: contentPadding,
            constraints: singleLine
                ? BoxConstraints(minHeight: tokens.minTouchTarget)
                : null,
            child: SelectionShift(
              selecting: isSelectionMode,
              width: 24 + tokens.gapMd,
              check: check,
              trailing: rowEnd,
              child: Row(
                children: [
                  if (check != null) ...[
                    Semantics(
                      checked: isSelected,
                      label: isSelected
                          ? context.l10n.a11yDeselectTrack
                          : context.l10n.a11ySelectTrack,
                      child: check,
                    ),
                    SizedBox(width: tokens.gapMd),
                  ],
                  DefaultTextStyle.merge(
                    style: supportingStyle,
                    child: rowLeading,
                  ),
                  SizedBox(width: tokens.gapMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (titleBadges.isEmpty && durationLabel == null)
                          titleText
                        else
                          Row(
                            children: [
                              Flexible(child: titleText),
                              for (final badge in titleBadges) ...[
                                const SizedBox(width: 6),
                                badge,
                              ],
                              if (durationLabel case final label?) ...[
                                SizedBox(width: tokens.gapSm),
                                Text(
                                  label,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: supportingStyle.color,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        if (subtitle != null) ...[
                          _subtitleGap,
                          DefaultTextStyle.merge(
                            style: supportingStyle,
                            child: subtitle!,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (columns case final columns?) ...[
                    SizedBox(width: tokens.gapLg),
                    DefaultTextStyle.merge(
                      style: theme.textTheme.bodyMedium?.merge(supportingStyle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: columns,
                    ),
                  ],
                  if (bars) ...[
                    SizedBox(width: tokens.gapSm),
                    NowPlayingIndicator(
                      playing: isPlaying,
                      color: material ? contentColor : colorScheme.primary,
                    ),
                    // In line with the end of the row's separator.
                    if (!material && (trailing == null || isSelectionMode))
                      SizedBox(width: tokens.gapMd - contentPadding.end),
                  ],
                  if (rowEnd != null) ...[
                    SizedBox(width: tokens.gapSm),
                    rowEnd,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
    // The swipe stays in the tree through selection mode, so the row keeps
    // its state when selection starts or ends.
    Widget swipe(Widget row) => queueSwipe == null
        ? row
        : QueueSwipe(
            actions: queueSwipe,
            enabled: !isSelectionMode,
            margin: cardMargin,
            borderRadius: borderRadius,
            child: row,
          );
    if (material) {
      final inset = cardMargin.resolve(textDirection);
      // The card keeps its connected-group corners; a clip inside the
      // margin rounds the current row's ends into a pill, ripple included.
      final row = swipe(
        DesktopContextMenuRegion(
          onContextMenu: onContextMenu,
          child: morph(
            card,
            from: RoundedRectangleBorder(borderRadius: borderRadius),
            to: const StadiumBorder(),
            inset: inset,
          ),
        ),
      );
      final holdsPlayer = RowPlayerScope.maybeOf(context);
      if (holdsPlayer == null) return row;
      return RowPlayerSlot(
        active: isCurrent && holdsPlayer,
        margin: inset,
        restColor: settingsGroupColor(context),
        restRadius: borderRadius,
        onLongPress: onLongPress,
        child: row,
      );
    }
    // A numbered list's last line closes it from the number's edge.
    final closesList =
        leadingWidth != null &&
        leadingWidth! < tokens.coverCompact &&
        (context.dependOnInheritedWidgetOfExactType<TrackCardSegment>()?.last ??
            false);
    return swipe(
      DesktopContextMenuRegion(
        onContextMenu: onContextMenu,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            card,
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: closesList
                    ? tokens.gapSm + tokens.gapMd
                    : cardMargin.resolve(TextDirection.ltr).left +
                          contentPadding.start +
                          (leadingWidth ?? tokens.coverList) +
                          tokens.gapMd,
                end: 20,
              ),
              // A light line on a dark page and a dark one on a light page.
              child: Divider(
                color: colorScheme.onSurface.withValues(alpha: 0.16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Gives the current Material row the colour scheme of the playing track's
/// artwork, like the mini player; other rows keep the app scheme. It stays
/// in the tree either way, so the row's shape morph and ripple survive the
/// switch, and it reads the player only while the row is current, so rows
/// outside a [ProviderScope] still build.
class CurrentTrackArtworkTheme extends StatefulWidget {
  const CurrentTrackArtworkTheme({
    super.key,
    required this.current,
    required this.child,
  });

  final bool current;
  final Widget child;

  @override
  State<CurrentTrackArtworkTheme> createState() =>
      _CurrentTrackArtworkThemeState();
}

class _CurrentTrackArtworkThemeState extends State<CurrentTrackArtworkTheme> {
  ProviderSubscription<String?>? _subscription;
  String? _artUri;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(CurrentTrackArtworkTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current != widget.current) _listen();
  }

  @override
  void dispose() {
    _subscription?.close();
    super.dispose();
  }

  void _listen() {
    if (!widget.current) {
      _subscription?.close();
      _subscription = null;
      _artUri = null;
      return;
    }
    if (_subscription != null) return;
    _subscription = ProviderScope.containerOf(context, listen: false).listen(
      currentMediaItemProvider.select((item) => item.value?.artUri?.toString()),
      (_, artUri) {
        if (mounted) setState(() => _artUri = artUri);
      },
    );
    _artUri = _subscription!.read();
  }

  @override
  Widget build(BuildContext context) => PlayerArtworkTheme(
    artUri: widget.current ? _artUri : null,
    animates: false,
    child: widget.child,
  );
}

/// Clips to [shape] laid out inside [inset], so a card's outer margin stays
/// outside its silhouette.
class _InsetShapeClipper extends CustomClipper<Path> {
  const _InsetShapeClipper({
    required this.from,
    required this.to,
    required this.progress,
    required this.inset,
    required this.textDirection,
  }) : super(reclip: progress);

  final ShapeBorder from;
  final ShapeBorder to;
  final Animation<double>? progress;
  final EdgeInsets inset;
  final TextDirection textDirection;

  @override
  Path getClip(Size size) {
    final t = progress?.value ?? 1.0;
    final shape = t == 1 ? to : ShapeBorder.lerp(from, to, t)!;
    return shape.getOuterPath(
      inset.deflateRect(Offset.zero & size),
      textDirection: textDirection,
    );
  }

  @override
  bool shouldReclip(_InsetShapeClipper oldClipper) =>
      progress != oldClipper.progress ||
      from != oldClipper.from ||
      to != oldClipper.to ||
      inset != oldClipper.inset ||
      textDirection != oldClipper.textDirection;
}

/// Grid counterpart of [TrackCard]: square artwork with overlays, then the
/// title and subtitle underneath.
class TrackGridCard extends StatelessWidget {
  const TrackGridCard({
    super.key,
    required this.cover,
    required this.title,
    this.subtitle,
    this.overlays = const [],
    this.onTap,
    this.onLongPress,
    this.onContextMenu,
    this.isSelected = false,
    this.semanticLabel,
    this.coverRadius,
    this.named = true,
  });

  /// The cover's corners, in place of the thumbnails' own.
  final double? coverRadius;

  /// Whether [title] and [subtitle] show under the cover.
  final bool named;

  /// Artwork, already sized to fill the square. Clipping is handled here.
  final Widget cover;

  final String title;

  /// Secondary line. A widget so cells can host a clickable artist name; plain
  /// `Text` children inherit the shared subtitle style.
  final Widget? subtitle;

  /// Progress rings, status badges and selection ticks stacked over the cover.
  final List<Widget> overlays;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Desktop right-click, with the global pointer position.
  final ValueChanged<Offset>? onContextMenu;
  final bool isSelected;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final radius = coverRadius;
    final borderRadius = radius == null
        ? tokens.borderRadiusThumb
        : BorderRadius.circular(radius);

    return DesktopContextMenuRegion(
      onContextMenu: onContextMenu,
      child: _buildCell(context, tokens, theme, colorScheme, borderRadius),
    );
  }

  Widget _buildCell(
    BuildContext context,
    AppTokens tokens,
    ThemeData theme,
    ColorScheme colorScheme,
    BorderRadius borderRadius,
  ) {
    return Semantics(
      label: semanticLabel,
      button: onTap != null,
      selected: isSelected,
      // A cell gives under the finger as Home's tiles do.
      child: PhonePressable(
        builder: (context, onPress) => InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          onHighlightChanged: onPress,
          borderRadius: borderRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(borderRadius: borderRadius, child: cover),
                    if (isSelected)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: borderRadius,
                          border: Border.all(
                            color: colorScheme.primary,
                            width: 2,
                          ),
                        ),
                      ),
                    ...overlays,
                  ],
                ),
              ),
              if (named) ...[
                SizedBox(height: tokens.gapXs + 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // Mornye's small body text is the secondary colour.
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurface,
                  ),
                ),
              ],
              if (named && subtitle != null)
                DefaultTextStyle.merge(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall!.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  child: subtitle!,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact play affordance for a track cover with a full-size touch target.
///
/// The visible circle intentionally stays smaller than its hit box so it does
/// not obscure the artwork while remaining accessible to touch users.
class TrackGridPlayButton extends StatelessWidget {
  const TrackGridPlayButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.icon = Icons.play_arrow,
    this.compact = false,
  });

  static const double visualDiameter = 36;
  static const double compactDiameter = 28;

  final String tooltip;
  final VoidCallback? onPressed;
  final IconData icon;

  /// A smaller circle, for a lesser action such as opening the details. The
  /// touch target stays the same.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;

    // The button's own overlay fills the whole hit box, beside the circle, so
    // the circle shows the state itself. Mornye has no hover fill.
    Color circleColor(Set<WidgetState> states) {
      final double layer =
          states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.focused)
          ? 0.10
          : states.contains(WidgetState.hovered) && !mornye
          ? 0.08
          : 0;
      return Color.alphaBlend(
        colorScheme.onPrimary.withValues(alpha: layer),
        colorScheme.primary,
      );
    }

    return PhonePressGive(
      enabled: onPressed != null,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        alignment: AlignmentDirectional.bottomEnd,
        style:
            IconButton.styleFrom(
              minimumSize: Size.square(tokens.minTouchTarget),
              padding: EdgeInsets.zero,
              overlayColor: Colors.transparent,
            ).copyWith(
              foregroundBuilder: (context, states, child) => Container(
                width: compact ? compactDiameter : visualDiameter,
                height: compact ? compactDiameter : visualDiameter,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: circleColor(states),
                  shape: BoxShape.circle,
                ),
                child: child,
              ),
            ),
        // Play and pause swap as the mini player's do.
        icon: GlyphSwap(
          value: icon,
          child: Icon(
            context.adaptiveIcon(icon),
            size: compact ? 16 : 18,
            color: colorScheme.onPrimary,
          ),
        ),
      ),
    );
  }
}

/// Square artwork placeholder shared by every track row and grid cell.
class TrackCoverPlaceholder extends StatelessWidget {
  const TrackCoverPlaceholder({super.key, this.size, this.borderRadius});

  /// Omit to fill the available space (grid cells).
  final double? size;

  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: borderRadius ?? tokens.borderRadiusThumb,
      ),
      child: Icon(
        context.adaptiveIcon(Icons.music_note),
        color: colorScheme.onSurfaceVariant,
        size: size == null ? null : size! * 0.45,
      ),
    );
  }
}

/// Morphs a row's clip shape between [from] and [to] without creating an
/// [AnimationController] or [Ticker] for non-current rows, while keeping
/// [ClipPath] at a stable tree slot so ink ripples never remount.
class _LazyShapeMorph extends StatefulWidget {
  const _LazyShapeMorph({
    required this.active,
    required this.motion,
    required this.from,
    required this.to,
    required this.inset,
    required this.textDirection,
    required this.child,
  });

  final bool active;
  final AppMotionSpec motion;
  final ShapeBorder from;
  final ShapeBorder to;
  final EdgeInsets inset;
  final TextDirection textDirection;
  final Widget child;

  @override
  State<_LazyShapeMorph> createState() => _LazyShapeMorphState();
}

// Each morph makes a new controller, so this provides more than one ticker.
class _LazyShapeMorphState extends State<_LazyShapeMorph>
    with TickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didUpdateWidget(_LazyShapeMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion.duration == Duration.zero) {
      _disposeController();
      return;
    }
    if (oldWidget.active == widget.active) return;
    final controller = _controller ??= AnimationController(
      vsync: this,
      value: oldWidget.active ? 1 : 0,
    )..addStatusListener(_onStatus);
    controller.animateTo(
      widget.active ? 1 : 0,
      duration: widget.motion.duration,
      curve: widget.motion.curve,
    );
  }

  void _onStatus(AnimationStatus status) {
    // animateTo completes in both directions, even when targeting zero.
    if (status != AnimationStatus.completed) return;
    _disposeController();
    if (mounted) setState(() {});
  }

  void _disposeController() {
    final controller = _controller;
    if (controller == null) return;
    _controller = null;
    controller
      ..removeStatusListener(_onStatus)
      ..dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the same ClipPath above the row and its artwork throughout the
    // move. Its clipper follows the spring without rebuilding the children.
    if (_controller == null && !widget.active) {
      return ClipPath(clipBehavior: Clip.none, child: widget.child);
    }
    return ClipPath(
      clipper: _InsetShapeClipper(
        from: widget.from,
        to: widget.to,
        progress: _controller,
        inset: widget.inset,
        textDirection: widget.textDirection,
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.child,
    );
  }
}
