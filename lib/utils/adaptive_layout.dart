import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/tv/tv_room.dart' show tvCanvasHeight;

/// Keeps touch-first tablets on the bottom navigation used by phones. A rail
/// is reserved for genuinely desktop-width windows; the old 600dp threshold
/// made an iPad portrait layout look like a shrunken desktop app.
const double navigationRailBreakpoint = 1440;

/// Material's expanded window class. Landscape tablets switch the Material
/// theme to a navigation rail and Mornye to compact, centered chrome; portrait
/// tablets stay below it.
const double expandedLayoutBreakpoint = 840;
const double defaultWideContentMaxWidth = 840;

bool useNavigationRailForWidth(double width) =>
    width >= navigationRailBreakpoint;

/// The Material theme follows Material's expanded window class.
bool useMaterialNavigationRailForWidth(double width) =>
    width >= expandedLayoutBreakpoint;

/// The narrowest window that holds the player's cover beside its controls.
const double playerTwoPaneMinWidth = 560;

/// Windows shorter than this cannot stack a full cover over the player's
/// controls, and have no height for a page's large title. Every phone's
/// main screen is taller; cover screens run from about 370 to 460.
const double shortWindowHeight = 480;

/// A flip phone's cover screen, or a phone's half of a split screen.
bool isShortWindow(Size size) => size.height < shortWindowHeight;

/// The most a large window's long side may exceed its short side and still
/// count as square: a foldable's inner screen is 1.04 to 1.25, while a
/// tablet held upright is 1.33 or more and keeps one column.
const double playerSquareMaxAspect = 1.3;

/// Whether the full player puts the cover beside the controls: a window
/// wider than tall with room for two panes, or a large, nearly square one,
/// as a foldable's inner screen held either way.
bool playerLandscape(Size size) =>
    (size.width > size.height && size.width >= playerTwoPaneMinWidth) ||
    (size.shortestSide >= 600 &&
        size.longestSide <= size.shortestSide * playerSquareMaxAspect);

/// Whether the full player is one short column, a small cover beside the
/// title over the controls: a flip phone's cover screen, a split screen half.
bool playerShort(Size size) => !playerLandscape(size) && isShortWindow(size);

/// Height the upright Material player's full column needs between the
/// system bars: header, two title lines, transport and footer over a strip
/// of cover. Below it the compact player takes the window.
const double materialPlayerFullMinHeight = 460;

/// [playerShort] for the Material player, which also counts the height the
/// system bars leave it, as a small phone at a large Interface size has.
bool materialPlayerShort(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (playerShort(size)) return true;
  return !playerLandscape(size) &&
      size.height - MediaQuery.viewPaddingOf(context).vertical <
          materialPlayerFullMinHeight;
}

/// The largest side of the full player's cover card. A tablet has room for a
/// larger cover than a phone, where 360 already fills the width. Divided by
/// the Interface size, so the cover stays as large on screen at any setting.
double playerCoverMaxSize(Size size, {double userScale = 1}) =>
    (size.shortestSide * userScale >= 600 ? 520 : 360) / userScale;

/// Explicit horizontal safe spacing for controls drawn in full-bleed detail
/// headers. iOS reports no left/right safe-area inset in portrait, so toolbar
/// buttons otherwise land only a few pixels from the device edge. Filled
/// expressive circles need the same breathing room on Android.
double detailHeaderEdgeInset(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS
      ? 12
      : 8;
}

/// Where a Mornye phone's bar controls stand from its edges, on every page.
const double mornyeBarEdge = 16;

/// The start inset of a round button's 48 dp target there, whose 44 pt disc
/// then stands at [mornyeBarEdge].
const double mornyeBarDiscInset = mornyeBarEdge - 2;

/// Visual scale for touch-first tablet surfaces. Large iPads have enough
/// pixels to make an unscaled phone density feel miniature, especially when
/// Simulator shrinks the whole device to fit a desktop display. Desktop
/// windows keep native density at every size, and so does [mornye], whose
/// sizes are the system's own.
double adaptiveUiScaleForSize(Size size, {bool mornye = false}) {
  if (isDesktopPlatform ||
      mornye ||
      size.shortestSide < 600 ||
      size.width >= navigationRailBreakpoint) {
    return 1;
  }
  return size.shortestSide >= 800 ? 1.2 : 1.1;
}

EdgeInsets _scaledInsets(EdgeInsets value, double divisor) => EdgeInsets.only(
  left: value.left / divisor,
  top: value.top / divisor,
  right: value.right / divisor,
  bottom: value.bottom / divisor,
);

/// The scale [AdaptiveUiScaler] applies below it: one logical pixel there
/// covers [scale] logical pixels of the window.
class AdaptiveUiScale extends InheritedWidget {
  const AdaptiveUiScale({
    super.key,
    required this.scale,
    this.userScale = 1,
    required super.child,
  });

  final double scale;

  /// The part of [scale] that is the Interface size setting.
  final double userScale;

  /// 1 outside an [AdaptiveUiScaler].
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdaptiveUiScale>()?.scale ?? 1;

  /// The Interface size setting; 1 outside an [AdaptiveUiScaler].
  static double userOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AdaptiveUiScale>()
          ?.userScale ??
      1;

  /// [position] on the window (a pointer's, or `localToGlobal` without an
  /// ancestor) in the units `MediaQuery` sizes use; reads no dependency.
  static Offset fromWindow(BuildContext context, Offset position) {
    final scale =
        context.getInheritedWidgetOfExactType<AdaptiveUiScale>()?.scale ?? 1;
    return scale == 1 ? position : position / scale;
  }

  /// [box]'s rect on the window, as a share sheet's anchor wants it:
  /// `localToGlobal` gives its corner there but not its size.
  static Rect windowRectOf(BuildContext context, RenderBox box) =>
      box.localToGlobal(Offset.zero) & box.size * of(context);

  @override
  bool updateShouldNotify(AdaptiveUiScale oldWidget) =>
      scale != oldWidget.scale || userScale != oldWidget.userScale;
}

/// Scales the complete app surface on tablets and TVs, and by the Interface
/// size setting everywhere, including controls, dialogs, navigation, spacing
/// and hit targets. The child receives the correspondingly smaller or larger
/// logical viewport so responsive layouts still reflow instead of being
/// cropped, while [FittedBox] maps that viewport back to the full screen.
class AdaptiveUiScaler extends StatefulWidget {
  const AdaptiveUiScaler({super.key, this.userScale = 1, required this.child});

  /// The Interface size setting, applied on top of the automatic scale.
  final double userScale;
  final Widget child;

  @override
  State<AdaptiveUiScaler> createState() => _AdaptiveUiScalerState();
}

class _AdaptiveUiScalerState extends State<AdaptiveUiScaler> {
  // Keeps the app's state (open pages, scroll positions) when the scale
  // starts or stops being 1, which adds or removes the layers around it.
  final _contentKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    ScaledDragProxy.trackPointers();
  }

  @override
  Widget build(BuildContext context) {
    // Check size alone before subscribing to the full MediaQueryData so the
    // default unscaled root does not rebuild on every keyboard inset frame.
    final size = MediaQuery.sizeOf(context);
    final scale =
        (isAndroidTv
            // Material's television pages are drawn for one picture height.
            ? (context.isMornye ? 1.15 : size.height / tvCanvasHeight)
            : adaptiveUiScaleForSize(size, mornye: context.isMornye)) *
        widget.userScale;
    final content = AdaptiveUiScale(
      key: _contentKey,
      scale: scale,
      userScale: widget.userScale,
      child: widget.child,
    );
    if (scale == 1) return content;

    final mediaQuery = MediaQuery.of(context);
    final scaledSize = Size(
      mediaQuery.size.width / scale,
      mediaQuery.size.height / scale,
    );
    final scaledMediaQuery = mediaQuery.copyWith(
      size: scaledSize,
      // One inner logical pixel occupies [scale] outer logical pixels.
      // Advertising the effective density keeps decoded artwork sharp.
      devicePixelRatio: mediaQuery.devicePixelRatio * scale,
      padding: _scaledInsets(mediaQuery.padding, scale),
      viewPadding: _scaledInsets(mediaQuery.viewPadding, scale),
      viewInsets: _scaledInsets(mediaQuery.viewInsets, scale),
      systemGestureInsets: _scaledInsets(mediaQuery.systemGestureInsets, scale),
    );

    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(
          size: scaledSize,
          child: MediaQuery(data: scaledMediaQuery, child: content),
        ),
      ),
    );
  }
}

/// Widest content span for a surface of [maxWidth]: lists, settings and
/// detail content stop at [contentMaxWidth], a comfortable reading width, and
/// center on wider tablet and landscape surfaces.
double adaptiveContentMaxWidth(
  double maxWidth, {
  double contentMaxWidth = defaultWideContentMaxWidth,
}) => maxWidth < contentMaxWidth ? maxWidth : contentMaxWidth;

/// Horizontal inset that centers content of [maxWidth] at
/// [adaptiveContentMaxWidth]; zero once it fits. Prefer this constraint-based
/// form when the widget may live inside an already clamped box (e.g. a bottom
/// sheet), where screen width would over-inset.
double wideInsetForWidth(
  double maxWidth, {
  double contentMaxWidth = defaultWideContentMaxWidth,
}) => maxWidth > contentMaxWidth ? (maxWidth - contentMaxWidth) / 2 : 0;

/// The column a list stands in on a page of two columns. While [active] the
/// page has already given the list its place, and [wideListInset] is zero.
class PageColumn extends InheritedWidget {
  const PageColumn({
    super.key,
    required this.active,
    this.margin = 16,
    required super.child,
  });

  final bool active;

  /// The side margin the lists here set themselves.
  final double margin;

  static bool placed(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageColumn>()?.active ?? false;

  /// Whether [context] is in a list of a collection page, in any form.
  static bool within(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageColumn>() != null;

  static double marginOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageColumn>()?.margin ?? 16;

  @override
  bool updateShouldNotify(PageColumn oldWidget) =>
      active != oldWidget.active || margin != oldWidget.margin;
}

/// Horizontal inset that centers full-width list content on a very wide
/// window; zero on phones and on most tablets, whose pages fill the screen.
/// Mornye pages run across the whole content pane and center only past
/// [desktopContentMaxWidth]. Material pages center past
/// [desktopMaterialContentMaxWidth], so long lists keep a reading width
/// instead of stretching across a wide window; a computer's
/// [WideContentPage] runs to [desktopContentMaxWidth]. In the Mornye desktop
/// Settings form, content starts at the form column's edge. The pages of a
/// Mornye tablet keep [_mornyeTabletInset] at least.
double wideListInset(BuildContext context, {double? contentMaxWidth}) {
  if (PageColumn.placed(context)) return 0;
  // Width only, so a height change does not rebuild the caller.
  final width = MediaQuery.widthOf(context);
  if (contentMaxWidth == null && MornyeSettingsForm.of(context)) {
    final inset = settingsFormColumn(width).left + SettingsFormMetrics.edge;
    return inset > 16 ? inset - 16 : 0;
  }
  final inset = wideInsetForWidth(
    width,
    contentMaxWidth:
        contentMaxWidth ??
        (context.isMornye || _onWideContentPage(context)
            ? desktopContentMaxWidth
            : desktopMaterialContentMaxWidth),
  );
  return MornyeTabletScope.maybeOf(context) == null
      ? inset
      : math.max(inset, _mornyeTabletInset);
}

/// Brings a phone's 20 pt page margin to a tablet's 34.
const _mornyeTabletInset = 14.0;

/// A page whose content sits in columns, grids or tables. On a computer its
/// Material content runs to [desktopContentMaxWidth] before centering, as
/// Mornye's does; other Material pages keep a reading width.
abstract interface class WideContentPage {}

/// Whether [context] is in a [WideContentPage] on a computer.
bool _onWideContentPage(BuildContext context) {
  if (!isDesktopPlatform) return false;
  if (context.widget is WideContentPage) return true;
  var found = false;
  context.visitAncestorElements((element) {
    found = element.widget is WideContentPage;
    return !found;
  });
  return found;
}

/// The Home tab's extra side inset. Material desktop runs Home across the
/// whole pane, as M3 panes do, with the 24dp margin of expanded and larger
/// windows (the 16dp phone edge plus 8), so its cover shelves reach the
/// edge; elsewhere Home centers with [wideListInset]. Mornye desktop adds 10
/// for the reference app's 34pt page margin.
double homeContentInset(BuildContext context) => isDesktopPlatform
    ? (context.isMornye ? wideListInset(context) + 10 : 8)
    : wideListInset(context);

/// A Mornye page's side margin: the reference phone's 20 pt on a phone or
/// tablet. A computer keeps its own 24.
double mornyePageMargin() => isDesktopPlatform ? 24 : 20;

/// The side margin of a page's fields, tools and grids: under the title's
/// edge in Mornye on a phone or tablet, 16 elsewhere.
double touchPageMargin(BuildContext context) =>
    context.isMornye && !isDesktopPlatform ? mornyePageMargin() : 16;

/// Between two covers of a Mornye phone's or tablet's grid, and between a
/// caption and the cover under it, [mornyeTileCaption] being 4 short of it.
const double mornyeTileGap = 20;

/// Between a cover and its caption in those grids.
const double mornyeTileCaptionGap = 8;

/// Both lines under a cover there: the name, then who made it in gray.
const TextStyle mornyeTileText = TextStyle(fontSize: 13, height: 1.4);

/// The room those lines take under the cover, with 4 to spare.
double mornyeTileCaption(BuildContext context) =>
    mornyeTileCaptionGap +
    2 * (MediaQuery.textScalerOf(context).scale(13) * 1.4).ceilToDouble() +
    4;

/// Where the parts of Search start, from its field to the feed's shelves.
double searchSectionEdge(BuildContext context) =>
    touchPageMargin(context) + homeContentInset(context);

const double desktopContentMaxWidth = 1600;

/// The widest a paragraph's box runs on a computer: about 80 characters of
/// body text with the box's padding.
const double desktopReadingMaxWidth = 680;

/// The M3 large window class starts at 1200dp; the extra 80dp leaves room
/// for the navigation rail, since the inset is measured on the window width.
const double desktopMaterialContentMaxWidth = 1280;

/// Discography cover geometry shared by loaded cards and loading placeholders.
double artistAlbumTileSize(BuildContext context) {
  final scale = responsiveScale(context: context, min: 0.82, max: 1.05);
  final textScale = effectiveTextScale(context);
  return 140 * scale * (1 + (textScale - 1) * 0.12);
}

/// The cover and its caption, grown with the text so a title of two lines
/// never clips.
double artistAlbumSectionHeight(BuildContext context) {
  final textTheme = Theme.of(context).textTheme;
  final caption =
      8 +
      2 * textLineHeight(context, textTheme.bodyMedium, 14) +
      2 +
      textLineHeight(context, textTheme.bodySmall, 12) +
      4;
  return artistAlbumTileSize(context) + math.max(64, caption.ceilToDouble());
}

/// One line of [style] at the person's text size, for shelves that need their
/// height up front.
double textLineHeight(
  BuildContext context,
  TextStyle? style,
  double fallback,
) =>
    MediaQuery.textScalerOf(context).scale(style?.fontSize ?? fallback) *
    (style?.height ?? 1.3);

/// Search results trade phone rows for cover grids and shelves once their
/// content is this wide (Material's expanded window class).
const double searchCoverLayoutMinWidth = 840;

/// The smallest cover of a search result grid: a wider pane adds columns
/// rather than growing covers far past it.
const double searchCoverMinExtent = 160;

const double searchCoverShelfExtent = 176;
const double searchCoverGap = 16;

/// The height of a Mornye Top Results card.
const double searchTopResultHeight = 80;

/// The height of a Recently Searched tile on a Mornye computer, as the
/// reference app sets its sideways row.
const double searchDesktopRecentHeight = 70;

/// Mornye Top Results cards across a pane [width] wide.
int searchTopResultColumns(double width) => width >= 840 ? 3 : 2;

/// Whether Search takes the Mornye computer layout: Home's shelf measures,
/// flat rows and 15 pt headings.
bool searchMornyeDesktop(BuildContext context) =>
    context.isMornye && isDesktopPlatform;

/// A flat result row on a Mornye computer, as an Up Next row measures.
const double searchDesktopRowHeight = 48;

/// The space between columns of flat result rows, as desktop row grids set.
const double searchDesktopRowGap = 26;

int searchDesktopRowColumns(double width) => width >= 840
    ? 3
    : width >= 520
    ? 2
    : 1;

/// The space between covers of a search shelf: Home's 20 pt on a Mornye
/// computer.
double searchShelfGap(BuildContext context) =>
    searchMornyeDesktop(context) ? 20 : searchCoverGap;

/// The cover side of a search shelf in a pane [paneWidth] wide. Mornye sizes
/// covers to the pane with the next one peeking: a little over
/// four albums or five artists. A Mornye computer takes Home's 204 pt
/// covers, with five artists in the room of four albums.
double searchShelfExtentFor(
  BuildContext context,
  double paneWidth, {
  required bool round,
}) {
  if (!context.isMornye) return searchCoverShelfExtent;
  if (isDesktopPlatform) return round ? 160 : 204;
  final content = paneWidth - 2 * searchCoverEdge(context);
  final perPane = round ? 5.2 : 4.17;
  return ((content + searchCoverGap) / perPane - searchCoverGap).clamp(
    searchCoverMinExtent - 20,
    280.0,
  );
}

int searchCoverGridColumns(double width) =>
    ((width + searchCoverGap) / (searchCoverMinExtent + searchCoverGap))
        .floor()
        .clamp(2, 12);

double searchCoverGridExtent(double width) {
  final columns = searchCoverGridColumns(width);
  return (width - searchCoverGap * (columns - 1)) / columns;
}

/// The title and subtitle under a search result cover, grown with the text
/// size so neither line clips.
double searchCoverTextHeight(BuildContext context) {
  final textTheme = Theme.of(context).textTheme;
  // Home's cover captions: two 12 pt lines on 15 pt, 7 pt under the cover.
  if (searchMornyeDesktop(context)) {
    return 7 + 2 * MediaQuery.textScalerOf(context).scale(15) + 4;
  }
  // The cover gap, both lines with the gap between them, and slack for
  // fonts whose line box runs past their nominal height.
  return 8 +
      textLineHeight(context, textTheme.bodyMedium, 14) +
      2 +
      textLineHeight(context, textTheme.bodySmall, 12) +
      4;
}

/// The side margin of search result grids and shelves: the section titles'
/// inset, so covers line up under them.
double searchCoverEdge(BuildContext context) =>
    (searchMornyeDesktop(context)
        ? 24
        : context.isMornye
        ? 20
        : 16) +
    homeContentInset(context);

/// Scales fixed sizes with the shortest screen side, clamped to [min]..[max].
double responsiveScale({
  required BuildContext context,
  double min = 0.82,
  double max = 1.08,
  double baseShortestSide = 390,
}) {
  final shortestSide = MediaQuery.sizeOf(context).shortestSide;
  final scale = shortestSide / baseShortestSide;
  if (scale < min) return min;
  if (scale > max) return max;
  return scale;
}

/// The system text scale clamped to 1.0..1.4 for fixed-height layouts.
double effectiveTextScale(BuildContext context) {
  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
  if (textScale < 1.0) return 1.0;
  if (textScale > 1.4) return 1.4;
  return textScale;
}
