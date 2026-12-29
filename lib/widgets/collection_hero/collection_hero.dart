import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/collection_hero/hero_sliver.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

export 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show
        CollectionForm,
        CollectionSliver,
        HeroPlace,
        HeroScope,
        HeroScroll,
        collectionFormOf,
        collectionHeroLayout,
        collectionListInset,
        collectionSongsTopGap,
        wideCollection;
export 'package:mornye/widgets/collection_hero/hero_sliver.dart'
    show HeroPictureKind;

/// The header of a Material collection page: a large cover with the page's
/// main action in its corner. Over the songs a scroll folds it into a small
/// shape beside the title in the bar; in a column beside them it stays (see
/// [CollectionForm]).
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
    this.titleBuilder,
    this.titleEnd = 0,
    this.barTitle,
    this.barLeading,
    this.subtitle,
    this.meta,
    this.portrait,
    this.actions,
    this.leading,
    this.barField,
    this.barActions,
    this.columnNames = false,
    this.figure,
  });

  /// What the page counts, as the time a book has left. It makes the cover
  /// smaller and stands beside it, over the buttons. In a column beside the
  /// songs the page sets it over them itself.
  final Widget? figure;

  final HeroPictureKind kind;
  final String title;

  /// Builds the picture for its side at rest.
  final Widget Function(BuildContext context, double side) picture;
  final Widget? titlePlaceholder;

  /// Draws the title itself, at the size and on the lines found for it.
  final Widget Function(BuildContext context, TextStyle style, int lines)?
  titleBuilder;

  /// Room [titleBuilder] needs after the title's words, as for a badge.
  final double titleEnd;

  /// Replaces the title in the bar, as a selection's count does.
  final String? barTitle;

  /// Stands after the back button of a page with its songs beside the cover.
  final Widget? barLeading;
  final Widget? subtitle;
  final Widget? meta;

  /// A small picture before the subtitle, as an album's artist.
  final Widget? portrait;
  final Widget? actions;

  /// Replaces the back button.
  final Widget? leading;

  /// A search field before [barActions], on a computer.
  final Widget? barField;
  final List<Widget>? barActions;

  /// Whether a table with the names of its columns follows, which stay under
  /// the bar and fade the songs out themselves.
  final bool columnNames;

  /// The picture's side at rest across a phone [width] wide.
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

  /// The picture's side on the page that opens over [context], in any form;
  /// null where that page keeps its picture small.
  static double? sideOnPage(BuildContext context, HeroPictureKind kind) {
    final width = MediaQuery.widthOf(context);
    return switch (collectionFormOf(context)) {
      null => null,
      CollectionForm.over => sideFor(context, kind, width),
      CollectionForm.side => _sideBeside(context, width),
      CollectionForm.pane => CollectionColumns.of(context).side,
    };
  }

  /// The picture's side beside its details on a page [width] wide.
  static double _sideBeside(BuildContext context, double width) =>
      math.min(width * 0.46, MediaQuery.heightOf(context) * 0.36);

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

  /// Whether the page's way in has let the button go.
  bool _opened = false;

  bool get _hasMain => widget.actions != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prepared) return;
    _prepared = true;
    final route = ModalRoute.of(context);
    if (route == null || !route.offstage) return _watchEntrance(route);
    // A page with a cover that may fly is laid out offstage first, where its
    // way in reads as over.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _watchEntrance(route);
    });
  }

  void _watchEntrance(ModalRoute<Object?>? route) {
    final entrance = route?.animation;
    if (entrance == null ||
        entrance.isCompleted ||
        MediaQuery.disableAnimationsOf(context)) {
      _opened = true;
      _presence.value = _hasMain ? 1 : 0;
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
    _opened = true;
    if (_hasMain) _moveMain();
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
    if ((oldWidget.actions != null) != _hasMain && _opened) {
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

  /// The title at the largest size that keeps it to one line in [width],
  /// else a step smaller on two lines or three.
  ({TextStyle style, bool oneLine, int lines}) _titleStyle(
    BuildContext context,
    CollectionForm form,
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
        ..layout(maxWidth: math.max(0, width - widget.titleEnd));
      return !painter.didExceedMaxLines;
    }

    final (size, lines) = switch (form) {
      CollectionForm.over => const [(31.0, 1), (27.0, 1), (26.0, 2)],
      CollectionForm.side => const [
        (44.0, 1),
        (38.0, 1),
        (32.0, 1),
        (30.0, 2),
        (26.0, 2),
      ],
      CollectionForm.pane => const [
        (36.0, 1),
        (32.0, 1),
        (29.0, 1),
        (26.0, 1),
        (26.0, 2),
      ],
    }.firstWhere((step) => fits(step.$1, step.$2), orElse: () => (22.0, 3));
    painter.dispose();
    return (
      style: base.copyWith(fontSize: size, letterSpacing: size * -0.02),
      oneLine: lines == 1,
      lines: lines,
    );
  }

  @override
  Widget build(BuildContext context) => BarBlurBuilder(
    builder: (context, blur) => SliverLayoutInfoBuilder<double>(
      select: (constraints) => constraints.crossAxisExtent,
      builder: (context, width) => _buildSliver(context, width, blur: blur),
    ),
  );

  HeroMetrics _metrics(
    BuildContext context,
    CollectionForm form,
    double width,
  ) {
    final statusBar = MediaQuery.paddingOf(context).top;
    final edge = detailHeaderEdgeInset(context);
    final backSlot = BarBackButton.slotWidth(context);
    final figured = widget.figure != null;
    if (form == CollectionForm.over && figured) {
      const margin = 16.0;
      final side = math.min(
        width * 232 / 412,
        MediaQuery.sizeOf(context).height * 0.32,
      );
      final aside = margin + side + side * 0.12;
      return HeroMetrics(
        side: side,
        left: margin,
        textStart: margin,
        textWidth: width - margin * 2,
        statusBar: statusBar,
        edgeInset: edge,
        backSlot: backSlot,
        pictureTop: statusBar + HeroMetrics.barHeight + 4,
        figured: true,
        asideStart: aside,
        asideWidth: width - aside - margin,
      );
    }
    if (form == CollectionForm.over) {
      final side = CollectionHero.sideFor(context, widget.kind, width);
      return HeroMetrics(
        side: side,
        left: (width - side) / 2,
        textStart: HeroMetrics.margin,
        textWidth: width - HeroMetrics.margin * 2,
        statusBar: statusBar,
        edgeInset: edge,
        backSlot: backSlot,
        pictureTop: switch (widget.kind) {
          HeroPictureKind.portrait => 6,
          HeroPictureKind.cover => side < width - 1 ? statusBar + 4 : 0,
          // Its pieces keep clear of the clock.
          HeroPictureKind.collage => side < width - 1 ? statusBar : 0,
        },
      );
    }
    final columns = CollectionColumns.of(context);
    final pane = form == CollectionForm.pane;
    final left = pane ? columns.start : CollectionColumns.marginOf(context);
    final end = pane ? columns.end : left;
    final side = pane
        ? columns.side
        : CollectionHero._sideBeside(context, width);
    final textStart = pane ? left : left + side + 36;
    // A bar button's circle stands 4 inside its touch target.
    final inset = edge + 4;
    return HeroMetrics(
      form: form,
      side: side,
      left: left,
      textStart: textStart,
      textWidth: pane ? side : width - textStart - end,
      statusBar: statusBar,
      edgeInset: edge,
      backSlot: backSlot,
      pictureTop: statusBar + HeroMetrics.barHeight + CollectionColumns.barGap,
      barStart: math.max(
        DesktopWindowButtonRoom.leadingOf(context) - edge,
        left - inset,
      ),
      barEnd: math.max(
        DesktopWindowButtonRoom.trailingOf(context) - edge,
        end - inset,
      ),
      songs: columns.songs,
      under: CollectionColumns.playerRoom(context),
      fades: !widget.columnNames,
      figured: figured,
    );
  }

  Widget _buildSliver(
    BuildContext context,
    double width, {
    required bool blur,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final edge = detailHeaderEdgeInset(context);
    final form = collectionFormOf(context) ?? CollectionForm.over;
    final metrics = _metrics(context, form, width);
    final side = metrics.side;
    final title = _titleStyle(context, form, metrics.textWidth);
    final placeholder = widget.titlePlaceholder;
    final barTitle = widget.barTitle;
    // Beside its songs the title stays, and the bar names only a selection.
    final stays = form == CollectionForm.pane;
    final travels =
        !stays && placeholder == null && title.oneLine && barTitle == null;
    Widget scope(HeroPlace place, Widget child) =>
        HeroScope(place: place, scroll: _scroll, form: form, child: child);
    final barStyle = title.style.copyWith(
      fontSize: HeroMetrics.dockedTitleSize,
      letterSpacing: -0.2,
    );
    Widget words(TextStyle style, int lines, String text) =>
        widget.titleBuilder?.call(context, style, lines) ??
        Text(
          text,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
    final actions = widget.actions;
    final leading = widget.leading;
    final backSlot = SizedBox(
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
    );
    final bar = barActions(context, widget.barActions, scheme: scheme);
    final field = widget.barField;
    return HeaderPalette(
      scheme: scheme,
      child: HeroSliver(
        metrics: metrics,
        kind: widget.kind,
        scroll: _scroll,
        mainPresence: _presence,
        surface: scheme.surface,
        blur: blur,
        titleSize: title.style.fontSize!,
        titleTravels: travels,
        children: {
          HeroSlot.clock: AnnotatedRegion(
            value: statusIconsOver(scheme.surface),
            child: const SizedBox.expand(),
          ),
          HeroSlot.picture: scope(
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
                child: words(title.style, title.lines, widget.title),
              ),
          if (barTitle != null)
            HeroSlot.barTitle: Text(
              barTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: barStyle,
            )
          else if (!stays && !travels && placeholder == null)
            HeroSlot.barTitle: words(barStyle, 1, widget.title),
          if (widget.subtitle != null || widget.meta != null)
            HeroSlot.details: scope(HeroPlace.details, _details(theme)),
          if (widget.figure case final figure? when !stays)
            HeroSlot.figure: scope(HeroPlace.details, figure),
          if (actions != null) ...{
            HeroSlot.row: scope(HeroPlace.row, actions),
            HeroSlot.main: scope(
              HeroPlace.corner,
              RepaintBoundary(child: actions),
            ),
          },
          HeroSlot.leading: stays && widget.barLeading != null
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [backSlot, widget.barLeading!],
                )
              : backSlot,
          if (bar != null || field != null)
            HeroSlot.trailing: scope(
              HeroPlace.bar,
              Padding(
                padding: EdgeInsetsDirectional.only(end: edge),
                child: SizedBox(
                  height: HeroMetrics.barHeight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The field keeps its own fill, out of the circles.
                      if (field != null) ...[field, const SizedBox(width: 8)],
                      ...?bar,
                    ],
                  ),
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
