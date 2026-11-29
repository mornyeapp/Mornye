import 'dart:math' as math;

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/app_bar_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// The collapsing header used by every top-level tab and every settings-style
/// sub-page.
///
/// Expanded titles use [AppTokens.headerExpandedTitleSize].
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
  }) : leading = null,
       onBack = null,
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
  }) : contentInset = null,
       titleTrailing = null,
       titleTrailingWidth = null,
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

  /// Lines the expanded title up with content centered by [wideListInset] on
  /// tablets. Full-bleed pages (carousels, grids) keep it at the screen edge.
  final bool alignToContent;

  /// The content's own side inset, when it is not [wideListInset].
  final double? contentInset;

  final bool _showLeading;

  /// Left inset of the collapsed title when a leading button is present: enough
  /// to clear a 48dp icon button plus the 8dp toolbar margin.
  static const double _leadingClearance = 56;

  /// Content margin the expanded title aligns to.
  static const double _contentMargin = 24;

  /// Square slot for [titleTrailing]: a 44pt avatar in a 56pt touch target.
  static const double _titleTrailingExtent = 56;

  /// Air between the status bar and a Mornye tab root's large title.
  static const double _tabRootTopGap = 6;

  static final _titleLineHeightCache = <Object, double>{};

  /// Height of the title's line, which [titleTrailing] centers on. The title
  /// inherits the style [FlexibleSpaceBar] gives it under Material 3.
  static double _titleLineHeight(
    BuildContext context,
    String text,
    TextStyle style,
  ) {
    final resolvedStyle = Theme.of(context).textTheme.titleLarge!.merge(style);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final key = (text, resolvedStyle, direction, scaler, locale);
    final cached = _titleLineHeightCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(text: text, style: resolvedStyle),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    if (_titleLineHeightCache.length >= 32) {
      _titleLineHeightCache.remove(_titleLineHeightCache.keys.first);
    }
    _titleLineHeightCache[key] = height;
    return height;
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
        actions: actions,
        alignToContent: alignToContent,
      );
    }
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    final topPadding = normalizedHeaderTopPadding(context);
    // A page at the root of a nested navigator, such as the desktop settings
    // detail pane, has nothing to go back to.
    final showLeading =
        _showLeading && (leading != null || !_isNestedNavigatorRoot(context));
    // Short landscape windows give the large title less headroom so content
    // starts higher. Portrait phones, even small ones, keep the full header.
    final screenSize = MediaQuery.sizeOf(context);
    final shortened =
        screenSize.height < screenSize.width && screenSize.height < 720
        ? tokens.headerExpandedHeight - 24
        : tokens.headerExpandedHeight;
    // A back button needs the full phone header: the shorter desktop and
    // landscape headers left the large title touching it. A short window,
    // as a flip phone's cover screen, keeps the title in the toolbar.
    final expandedTitleStyle = TextStyle(
      fontSize: tokens.headerExpandedTitleSize,
      fontWeight: FontWeight.bold,
      letterSpacing: context.isMornye ? -0.7 : null,
      color: colorScheme.onSurface,
    );
    // A Mornye tab root on a phone has nothing in its toolbar row, so the
    // large title starts right under the status bar, as on iOS.
    final titleLed =
        context.isMornye &&
        !isDesktopPlatform &&
        !_showLeading &&
        (actions?.isEmpty ?? true);
    late final lineHeight = _titleLineHeight(
      context,
      title,
      expandedTitleStyle,
    );
    final expandedHeight = isShortWindow(screenSize)
        ? kToolbarHeight
        : titleLed
        ? math.max(kToolbarHeight, _tabRootTopGap + lineHeight + tokens.gapLg)
        : showLeading
        ? math.max(shortened, AppTokens.standard.headerExpandedHeight)
        : shortened;
    final maxHeight = expandedHeight + (titleLed ? 0 : topPadding);
    // That title is part of its page: it keeps its size and leaves with the
    // page, and only the status bar's band stays.
    final scrollsAway = titleLed && !isShortWindow(screenSize);
    final edgeInset = detailHeaderEdgeInset(context);
    final contentOffset = alignToContent
        ? contentInset ?? wideListInset(context)
        : 0.0;
    final contentMargin = _contentMargin + contentOffset;
    final trailingInset = edgeInset + contentOffset;
    final titleEnd = titleTrailing == null
        ? tokens.gapLg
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
      return SliverAppBar(
        expandedHeight: maxHeight,
        toolbarHeight: 0,
        collapsedHeight: 0,
        pinned: true,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        flexibleSpace: ClipRect(
          clipper: _BelowBand(MediaQuery.paddingOf(context).top),
          child: Stack(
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
                    child: Text(
                      title,
                      style: Theme.of(
                        context,
                      ).textTheme.titleLarge!.merge(expandedTitleStyle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              if (titleTrailing != null) trailingButton(1),
            ],
          ),
        ),
      );
    }
    return SliverAppBar(
      expandedHeight: maxHeight,
      collapsedHeight: kToolbarHeight,
      floating: false,
      pinned: true,
      backgroundColor: colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      automaticallyImplyLeading: false,
      leadingWidth: showLeading ? kToolbarHeight + edgeInset : null,
      leading: showLeading
          ? Padding(
              padding: EdgeInsetsDirectional.only(start: edgeInset),
              child:
                  leading ??
                  (context.isMornye
                      ? AppIconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).backButtonTooltip,
                          icon: const AppIcon.adaptive(Icons.arrow_back),
                          onPressed: onBack ?? () => Navigator.pop(context),
                        )
                      // Expressive app bars hold navigation in a tonal circle.
                      : AppIconButton.filledTonal(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).backButtonTooltip,
                          icon: const AppIcon(Icons.arrow_back),
                          style: ButtonStyle(
                            backgroundColor: WidgetStatePropertyAll(
                              colorScheme.surfaceContainerHighest,
                            ),
                            foregroundColor: WidgetStatePropertyAll(
                              colorScheme.onSurface,
                            ),
                          ),
                          onPressed: onBack ?? () => Navigator.pop(context),
                        )),
            )
          : null,
      actionsPadding: EdgeInsetsDirectional.only(end: edgeInset),
      actions: actions,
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
          final leftPadding = showLeading
              ? (_leadingClearance + edgeInset) -
                    (((_leadingClearance + edgeInset) - contentMargin) *
                        expandRatio)
              : contentMargin;
          final fontSize =
              tokens.headerCollapsedTitleSize +
              (tokens.headerExpandedTitleSize -
                      tokens.headerCollapsedTitleSize) *
                  expandRatio;
          final collapsedTitleStyle = TextStyle(
            fontSize: tokens.headerCollapsedTitleSize,
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          );
          // Render crisp native glyphs at both resting states and picture-scale
          // the expanded title during intermediate collapse frames so scrolling
          // does not rebuild the GPU glyph atlas at a new font size each frame.
          final Widget titleWidget;
          if (expandRatio <= 0.001) {
            titleWidget = Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: collapsedTitleStyle,
            );
          } else if (expandRatio >= 0.999) {
            titleWidget = Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: expandedTitleStyle,
            );
          } else {
            final scale = fontSize / tokens.headerExpandedTitleSize;
            // Tracking eases out with the collapse, as drawn after the
            // scale, so the collapsed style takes over without a jump.
            final scaledTitleStyle = context.isMornye && scale > 0
                ? expandedTitleStyle.copyWith(
                    letterSpacing: -0.7 * expandRatio / scale,
                  )
                : expandedTitleStyle;
            titleWidget = LayoutBuilder(
              builder: (context, titleConstraints) {
                final text = Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scaledTitleStyle,
                );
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
              // A long greeting ellipsizes before it reaches the avatar.
              end: titleEnd,
              bottom: tokens.gapLg,
            ),
            title: Semantics(header: true, child: titleWidget),
          );
          final bar = titleTrailing == null
              ? flexibleBar
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    flexibleBar,
                    trailingButton(fontSize / tokens.headerExpandedTitleSize),
                  ],
                );
          if (context.isMornye) return bar;
          // Collapsed expressive bars sit on a container tone, like a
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
  }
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
