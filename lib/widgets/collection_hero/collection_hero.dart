import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/collection_hero/hero_sliver.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

export 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show HeroPlace, HeroScope, HeroScroll, collectionHeroLayout;
export 'package:mornye/widgets/collection_hero/hero_sliver.dart'
    show HeroPictureKind;

/// The header of a collection on a Material phone held upright: its cover
/// runs across the screen with the page's main action in its corner, and a
/// scroll folds it into a small shape beside the title in the bar.
///
/// [actions] is built twice, once for the corner and once for the row under
/// the cover: the widgets in it read [HeroScope.placeOf] and draw the part
/// that belongs there.
class CollectionHero extends StatefulWidget {
  const CollectionHero({
    super.key,
    required this.kind,
    required this.title,
    required this.picture,
    this.titlePlaceholder,
    this.barTitle,
    this.subtitle,
    this.meta,
    this.portrait,
    this.actions,
    this.leading,
    this.barActions,
  });

  final HeroPictureKind kind;
  final String title;

  /// Builds the picture for its side at rest.
  final Widget Function(BuildContext context, double side) picture;
  final Widget? titlePlaceholder;

  /// Replaces the title in the bar, as a selection's count does.
  final String? barTitle;
  final Widget? subtitle;
  final Widget? meta;

  /// A small picture before the subtitle, as an album's artist.
  final Widget? portrait;
  final Widget? actions;

  /// Replaces the back button.
  final Widget? leading;
  final List<Widget>? barActions;

  /// The picture's side at rest, for a page [width] wide.
  static double sideFor(
    BuildContext context,
    HeroPictureKind kind,
    double width,
  ) {
    final fits = MediaQuery.sizeOf(context).height * 0.5;
    final side = math.min(width, fits);
    return kind == HeroPictureKind.portrait
        ? math.min(side, width * 364 / 412)
        : side;
  }

  @override
  State<CollectionHero> createState() => _CollectionHeroState();
}

class _CollectionHeroState extends State<CollectionHero>
    with SingleTickerProviderStateMixin {
  /// The corner button lands with a small bounce.
  static final _pop = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 230,
    ratio: 0.58,
  );

  final _scroll = HeroScroll();
  late final _presence = AnimationController.unbounded(vsync: this);
  Animation<double>? _entrance;
  bool _prepared = false;

  bool get _hasMain => widget.actions != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prepared) return;
    _prepared = true;
    final entrance = ModalRoute.of(context)?.animation;
    if (!_hasMain) return;
    if (entrance == null ||
        entrance.isCompleted ||
        MediaQuery.disableAnimationsOf(context)) {
      _presence.value = 1;
      return;
    }
    _entrance = entrance..addListener(_entering);
    _entering();
  }

  void _entering() {
    final entrance = _entrance;
    if (entrance == null || entrance.value < 0.55 && !entrance.isCompleted) {
      return;
    }
    entrance.removeListener(_entering);
    _entrance = null;
    _moveMain();
  }

  void _moveMain() {
    final to = _hasMain ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _presence.value = to;
      return;
    }
    _presence.animateWith(
      SpringSimulation(
        MotionPace.spring(_pop),
        _presence.value,
        to,
        _presence.velocity,
        snapToEnd: true,
      ),
    );
  }

  @override
  void didUpdateWidget(CollectionHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.actions != null) != _hasMain && _entrance == null) {
      _moveMain();
    }
  }

  @override
  void dispose() {
    _entrance?.removeListener(_entering);
    _presence.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The title at the largest size that keeps it to one line, else a step
  /// smaller on two lines or three.
  ({TextStyle style, bool oneLine, int lines}) _titleStyle(
    BuildContext context,
    double width,
  ) {
    final theme = Theme.of(context);
    final base = (theme.textTheme.headlineMedium ?? const TextStyle()).copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w700,
      height: 1.16,
    );
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    bool fits(double size, int lines) {
      painter
        ..maxLines = lines
        ..text = TextSpan(
          text: widget.title,
          style: base.copyWith(fontSize: size, letterSpacing: size * -0.02),
        )
        ..layout(maxWidth: math.max(0, width - HeroMetrics.margin * 2));
      return !painter.didExceedMaxLines;
    }

    final (size, lines) = fits(31, 1)
        ? (31.0, 1)
        : fits(27, 1)
        ? (27.0, 1)
        : fits(26, 2)
        ? (26.0, 2)
        : (22.0, 3);
    painter.dispose();
    return (
      style: base.copyWith(fontSize: size, letterSpacing: size * -0.02),
      oneLine: lines == 1,
      lines: lines,
    );
  }

  Widget _scope(HeroPlace place, Widget child) =>
      HeroScope(place: place, scroll: _scroll, child: child);

  @override
  Widget build(BuildContext context) => SliverLayoutInfoBuilder<double>(
    select: (constraints) => constraints.crossAxisExtent,
    builder: _buildSliver,
  );

  Widget _buildSliver(BuildContext context, double width) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final statusBar = MediaQuery.paddingOf(context).top;
    final edge = detailHeaderEdgeInset(context);
    final side = CollectionHero.sideFor(context, widget.kind, width);
    final metrics = HeroMetrics(
      side: side,
      statusBar: statusBar,
      edgeInset: edge,
      backSlot: BarBackButton.slotWidth(context),
      pictureTop: switch (widget.kind) {
        HeroPictureKind.portrait => 6,
        HeroPictureKind.cover => side < width - 1 ? statusBar + 4 : 0,
        // Its pieces keep clear of the clock.
        HeroPictureKind.collage => side < width - 1 ? statusBar : 0,
      },
    );
    final title = _titleStyle(context, width);
    final placeholder = widget.titlePlaceholder;
    final barTitle = widget.barTitle;
    final travels = placeholder == null && title.oneLine && barTitle == null;
    final barStyle = title.style.copyWith(
      fontSize: HeroMetrics.dockedTitleSize,
      letterSpacing: -0.2,
    );
    final actions = widget.actions;
    final leading = widget.leading;
    final bar = barActions(context, widget.barActions, scheme: scheme);
    return HeaderPalette(
      scheme: scheme,
      child: HeroSliver(
        metrics: metrics,
        kind: widget.kind,
        scroll: _scroll,
        mainPresence: _presence,
        surface: scheme.surface,
        titleSize: title.style.fontSize!,
        titleTravels: travels,
        children: {
          HeroSlot.picture: _scope(
            HeroPlace.details,
            RepaintBoundary(
              child: Builder(
                builder: (context) => widget.picture(context, side),
              ),
            ),
          ),
          HeroSlot.title:
              placeholder ??
              Semantics(
                header: true,
                child: Text(
                  widget.title,
                  maxLines: title.lines,
                  overflow: TextOverflow.ellipsis,
                  style: title.style,
                ),
              ),
          if (!travels && placeholder == null)
            HeroSlot.barTitle: Text(
              barTitle ?? widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: barStyle,
            ),
          if (widget.subtitle != null || widget.meta != null)
            HeroSlot.details: _scope(HeroPlace.details, _details(theme)),
          if (actions != null) ...{
            HeroSlot.row: _scope(HeroPlace.row, actions),
            HeroSlot.main: _scope(
              HeroPlace.corner,
              RepaintBoundary(child: actions),
            ),
          },
          HeroSlot.leading: SizedBox(
            width: BarBackButton.slotWidth(context),
            // Loose, so the button keeps its circle.
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: leading == null
                  ? BarBackButton(
                      scheme: scheme,
                      onPressed: () => Navigator.pop(context),
                      leavesPage: true,
                    )
                  : Padding(
                      padding: EdgeInsetsDirectional.only(start: edge),
                      // A page may center it for the slot of an app bar.
                      child: UnconstrainedBox(
                        child: AppIconButtonTone(
                          style: barControlStyle(scheme),
                          child: leading,
                        ),
                      ),
                    ),
            ),
          ),
          if (bar != null)
            HeroSlot.trailing: _scope(
              HeroPlace.bar,
              Padding(
                padding: EdgeInsetsDirectional.only(end: edge),
                child: SizedBox(
                  height: HeroMetrics.barHeight,
                  child: Row(mainAxisSize: MainAxisSize.min, children: bar),
                ),
              ),
            ),
        },
      ),
    );
  }

  Widget _details(ThemeData theme) {
    final subtitle = widget.subtitle;
    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 1,
      children: [
        if (subtitle != null)
          DefaultTextStyle.merge(
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
            child: subtitle,
          ),
        ?widget.meta,
      ],
    );
    final portrait = widget.portrait;
    if (portrait == null) return lines;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        portrait,
        Flexible(child: lines),
      ],
    );
  }
}
