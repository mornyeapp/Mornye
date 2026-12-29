import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart'
    show PipelineOwner, RenderProxySliver, RenderTransform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/album_quality.dart';
import 'package:mornye/widgets/animation_utils.dart'
    show ShimmerLoading, SkeletonBox;
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart'
    show BarDiscTarget, SidebarRootPage;
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/mornye_bar_anchor.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/mornye_glyph_replace.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/separated_wrap.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/settled_blur.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

/// Material phone header: gap between the cover and the title, and the room
/// under the actions before the list starts.
const _materialCoverGap = 16.0;
const _materialContentBottom = 12.0;
const _materialBesideGap = 24.0;

/// The height a collection header can rest at on a phone or tablet: from
/// under the status bar to the top of the floating player and bar.
double collectionHeaderRoom(BuildContext context) {
  final padding = MediaQuery.paddingOf(context);
  return MediaQuery.sizeOf(context).height - padding.top - padding.bottom;
}

/// The side of a Material collection cover: half the width, 200 to 240 dp.
double materialHeaderCoverSize(double width) =>
    (width * 0.5).clamp(200.0, 240.0);

/// The side of a Mornye phone album's centered cover, 253 pt on a 390 pt
/// screen as on the reference phone.
double mornyeCenteredCoverSize(double width) => math.min(width * 0.65, 280);

/// How far a page with that cover scrolls before its title has left.
double mornyeCenteredTitleOffset(BuildContext context) =>
    mornyeCenteredCoverSize(MediaQuery.widthOf(context)) + 62;

/// Collapsing album-detail header shared by the album, local-album, and
/// downloaded-album screens: full-bleed [background] (optionally blurred and
/// scrimmed), bottom gradient, centered square cover, title, optional
/// subtitle/meta/actions rows, and a circular back button. Content fades out
/// below 30% expansion; the [title] fades into the toolbar instead.
///
/// Colours come from a scheme derived from [paletteSource] (see [CoverPalette])
/// and are published to descendants through [HeaderPalette], so the header
/// follows both the artwork and the app's light/dark mode instead of assuming a
/// black backdrop with white text. The Material desktop header scopes the same
/// scheme to its artwork and details (see [desktopDetailHeaderSlivers]).
class AlbumDetailHeader extends StatelessWidget {
  const AlbumDetailHeader({
    super.key,
    required this.title,
    this.titlePlaceholder,
    required this.expandedHeight,
    required this.showTitleInAppBar,
    this.showTitleListenable,
    required this.background,
    this.paletteSource,
    this.previewSource,
    this.blurAndScrimBackground = true,
    this.coverBuilder,
    this.coverShadow = true,
    this.subtitle,
    this.meta,
    this.actions,
    this.appBarActions,
    this.appBarTitle,
    this.leading,
    this.backgroundColor,
    this.immersive = false,
    this.squareArtwork = true,
    this.moreMenu,
    this.desktopCompactArtworkSize,
    this.desktopDescription,
    this.awaitArtwork = true,
    this.toolbarSearch,
    this.hero,
    this.heroPicture,
    this.heroPortrait,
    this.heroFigure,
    this.columnNames = false,
  });

  /// Opens a page of songs with a large cover in the Material style (see
  /// [CollectionHero]); a phone on its side and a television keep the smaller
  /// one.
  final HeroPictureKind? hero;

  /// The wide cover's own picture, instead of [coverBuilder]'s.
  final Widget Function(BuildContext context, double side)? heroPicture;

  /// A small picture before the wide cover's subtitle, as its artist.
  final Widget? heroPortrait;

  /// See [CollectionHero.figure].
  final Widget? heroFigure;

  /// Whether a computer's table with the names of its columns follows a
  /// large cover.
  final bool columnNames;

  /// Whether this page takes its colours from [paletteSource] all over.
  bool tintsPage(BuildContext context) =>
      hero != null && materialRefreshedLayout(context);

  /// Desktop only: a compact field set in the toolbar before its buttons.
  final Widget? toolbarSearch;

  /// Whether a Material phone page gives a local cover a short head start.
  /// Off where the opener readies the artwork before the push.
  final bool awaitArtwork;

  /// Mornye on a computer: a smaller header with the cover at this side.
  final double? desktopCompactArtworkSize;

  /// Mornye on a computer: notes over the actions, as an album's.
  final Widget? desktopDescription;

  /// Desktop only: page actions behind a "More" button in the toolbar.
  final List<List<ContextMenuAction>> Function()? moreMenu;

  final String title;

  /// Keeps the title line in place when a song only supplied an album ID.
  final Widget? titlePlaceholder;

  final double expandedHeight;
  final bool showTitleInAppBar;

  /// Replaces [showTitleInAppBar] when set; see [headerToolbarTitle].
  final ValueListenable<bool>? showTitleListenable;

  /// Full-bleed background content (cover image, motion banner, placeholder).
  final Widget background;

  /// Cover URL or local path the header palette is derived from. Null keeps the
  /// app's own colour scheme.
  final String? paletteSource;

  /// Retain the opening picture's tint while its replacement loads.
  final String? previewSource;

  /// Blur the background and dim it 35%; disable for motion banners and
  /// placeholder backgrounds.
  final bool blurAndScrimBackground;

  /// Builds the centered square cover for the given side length; null hides
  /// the cover block (the header wraps it in the shared shadow + rounding).
  final Widget Function(BuildContext context, double coverSize)? coverBuilder;

  /// Whether the Material phone cover casts its shadow. A loading screen
  /// turns it off: its cover is a flat placeholder, and a picture that has
  /// not arrived would leave the shadow alone on the page as a grey blur.
  final bool coverShadow;

  /// Artist line under the title (plain text or a clickable artist widget).
  final Widget? subtitle;

  /// "•"-joined meta row under the subtitle.
  final Widget? meta;

  /// Action row (play/shuffle, download-all, ...) under the meta row.
  final Widget? actions;

  /// Extra toolbar actions (top-right).
  final List<Widget>? appBarActions;

  /// Toolbar title when it should differ from [title] (e.g. a selection
  /// count); defaults to [title].
  final String? appBarTitle;

  /// Replaces the default circular back button.
  final Widget? leading;

  final Color? backgroundColor;
  final bool immersive;

  /// Ordinary cover art stays 1:1; provider-supplied banners may fill a header.
  final bool squareArtwork;

  /// Shrinks long titles so up to three lines fit the header.
  double _titleFontSize() {
    final length = title.trim().length;
    if (length > 45) return 18;
    if (length > 30) return 21;
    return 24;
  }

  /// The Material title: the collection title role, a step smaller for long
  /// titles so up to three lines fit.
  TextStyle _materialTitleStyle(BuildContext context, Color color) {
    final base = Theme.of(context).textTheme.headlineSmall ?? const TextStyle();
    final length = title.trim().length;
    final size = length > 45
        ? 20.0
        : length > 30
        ? 22.0
        : base.fontSize ?? 26;
    return base.copyWith(
      color: color,
      fontSize: size,
      fontWeight: FontWeight.w700,
      height: size < (base.fontSize ?? 26) ? 1.25 : base.height,
    );
  }

  /// Height of the Material details under the cover, or [beside] it: title,
  /// subtitle, meta and actions with their gaps, at the system text scale.
  double _materialDetailsExtent(
    BuildContext context,
    double width, {
    bool beside = false,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: _materialTitleStyle(context, Colors.transparent),
      ),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 3,
    )..layout(maxWidth: math.max(0, width));
    final titleExtent = painter.height;
    painter.dispose();
    double line(double size, double height) => scaler.scale(size) * height;
    return (coverBuilder == null || beside ? 0 : _materialCoverGap) +
        titleExtent +
        (subtitle == null ? 0 : 4 + line(16, 1.5)) +
        (meta == null ? 0 : 6 + line(14, 1.45)) +
        (actions == null
            ? 0
            : 16 + math.max(48, line(14, 1.45) + 24).toDouble()) +
        _materialContentBottom;
  }

  @override
  Widget build(BuildContext context) {
    final hero = this.hero;
    if (hero != null && collectionHeroLayout(context)) {
      final more = moreMenu;
      return _CoverEntranceHold(
        source: awaitArtwork ? paletteSource : null,
        backdrop: false,
        child: CollectionHero(
          kind: hero,
          title: title,
          titlePlaceholder: titlePlaceholder,
          barTitle: appBarTitle == title ? null : appBarTitle,
          picture: heroPicture ?? coverBuilder ?? (_, _) => background,
          portrait: heroPortrait,
          figure: heroFigure,
          subtitle: subtitle,
          meta: meta,
          actions: actions,
          leading: leading,
          barField: toolbarSearch,
          barActions: isDesktopPlatform
              ? [
                  ...?appBarActions,
                  if (more != null) HeaderMoreButton(groups: more),
                ]
              : appBarActions,
          columnNames: columnNames,
        ),
      );
    }
    if (isDesktopPlatform ||
        (context.isMornye && (coverBuilder != null || immersive))) {
      final scheme = Theme.of(context).colorScheme;
      return HeaderPalette(
        scheme: scheme,
        child: Builder(
          builder: (context) =>
              SliverMainAxisGroup(slivers: buildSlivers(context)),
        ),
      );
    }
    return _CoverEntranceHold(
      source: coverBuilder == null || !awaitArtwork ? null : paletteSource,
      backdrop: blurAndScrimBackground,
      child: CoverPaletteBuilder(
        imageSource: paletteSource,
        previewSource: previewSource,
        // Sized by the page's own width, which a split screen makes narrower
        // than the window.
        builder: (context, headerScheme) => SliverLayoutInfoBuilder<double>(
          select: (constraints) => constraints.crossAxisExtent,
          builder: (context, width) =>
              _buildAppBar(context, headerScheme, width),
        ),
      ),
    );
  }

  /// Keep the toolbar at the collection scroll-view level so it stays pinned
  /// after the dynamically sized artwork and metadata have scrolled away.
  List<Widget> buildSlivers(BuildContext context) {
    if (hero != null && collectionHeroLayout(context)) return [this];
    if (isDesktopPlatform) return _buildDesktopSlivers(context);
    if (!context.isMornye || (coverBuilder == null && !immersive)) {
      return [this];
    }
    final scheme = Theme.of(context).colorScheme;
    final edgeInset = detailHeaderEdgeInset(context);
    final screenSize = MediaQuery.sizeOf(context);
    // On a phone the artwork spans the width, however wide the phone or
    // small its Interface size; only tablets cap it. Landscape screens are
    // short: the artwork also yields to the height so the title and actions
    // stay on the first screen.
    final artworkSize = math.min(
      screenSize.shortestSide >= 600
          ? screenSize.width.clamp(0.0, 440.0)
          : screenSize.width,
      math.max(240.0, screenSize.height * 0.55),
    );
    final details = _buildMornyeDetails(context);
    // Built once, so toolbar rebuilds keep the same glass button element.
    final back = Padding(
      padding: const EdgeInsetsDirectional.only(start: mornyeBarDiscInset),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: MornyeBarAnchor(
          child:
              leading ??
              HeaderCircleButton(
                icon: CupertinoIcons.back,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.pop(context),
              ),
        ),
      ),
    );
    // A page a tablet's sidebar opened has nothing to go back to.
    final sidebarRoot = leading == null && SidebarRootPage.of(context);
    // The title dissolves in on the effects spring, and with reduced motion
    // as well.
    final titleFade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 180), Curves.linear),
    );
    final beside = _besideCover(context);
    // The songs pass under the bar, which frosts them.
    final frosted = pagesPassUnderBars;
    Widget toolbar({
      bool collapsed = true,
      double? frost,
      bool titleLeft = false,
    }) => SliverAppBar(
      pinned: true,
      backgroundColor: collapsed && !frosted
          ? scheme.surface
          : Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      // Over the picture the icons stay light.
      systemOverlayStyle: collapsed ? statusIconsOver(scheme.surface) : null,
      flexibleSpace: frosted ? TopBarFrost(amount: frost) : null,
      title: headerToolbarTitle(
        showTitleListenable,
        showTitleInAppBar,
        (showTitle) => AnimatedOpacity(
          opacity:
              appBarTitle != null ||
                  (beside ? titleLeft : showTitle || (immersive && collapsed))
              ? 1
              : 0,
          duration: titleFade.duration,
          curve: titleFade.curve,
          child: MornyeTabletScope.besideTabs(
            context,
            Text(
              appBarTitle ?? title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
      leadingWidth: kToolbarHeight + edgeInset,
      automaticallyImplyLeading: false,
      leading: sidebarRoot ? null : back,
      actionsPadding: EdgeInsetsDirectional.only(
        // Without a way back at its start, the bar ends with the songs.
        end: sidebarRoot
            ? mornyePageMargin() + wideListInset(context)
            : mornyeBarEdge,
      ),
      actions: appBarActions,
      centerTitle: MornyeTabletScope.underTabsOf(context) ? false : null,
    );
    if (beside) {
      return [
        // The title stands at the top of its header, so it leaves long
        // before the cover beside it.
        SliverLayoutInfoBuilder<bool>(
          select: (constraints) => constraints.scrollOffset >= 48,
          builder: (context, left) => toolbar(titleLeft: left),
        ),
        SliverToBoxAdapter(child: details),
      ];
    }
    if (immersive) {
      final detailsTop = (artworkSize - 20).clamp(0.0, double.infinity);
      final artwork = Stack(
        fit: StackFit.expand,
        children: [
          background,
          // Taps reach the artwork, which may open the cover viewer.
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.48, 1],
                  colors: [
                    Colors.black.withValues(alpha: 0.12),
                    scheme.surface.withValues(alpha: 0),
                    scheme.surface,
                  ],
                ),
              ),
            ),
          ),
        ],
      );
      return [
        // The toolbar paints above the header without reserving a second
        // status-bar inset. Metadata still has its natural, scrollable height.
        Builder(
          builder: (context) {
            final toolbarHeight =
                kToolbarHeight + MediaQuery.paddingOf(context).top;
            final collapseOffset = detailsTop - toolbarHeight;
            return SliverLayoutInfoBuilder(
              select: (constraints) => (
                constraints.scrollOffset >= collapseOffset,
                ((constraints.scrollOffset - collapseOffset) / TopBarFrost.ramp)
                    .clamp(0.0, 1.0),
              ),
              builder: (context, scrolled) {
                final (collapsed, frost) = scrolled;
                return _AlbumOverlayToolbar(
                  child: toolbar(collapsed: collapsed, frost: frost),
                );
              },
            );
          },
        ),
        SliverToBoxAdapter(
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              Positioned.fill(
                child: squareArtwork
                    ? Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox.square(
                          dimension: artworkSize,
                          child: _AlbumStretchArtwork(child: artwork),
                        ),
                      )
                    : _AlbumStretchArtwork(child: artwork),
              ),
              Column(
                children: [
                  SizedBox(height: detailsTop),
                  details,
                ],
              ),
            ],
          ),
        ),
      ];
    }
    return [
      Builder(builder: (_) => toolbar()),
      SliverToBoxAdapter(child: details),
    ];
  }

  List<Widget> _buildDesktopSlivers(BuildContext context) =>
      desktopDetailHeaderSlivers(
        context,
        title: title,
        titlePlaceholder: titlePlaceholder,
        artwork: (context, size) =>
            coverBuilder?.call(context, size) ?? background,
        paletteSource: paletteSource,
        subtitle: subtitle,
        meta: meta,
        description: desktopDescription,
        actions: actions,
        appBarActions: appBarActions,
        moreMenu: moreMenu,
        appBarTitle: appBarTitle,
        leading: leading,
        backgroundColor: backgroundColor,
        compactArtworkSize: desktopCompactArtworkSize,
        toolbarSearch: toolbarSearch,
      );

  // A centered cover's details sit as tight as the platform's and close with
  // a line over the first song.
  Widget _buildMornyeDetails(BuildContext context) {
    if (_besideCover(context)) return _buildMornyeBeside(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        immersive ? 0 : 12,
        20,
        immersive ? 28 : 0,
      ),
      child: Column(
        children: [
          if (!immersive)
            _mornyeCover(mornyeCenteredCoverSize(MediaQuery.widthOf(context))),
          if (!immersive) const SizedBox(height: 20),
          titlePlaceholder ??
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
          if (subtitle != null) ...[
            SizedBox(height: immersive ? 5 : 1),
            subtitle!,
          ],
          if (meta != null) ...[
            if (immersive) const SizedBox(height: 5),
            meta!,
          ],
          if (actions != null) ...[
            SizedBox(height: immersive ? 16 : 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: actions!,
            ),
          ],
          if (!immersive) ...[
            const SizedBox(height: 23),
            _mornyeDetailsEnd(context),
          ],
        ],
      ),
    );
  }

  /// Whether a tablet sets the details beside the cover. A moving or tall
  /// picture keeps the page's whole width.
  bool _besideCover(BuildContext context) =>
      (!immersive || squareArtwork) && HeaderBeside.fits(context);

  /// A tablet's details beside the cover, from its leading edge, with the
  /// buttons on its bottom edge.
  Widget _buildMornyeBeside(BuildContext context) {
    final side = HeaderBeside.coverSize(context);
    final margin = mornyePageMargin() + wideListInset(context);
    return HeaderBeside(
      child: Padding(
        padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _mornyeCover(side),
                const SizedBox(width: 28),
                Expanded(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: side),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              titlePlaceholder ??
                                  Text(
                                    title,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineMedium
                                        ?.copyWith(
                                          fontSize: 28,
                                          height: 1.15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                              if (subtitle != null) ...[
                                const SizedBox(height: 4),
                                subtitle!,
                              ],
                              if (meta != null) ...[
                                const SizedBox(height: 6),
                                meta!,
                              ],
                            ],
                          ),
                        ),
                        if (actions != null)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: actions!,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            _mornyeDetailsEnd(context),
          ],
        ),
      ),
    );
  }

  Widget _mornyeDetailsEnd(BuildContext context) => Divider(
    height: 1,
    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.16),
  );

  Widget _mornyeCover(double side) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: side),
    child: AspectRatio(
      aspectRatio: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LayoutBuilder(
            builder: (context, constraints) =>
                coverBuilder?.call(context, constraints.maxWidth) ?? background,
          ),
        ),
      ),
    ),
  );

  Widget _buildAppBar(
    BuildContext context,
    ColorScheme headerScheme,
    double width,
  ) {
    final tokens = context.tokens;
    final material = !context.isMornye;
    final plainArtworkHeader = context.isMornye && coverBuilder != null;
    // Material: the backdrop fades into the page, and the list starts on it
    // with no raised band.
    final contentBottom = material ? _materialContentBottom : 40.0;
    final pageColor = Theme.of(context).colorScheme.surface;
    // iOS does not add horizontal safe-area padding in portrait. Give toolbar
    // controls and header content an explicit inset so circular actions do not
    // sit against the glass edge on either iPhone or iPad. Android uses a
    // smaller inset for the same reason.
    final iosEdgeInset = detailHeaderEdgeInset(context);
    // A Material header is as tall as its content: a cover of at least 200 dp
    // and the details, so the first songs show under it. Like
    // [expandedHeight], it leaves out the status bar, which the bar adds.
    final height = MediaQuery.heightOf(context);
    final refreshed = materialRefreshedLayout(context);
    // A page wider than tall sets the details beside a cover bound by the
    // height, so its first songs still show.
    final beside =
        refreshed && coverBuilder != null && width > height && width >= 560;
    final contentWidth = width - 2 * (20 + iosEdgeInset);
    final materialCover = coverBuilder == null
        ? 0.0
        : beside
        ? math.min(
            materialHeaderCoverSize(width),
            math.max(120.0, height * 0.4),
          )
        : materialHeaderCoverSize(width);
    final materialDetails = material
        ? _materialDetailsExtent(
            context,
            beside
                ? contentWidth - materialCover - _materialBesideGap
                : contentWidth,
            beside: beside,
          )
        : 0.0;
    // A backdrop shown whole, as a moving cover is, keeps the full height.
    final wholeBackdrop = coverBuilder == null && !squareArtwork;
    double fit(double cover) => beside
        ? kToolbarHeight +
              math.max(cover + _materialContentBottom, materialDetails)
        : kToolbarHeight + cover + materialDetails;
    var headerHeight = material && !wholeBackdrop
        ? math.min(expandedHeight, fit(materialCover).ceilToDouble())
        : expandedHeight;
    // The header rests above the floating player and bar, its cover giving
    // way first.
    if (refreshed && !wholeBackdrop && coverBuilder != null) {
      headerHeight = math.min(
        headerHeight,
        math
            .max(
              fit(math.min(materialCover, 96)),
              collectionHeaderRoom(context),
            )
            .ceilToDouble(),
      );
    }
    // Scrim and gradient are drawn from the palette surface instead of black,
    // so a light theme gets a light header with dark text and a dark theme
    // keeps the familiar dark treatment, both tinted by the artwork.
    final scrimColor = headerScheme.surface;
    final onHeader = headerScheme.onSurface;
    final expressive = materialExpressiveEnabled(context);
    final fallbackMotion = AppMotionSpec(tokens.motionFast, Curves.linear);
    final titleSlide = AppMotion.spatial(context, fallbackMotion);
    final titleFade = AppMotion.effects(context, fallbackMotion);
    Widget toolbarTitle(bool showTitle) {
      final fading = AnimatedOpacity(
        duration: titleFade.duration,
        curve: titleFade.curve,
        opacity: showTitle ? 1.0 : 0.0,
        child: Text(
          appBarTitle ?? title,
          style: material
              ? Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(color: onHeader)
              : TextStyle(
                  color: onHeader,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
      if (!expressive) return fading;
      return AnimatedSlide(
        duration: titleSlide.duration,
        curve: titleSlide.curve,
        offset: showTitle ? Offset.zero : const Offset(0, 0.6),
        child: fading,
      );
    }

    // The list passes under a refreshed Material bar, which frosts it.
    final seeThrough = material && refreshed;
    // The artwork and details fit the pane, independently of the current
    // scroll offset. Only their fade and scale follow the collapsing bar.
    final toolbarBottom = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final detailsHeight =
        contentBottom +
        20 +
        58 +
        (subtitle == null ? 0 : 28) +
        (meta == null ? 0 : 34) +
        (actions == null ? 0 : 64);
    final coverSize = material
        ? math.min(
            materialCover,
            math.max(
              96.0,
              headerHeight -
                  kToolbarHeight -
                  (beside ? _materialContentBottom : materialDetails),
            ),
          )
        : math.min(
            (width * 0.5).clamp(150.0, 210.0),
            math.max(96.0, expandedHeight - toolbarBottom - detailsHeight),
          );
    final content = _AlbumHeaderBody(
      beside: beside,
      coverBuilder: coverBuilder,
      coverSize: coverSize,
      coverShadow: coverShadow,
      plainArtworkHeader: plainArtworkHeader,
      shadowColor: headerScheme.shadow,
      title: title,
      titlePlaceholder: titlePlaceholder,
      titleColor: onHeader,
      titleFontSize: _titleFontSize(),
      materialTitleStyle: material
          ? _materialTitleStyle(context, onHeader)
          : null,
      subtitle: subtitle,
      meta: meta,
      actions: actions,
    );
    // Retain the live artwork and text while the scale changes each frame.
    final scaledContent = expressive
        ? RepaintBoundary(child: content)
        : content;

    Widget collapsingContent(BuildContext context) {
      final settings = context
          .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>()!;
      final collapseRatio =
          (settings.currentExtent - kToolbarHeight) /
          (headerHeight - kToolbarHeight);
      if (!expressive) {
        return AnimatedOpacity(
          duration: titleFade.duration,
          curve: titleFade.curve,
          opacity: collapseRatio > 0.3 ? 1.0 : 0.0,
          child: content,
        );
      }
      final progress = Curves.easeOut.transform(
        ((collapseRatio - 0.3) / 0.5).clamp(0.0, 1.0),
      );
      return IgnorePointer(
        ignoring: progress == 0,
        child: Opacity(
          opacity: progress,
          child: Transform.scale(
            scale: 0.9 + 0.1 * progress,
            alignment: Alignment.bottomCenter,
            // Scale as a picture to avoid rasterizing glyphs at each size.
            filterQuality: progress > 0 && progress < 1
                ? FilterQuality.low
                : null,
            child: scaledContent,
          ),
        ),
      );
    }

    // The bar's own fade takes the backdrop away as it docks, so the
    // list shows under the bar.
    final space = FlexibleSpaceBar(
      collapseMode: CollapseMode.pin,
      background: Stack(
        fit: StackFit.expand,
        children: [
          if (plainArtworkHeader)
            ColoredBox(color: headerScheme.surface)
          else if (blurAndScrimBackground)
            SettledBlur(sigma: 32, child: background)
          else if (coverBuilder != null)
            // Not the placeholder, whose icon would show past the cover;
            // a refreshed bar's circles need a tone below their own.
            ColoredBox(
              color: seeThrough
                  ? headerScheme.surfaceContainer
                  : headerScheme.surfaceContainerHighest,
            )
          else
            background,
          if (!plainArtworkHeader && blurAndScrimBackground)
            ColoredBox(color: scrimColor.withValues(alpha: 0.4)),
          if (!plainArtworkHeader)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: headerHeight * 0.65,
              child: DecoratedBox(
                key: const ValueKey('header-bottom-fade'),
                // Material ends on the page colour, so the list under
                // the header starts with no visible edge.
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: material ? const [0, 0.55, 1] : null,
                    colors: [
                      scrimColor.withValues(alpha: 0),
                      if (material)
                        Color.lerp(
                          scrimColor,
                          pageColor,
                          0.5,
                        )!.withValues(alpha: 0.7),
                      material ? pageColor : scrimColor.withValues(alpha: 0.92),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            left: 20 + iosEdgeInset,
            right: 20 + iosEdgeInset,
            bottom: contentBottom,
            child: Builder(builder: collapsingContent),
          ),
        ],
      ),
      stretchModes: const [StretchMode.zoomBackground],
    );
    final flexibleSpace = seeThrough
        ? FrostedBarSpace(color: backgroundColor ?? pageColor, child: space)
        : space;
    Widget appBar({bool docked = false}) => SliverAppBar(
      expandedHeight: headerHeight,
      pinned: true,
      stretch: true,
      // Material: the page colour, so no tinted hairline shows where the
      // faded backdrop meets the list.
      backgroundColor: seeThrough
          ? Colors.transparent
          : backgroundColor ?? (material ? pageColor : headerScheme.surface),
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: seeThrough ? 0 : null,
      title: headerToolbarTitle(
        showTitleListenable,
        showTitleInAppBar,
        (showTitle) => toolbarTitle(showTitle || docked),
      ),
      // A refreshed bar's word starts after its back button, as on every
      // other bar, and gives way to the actions before reaching them.
      centerTitle: seeThrough ? false : null,
      titleSpacing: seeThrough ? 0 : null,
      flexibleSpace: flexibleSpace,
      leadingWidth: kToolbarHeight + iosEdgeInset,
      // A refreshed bar's back button, its actions and a page's own control
      // are one family of tonal circles in the header's colours.
      leading: seeThrough && leading == null
          ? BarBackButton(
              scheme: headerScheme,
              onPressed: () => Navigator.pop(context),
              leavesPage: true,
            )
          : Padding(
              padding: EdgeInsetsDirectional.only(start: iosEdgeInset),
              child: seeThrough
                  ? barLeadingCircle(
                      AppIconButtonTone(
                        style: barControlStyle(headerScheme),
                        child: leading!,
                      ),
                    )
                  : leading ??
                        // Centered so the tight leading slot cannot stretch
                        // the circle.
                        Center(
                          child: material
                              // The same round fill as Share and More.
                              ? HeaderCircleButton(
                                  icon: Icons.arrow_back,
                                  tooltip: MaterialLocalizations.of(
                                    context,
                                  ).backButtonTooltip,
                                  onPressed: () => Navigator.pop(context),
                                )
                              : AppIconButton.filledTonal(
                                  tooltip: MaterialLocalizations.of(
                                    context,
                                  ).backButtonTooltip,
                                  icon: const AppIcon(Icons.chevron_left),
                                  style: IconButton.styleFrom(
                                    minimumSize: Size.square(
                                      tokens.minTouchTarget,
                                    ),
                                    backgroundColor: headerScheme
                                        .surfaceContainerHigh
                                        .withValues(alpha: 0.75),
                                    foregroundColor:
                                        headerScheme.onSurfaceVariant,
                                  ),
                                  onPressed: () => Navigator.pop(context),
                                ),
                        ),
            ),
      actionsPadding: EdgeInsetsDirectional.only(end: iosEdgeInset),
      actions: seeThrough
          ? barActions(context, appBarActions, scheme: headerScheme)
          : appBarActions,
    );
    if (!material) return appBar();
    // A header fitted to its content docks before the page's own reveal
    // offset, so the title also follows the header's docking.
    final dockOffset = headerHeight - kToolbarHeight - 20;
    return SliverLayoutInfoBuilder<bool>(
      select: (constraints) => constraints.scrollOffset > dockOffset,
      builder: (context, docked) => appBar(docked: docked),
    );
  }
}

/// Join any local cover work begun under the finger. A cache hit gives the
/// header its picture and colours together. A collection on a lower tier
/// leaves fresh colours to the page after its entrance. A cold file gets at most
/// [detailCoverHeadStart] to avoid stalling the whole entrance.
class _CoverEntranceHold extends StatefulWidget {
  const _CoverEntranceHold({
    required this.source,
    required this.backdrop,
    required this.child,
  });

  final String? source;
  final bool backdrop;
  final Widget child;

  @override
  State<_CoverEntranceHold> createState() => _CoverEntranceHoldState();
}

class _CoverEntranceHoldState extends State<_CoverEntranceHold> {
  bool _checked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) return;
    _checked = true;
    final source = widget.source;
    if (source == null || !materialRefreshedLayout(context)) return;
    if (isHttpCoverUrl(source) || coverFilePath(source) == null) return;
    final Object? route = ModalRoute.of(context);
    if (route is! SteadyStartRoute) return;
    final brightness = Theme.of(context).brightness;
    final images = [
      coverImageProvider(
        source,
        cacheWidth: detailHeaderCoverCacheWidth(context),
      ),
      if (widget.backdrop)
        coverImageProvider(
          source,
          cacheWidth: metadataBackdropCacheExtent(context),
        ),
    ];
    route.holdStart(
      Future.wait<void>([
        if ((widget.child is! CollectionHero ||
                MaterialMotionScope.of(
                  context,
                ).atLeast(MaterialMotionTier.high)) &&
            CoverPalette.peek(source, brightness, neutralGrayscale: true) ==
                null)
          CoverPalette.resolve(source, brightness, neutralGrayscale: true),
        for (final image in images)
          if (image != null) precacheImage(image, context, onError: (_, _) {}),
      ]).timeout(detailCoverHeadStart(context), onTimeout: () => const []),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Reuses the artwork and metadata when a toolbar or palette update leaves
/// the body unchanged.
class _AlbumHeaderBody extends StatefulWidget {
  const _AlbumHeaderBody({
    this.beside = false,
    required this.coverBuilder,
    required this.coverSize,
    required this.coverShadow,
    required this.plainArtworkHeader,
    required this.shadowColor,
    required this.title,
    required this.titlePlaceholder,
    required this.titleColor,
    required this.titleFontSize,
    required this.materialTitleStyle,
    required this.subtitle,
    required this.meta,
    required this.actions,
  });

  /// Sets the details beside the cover, from its leading edge.
  final bool beside;
  final Widget Function(BuildContext context, double coverSize)? coverBuilder;
  final double coverSize;
  final bool coverShadow;
  final bool plainArtworkHeader;
  final Color shadowColor;
  final String title;
  final Widget? titlePlaceholder;
  final Color titleColor;
  final double titleFontSize;

  /// The Material title and spacing; null keeps the Mornye ones.
  final TextStyle? materialTitleStyle;
  final Widget? subtitle;
  final Widget? meta;
  final Widget? actions;

  @override
  State<_AlbumHeaderBody> createState() => _AlbumHeaderBodyState();
}

class _AlbumHeaderBodyState extends State<_AlbumHeaderBody> {
  Widget? _cached;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cached = null;
  }

  @override
  void didUpdateWidget(_AlbumHeaderBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.beside != widget.beside ||
        oldWidget.coverBuilder != widget.coverBuilder ||
        oldWidget.coverSize != widget.coverSize ||
        oldWidget.coverShadow != widget.coverShadow ||
        oldWidget.plainArtworkHeader != widget.plainArtworkHeader ||
        oldWidget.shadowColor != widget.shadowColor ||
        oldWidget.title != widget.title ||
        oldWidget.titlePlaceholder != widget.titlePlaceholder ||
        oldWidget.titleColor != widget.titleColor ||
        oldWidget.titleFontSize != widget.titleFontSize ||
        oldWidget.materialTitleStyle != widget.materialTitleStyle ||
        oldWidget.subtitle != widget.subtitle ||
        oldWidget.meta != widget.meta ||
        oldWidget.actions != widget.actions) {
      _cached = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cached = _cached;
    if (cached != null) return cached;
    final tokens = context.tokens;
    final materialTitle = widget.materialTitleStyle;
    final material = materialTitle != null;
    // Material: the large quiet-card corner and a soft, low shadow.
    final coverRadius = context.isMornye ? tokens.radiusControl : 24.0;
    final beside = widget.beside;
    final cover = widget.coverBuilder == null
        ? null
        : Container(
            width: widget.coverSize,
            height: widget.coverSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                widget.plainArtworkHeader ? tokens.radiusCover : coverRadius,
              ),
              boxShadow: [
                if (widget.coverShadow)
                  BoxShadow(
                    color: widget.shadowColor.withValues(
                      alpha: material ? 0.28 : 0.45,
                    ),
                    blurRadius: material ? 32 : 24,
                    offset: Offset(0, material ? 12 : 8),
                  ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(coverRadius),
              child: widget.coverBuilder!(context, widget.coverSize),
            ),
          );
    final details = [
      widget.titlePlaceholder ??
          Text(
            widget.title,
            style:
                materialTitle ??
                TextStyle(
                  color: widget.titleColor,
                  fontSize: widget.titleFontSize,
                  fontWeight: FontWeight.bold,
                  height: 1.2,
                ),
            textAlign: beside ? TextAlign.start : TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
      if (widget.subtitle != null) ...[
        SizedBox(height: material ? 4 : 6),
        widget.subtitle!,
      ],
      if (widget.meta != null) ...[
        SizedBox(height: material ? 6 : 12),
        widget.meta!,
      ],
      if (widget.actions != null) ...[
        const SizedBox(height: 16),
        // A tablet's width would stretch Play across the whole page.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: widget.actions!,
        ),
      ],
    ];
    final built = beside && cover != null
        ? Row(
            children: [
              cover,
              const SizedBox(width: _materialBesideGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: details,
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (cover != null) ...[
                cover,
                SizedBox(height: material ? _materialCoverGap : 20),
              ],
              ...details,
            ],
          );
    _cached = built;
    return built;
  }
}

/// Marks a Mornye tablet's collection header whose details lie beside the
/// cover: they start at its edge instead of centering under it.
class HeaderBeside extends InheritedWidget {
  const HeaderBeside({super.key, required super.child});

  /// The narrowest page that holds the cover with its details beside it.
  static const double _minWidth = 600;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeaderBeside>() != null;

  /// How a header's lines align: from the edge beside a cover, else as its
  /// page has them.
  static TextAlign textAlignOf(BuildContext context) =>
      of(context) ? TextAlign.start : HeroScope.textAlignOf(context);

  static bool fits(BuildContext context) =>
      MornyeTabletScope.maybeOf(context) != null &&
      MediaQuery.widthOf(context) >= _minWidth;

  /// The cover beside its details, bound by a low window's height too, so
  /// the first songs show under it.
  static double coverSize(BuildContext context) {
    final page = MediaQuery.sizeOf(context);
    return math.min(page.width * 0.34, page.height * 0.4).clamp(180, 280);
  }

  @override
  bool updateShouldNotify(HeaderBeside oldWidget) => false;
}

/// Marks header buttons grouped in one glass capsule, where they drop their
/// own glass circle.
class HeaderActionGroup extends InheritedWidget {
  const HeaderActionGroup({super.key, this.extent, required super.child});

  /// The capsule's height when it is not the default, which its buttons
  /// take as theirs.
  final double? extent;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeaderActionGroup>() != null;

  static double? extentOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeaderActionGroup>()?.extent;

  @override
  bool updateShouldNotify(HeaderActionGroup oldWidget) =>
      extent != oldWidget.extent;
}

/// Mornye page actions grouped in one glass capsule.
class MornyeActionCapsule extends ConsumerWidget {
  const MornyeActionCapsule({
    super.key,
    this.extent,
    this.inset = 2,
    required this.children,
  });

  /// The capsule's height; null keeps 44, level with the round back button.
  final double? extent;

  /// Room at the capsule's ends; none keeps a single control round.
  final double inset;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Level with the round back button beside it.
    final radius = (extent ?? 44) / 2;
    return Center(
      widthFactor: 1,
      // Stays put while its page slides, as the system's bar does.
      child: MornyeBarAnchor(
        // On a computer only the button under the pointer lights, at once.
        child: MornyeGlassPress(
          radius: radius,
          enabled: !isDesktopPlatform,
          child: MornyeGlass.navigation(
            radius: radius,
            tintColor: dark ? Colors.black : Colors.white,
            tintOpacity: dark ? 0.45 : 0.55,
            blurEnabled: ref.watch(mornyeBlurEnabledProvider),
            child: HeaderActionGroup(
              extent: extent,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The capsule is not round, so a button's menu has no
                    // round drop: it presses the glyph back instead.
                    for (final child in children)
                      MornyeMenuReturn(child: child),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AlbumStretchArtwork extends SingleChildRenderObjectWidget {
  _AlbumStretchArtwork({required Widget child})
    : super(child: RepaintBoundary(child: child));

  ScrollPosition? _positionOf(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? null
      : Scrollable.maybeOf(context)?.position;

  @override
  _RenderAlbumStretchArtwork createRenderObject(BuildContext context) =>
      _RenderAlbumStretchArtwork(_positionOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAlbumStretchArtwork renderObject,
  ) => renderObject.position = _positionOf(context);
}

class _RenderAlbumStretchArtwork extends RenderTransform {
  _RenderAlbumStretchArtwork(this._position)
    : super(transform: Matrix4.identity(), alignment: Alignment.topCenter);

  ScrollPosition? _position;
  double _height = 0;
  double _overscroll = 0;
  double _scale = 1;

  set position(ScrollPosition? value) {
    if (identical(value, _position)) return;
    if (attached) _position?.removeListener(_updateStretch);
    _position = value;
    if (attached) _position?.addListener(_updateStretch);
    _updateStretch();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position?.addListener(_updateStretch);
    _updateStretch();
  }

  @override
  void detach() {
    _position?.removeListener(_updateStretch);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _height = size.height;
    _updateStretch();
  }

  void _updateStretch() {
    final position = _position;
    final pull = position != null && position.hasContentDimensions
        ? math.max(0.0, position.minScrollExtent - position.pixels)
        : 0.0;
    final scale = _height > 0 ? 1 + pull / _height : 1.0;
    if (pull == _overscroll && scale == _scale) return;
    _overscroll = pull;
    _scale = scale;
    // The viewport moves the details down during a pull. Anchor the painted
    // image to its top edge without rebuilding or laying out the cover.
    transform = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(0, -pull, 0);
    filterQuality = pull > 0 ? FilterQuality.low : null;
  }
}

/// Builds a collapsing toolbar title with [showTitle], or with [listenable]'s
/// value when one is given, so crossing the threshold rebuilds only the title.
Widget headerToolbarTitle(
  ValueListenable<bool>? listenable,
  bool showTitle,
  Widget Function(bool showTitle) builder,
) => MornyePickFade(
  child: listenable == null
      ? builder(showTitle)
      : ValueListenableBuilder<bool>(
          valueListenable: listenable,
          builder: (_, showTitle, _) => builder(showTitle),
        ),
);

/// Keeps the pinned toolbar above the artwork without shifting the artwork or
/// metadata down by the toolbar's safe-area height.
class _AlbumOverlayToolbar extends SingleChildRenderObjectWidget {
  const _AlbumOverlayToolbar({required super.child});

  @override
  RenderProxySliver createRenderObject(BuildContext context) =>
      _RenderAlbumOverlayToolbar();
}

class _RenderAlbumOverlayToolbar extends RenderProxySliver {
  @override
  void performLayout() {
    super.performLayout();
    final childGeometry = geometry!;
    if (childGeometry.scrollOffsetCorrection != null) return;
    geometry = childGeometry.copyWith(
      scrollExtent: 0,
      layoutExtent: 0,
      cacheExtent: 0,
    );
  }
}

/// Mornye's play row on a phone or tablet: round buttons either side of a
/// 160 pt Play capsule, the same on albums, playlists and mixes.
class MornyePlayRow extends StatelessWidget {
  const MornyePlayRow({
    super.key,
    required this.playLabel,
    required this.onPlay,
    this.isPlaying = false,
    this.leading = const [],
    this.trailing = const [],
  });

  final String playLabel;
  final VoidCallback onPlay;
  final bool isPlaying;

  /// [MornyePlayRowButton]s before and after Play.
  final List<Widget> leading;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final play = Flexible(
      child: SizedBox(
        width: 160,
        child: HeaderFilledButton(
          icon: isPlaying
              ? CupertinoIcons.pause_fill
              : CupertinoIcons.play_fill,
          label: playLabel,
          onPressed: onPlay,
        ),
      ),
    );
    // Beside a tablet's cover the row starts with Play.
    final beside = HeaderBeside.of(context);
    return Row(
      mainAxisAlignment: beside
          ? MainAxisAlignment.start
          : MainAxisAlignment.center,
      spacing: 14,
      children: [if (beside) play, ...leading, if (!beside) play, ...trailing],
    );
  }
}

/// A round button of a [MornyePlayRow].
class MornyePlayRowButton extends StatelessWidget {
  const MornyePlayRowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => HeaderCircleButton(
    icon: icon,
    tooltip: tooltip,
    tonal: true,
    buttonSize: 48,
    iconColor: HeaderPalette.of(context).onSurface,
    onPressed: onPressed,
  );
}

/// Primary "play" pill + shuffle circle used by the local and downloaded album
/// headers. Colours follow the [HeaderPalette].
class AlbumPlayActions extends StatelessWidget {
  const AlbumPlayActions({
    super.key,
    required this.playLabel,
    required this.shuffleTooltip,
    required this.onPlay,
    required this.onShuffle,
    this.showShuffle = true,
    this.isPlaying = false,
    this.onAddToPlaylist,
    this.onDownload,
    this.heroAction,
  });

  /// One more button before Shuffle in the row under a wide cover.
  final Widget? heroAction;

  final String playLabel;
  final String shuffleTooltip;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  /// Off while another app plays the music: it takes one song at a time.
  final bool showShuffle;
  final bool isPlaying;

  /// Mornye and desktop: a round "+" after Play that adds the songs to a
  /// playlist.
  final VoidCallback? onAddToPlaylist;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scheme = HeaderPalette.of(context);
    final heroScope = HeroScope.maybeOf(context);
    if (isDesktopPlatform && heroScope == null) {
      return _buildDesktop(context, scheme);
    }
    if (context.isMornye) {
      return MornyePlayRow(
        playLabel: playLabel,
        onPlay: onPlay,
        isPlaying: isPlaying,
        leading: [
          if (onDownload != null)
            MornyePlayRowButton(
              icon: Icons.download_for_offline_outlined,
              tooltip: context.l10n.offlineSave,
              onPressed: onDownload!,
            ),
          if (showShuffle)
            MornyePlayRowButton(
              icon: CupertinoIcons.shuffle,
              tooltip: shuffleTooltip,
              onPressed: onShuffle,
            ),
        ],
        trailing: [
          if (onAddToPlaylist != null)
            MornyePlayRowButton(
              icon: CupertinoIcons.add,
              tooltip: context.l10n.tooltipAddToPlaylist,
              onPressed: onAddToPlaylist!,
            ),
        ],
      );
    }
    switch (heroScope?.place) {
      case HeroPlace.corner:
        return HeroMainButton(
          icon: isPlaying ? Icons.pause : Icons.play_arrow,
          label: playLabel,
          playing: isPlaying,
          onPressed: onPlay,
        );
      case HeroPlace.row:
        return HeroActionRow(
          children: [
            if (onDownload != null)
              HeroRowButton(
                icon: Icons.download_for_offline_outlined,
                label: context.l10n.offlineSave,
                onPressed: onDownload,
              ),
            ?heroAction,
            // A phone has it in the menu.
            if (onAddToPlaylist != null &&
                heroScope!.form != CollectionForm.over)
              HeroRowButton(
                icon: Icons.playlist_add,
                label: context.l10n.collectionAddToPlaylist,
                onPressed: onAddToPlaylist,
              ),
            if (showShuffle)
              HeroRowButton(
                icon: Icons.shuffle,
                label: shuffleTooltip,
                onPressed: onShuffle,
              ),
          ],
        );
      case _:
        break;
    }
    return ExpressiveButtonGroup(
      flexible: {onDownload == null ? 0 : 1},
      spacing: tokens.gapMd,
      slotWidth: tokens.minTouchTarget,
      children: [
        if (onDownload != null)
          HeaderCircleButton(
            icon: Icons.download_for_offline_outlined,
            tooltip: context.l10n.offlineSave,
            onPressed: onDownload,
          ),
        ExpressiveButton(
          onPressed: onPlay,
          icon: GlyphSwap(
            value: isPlaying,
            child: AppIcon(
              isPlaying ? Icons.pause : Icons.play_arrow,
              size: 20,
            ),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            minimumSize: Size(0, tokens.minTouchTarget),
            shape: const StadiumBorder(),
          ),
          child: Text(playLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        // The same round fill as the header's other circles.
        if (showShuffle)
          HeaderCircleButton(
            icon: Icons.shuffle,
            tooltip: shuffleTooltip,
            onPressed: onShuffle,
          ),
      ],
    );
  }

  /// Shuffle, Play and "+" at their own widths along the artwork's bottom
  /// edge: shuffle, the high-contrast Play capsule, then download and "+" as
  /// round buttons in Mornye; a filled Play button with tonal icon buttons
  /// in Material.
  Widget _buildDesktop(BuildContext context, ColorScheme scheme) {
    final addLabel = context.l10n.collectionAddToPlaylist;
    if (context.isMornye) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          if (showShuffle)
            HeaderCircleButton(
              icon: CupertinoIcons.shuffle,
              tooltip: shuffleTooltip,
              tonal: true,
              onPressed: onShuffle,
            ),
          _MornyeHeaderButton(
            icon: isPlaying
                ? CupertinoIcons.pause_fill
                : CupertinoIcons.play_fill,
            label: playLabel,
            onPressed: onPlay,
            prominent: true,
          ),
          if (onDownload != null)
            HeaderCircleButton(
              icon: Icons.download_for_offline_outlined,
              tooltip: context.l10n.offlineSave,
              tonal: true,
              onPressed: onDownload,
            ),
          if (onAddToPlaylist != null)
            HeaderCircleButton(
              icon: CupertinoIcons.add,
              tooltip: addLabel,
              tonal: true,
              onPressed: onAddToPlaylist,
            ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        if (onDownload != null)
          HeaderCircleButton(
            icon: Icons.download_for_offline_outlined,
            tooltip: context.l10n.offlineSave,
            onPressed: onDownload,
          ),
        FilledButton.icon(
          onPressed: onPlay,
          icon: AppIcon(isPlaying ? Icons.pause : Icons.play_arrow, size: 20),
          label: Text(playLabel),
          // As tall as the 40dp icon buttons beside it, whatever the theme's
          // button height and the desktop's compact density say.
          style: FilledButton.styleFrom(
            minimumSize: const Size(112, 40),
            fixedSize: const Size.fromHeight(40),
            visualDensity: VisualDensity.standard,
          ),
        ),
        if (showShuffle)
          IconButton.filledTonal(
            tooltip: shuffleTooltip,
            onPressed: onShuffle,
            icon: const AppIcon(Icons.shuffle),
          ),
        if (onAddToPlaylist != null)
          IconButton.filledTonal(
            tooltip: addLabel,
            onPressed: onAddToPlaylist,
            icon: const AppIcon(Icons.playlist_add),
          ),
      ],
    );
  }
}

/// The line under a Material phone collection title (artist, owner, kind of
/// mix): quiet supporting text a step under the title. Build it inside the
/// header, where [HeaderPalette] holds the artwork's scheme.
TextStyle? materialHeaderSubtitleStyle(BuildContext header) =>
    Theme.of(header).textTheme.bodyLarge?.copyWith(
      // Under a wide cover the artist leads its details.
      color: HeroScope.placeOf(header) == null
          ? HeaderPalette.of(header).onSurfaceVariant
          : HeaderPalette.of(header).onSurface,
      fontWeight: FontWeight.w600,
    );

/// Primary action pill in a detail header (download all, play all). Reads its
/// colours from [HeaderPalette] so it works on light and dark headers alike.
class HeaderFilledButton extends StatelessWidget {
  const HeaderFilledButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.tonal = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scheme = HeaderPalette.of(context);
    if (context.isMornye) {
      return _MornyeHeaderButton(
        icon: mornyeIconFor(icon),
        label: label,
        onPressed: onPressed,
        prominent: !tonal,
      );
    }
    return ExpressiveButton(
      onPressed: onPressed,
      // A glyph that changes, as Play to Pause, swaps on a spring.
      icon: GlyphSwap(value: icon, child: AppIcon(icon, size: 18)),
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        disabledBackgroundColor: scheme.primary.withValues(alpha: 0.4),
        disabledForegroundColor: scheme.onPrimary.withValues(alpha: 0.7),
        minimumSize: Size(0, tokens.minTouchTarget),
        shape: const StadiumBorder(),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// Builds a [CupertinoButton] child with whether a press is on it, using the
/// button's own reach: a press slid farther off stops counting.
class _PressedBuilder extends StatefulWidget {
  const _PressedBuilder({required this.builder});

  final Widget Function(bool pressed) builder;

  @override
  State<_PressedBuilder> createState() => _PressedBuilderState();
}

class _PressedBuilderState extends State<_PressedBuilder> {
  bool _pressed = false;

  void _set(bool pressed) {
    if (pressed != _pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => _set(event.buttons == kPrimaryButton),
    onPointerMove: (event) {
      final size = context.size;
      if (size == null || event.buttons != kPrimaryButton) return;
      final reach = (Offset.zero & size).inflate(CupertinoButton.tapMoveSlop());
      _set(reach.contains(event.localPosition));
    },
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: widget.builder(_pressed),
  );
}

/// As in the reference app, the pointer lights a desktop circle a step in one
/// frame and a press keeps that look, with no swell or fade.
ButtonStyle _desktopCircleHover(ColorScheme scheme) => ButtonStyle(
  animationDuration: Duration.zero,
  splashFactory: NoSplash.splashFactory,
  overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  backgroundColor: WidgetStateProperty.resolveWith(
    (states) =>
        states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.pressed)
        ? scheme.onSurface.withValues(alpha: 0.105)
        : Colors.transparent,
  ),
);

/// Circular header icon button (add-to-playlist, love-all, ...). Sized to the
/// minimum touch target and tinted from the [HeaderPalette].
class HeaderCircleButton extends ConsumerWidget {
  const HeaderCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconColor,
    this.tonal = false,
    this.glassTintColor,
    this.glassTintOpacity,
    this.buttonSize,
    this.iconSize = 22,
    this.selected,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Overrides the palette foreground, e.g. to mark an active "loved" state.
  final Color? iconColor;

  /// Makes the Material button a toggle: it morphs its shape on the
  /// expressive toggle springs and crossfades a changed [icon]. Null keeps
  /// a plain action. Mornye ignores it.
  final bool? selected;

  /// Uses the same translucent fill as the local album's Play/Shuffle pills.
  final bool tonal;

  /// Optional tint for controls floating over artwork-colored surfaces.
  final Color? glassTintColor;
  final double? glassTintOpacity;
  final double? buttonSize;
  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final scheme = HeaderPalette.of(context);
    // Desktop headers use pointer-sized controls.
    final desktop = isDesktopPlatform;
    // Tonal circles stay level with the action pills beside them.
    final toolbarGlass = context.isMornye && !tonal;
    final buttonSize =
        this.buttonSize ??
        (desktop ? (context.isMornye ? (tonal ? 36.0 : 44.0) : 40.0) : null);
    final iconSize = desktop && this.iconSize == 22 && !toolbarGlass
        ? 18.0
        : this.iconSize;
    if (context.isMornye && HeaderActionGroup.of(context)) {
      // A shorter capsule sizes its buttons and glyphs to match.
      final extent = HeaderActionGroup.extentOf(context);
      return IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: AppIcon(
          mornyeIconFor(icon),
          size: extent != null && this.iconSize == 22 ? 18 : iconSize,
        ),
        style: (desktop ? _desktopCircleHover(scheme) : const ButtonStyle())
            .merge(
              IconButton.styleFrom(
                // Pointer controls use a compact width within the shared
                // capsule.
                minimumSize: extent != null
                    ? Size.square(extent)
                    : desktop
                    ? Size(42, buttonSize ?? 44)
                    : Size.square(buttonSize ?? 44),
                padding: desktop ? EdgeInsets.zero : null,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: iconColor ?? scheme.onSurface,
              ),
            ),
      );
    }
    if (context.isMornye) {
      if (tonal) {
        final dark = scheme.brightness == Brightness.dark;
        // On a dark desktop page a press lights the fill (42 to 60 on a 30
        // page, as measured) instead of dimming the button.
        final lightOnPress = desktop && dark && onPressed != null;
        Widget circle(bool pressed) => CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.square(buttonSize ?? 44),
          borderRadius: BorderRadius.circular((buttonSize ?? 48) / 2),
          pressedOpacity: lightOnPress ? 1 : 0.4,
          // Desktop circles take a monochrome glyph; in the dark theme their
          // fill lands on the reference app's (50 on a 34 page).
          color: scheme.onSurface.withValues(
            alpha: dark ? (desktop ? (pressed ? 0.16 : 0.075) : 0.10) : 0.06,
          ),
          onPressed: onPressed,
          child: AppIcon(
            mornyeIconFor(icon),
            size: iconSize,
            color: onPressed == null
                ? scheme.onSurfaceVariant
                : iconColor ?? (desktop ? scheme.onSurface : scheme.primary),
          ),
        );
        final button = lightOnPress
            ? _PressedBuilder(builder: circle)
            : circle(false);
        return Tooltip(
          message: tooltip,
          child: SizedBox.square(
            dimension: buttonSize ?? 44,
            // The reference app's circle does not change under the pointer.
            child: MornyeGlassPress(
              radius: (buttonSize ?? 44) / 2,
              enabled: onPressed != null && !desktop,
              child: desktop
                  ? DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: ShapeDecoration(
                        shape: CircleBorder(
                          side: BorderSide(
                            color: Colors.black.withValues(
                              alpha: dark ? 0.35 : 0.08,
                            ),
                            width: 0.5,
                          ),
                        ),
                      ),
                      child: button,
                    )
                  : button,
            ),
          ),
        );
      }
      final blurEnabled = ref.watch(mornyeBlurEnabledProvider);
      var style = IconButton.styleFrom(
        minimumSize: Size.square(buttonSize ?? 44),
        // Keep the glass circle at the button's size for the pointer.
        // On touch the target around the disc grows instead.
        tapTargetSize: desktop || buttonSize == null
            ? MaterialTapTargetSize.shrinkWrap
            : null,
        foregroundColor: iconColor ?? scheme.onSurface,
      );
      if (desktop) style = _desktopCircleHover(scheme).merge(style);
      final button = IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        // A star that fills bounces in.
        icon: MornyeGlyphReplace(
          child: AppIcon(
            mornyeIconFor(icon),
            key: ValueKey(icon),
            size: iconSize,
          ),
        ),
        style: style,
      );
      final disc = MornyeGlassPress(
        radius: (buttonSize ?? 44) / 2,
        enabled: onPressed != null && !desktop,
        child: MornyeGlass.navigation(
          radius: (buttonSize ?? 44) / 2,
          tintColor:
              glassTintColor ??
              (scheme.brightness == Brightness.dark
                  ? Colors.black
                  : Colors.white),
          tintOpacity:
              glassTintOpacity ??
              (scheme.brightness == Brightness.dark ? 0.45 : 0.55),
          blurEnabled: blurEnabled,
          child: button,
        ),
      );
      return Center(
        widthFactor: 1,
        child: buttonSize != null
            ? disc
            // As large as the capsule beside it, in a 48 dp target.
            : BarDiscTarget(
                enabled: true,
                inset: 2,
                child: Padding(padding: const EdgeInsets.all(2), child: disc),
              ),
      );
    }
    // In a bar's row it takes the bar's circle, as its back button does.
    final tone = AppIconButtonTone.maybeOf(context);
    final foreground =
        iconColor ??
        (tone == null ? scheme.onSurfaceVariant : scheme.onSurface);
    // A toggle's glyph carries its own colour, so the outgoing one keeps
    // the old colour while it fades instead of taking the new one.
    final glyph = AppIcon(
      icon,
      key: ValueKey(icon),
      size: tone == null ? iconSize : null,
      color: selected == null
          ? null
          : onPressed == null
          ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38)
          : foreground,
    );
    final shownIcon = selected == null
        ? glyph
        // A Material heart grows past its size as it fills.
        : materialRefreshedLayout(context)
        ? GlyphSwap(
            value: selected,
            kind: selected! ? GlyphSwapKind.love : GlyphSwapKind.settle,
            child: glyph,
          )
        : AnimatedSwitcher(
            duration: AppMotion.effectsFast(
              context,
              const AppMotionSpec(Duration.zero, Curves.linear),
            ).duration,
            child: glyph,
          );
    if (tone != null) {
      return AppIconButton.filledTonal(
        icon: shownIcon,
        tooltip: tooltip,
        onPressed: onPressed,
        isSelected: selected,
        style: iconColor == null
            ? tone
            : tone.copyWith(foregroundColor: WidgetStatePropertyAll(iconColor)),
      );
    }
    return ExpressiveIconButton(
      onPressed: onPressed,
      icon: shownIcon,
      selected: selected,
      tooltip: tooltip,
      size: buttonSize ?? tokens.minTouchTarget,
      backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
      foregroundColor: foreground,
    );
  }
}

/// The page's More button, opening [groups] below itself.
class HeaderMoreButton extends StatelessWidget {
  const HeaderMoreButton({super.key, required this.groups, this.subject});

  final List<List<ContextMenuAction>> Function() groups;

  /// What the menu is about, over its rows on a Material phone.
  final MenuSubject? subject;

  @override
  Widget build(BuildContext context) => CompactMenuPress(
    onOpen: () => showContextMenu(
      context,
      position:
          contextMenuPositionBelow(context) ??
          contextMenuOriginOf(context) ??
          Offset.zero,
      origin: contextMenuOriginOf(context),
      // Round while it stands alone; a capsule's buttons are marked plain.
      roundControl: true,
      groups: groups(),
      subject: subject,
    ),
    builder: (context, onPressed) => HeaderCircleButton(
      icon: context.isMornye ? CupertinoIcons.ellipsis : Icons.more_horiz,
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onPressed: onPressed,
    ),
  );
}

class _MornyeHeaderButton extends StatelessWidget {
  const _MornyeHeaderButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.prominent = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final scheme = HeaderPalette.of(context);
    // Desktop action pills are compact: the prominent one inverts the page
    // (white with black content on a dark page), the rest a neutral fill.
    final desktop = isDesktopPlatform;
    final filled = prominent && !desktop;
    final inverse = prominent && desktop;
    final transport =
        icon == CupertinoIcons.play_fill || icon == CupertinoIcons.pause_fill;
    final foreground = onPressed == null
        ? scheme.onSurfaceVariant
        : inverse
        ? scheme.surface
        : filled
        ? scheme.onPrimary
        : scheme.primary;
    return ConstrainedBox(
      constraints: desktop
          ? const BoxConstraints(minHeight: 36, maxHeight: 36, minWidth: 130)
          : const BoxConstraints(minHeight: 50),
      // The reference app's desktop pill neither dims nor swells under a
      // press.
      child: MornyeGlassPress(
        radius: desktop ? 18 : 28,
        enabled: onPressed != null && !desktop,
        child: CupertinoButton(
          padding: desktop
              ? const EdgeInsets.symmetric(horizontal: 18)
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          minimumSize: desktop ? const Size(130, 36) : null,
          borderRadius: BorderRadius.circular(desktop ? 18 : 28),
          pressedOpacity: inverse ? 1 : 0.4,
          // The inverse pill is 95% opaque: 243 on the reference app's dark
          // page, brighter than its 85% labels.
          color: inverse
              ? scheme.onSurface.withValues(alpha: 0.95)
              : filled
              ? scheme.primary
              : scheme.onSurface.withValues(
                  alpha: scheme.brightness == Brightness.dark ? 0.10 : 0.06,
                ),
          onPressed: onPressed,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The inverse pill's triangle is 12 by 13.5 pt, its ink 5 pt
              // before the label, as measured; other glyphs keep a gap.
              MornyeGlyphReplace(
                child: AppIcon(
                  icon,
                  key: ValueKey(icon),
                  size: desktop ? (inverse && transport ? 20 : 16) : 20,
                  color: foreground,
                ),
              ),
              SizedBox(width: desktop ? (inverse && transport ? 0 : 6) : 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: desktop ? 15 : 17,
                    fontWeight: inverse ? FontWeight.w700 : FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A line of the header whose words come with the songs. While [loading] a
/// bone stands in the line, as tall as words in [style], and the words
/// dissolve over it without moving what is below.
class HeaderLateLine extends StatelessWidget {
  const HeaderLateLine({
    super.key,
    required this.loading,
    required this.child,
    this.style,
    this.minHeight = 0,
    this.width = 140,
  });

  final bool loading;
  final Widget child;
  final TextStyle? style;
  final double minHeight;

  /// The bone's length.
  final double width;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
    );
    final alignment =
        isDesktopPlatform ||
            HeaderBeside.textAlignOf(context) == TextAlign.start
        ? AlignmentDirectional.centerStart
        : AlignmentDirectional.center;
    final size = style?.fontSize ?? 14;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: AnimatedSwitcher(
        duration: motion.duration,
        switchInCurve: motion.curve,
        switchOutCurve: motion.curve.flipped,
        layoutBuilder: (current, previous) =>
            Stack(alignment: alignment, children: [...previous, ?current]),
        child: KeyedSubtree(
          key: ValueKey(loading),
          child: !loading
              ? child
              : ExcludeSemantics(
                  child: Stack(
                    alignment: alignment,
                    children: [
                      // An unseen character gives the line its height.
                      if (style != null) Text(' ', style: style),
                      ShimmerLoading(
                        child: SkeletonBox(
                          width: width,
                          height: size * 0.8,
                          borderRadius: 4,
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

/// "•"-joined row of [HeaderMetaItem]s shown under the header subtitle
/// (track count, duration, quality, ...).
class HeaderMetaRow extends StatelessWidget {
  const HeaderMetaRow({super.key, required this.items});

  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final scheme = HeaderPalette.of(context);
    // Mornye desktop joins its details with a middle dot, and so do a
    // Material phone and a large cover's page, in their supporting text.
    final large = HeroScope.placeOf(context) != null;
    final material = !context.isMornye && (!isDesktopPlatform || large);
    final dot = (isDesktopPlatform && context.isMornye) || material;
    // No dot is left hanging where the details break onto a second line.
    return SeparatedWrap(
      center: !isDesktopPlatform && !large && !HeaderBeside.of(context),
      runSpacing: material ? 0 : 4,
      separator: Padding(
        padding: EdgeInsets.symmetric(horizontal: dot ? 4 : 6),
        child: Text(
          dot ? '·' : '•',
          style: material
              ? Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)
              : TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: dot ? 13 : 12,
                  fontWeight: dot ? FontWeight.w600 : null,
                ),
        ),
      ),
      items: items,
    );
  }
}

/// Songs without an album tag share one album that has no name.
String libraryAlbumTitle(BuildContext context, String name) =>
    name.trim().isEmpty ? context.l10n.unknownAlbum : name;

/// Read the desktop artwork palette inside the header.
Widget libraryAlbumSubtitle(BuildContext context, String artist) => Builder(
  builder: (header) =>
      !context.isMornye &&
          (!isDesktopPlatform || HeroScope.placeOf(header) != null)
      ? ClickableArtistName(
          artistName: artist,
          style: materialHeaderSubtitleStyle(header),
          textAlign: HeroScope.textAlignOf(header),
        )
      : Text(
          artist,
          style: isDesktopPlatform
              ? desktopDetailSubtitleStyle(header)
              : TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontSize: context.tokens.headerSubtitleSize,
                  fontWeight: FontWeight.w400,
                ),
          textAlign: HeaderBeside.textAlignOf(header),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
);

HeaderMetaRow libraryAlbumDetailsMeta(
  BuildContext context,
  AlbumHeaderDetails details, {
  required String countLabel,
}) {
  final (:minutes, :genre, :releaseDate, :quality) = details;
  // Mornye desktop lists the counts under the songs instead.
  if (!isDesktopPlatform || !context.isMornye) {
    return HeaderMetaRow(
      items: [
        HeaderMetaItem(countLabel),
        if (minutes > 0)
          HeaderMetaItem(context.l10n.listeningStatsMinutes(minutes)),
        if (quality != null) AlbumQualityMeta(quality),
      ],
    );
  }
  final year = RegExp(r'\d{4}').firstMatch(releaseDate ?? '')?.group(0);
  return HeaderMetaRow(
    items: [
      if (genre != null && genre.trim().isNotEmpty)
        HeaderMetaItem(genre.trim()),
      if (year != null) HeaderMetaItem(year),
      if (quality != null) AlbumQualityMeta(quality),
    ],
  );
}

class AlbumQualityMeta extends StatelessWidget {
  const AlbumQualityMeta(this.quality, {super.key});

  final AlbumQualitySummary quality;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = quality.label(l10n);
    if (quality.counts.length < 2) {
      return HeaderMetaItem(label, icon: Icons.graphic_eq);
    }
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showAppScrollableBottomSheet<void>(
          context: context,
          title: l10n.trackAudioQuality,
          builder: (context, controller) => SingleChildScrollView(
            controller: controller,
            child: AppSheetOptions(
              children: [
                for (final group in quality.counts.entries)
                  AppSheetOption(
                    title: Text(group.key ?? l10n.albumUnknownQuality),
                    subtitle: Text(l10n.tracksCount(group.value)),
                  ),
              ],
            ),
          ),
        ),
        child: HeaderMetaItem(label, icon: Icons.graphic_eq, expandable: true),
      ),
    );
  }
}

/// Single meta label (optional leading icon) for [HeaderMetaRow].
class HeaderMetaItem extends StatelessWidget {
  const HeaderMetaItem(
    this.label, {
    super.key,
    this.icon,
    this.expandable = false,
  });

  final String label;
  final IconData? icon;
  final bool expandable;

  @override
  Widget build(BuildContext context) {
    final scheme = HeaderPalette.of(context);
    final desktop = isDesktopPlatform;
    final plain = !desktop || HeroScope.placeOf(context) != null;
    // A Material phone shows its details as plain supporting text, and so
    // does a large cover's page.
    if (!context.isMornye && plain && label.isNotEmpty) {
      // A count that changes, as songs leave a playlist, rolls.
      return RollingCountText(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      );
    }
    // A Mornye computer sets the details in 12pt, as the reference.
    final textStyle = TextStyle(
      color: context.isMornye || desktop
          ? scheme.onSurfaceVariant
          : scheme.onSurface,
      fontSize: context.isMornye && desktop ? 12 : 13,
      fontWeight: desktop ? FontWeight.w600 : FontWeight.w500,
    );
    if (icon == null) return Text(label, style: textStyle);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: 15, color: textStyle.color),
        const SizedBox(width: 4),
        Flexible(child: Text(label, style: textStyle)),
        if (expandable)
          AppIcon(Icons.expand_more, size: 16, color: textStyle.color),
      ],
    );
  }
}
