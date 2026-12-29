import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart'
    show
        BoxHitTestEntry,
        BoxHitTestResult,
        OverflowBoxFit,
        RenderProxyBox,
        SemanticsConfiguration;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopOwnTitleBarFor, desktopTitleBarHeightFor, desktopWindowActive;
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/motion/mark_title_latch.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialRefreshedLayout;
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/app_bar_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// The fade a Mornye phone tab root lays over the status bar's band.
const statusBarFadeKey = ValueKey('app-sliver-header-status-bar-fade');

/// The collapsing header used by every top-level tab and every settings-style
/// sub-page.
///
/// Expanded titles use [AppTokens.headerExpandedTitleSize], except on a
/// Material phone, which sets them at 34/40.
class AppSliverHeader extends StatelessWidget {
  /// Root of a navigation tab: no back button, and the title stays aligned with
  /// the content margin at every collapse ratio.
  const AppSliverHeader.tabRoot({
    super.key,
    required this.title,
    this.actions,
    this.titleTrailing,
    this.titleTrailingWidth,
    this.alignToContent = false,
    this.contentInset,
    this.desktopToolbar,
    this.markTitle,
    this.headingEnd,
    this.headingEndFills = false,
    this.headingNote,
    this.arrival = kAlwaysCompleteAnimation,
    this.opacity = kAlwaysCompleteAnimation,
    this.ground = kAlwaysCompleteAnimation,
    this.headBelow = false,
  }) : leading = null,
       onBack = null,
       desktopBand = false,
       desktopCenter = null,
       _showLeading = false;

  /// A pushed page: shows [leading] (a back button by default) and slides the
  /// title clear of it as the header collapses.
  const AppSliverHeader.page({
    super.key,
    required this.title,
    this.actions,
    this.leading,
    this.onBack,
    this.alignToContent = true,
    this.titleTrailing,
    this.titleTrailingWidth,
    this.desktopBand = false,
    this.desktopCenter,
    this.headingEnd,
    this.headingEndFills = false,
    this.headingNote,
    this.opacity = kAlwaysCompleteAnimation,
    this.ground = kAlwaysCompleteAnimation,
  }) : contentInset = null,
       headBelow = false,
       desktopToolbar = null,
       markTitle = null,
       arrival = kAlwaysCompleteAnimation,
       _showLeading = true;

  final String title;
  final List<Widget>? actions;

  /// One button on the title's line at its trailing end, such as Home's
  /// account avatar, as beside iOS large titles. It follows the title as the
  /// header collapses and ends centered in the bar; [actions] stay in the top
  /// row. It must fit a [_titleTrailingExtent] square, or a slot of
  /// [titleTrailingWidth] at that height, where it sits at the trailing end.
  final Widget? titleTrailing;

  /// Widens the [titleTrailing] slot for a group of controls; the title
  /// ellipsizes before it.
  final double? titleTrailingWidth;

  /// Overrides the default back button. Only used by the page variant.
  final Widget? leading;

  /// What the default back button does, in place of popping the page.
  final VoidCallback? onBack;

  /// Mornye desktop: sets the toolbar on a lighter band with a hairline
  /// under it, as the reference app's album grid does. Other pages keep the
  /// page color.
  final bool desktopBand;

  /// Mornye desktop: a control in the middle of the page's toolbar, such as
  /// the switch between its periods.
  final Widget? desktopCenter;

  /// Lines the expanded title up with content centered by [wideListInset] on
  /// tablets. Full-bleed pages (carousels, grids) keep it at the screen edge.
  final bool alignToContent;

  /// The content's own side inset, when it is not [wideListInset].
  final double? contentInset;

  /// A Mornye computer's tab root: a pinned toolbar row over the large
  /// title, which scrolls away under it.
  final Widget? desktopToolbar;

  /// A Material phone's Home: the app's mark starts the top row, with
  /// [titleTrailing] at its end, and turns into this word in the bar once
  /// the page is scrolled; [title] is a large line under the row that
  /// leaves with the page. Other layouts show [title] as usual.
  final String? markTitle;

  /// A refreshed Material page's controls at the end of the large title's
  /// line. They leave with it, unlike [titleTrailing].
  final Widget? headingEnd;

  /// Gives [headingEnd] the whole line after the title, not just its end.
  final bool headingEndFills;

  /// A few quiet words right after a refreshed Material page's large title,
  /// on its baseline, such as how much the page holds. They leave with it.
  /// Not shown when [headingEndFills].
  final Widget? headingNote;

  /// How far a refreshed Material tab's large line, with its controls, has
  /// risen into its place.
  final Animation<double> arrival;

  /// How visible the title and the controls are while they leave with the
  /// page. A refreshed bar's frost stays outside this fade: in a faded layer
  /// it could not see the page, which would show sharp under the bar.
  final Animation<double> opacity;

  /// How solid the page's color is behind a refreshed Material page's large
  /// title. Content that moves up over that room would be cut along its edge.
  final Animation<double> ground;

  /// Whether a head pinned right under this one frosts the collapsed bar
  /// together with itself.
  final bool headBelow;

  final bool _showLeading;

  /// Left inset of the collapsed title when a leading button is present: enough
  /// to clear a 48dp icon button plus the 8dp toolbar margin.
  static const double _leadingClearance = 56;

  /// Content margin the expanded title aligns to.
  static const double _contentMargin = 24;

  /// Square slot for [titleTrailing]: a 44pt avatar in a 56pt touch target.
  static const double _titleTrailingExtent = 56;

  /// The tallest [headingEnd]: a finger needs the whole target.
  static double get _headingEndExtent => isDesktopPlatform ? 40 : 48;

  /// [titleTrailing]'s size beside [markTitle]'s word.
  static const double _trailingLatchedScale = 0.9;

  /// Air between the status bar and a Mornye tab root's large title.
  static const double _tabRootTopGap = 6;

  /// Air between the Settings tab band and its form, as measured.
  static const double _formTopGap = 20;

  /// How much higher a Mornye desktop tab root sets its large title, to sit
  /// where the reference app's does.
  static const double _mornyeDesktopRootLift = 11.5;

  /// Under this height a window gives the large title less headroom.
  static const double _lowWindowHeight = 720;

  /// The Material phone's expanded page title: 34/40, bold and tight.
  static const double _materialTitleSize = 34;
  static const double _materialTitleLineHeight = 40;
  static const double _materialTitleTracking = -0.8;

  static final _titleExtentCache = <Object, Size>{};

  /// Size of the title on one unbroken line. The title inherits the style
  /// [FlexibleSpaceBar] gives it under Material 3.
  static Size _titleExtent(BuildContext context, String text, TextStyle style) {
    final resolvedStyle = Theme.of(context).textTheme.titleLarge!.merge(style);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final key = (text, resolvedStyle, direction, scaler, locale);
    final cached = _titleExtentCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(text: text, style: resolvedStyle),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 1,
    )..layout();
    final extent = painter.size;
    painter.dispose();
    if (_titleExtentCache.length >= 32) {
      _titleExtentCache.remove(_titleExtentCache.keys.first);
    }
    _titleExtentCache[key] = extent;
    return extent;
  }

  /// The width a Material computer's tab title takes with its margins, up to
  /// where a filling [headingEnd] starts.
  static double headingEndStart(BuildContext context, String title) {
    final tokens = context.tokens;
    final style = TextStyle(
      fontSize: tokens.headerExpandedTitleSize,
      fontWeight: FontWeight.bold,
    );
    final width = _titleExtent(context, title, style).width.ceilToDouble();
    return tokens.gapLg + 8 + width + tokens.gapXl;
  }

  /// Height of the title's line, which [titleTrailing] centers on.
  static double _titleLineHeight(
    BuildContext context,
    String text,
    TextStyle style,
  ) => _titleExtent(context, text, style).height;

  /// [style] shrunk toward [floor] until [title] fits [room] on one line,
  /// in a line still [lineHeight] tall; [style] itself when it fits.
  static TextStyle _fitTitle(
    BuildContext context,
    String title,
    TextStyle style, {
    required double room,
    required double floor,
    required double lineHeight,
  }) {
    final size = style.fontSize!;
    final width = _titleExtent(context, title, style).width;
    if (!room.isFinite || room <= 0 || width <= room) return style;
    final fitted = math.max(floor, (size * room / width).floorToDouble());
    return style.copyWith(
      fontSize: fitted,
      height: lineHeight / MediaQuery.textScalerOf(context).scale(fitted),
    );
  }

  /// The form's glyph buttons are 22 pt, 4 pt apart, not phone touch
  /// targets.
  static Widget _formGlyphButtons(BuildContext context, Widget child) =>
      IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            fixedSize: const Size.square(22),
            minimumSize: const Size.square(22),
            padding: EdgeInsets.zero,
            iconSize: 15,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ).merge(IconButtonTheme.of(context).style),
        ),
        child: child,
      );

  /// A glass toolbar button's size on a Mornye phone.
  static const double _barButton = 44;

  /// [child] on a round glass disc when [glass].
  static Widget _onBarGlass(bool glass, Widget child) =>
      glass ? _BarGlass(children: [child]) : child;

  /// A page's own actions on glass: one round disc or one capsule. Groups
  /// that already draw their glass are left alone.
  static List<Widget>? _barActions(List<Widget>? actions) {
    if (actions == null ||
        actions.isEmpty ||
        actions.any(
          (action) =>
              action is HeaderPassingAction ||
              action is HeaderToolbarGroup ||
              action is HeaderToolbarActions ||
              action is HeaderCircleButton ||
              action is HeaderMoreButton ||
              action is HeaderShareMore,
        )) {
      return actions;
    }
    return [_BarGlass(children: actions)];
  }

  static bool _isNestedNavigatorRoot(BuildContext context) {
    if (ModalRoute.of(context)?.canPop ?? true) return false;
    final navigator = Navigator.maybeOf(context);
    return navigator != null &&
        !identical(navigator, Navigator.maybeOf(context, rootNavigator: true));
  }

  @override
  Widget build(BuildContext context) {
    // Pages inside a page sheet take its fixed header. A custom [leading]
    // gives way to the sheet's Back, which still runs the page's PopScope.
    if (_showLeading && MornyePageSheetScope.maybeOf(context) != null) {
      return MornyePageSheetHeader(
        title: title,
        actions: _barActions(actions),
        alignToContent: alignToContent,
      );
    }
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    final topPadding = normalizedHeaderTopPadding(context);
    // A page at the root of a nested navigator, such as the desktop settings
    // detail pane, has nothing to go back to.
    final showLeading =
        _showLeading &&
        (leading != null ||
            (!_isNestedNavigatorRoot(context) && !SidebarRootPage.of(context)));
    // A Settings form page at its pane's root is named by the tab band above
    // it; only its actions stay, at the column's trailing end.
    if (_showLeading &&
        leading == null &&
        MornyeSettingsForm.of(context) &&
        _isNestedNavigatorRoot(context)) {
      final actions = this.actions;
      return SliverToBoxAdapter(
        child: actions == null || actions.isEmpty
            ? const SizedBox(height: _formTopGap)
            : LayoutBuilder(
                builder: (context, constraints) => Padding(
                  padding: EdgeInsetsDirectional.only(
                    top: 8,
                    end: settingsFormColumn(constraints.maxWidth).right,
                  ),
                  child: _formGlyphButtons(
                    context,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 4,
                      children: actions,
                    ),
                  ),
                ),
              ),
      );
    }
    // A page pushed inside the Settings form keeps the band as its toolbar:
    // a small back button and its title start the column instead.
    if (showLeading && leading == null && MornyeSettingsForm.of(context)) {
      final actions = this.actions;
      return SliverToBoxAdapter(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final column = settingsFormColumn(constraints.maxWidth);
            return Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                column.left + SettingsFormMetrics.edge,
                12,
                column.right,
                14,
              ),
              child: _formGlyphButtons(
                context,
                Row(
                  spacing: 4,
                  children: [
                    AppIconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).backButtonTooltip,
                      onPressed: onBack ?? () => Navigator.maybePop(context),
                      icon: const AppIcon.adaptive(Icons.arrow_back),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    ...?actions,
                  ],
                ),
              ),
            );
          },
        ),
      );
    }
    // Mornye desktop pages take a 52pt toolbar with a small title.
    if (_showLeading && context.isMornye && isDesktopPlatform) {
      return _MornyeDesktopToolbar(
        title: title,
        actions: actions,
        band: desktopBand,
        center: desktopCenter,
        leading: showLeading
            ? leading ??
                  MornyeToolbarDisc(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).backButtonTooltip,
                    icon: Icons.arrow_back,
                    onPressed: onBack ?? () => Navigator.pop(context),
                  )
            : null,
      );
    }
    // Short landscape windows give the large title less headroom so content
    // starts higher; a Material tab root does so in portrait too.
    final screenSize = MediaQuery.sizeOf(context);
    final shortened =
        screenSize.height < screenSize.width &&
            screenSize.height < _lowWindowHeight
        ? tokens.headerExpandedHeight - 24
        : tokens.headerExpandedHeight;
    // A back button needs the full phone header: the shorter desktop and
    // landscape headers left the large title touching it. A short window,
    // as a flip phone's cover screen, keeps the title in the toolbar.
    final materialPhone = !context.isMornye && !isDesktopPlatform;
    final wideTitleSize = materialPhone
        ? _materialTitleSize
        : tokens.headerExpandedTitleSize;
    final wideTitleStyle = TextStyle(
      fontSize: wideTitleSize,
      height: materialPhone ? _materialTitleLineHeight / wideTitleSize : null,
      fontWeight: FontWeight.bold,
      // A Mornye computer spaces the title as the reference app's (+0.4pt).
      letterSpacing: materialPhone
          ? _materialTitleTracking
          : !context.isMornye
          ? null
          : isDesktopPlatform
          ? 0.4
          : -0.7,
      color: colorScheme.onSurface,
    );
    // A Mornye tab root on a phone has nothing in its toolbar row, so the
    // large title starts right under the status bar, as on iOS.
    final titleLed =
        context.isMornye &&
        !isDesktopPlatform &&
        !_showLeading &&
        (actions?.isEmpty ?? true);
    // A page a tablet's sidebar opened has no back button, which leaves its
    // title the toolbar's row, as high as a tab root's.
    final inRow =
        context.isMornye &&
        !isDesktopPlatform &&
        _showLeading &&
        leading == null &&
        SidebarRootPage.of(context);
    late final lineHeight = _titleLineHeight(context, title, wideTitleStyle);
    // A Material computer's pane is shorter than its window: its roots keep
    // the large title as its pushed pages do, at any Interface size.
    final shortWindow =
        isShortWindow(screenSize) && (context.isMornye || !isDesktopPlatform);
    final expandedHeight = shortWindow
        ? kToolbarHeight
        : titleLed || inRow
        ? math.max(kToolbarHeight, _tabRootTopGap + lineHeight + tokens.gapLg)
        : showLeading
        ? math.max(shortened, AppTokens.standard.headerExpandedHeight)
        : context.isMornye && isDesktopPlatform
        ? shortened - _mornyeDesktopRootLift
        : shortened;
    // A Mornye computer's tab root keeps no bar either: its title leaves
    // with the page, as on the reference app's Home and Radio.
    final desktopRoot =
        context.isMornye &&
        isDesktopPlatform &&
        !_showLeading &&
        (actions?.isEmpty ?? true);
    // Only its own toolbar row stays, when it has one.
    final toolbar = desktopRoot ? desktopToolbar : null;
    final toolbarExtent = toolbar == null ? 0.0 : _MornyeDesktopToolbar.height;
    final maxHeight = toolbar == null
        ? expandedHeight + (titleLed ? 0 : topPadding)
        : math.max(
            expandedHeight + topPadding,
            toolbarExtent + lineHeight + tokens.gapLg,
          );
    // That title is part of its page: it keeps its size and leaves with the
    // page, and only the status bar's band stays.
    final scrollsAway =
        (titleLed || desktopRoot) && (toolbar != null || !shortWindow);
    // With the window buttons in the page's top row, that row frosts what
    // scrolls under them.
    final frostedRow = desktopRoot && desktopOwnTitleBarFor(context)
        ? desktopTitleBarHeightFor(context)
        : 0.0;
    final edgeInset = detailHeaderEdgeInset(context);
    // A Mornye phone's page controls float on glass with plain glyphs, as
    // the system's toolbar buttons do.
    final barGlass = _showLeading && context.isMornye && !isDesktopPlatform;
    final contentOffset = alignToContent
        ? contentInset ?? wideListInset(context)
        : 0.0;
    final contentMargin =
        (context.isMornye ? mornyePageMargin() : _contentMargin) +
        contentOffset;
    final trailingInset = edgeInset + contentOffset;
    final titleEnd = titleTrailing == null
        ? tokens.gapLg +
              (inRow ? (actions?.length ?? 0) * _barButton + tokens.gapLg : 0)
        : trailingInset +
              (titleTrailingWidth ?? _titleTrailingExtent) +
              tokens.gapSm;

    Widget trailingButton(double scale) => PositionedDirectional(
      end: trailingInset,
      bottom: tokens.gapLg + (lineHeight * scale - _titleTrailingExtent) / 2,
      width: titleTrailingWidth ?? _titleTrailingExtent,
      height: _titleTrailingExtent,
      child: Align(
        alignment: titleTrailingWidth == null
            ? Alignment.center
            : AlignmentDirectional.centerEnd,
        child: titleTrailing,
      ),
    );
    if (scrollsAway) {
      final band = MediaQuery.paddingOf(context).top;
      // A phone's page shows through the status bar's band, faded so the
      // status icons stay legible, as it scrolls under iOS's status bar.
      final seeThrough = titleLed && band > 0;
      // The large title reaches the bar before the page under it does. Clear
      // at rest also where the title starts within the bar.
      Widget frost(double extent) => TopBarFrost(
        lead: math.min(
          tokens.gapLg + lineHeight,
          math.max(0, maxHeight - extent),
        ),
      );
      Widget fadesUnder(double row, Widget child) => _FadesUnderRow(
        row: row,
        line: lineHeight,
        below: tokens.gapLg,
        child: child,
      );
      Widget clipped(Widget child) =>
          ClipRect(clipper: _BelowBand(band + toolbarExtent), child: child);
      final heading = Stack(
        children: [
          PositionedDirectional(
            start: contentMargin,
            end: titleEnd,
            bottom: tokens.gapLg,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                header: true,
                namesRoute: switch (Theme.of(context).platform) {
                  TargetPlatform.iOS || TargetPlatform.macOS => false,
                  _ => true,
                },
                // A phone's title shrinks before it ellipsizes, as a larger
                // Interface size leaves it less room beside its controls.
                child: LayoutBuilder(
                  builder: (context, constraints) => Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge!.merge(
                      titleLed
                          ? _fitTitle(
                              context,
                              title,
                              wideTitleStyle,
                              room: constraints.maxWidth,
                              floor: tokens.headerCollapsedTitleSize,
                              lineHeight: lineHeight,
                            )
                          : wideTitleStyle,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ),
          if (titleTrailing != null) trailingButton(1),
        ],
      );
      if (toolbar == null && frostedRow > 0) {
        return SliverAppBar(
          expandedHeight: maxHeight,
          toolbarHeight: 0,
          collapsedHeight: frostedRow,
          pinned: true,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          flexibleSpace: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: fadesUnder(frostedRow, heading)),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: frostedRow,
                child: frost(frostedRow),
              ),
            ],
          ),
        );
      }
      final clear = seeThrough || toolbar != null;
      final extent = band + toolbarExtent;
      return SliverAppBar(
        expandedHeight: maxHeight,
        toolbarHeight: 0,
        collapsedHeight: toolbarExtent,
        pinned: true,
        backgroundColor: clear ? Colors.transparent : colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: clear ? 0 : null,
        scrolledUnderElevation: clear ? 0 : null,
        // A clear bar would read as dark: the icons follow the page instead.
        systemOverlayStyle: clear ? statusIconsOver(colorScheme.surface) : null,
        automaticallyImplyLeading: false,
        flexibleSpace: !clear
            ? clipped(heading)
            : BarBlurBuilder(
                builder: (context, blur) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      // Without blur the title ends at the bar's edge.
                      child: blur
                          ? fadesUnder(extent, heading)
                          : clipped(heading),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: extent,
                      child: IgnorePointer(
                        key: toolbar == null ? statusBarFadeKey : null,
                        child: blur || toolbar != null
                            ? frost(extent)
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const [0, 0.5, 1],
                                    colors: [
                                      for (final alpha in const <double>[
                                        0.92,
                                        0.7,
                                        0,
                                      ])
                                        colorScheme.surface.withValues(
                                          alpha: alpha,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                    ),
                    if (toolbar != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: toolbarExtent,
                        child: toolbar,
                      ),
                  ],
                ),
              ),
      );
    }
    // A refreshed Material page passes under its bar, which frosts it, on a
    // phone, a tablet or a computer alike.
    final refreshed = materialRefreshedLayout(context);
    final ownLeading = leading;
    final leadingButton = !showLeading
        ? null
        // Expressive app bars hold navigation in a tonal circle.
        : ownLeading == null && !context.isMornye
        ? BarBackButton(
            onPressed: onBack ?? () => Navigator.pop(context),
            leavesPage: onBack == null,
          )
        : BarDiscTarget(
            enabled: barGlass && ownLeading == null,
            inset: tokens.gapLg,
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                start: barGlass ? tokens.gapLg : edgeInset,
              ),
              child: _onBarGlass(
                barGlass,
                ownLeading == null
                    ? AppIconButton(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        icon: const AppIcon.adaptive(Icons.arrow_back),
                        onPressed: onBack ?? () => Navigator.pop(context),
                      )
                    // A page's own control, as a selection's close, joins the
                    // bar's circles.
                    : refreshed
                    ? barLeadingCircle(
                        AppIconButtonTone(
                          style: barControlStyle(colorScheme),
                          child: ownLeading,
                        ),
                      )
                    : ownLeading,
              ),
            ),
          );
    if (refreshed && !shortWindow) {
      return _latchHeader(
        context,
        maxHeight: maxHeight,
        titleStyle: Theme.of(
          context,
        ).textTheme.titleLarge!.merge(wideTitleStyle),
        contentMargin: contentMargin,
        edgeInset: edgeInset,
        trailingInset: trailingInset,
        leading: leadingButton == null ? null : _fading(leadingButton),
      );
    }
    // As in iOS, the large title leaves with the page and a small one comes
    // in at the middle of the bar, unless a tablet's tabs lie there.
    final centersSmallTitle =
        barGlass && !MornyeTabletScope.underTabsOf(context);
    // The page passes under the bar, which frosts it, in either style.
    final frosted = pagesPassUnderBars;
    final header = SliverAppBar(
      expandedHeight: maxHeight,
      collapsedHeight: kToolbarHeight,
      floating: false,
      pinned: true,
      backgroundColor: frosted ? Colors.transparent : colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: frosted ? 0 : null,
      // A clear Mornye bar would read as dark, as its theme names no icons.
      systemOverlayStyle: frosted && context.isMornye
          ? statusIconsOver(colorScheme.surface)
          : null,
      automaticallyImplyLeading: false,
      leadingWidth: !showLeading
          ? null
          : barGlass
          ? tokens.gapLg + _barButton
          : kToolbarHeight + edgeInset,
      leading: leadingButton == null ? null : _fading(leadingButton),
      actionsPadding: EdgeInsetsDirectional.only(
        // Without a way back at its start, a tablet's bar ends with the
        // content of its page.
        end: !showLeading && MornyeTabletScope.maybeOf(context) != null
            ? mornyePageMargin() + contentOffset
            : barGlass
            ? tokens.gapLg
            : edgeInset,
      ),
      actions: barGlass
          ? _barActions(actions)
          : refreshed
          ? barActions(context, actions)?.map(_fading).toList()
          : actions,
      centerTitle: centersSmallTitle ? true : null,
      title: centersSmallTitle ? _SmallBarTitle(title) : null,
      flexibleSpace: LayoutBuilder(
        builder: (context, constraints) {
          // SliverAppBar adds the platform's actual top safe-area inset to its
          // extents. Deriving the collapse ratio from our requested heights
          // left notched iPhones looking almost fully expanded even after the
          // toolbar had collapsed, so the large title occupied the back
          // button's space. Read the resolved sliver geometry instead.
          final settings = context
              .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
          final minExtent = settings?.minExtent ?? kToolbarHeight;
          final maxExtent = settings?.maxExtent ?? maxHeight;
          final currentExtent =
              settings?.currentExtent ?? constraints.maxHeight;
          final extentDelta = maxExtent - minExtent;
          final expandRatio = extentDelta > 0
              ? ((currentExtent - minExtent) / extentDelta).clamp(0.0, 1.0)
              : 0.0;
          final leftPadding = showLeading && !centersSmallTitle
              ? (_leadingClearance + edgeInset) -
                    (((_leadingClearance + edgeInset) - contentMargin) *
                        expandRatio)
              : contentMargin;
          // A long phone title, as a greeting or a computer's name, shrinks
          // toward the collapsed size before it ellipsizes.
          final titleRoom = constraints.maxWidth - contentMargin - titleEnd;
          final mornyeFit = context.isMornye && !isDesktopPlatform
              ? _fitTitle(
                  context,
                  title,
                  wideTitleStyle,
                  room: titleRoom,
                  floor: tokens.headerCollapsedTitleSize,
                  lineHeight: lineHeight,
                )
              : null;
          final titleWidth = materialPhone && titleRoom > 0
              ? _titleExtent(context, title, wideTitleStyle).width
              : 0.0;
          final expandedTitleSize =
              mornyeFit?.fontSize ??
              (titleWidth > titleRoom
                  ? math.max(
                      tokens.headerCollapsedTitleSize,
                      (_materialTitleSize * titleRoom / titleWidth)
                          .floorToDouble(),
                    )
                  : wideTitleSize);
          final expandedTitleStyle =
              mornyeFit ??
              (expandedTitleSize == wideTitleSize
                  ? wideTitleStyle
                  : wideTitleStyle.copyWith(
                      fontSize: expandedTitleSize,
                      height: _materialTitleLineHeight / expandedTitleSize,
                    ));
          final fontSize =
              tokens.headerCollapsedTitleSize +
              (expandedTitleSize - tokens.headerCollapsedTitleSize) *
                  expandRatio;
          final collapsedTitleStyle = TextStyle(
            fontSize: tokens.headerCollapsedTitleSize,
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          );
          Widget titleText(TextStyle style) => Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
          // Render crisp native glyphs at both resting states and picture-scale
          // the expanded title during intermediate collapse frames so scrolling
          // does not rebuild the GPU glyph atlas at a new font size each frame.
          final Widget titleWidget;
          if (centersSmallTitle) {
            titleWidget = Opacity(
              opacity: _SmallBarTitle.largeOpacity(expandRatio),
              alwaysIncludeSemantics: expandRatio > 0.001,
              child: titleText(expandedTitleStyle),
            );
          } else if (expandRatio <= 0.001) {
            titleWidget = titleText(collapsedTitleStyle);
          } else if (expandRatio >= 0.999) {
            titleWidget = titleText(expandedTitleStyle);
          } else {
            final scale = fontSize / expandedTitleSize;
            // Tracking eases out with the collapse, as drawn after the
            // scale, so the collapsed style takes over without a jump.
            final tracking = materialPhone ? _materialTitleTracking : -0.7;
            final scaledTitleStyle =
                (context.isMornye || materialPhone) && scale > 0
                ? expandedTitleStyle.copyWith(
                    letterSpacing: tracking * expandRatio / scale,
                  )
                : expandedTitleStyle;
            titleWidget = LayoutBuilder(
              builder: (context, titleConstraints) {
                final text = titleText(scaledTitleStyle);
                if (!titleConstraints.maxWidth.isFinite || scale <= 0) {
                  return Transform.scale(
                    scale: scale,
                    alignment: AlignmentDirectional.bottomStart,
                    filterQuality: FilterQuality.low,
                    child: text,
                  );
                }
                return Transform.scale(
                  scale: scale,
                  alignment: AlignmentDirectional.bottomStart,
                  filterQuality: FilterQuality.low,
                  child: OverflowBox(
                    alignment: AlignmentDirectional.bottomStart,
                    minWidth: 0,
                    maxWidth: titleConstraints.maxWidth / scale,
                    fit: OverflowBoxFit.deferToChild,
                    child: text,
                  ),
                );
              },
            );
          }

          final flexibleBar = FlexibleSpaceBar(
            centerTitle: false,
            expandedTitleScale: 1.0,
            titlePadding: EdgeInsetsDirectional.only(
              start: leftPadding,
              // A long greeting ellipsizes before it reaches the avatar, and
              // a collapsed title before a tablet's tabs.
              end: !_showLeading || expandRatio >= 1
                  ? titleEnd
                  : lerpDouble(
                      MornyeTabletScope.titleEnd(context, titleEnd),
                      titleEnd,
                      expandRatio,
                    )!,
              bottom: tokens.gapLg,
            ),
            title: MornyePickFade(
              amount: 1 - expandRatio,
              child: Semantics(header: true, child: titleWidget),
            ),
          );
          final bar = titleTrailing == null
              ? flexibleBar
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    flexibleBar,
                    trailingButton(fontSize / expandedTitleSize),
                  ],
                );
          if (frosted) {
            return FrostedBarSpace(
              behind: true,
              page: opacity,
              yields: headBelow,
              child: _fading(bar),
            );
          }
          // A tablet's bar stays on the page colour when collapsed.
          if (context.isMornye || materialPhone) return bar;
          // Collapsed desktop bars sit on a container tone, like a
          // scrolled-under app bar, and fade back to the surface on expand.
          return ColoredBox(
            color: Color.lerp(
              colorScheme.surfaceContainer,
              colorScheme.surface,
              expandRatio,
            )!,
            child: bar,
          );
        },
      ),
    );
    // The frosted toolbar controls sit side by side, so they can share a
    // single blur. A moving title action may pass under one of the controls.
    return barGlass && titleTrailing == null
        ? BackdropGroup(child: header)
        : DesktopTopRow(trailing: edgeInset, child: header);
  }

  Widget _fading(Widget child) => opacity == kAlwaysCompleteAnimation
      ? child
      : FadeTransition(opacity: opacity, child: child);

  /// Out of reach, and unsaid, until it starts to come in.
  Widget _rising(Widget child) => arrival == kAlwaysCompleteAnimation
      ? child
      : AnimatedBuilder(
          animation: arrival,
          child: child,
          builder: (context, child) {
            final hidden = arrival.value <= 0;
            return ExcludeFocus(
              excluding: hidden,
              child: IgnorePointer(
                ignoring: hidden,
                child: ExcludeSemantics(
                  excluding: hidden,
                  child: Opacity(
                    opacity: arrival.value.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - arrival.value)),
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
        );

  /// A Material phone's header: the large [title] leaves with the page,
  /// under the pinned row, and once its middle has passed under the row the
  /// row's word comes into focus on the latch's spring. With a [markTitle]
  /// the app's mark holds that place at rest and turns into that word.
  /// [titleTrailing] ends the row, after [actions].
  Widget _latchHeader(
    BuildContext context, {
    required double maxHeight,
    required TextStyle titleStyle,
    required double contentMargin,
    required double edgeInset,
    required double trailingInset,
    required Widget? leading,
  }) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final band = MediaQuery.paddingOf(context).top;
    final markTitle = this.markTitle;
    final wordStyle = theme.textTheme.titleLarge!.merge(
      TextStyle(
        fontSize: tokens.headerCollapsedTitleSize,
        fontWeight: FontWeight.bold,
        color: colorScheme.onSurface,
      ),
    );
    final trailing = titleTrailing;
    final trailingWidth = titleTrailingWidth ?? _titleTrailingExtent;
    // A shrunk long line keeps the same line height.
    final line = _titleExtent(context, title, titleStyle);
    final lineHeight = line.height;
    // The controls center on the line, which keeps its place.
    final headingEnd = this.headingEnd;
    final headingRow = headingEnd == null
        ? lineHeight
        : math.max(lineHeight, _headingEndExtent);
    // A tab root in a short portrait window, as a small phone or a large
    // Interface size makes, sets its large line right under the row.
    final size = MediaQuery.sizeOf(context);
    final low =
        leading == null &&
        !isDesktopPlatform &&
        size.height >= size.width &&
        size.height < _lowWindowHeight;
    // At rest the large line paints whole below the row, also where a short
    // landscape, computer or scaled header would tuck it under. The window
    // buttons, taller than the row at a small Interface size, also need the
    // line's controls whole below them.
    final buttons = desktopOwnTitleBarFor(context)
        ? desktopTitleBarHeightFor(context)
        : 0.0;
    final underRow = math.max(
      kToolbarHeight + tokens.gapLg + lineHeight,
      buttons + tokens.gapLg + (headingRow + lineHeight) / 2,
    );
    final expandedHeight = low ? underRow : math.max(maxHeight, underRow);
    // Scrolled this far, the large line's middle is under the row.
    final latchAt =
        expandedHeight - kToolbarHeight - tokens.gapLg - lineHeight / 2;
    // The line fits the width of its slot. Only its opacity depends on the
    // changing height of the bar, including when the word takes over.
    final bar = band + kToolbarHeight;
    final titleSize = titleStyle.fontSize!;
    final heading = LayoutBuilder(
      builder: (context, constraints) {
        // A long line shrinks toward the bar's size before it ellipsizes.
        final room = constraints.maxWidth;
        final fontSize = line.width > room
            ? math.max(
                tokens.headerCollapsedTitleSize,
                (titleSize * room / line.width).floorToDouble(),
              )
            : titleSize;
        return Text(
          title,
          style: fontSize == titleSize
              ? titleStyle
              : titleStyle.copyWith(
                  fontSize: fontSize,
                  height: switch (titleStyle.height) {
                    null => null,
                    final height => height * titleSize / fontSize,
                  },
                ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );

    final fadingHeading = Semantics(
      header: true,
      namesRoute: switch (theme.platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => false,
        _ => true,
      },
      child: _FadesUnderRow(
        row: bar,
        line: lineHeight,
        below: tokens.gapLg,
        child: heading,
      ),
    );

    Widget fadingHeadingEnd(BuildContext context) {
      final opacity = _FadesUnderRow.opacityOf(
        context,
        row: bar,
        line: lineHeight,
        below: tokens.gapLg,
      );
      return ExcludeFocus(
        excluding: opacity == 0,
        child: IgnorePointer(
          ignoring: opacity == 0,
          child: Opacity(opacity: opacity, child: headingEnd),
        ),
      );
    }

    final note = headingNote;
    final notedHeading = note == null
        ? fadingHeading
        : Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(child: fadingHeading),
              SizedBox(width: tokens.gapMd),
              _FadesUnderRow(
                row: bar,
                line: lineHeight,
                below: tokens.gapLg,
                child: note,
              ),
            ],
          );

    final flexibleSpace = FrostedBarSpace(
      lead: tokens.gapLg + lineHeight,
      page: opacity,
      yields: headBelow,
      child: _fading(
        Stack(
          children: [
            Positioned(
              top: bar,
              left: 0,
              right: 0,
              bottom: 0,
              child: ground == kAlwaysCompleteAnimation
                  ? ColoredBox(color: colorScheme.surface)
                  : FadeTransition(
                      opacity: ground,
                      child: ColoredBox(color: colorScheme.surface),
                    ),
            ),
            PositionedDirectional(
              start: contentMargin,
              end: headingEnd == null ? tokens.gapLg : _contentMargin,
              bottom: tokens.gapLg - (headingRow - lineHeight) / 2,
              height: headingEnd == null ? null : headingRow,
              child: _rising(
                Row(
                  children: [
                    if (headingEndFills)
                      fadingHeading
                    else
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: notedHeading,
                        ),
                      ),
                    if (headingEnd != null) ...[
                      SizedBox(width: tokens.gapXl),
                      if (headingEndFills)
                        Expanded(child: Builder(builder: fadingHeadingEnd))
                      else
                        Builder(builder: fadingHeadingEnd),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final barEnd = trailing == null ? edgeInset : trailingInset;
    final header = SliverLayoutInfoBuilder<bool>(
      select: (constraints) =>
          constraints.scrollOffset > 0 && constraints.scrollOffset >= latchAt,
      builder: (context, latched) => MarkTitleLatch(
        latched: latched,
        builder: (context, progress) => SliverAppBar(
          expandedHeight: expandedHeight,
          collapsedHeight: kToolbarHeight,
          pinned: true,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          // The large line is the page's one heading.
          excludeHeaderSemantics: true,
          leadingWidth: leading == null ? null : kToolbarHeight + edgeInset,
          leading: leading,
          centerTitle: false,
          titleSpacing: leading == null ? contentMargin : 0,
          title: _fading(
            ExcludeSemantics(
              child: _WordWhileLatching(
                progress: progress,
                // A wide window's rail or sidebar already carries the app;
                // there the word arrives alone.
                mark: markTitle != null && materialPhoneLayout(context),
                word: Text(
                  markTitle ?? title,
                  style: wordStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          actionsPadding: EdgeInsetsDirectional.only(end: barEnd),
          actions: [
            ...?barActions(context, actions)?.map(_fading),
            if (trailing != null)
              // A picture gives way slightly to the word.
              _fading(
                ScaleTransition(
                  scale: progress.drive(
                    Tween(begin: 1.0, end: _trailingLatchedScale),
                  ),
                  child: SizedBox(
                    width: trailingWidth,
                    height: _titleTrailingExtent,
                    child: Align(
                      alignment: titleTrailingWidth == null
                          ? Alignment.center
                          : AlignmentDirectional.centerEnd,
                      child: RepaintBoundary(child: trailing),
                    ),
                  ),
                ),
              ),
          ],
          flexibleSpace: flexibleSpace,
        ),
      ),
    );
    return DesktopTopRow(trailing: barEnd, child: header);
  }
}

/// Fades a header's large title out as it passes under the pinned [row].
class _FadesUnderRow extends StatelessWidget {
  const _FadesUnderRow({
    required this.row,
    required this.line,
    required this.below,
    required this.child,
  });

  final double row;

  /// The title's line height, and the space under it in the header.
  final double line;
  final double below;
  final Widget child;

  static double opacityOf(
    BuildContext context, {
    required double row,
    required double line,
    required double below,
  }) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>()!;
    // Whole at rest, also where it starts within the row.
    final under = math.min(
      row - (settings.currentExtent - below - line),
      settings.maxExtent - settings.currentExtent,
    );
    return (1 - (under / line - 0.25) / 0.65).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final opacity = opacityOf(context, row: row, line: line, below: below);
    return IgnorePointer(
      ignoring: opacity == 0,
      child: Opacity(
        opacity: opacity,
        // Still the page's heading for a screen reader.
        alwaysIncludeSemantics: true,
        child: child,
      ),
    );
  }
}

/// The bar's [MarkTitle]. Without the mark nothing is painted at rest, so the
/// word leaves the tree there and the large line is the page's one title.
class _WordWhileLatching extends StatefulWidget {
  const _WordWhileLatching({
    required this.progress,
    required this.mark,
    required this.word,
  });

  final Animation<double> progress;
  final bool mark;
  final Text word;

  @override
  State<_WordWhileLatching> createState() => _WordWhileLatchingState();
}

class _WordWhileLatchingState extends State<_WordWhileLatching> {
  late bool _moved = widget.progress.value > 0;

  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_follow);
  }

  @override
  void didUpdateWidget(_WordWhileLatching oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(widget.progress, oldWidget.progress)) return;
    oldWidget.progress.removeListener(_follow);
    widget.progress.addListener(_follow);
    _moved = widget.progress.value > 0;
  }

  @override
  void dispose() {
    widget.progress.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final moved = widget.progress.value > 0;
    if (moved != _moved) setState(() => _moved = moved);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.mark && !_moved) return const SizedBox.shrink();
    return MarkTitle(
      progress: widget.progress,
      mark: widget.mark,
      child: widget.word,
    );
  }
}

/// Marks a page that a sidebar link opened in place of its section's root:
/// its header has nothing to go back to.
class SidebarRootPage extends InheritedWidget {
  const SidebarRootPage({super.key, this.active = true, required super.child});

  /// False while a tablet shows its tabs instead of the sidebar, where the
  /// page needs its way back.
  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SidebarRootPage>()?.active ??
      false;

  @override
  bool updateShouldNotify(SidebarRootPage oldWidget) =>
      active != oldWidget.active;
}

/// The Mornye desktop page toolbar, as in the reference app: a pinned 52pt
/// row, optionally on a band a step lighter than the page with a hairline
/// under it, a 13pt secondary title and round glass buttons.
class _MornyeDesktopToolbar extends StatelessWidget {
  const _MornyeDesktopToolbar({
    required this.title,
    required this.actions,
    required this.leading,
    required this.band,
    this.center,
  });

  static const double height = 52;

  /// Room after the last button.
  static const double _trailing = 8;

  final String title;
  final List<Widget>? actions;
  final Widget? leading;
  final bool band;
  final Widget? center;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: desktopWindowActive,
    builder: (context, active, _) => _build(context, active),
  );

  Widget _build(BuildContext context, bool active) {
    final colorScheme = Theme.of(context).colorScheme;
    // The reference app's toolbar buttons show no tooltip. A hover delay
    // that never ends hides them and, unlike TooltipVisibility, keeps their
    // labels for screen readers.
    return TooltipTheme(
      data: TooltipTheme.of(
        context,
      ).copyWith(waitDuration: const Duration(days: 1)),
      child: DesktopTopRow(
        trailing: _trailing,
        child: _bar(context, colorScheme, active),
      ),
    );
  }

  Widget _bar(BuildContext context, ColorScheme colorScheme, bool active) {
    return SliverAppBar(
      pinned: true,
      toolbarHeight: height,
      // The page passes under the bar, which frosts it.
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      systemOverlayStyle: statusIconsOver(colorScheme.surface),
      automaticallyImplyLeading: false,
      shape: band
          ? Border(
              bottom: BorderSide(
                color: colorScheme.onSurface.withValues(alpha: 0.07),
                width: 0.5,
              ),
            )
          : null,
      leadingWidth: leading == null ? 0 : 8 + MornyeToolbarDisc.size + 4,
      leading: leading == null
          ? null
          : Padding(
              padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
              child: Center(child: leading),
            ),
      flexibleSpace: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            // Its edge stays, as on a Mac: rows as dense as a table's would
            // run into the title under a soft one.
            child: TopBarFrost(
              band: band
                  ? Color.alphaBlend(
                      colorScheme.onSurface.withValues(alpha: 0.035),
                      colorScheme.surface,
                    )
                  : colorScheme.surface,
            ),
          ),
          if (center != null) Positioned.fill(child: Center(child: center)),
        ],
      ),
      centerTitle: false,
      titleSpacing: leading == null ? 17 : 8,
      title: Semantics(
        header: true,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurfaceVariant.withValues(
              alpha: active ? 1 : 0.5,
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsetsDirectional.only(end: _trailing),
      actions: actions == null
          ? null
          : [
              IconButtonTheme(
                data: IconButtonThemeData(
                  style: MornyeToolbarDisc.style(colorScheme, active: active),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (index, action) in actions!.indexed) ...[
                      if (index > 0) const SizedBox(width: 9),
                      action,
                    ],
                  ],
                ),
              ),
            ],
    );
  }
}

/// Toolbar controls of a Mornye phone page on one glass shape, round for a
/// single control, with their glyphs in the page's text color.
class _BarGlass extends StatelessWidget {
  const _BarGlass({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => IconButtonTheme(
    data: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        minimumSize: const Size.square(AppSliverHeader._barButton),
        iconSize: 22,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ).merge(IconButtonTheme.of(context).style),
    ),
    child: MornyeActionCapsule(
      inset: children.length > 1 ? 2 : 0,
      children: children,
    ),
  );
}

/// The small title in the middle of a Mornye phone's bar. It comes in once
/// the large title under it has faded on its way behind the bar.
class _SmallBarTitle extends StatelessWidget {
  const _SmallBarTitle(this.title);

  final String title;

  /// How visible the large title is while [ratio] of its room is still open.
  static double largeOpacity(double ratio) =>
      const Interval(0.45, 0.85).transform(ratio);

  static double _smallOpacity(double ratio) =>
      1 - const Interval(0, 0.3).transform(ratio);

  @override
  Widget build(BuildContext context) {
    final space = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final room = space == null ? 0.0 : space.maxExtent - space.minExtent;
    final ratio = room > 0
        ? ((space!.currentExtent - space.minExtent) / room).clamp(0.0, 1.0)
        : 0.0;
    final opacity = _smallOpacity(ratio);
    if (opacity == 0) return const SizedBox.shrink();
    return ExcludeSemantics(
      // The large title speaks until it is gone.
      excluding: ratio > 0.001,
      child: Semantics(
        header: true,
        child: Opacity(
          opacity: opacity,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.titleLarge?.fontFamily,
              fontSize: context.tokens.headerCollapsedTitleSize,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.4,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// A slot with one of Mornye's 44 pt glass discs, such as a bar's back: its
/// tap target and semantic box grow to 48 dp around the disc as drawn.
class BarDiscTarget extends SingleChildRenderObjectWidget {
  const BarDiscTarget({
    super.key,
    required this.enabled,
    required this.inset,
    required super.child,
  });

  final bool enabled;

  /// The disc's start inset in the slot.
  final double inset;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBarDiscTarget(enabled, inset, Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderBarDiscTarget)
      ..enabled = enabled
      ..inset = inset
      ..textDirection = Directionality.of(context);
  }
}

class _RenderBarDiscTarget extends RenderProxyBox {
  _RenderBarDiscTarget(this._enabled, this._inset, this._textDirection);

  bool _enabled;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    markNeedsSemanticsUpdate();
  }

  double _inset;
  set inset(double value) {
    if (_inset == value) return;
    _inset = value;
    markNeedsSemanticsUpdate();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsSemanticsUpdate();
  }

  /// The drawn disc, centred in the slot's height.
  Rect get _disc {
    const side = AppSliverHeader._barButton;
    final left = _textDirection == TextDirection.ltr
        ? _inset
        : size.width - _inset - side;
    return Rect.fromLTWH(left, (size.height - side) / 2, side, side);
  }

  Rect get _target => Rect.fromCenter(
    center: _disc.center,
    width: math.max(kMinInteractiveDimension, _disc.width),
    height: math.max(kMinInteractiveDimension, _disc.height),
  );

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!_enabled) return super.hitTest(result, position: position);
    if (!_target.contains(position)) return false;
    // A touch beside the disc is passed on as one at its nearest edge.
    final disc = _disc.deflate(0.5);
    final inside = Offset(
      position.dx.clamp(disc.left, disc.right),
      position.dy.clamp(disc.top, disc.bottom),
    );
    if (!hitTestChildren(result, position: inside)) return false;
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  Rect get semanticBounds => _enabled ? _target : super.semanticBounds;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (!_enabled) return;
    // One node, the button's, over the whole target.
    config
      ..isSemanticBoundary = true
      ..isMergingSemanticsOfDescendants = true;
  }
}

/// A round glass toolbar button of the Mornye desktop toolbar.
class MornyeToolbarDisc extends StatelessWidget {
  const MornyeToolbarDisc({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  static const double size = 37;

  /// The disc's look, for icon buttons placed in the toolbar. An inactive
  /// window ([active] false) flattens the fill and grays the glyph.
  static ButtonStyle style(ColorScheme colorScheme, {bool active = true}) {
    final dark = colorScheme.brightness == Brightness.dark;
    final rest = (dark ? 0.1 : 0.05) * (active ? 1 : 0.7);
    return IconButton.styleFrom(
      fixedSize: const Size.square(size),
      minimumSize: const Size.square(size),
      padding: EdgeInsets.zero,
      iconSize: 17,
      foregroundColor: colorScheme.onSurface.withValues(
        alpha: active ? 1 : 0.26,
      ),
      splashFactory: NoSplash.splashFactory,
      animationDuration: Duration.zero,
      shape: CircleBorder(
        side: BorderSide(
          color: Colors.black.withValues(alpha: dark ? 0.6 : 0.1),
          width: 0.5,
        ),
      ),
    ).copyWith(
      // Hover lights the disc a step in one frame and a press keeps that
      // look, with no fade.
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => colorScheme.onSurface.withValues(
          alpha:
              states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.pressed)
              ? rest + (1 - rest) * 0.1
              : rest,
        ),
      ),
    );
  }

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: desktopWindowActive,
    builder: (context, active, _) => IconButton(
      tooltip: tooltip,
      style: style(Theme.of(context).colorScheme, active: active),
      icon: AppIcon.adaptive(icon),
      onPressed: onPressed,
    ),
  );
}

/// Everything under a band of [height] at the top.
class _BelowBand extends CustomClipper<Rect> {
  const _BelowBand(this.height);

  final double height;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, math.min(height, size.height), size.width, size.height);

  @override
  bool shouldReclip(_BelowBand oldClipper) => height != oldClipper.height;
}
