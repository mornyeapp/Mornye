import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';

/// What the picture of a wide cover is.
enum HeroPictureKind {
  /// A square cover across the screen, cut for the button in its corner.
  cover,

  /// An artist's portrait in the soft shape of every artist.
  portrait,

  /// Covers in shapes of their own, among which the button is one.
  collage,
}

enum HeroSlot {
  details,
  row,
  title,
  picture,
  barTitle,
  leading,
  trailing,
  main,
}

/// The sizes the wide cover is laid out with.
@immutable
class HeroMetrics {
  const HeroMetrics({
    required this.side,
    required this.statusBar,
    required this.edgeInset,
    required this.backSlot,
    this.pictureTop = 0,
  });

  /// The picture's side at rest.
  final double side;

  /// The status bar's height, over which the picture runs.
  final double statusBar;

  /// The bar buttons' inset from the screen's edge.
  final double edgeInset;

  /// The room the back button takes at the start of the bar.
  final double backSlot;

  /// Where a picture narrower than the screen starts.
  final double pictureTop;

  static const barHeight = kToolbarHeight;

  /// The cover's side and the button's radius once they are in the bar.
  static const dockedPicture = 44.0;
  static const dockedButton = 23.0;

  static const margin = 20.0;
  static const corner = 44.0;
  static const barFade = 18.0;
  static const dockedTitleSize = 18.0;

  double get barBottom => statusBar + barHeight;
  double get barCenter => statusBar + barHeight / 2;
  double get foot => pictureTop + side;

  /// The button's radius at rest.
  double buttonRadius(HeroPictureKind kind) => kind == HeroPictureKind.collage
      ? side * 62 / 412
      : math.min(52, side * 52 / 364);

  @override
  bool operator ==(Object other) =>
      other is HeroMetrics &&
      side == other.side &&
      statusBar == other.statusBar &&
      edgeInset == other.edgeInset &&
      backSlot == other.backSlot &&
      pictureTop == other.pictureTop;

  @override
  int get hashCode =>
      Object.hash(side, statusBar, edgeInset, backSlot, pictureTop);
}

/// The wide cover, its title and its buttons as one pinned sliver. A scroll
/// only places the parts again: none of them is rebuilt.
class HeroSliver
    extends SlottedMultiChildRenderObjectWidget<HeroSlot, RenderBox> {
  const HeroSliver({
    super.key,
    required this.metrics,
    required this.kind,
    required this.scroll,
    required this.mainPresence,
    required this.surface,
    required this.titleSize,
    required this.titleTravels,
    required this.children,
  });

  final HeroMetrics metrics;
  final HeroPictureKind kind;
  final HeroScroll scroll;

  /// How much of the corner button shows: it pops in as the page opens.
  final Animation<double> mainPresence;

  /// The page's colour, which the bar takes over the list.
  final Color surface;

  /// The title's type size at rest.
  final double titleSize;

  /// Whether the title itself moves into the bar. A title of several lines
  /// leaves with the page, and [HeroSlot.barTitle] takes over.
  final bool titleTravels;

  final Map<HeroSlot, Widget> children;

  @override
  Iterable<HeroSlot> get slots => HeroSlot.values;

  @override
  Widget? childForSlot(HeroSlot slot) => children[slot];

  @override
  RenderHeroSliver createRenderObject(BuildContext context) => RenderHeroSliver(
    metrics: metrics,
    kind: kind,
    scroll: scroll,
    mainPresence: mainPresence,
    surface: surface,
    titleSize: titleSize,
    titleTravels: titleTravels,
    textDirection: Directionality.of(context),
  );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHeroSliver renderObject,
  ) => renderObject
    ..metrics = metrics
    ..kind = kind
    ..mainPresence = mainPresence
    ..surface = surface
    ..titleSize = titleSize
    ..titleTravels = titleTravels
    ..textDirection = Directionality.of(context);
}

class _PartData extends ParentData {
  Matrix4 transform = Matrix4.identity();
  double opacity = 1;
}

class RenderHeroSliver extends RenderSliver
    with SlottedContainerRenderObjectMixin<HeroSlot, RenderBox> {
  RenderHeroSliver({
    required HeroMetrics metrics,
    required HeroPictureKind kind,
    required this.scroll,
    required Animation<double> mainPresence,
    required Color surface,
    required double titleSize,
    required bool titleTravels,
    required TextDirection textDirection,
  }) : _metrics = metrics,
       _kind = kind,
       _mainPresence = mainPresence,
       _surface = surface,
       _titleSize = titleSize,
       _titleTravels = titleTravels,
       _textDirection = textDirection;

  /// How far before its place in the bar the title starts to shrink.
  static const _titleRun = 92.0;

  final HeroScroll scroll;

  HeroMetrics _metrics;
  set metrics(HeroMetrics value) {
    if (value == _metrics) return;
    _metrics = value;
    markNeedsLayout();
  }

  HeroPictureKind _kind;
  set kind(HeroPictureKind value) {
    if (value == _kind) return;
    _kind = value;
    markNeedsLayout();
  }

  Animation<double> _mainPresence;
  set mainPresence(Animation<double> value) {
    if (value == _mainPresence) return;
    if (attached) {
      _mainPresence.removeListener(_presenceChanged);
      value.addListener(_presenceChanged);
    }
    _mainPresence = value;
    markNeedsLayout();
  }

  Color _surface;
  set surface(Color value) {
    if (value == _surface) return;
    _surface = value;
    markNeedsPaint();
  }

  double _titleSize;
  set titleSize(double value) {
    if (value == _titleSize) return;
    _titleSize = value;
    markNeedsLayout();
  }

  bool _titleTravels;
  set titleTravels(bool value) {
    if (value == _titleTravels) return;
    _titleTravels = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  final _pictureClip = LayerHandle<ClipPathLayer>();
  final _transforms = <HeroSlot, LayerHandle<TransformLayer>>{};
  final _barTitleFade = LayerHandle<OpacityLayer>();

  double _width = 0;
  double _rowTop = 0;
  double _rowHeight = 0;
  double _titleTop = 0;
  double _bar = 0;
  double _along = 0;
  double _ride = 0;
  Path? _picturePath;
  Rect _pictureRect = Rect.zero;

  RenderBox? _part(HeroSlot slot) => childForSlot(slot);
  _PartData _dataOf(RenderBox child) => child.parentData! as _PartData;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _PartData) child.parentData = _PartData();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _mainPresence.addListener(_presenceChanged);
  }

  @override
  void detach() {
    _mainPresence.removeListener(_presenceChanged);
    super.detach();
  }

  @override
  void dispose() {
    _pictureClip.layer = null;
    _barTitleFade.layer = null;
    for (final handle in _transforms.values) {
      handle.layer = null;
    }
    super.dispose();
  }

  void _presenceChanged() {
    if (geometry == null || _width == 0) return;
    _placePicture();
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void performLayout() {
    final m = _metrics;
    final width = _width = constraints.crossAxisExtent;
    final loose = BoxConstraints(maxWidth: width);
    _part(HeroSlot.picture)?.layout(BoxConstraints.tight(Size.square(m.side)));
    _part(
      HeroSlot.main,
    )?.layout(BoxConstraints.tight(Size.square(m.buttonRadius(_kind) * 2)));
    for (final slot in const [HeroSlot.leading, HeroSlot.trailing]) {
      _part(slot)?.layout(
        loose.copyWith(maxHeight: HeroMetrics.barHeight),
        parentUsesSize: true,
      );
    }
    final row = _part(HeroSlot.row)?..layout(loose, parentUsesSize: true);
    final rowWidth = row == null || row.size.isEmpty
        ? 0.0
        : row.size.width + HeroMetrics.margin - 4 + 12;
    final details = _part(HeroSlot.details)
      ?..layout(
        BoxConstraints(
          maxWidth: math.max(0, width - HeroMetrics.margin * 2 - rowWidth + 4),
        ),
        parentUsesSize: true,
      );
    final title = _part(HeroSlot.title)
      ?..layout(
        BoxConstraints(maxWidth: math.max(0, width - HeroMetrics.margin * 2)),
        parentUsesSize: true,
      );
    // The button hangs below a cover: a title that reaches it starts under it.
    final reaches =
        _kind == HeroPictureKind.cover &&
        _part(HeroSlot.main) != null &&
        title != null &&
        HeroMetrics.margin + title.size.width >
            _mainRest.dx - m.buttonRadius(_kind) - 8;
    _titleTop = m.foot + (reaches ? _buttonDrop + 2 : 12);
    _rowTop = _titleTop + (title?.size.height ?? 0) + 6;
    _rowHeight = math.max(details?.size.height ?? 0, row?.size.height ?? 0);
    final maxExtent = _rowTop + _rowHeight + 16;
    final minExtent = m.barBottom;

    final offset = constraints.scrollOffset;
    final pull = offset > 0 ? 0.0 : math.max(0.0, -constraints.overlap);
    _place(offset, pull);

    final extent = math.max(minExtent, maxExtent - offset + pull);
    final room = math.max(
      0.0,
      constraints.remainingPaintExtent - constraints.overlap,
    );
    final layoutExtent = (maxExtent - offset).clamp(0.0, room);
    geometry = SliverGeometry(
      scrollExtent: maxExtent,
      paintOrigin: constraints.overlap,
      paintExtent: math.min(extent, room),
      layoutExtent: layoutExtent,
      maxPaintExtent: maxExtent + pull,
      maxScrollObstructionExtent: minExtent,
      cacheExtent: layoutExtent > 0
          ? -constraints.cacheOrigin + layoutExtent
          : layoutExtent,
      hasVisualOverflow: true,
    );
  }

  double _offset = 0;
  double _pull = 0;

  void _place(double offset, double pull) {
    final m = _metrics;
    _offset = offset;
    _pull = pull;
    final undocked = m.foot - m.barBottom;
    _bar = segment(offset, undocked - 20, undocked + 6);
    _placePicture();

    final scrolled = pull - offset;
    if (_part(HeroSlot.details) case final details?) {
      _put(
        details,
        HeroMetrics.margin,
        _rowTop + (_rowHeight - details.size.height) / 2 + scrolled,
      );
    }
    if (_part(HeroSlot.row) case final row?) {
      _put(
        row,
        _width - HeroMetrics.margin + 4 - row.size.width,
        _rowTop + (_rowHeight - row.size.height) / 2 + scrolled,
      );
    }
    if (_part(HeroSlot.leading) case final leading?) {
      _put(leading, 0, m.barCenter - leading.size.height / 2);
    }
    final trailing = _part(HeroSlot.trailing);
    if (trailing != null) {
      _put(
        trailing,
        _width - trailing.size.width,
        m.barCenter - trailing.size.height / 2,
      );
    }
    _placeTitle(trailing?.size.width ?? m.edgeInset);
  }

  void _placeTitle(double trailingWidth) {
    final m = _metrics;
    final scrolled = _pull - _offset;
    final start = m.backSlot + 4 + HeroMetrics.dockedPicture + 10;
    final end = _part(HeroSlot.main) == null
        ? _width - trailingWidth - 8
        : _mainDock.dx - HeroMetrics.dockedButton - 10;
    final room = math.max(0.0, end - start);
    var docked = 0.0;
    if (_part(HeroSlot.title) case final title?) {
      if (_titleTravels) {
        final rest = _titleTop + title.size.height / 2;
        final run = rest - m.barCenter;
        docked = smooth((_offset - run + _titleRun) / _titleRun);
        final scale = mix(
          1,
          math.min(1, HeroMetrics.dockedTitleSize / _titleSize),
          docked,
        );
        title.layout(
          BoxConstraints(
            maxWidth: mix(
              math.max(0, _width - HeroMetrics.margin * 2),
              room / scale,
              docked,
            ),
          ),
          parentUsesSize: true,
        );
        _put(
          title,
          mix(HeroMetrics.margin, start, docked),
          math.max(m.barCenter, rest + scrolled) -
              title.size.height * scale / 2,
          scale: scale,
        );
      } else {
        _put(title, HeroMetrics.margin, _titleTop + scrolled);
        final foot = _titleTop + title.size.height - _offset - m.barBottom;
        docked = smooth(1 - segment(foot, -10, 26));
      }
    }
    if (_part(HeroSlot.barTitle) case final barTitle?) {
      barTitle.layout(BoxConstraints(maxWidth: room), parentUsesSize: true);
      _put(
        barTitle,
        start,
        m.barCenter - barTitle.size.height / 2 + (1 - docked) * 10,
      );
      _dataOf(barTitle).opacity = docked;
    }
    scroll.update(
      along: _along,
      ride: _part(HeroSlot.main) == null ? 0 : _ride,
      roll: _offset * 0.004,
    );
  }

  /// Where the button waits in the bar: the place before the last action.
  Offset get _mainDock =>
      Offset(_width - _metrics.edgeInset - 48 - 8 - 24, _metrics.barCenter);

  /// How far the button hangs below a cover.
  static const _buttonDrop = 24.0;

  /// The button's middle at the top of the page.
  Offset get _mainRest {
    final m = _metrics;
    final left = (_width - m.side) / 2;
    final radius = m.buttonRadius(_kind);
    return switch (_kind) {
      HeroPictureKind.cover => Offset(
        left + m.side - radius - 14,
        m.foot - radius + _buttonDrop,
      ),
      HeroPictureKind.portrait => Offset(
        left + m.side * 0.835,
        m.pictureTop + m.side * 0.873,
      ),
      HeroPictureKind.collage => Offset(
        left + m.side * 340.7 / 412,
        m.pictureTop + m.side * 344.7 / 412,
      ),
    };
  }

  void _placePicture() {
    final m = _metrics;
    final offset = _offset;
    final pull = _pull;
    final kind = _kind;
    const small = HeroMetrics.dockedPicture;
    final left = (_width - m.side) / 2;

    // The button first: the picture is cut around it.
    final radius = m.buttonRadius(kind);
    final rest = _mainRest;
    final dock = _mainDock;
    final ride = _ride = (offset / (rest.dy - dock.dy)).clamp(0.0, 1.0);
    final center = Offset(
      mix(rest.dx, dock.dx, smooth(ride)) + pull * 0.3,
      math.max(dock.dy, rest.dy - offset + pull),
    );
    final presence = _mainPresence.value;
    final size =
        (mix(radius, HeroMetrics.dockedButton, smooth(segment(ride, 0.3, 1))) +
            pull * 0.05) *
        presence;
    final main = _part(HeroSlot.main);
    if (main != null) {
      final scale = size / radius;
      _put(
        main,
        center.dx - size,
        center.dy - size,
        scale: math.max(scale, 1e-3),
        width: size * 2,
      );
      _dataOf(main).opacity = presence < 0.02 ? 0 : 1;
    }

    final dockFoot = m.barCenter + small / 2;
    final along = _along = (offset / (m.foot - dockFoot)).clamp(0.0, 1.0);
    final top = mix(m.pictureTop, m.barCenter - small / 2, along);
    final foot = math.max(dockFoot, m.foot - offset + pull);
    final side = foot - top;
    final x = mix(left, m.backSlot + 4, along) - pull / 2;
    final picture = _part(HeroSlot.picture);
    if (picture == null) {
      _picturePath = null;
      return;
    }
    final mirrored = _mirror(x, side);
    _pictureRect = Rect.fromLTWH(mirrored, top, side, side);
    // A shape's points reach past its middle circle: fill them too.
    final overscan = kind == HeroPictureKind.collage
        ? 1.0
        : 1 + 0.03 * (kind == HeroPictureKind.cover ? along : 1);
    _put(
      picture,
      x - side * (overscan - 1) / 2,
      top - side * (overscan - 1) / 2,
      scale: side * overscan / m.side,
      width: side * overscan,
    );
    if (kind == HeroPictureKind.collage) {
      _picturePath = null;
      return;
    }
    // Follows the presence alone: the cut closes after the button has left.
    final bite = (size + 9) * presence.clamp(0.0, 1.0);
    final cover = kind == HeroPictureKind.cover;
    final corner = math.min(HeroMetrics.corner, side * 0.27);
    final narrow = m.side < _width - 1;
    _picturePath = heroOutline(
      center: _pictureRect.center,
      half: cover ? side / 2 : side * 0.476,
      top: narrow ? corner : corner * segment(along, 0, 0.12),
      bottom: corner,
      melt: cover ? smooth(segment(along, 0.55, 1)) : 1,
      shape: SoftShape.cookie9.radii,
      turn: along * (cover ? 1.4 : 1.6) + pull * 0.004,
      biteCenter: Offset(_mirror(center.dx, 0), center.dy),
      biteRadius: bite,
    );
  }

  double _mirror(double x, double width) =>
      _textDirection == TextDirection.ltr ? x : _width - x - width;

  void _put(
    RenderBox child,
    double x,
    double y, {
    double scale = 1,
    double? width,
  }) {
    final left = _mirror(x, width ?? child.size.width * scale);
    _dataOf(child).transform = Matrix4.identity()
      ..translateByDouble(left, y, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  bool _shows(HeroSlot slot, RenderBox child) {
    if (_dataOf(child).opacity <= 0) return false;
    final hidden = _metrics.barBottom;
    return switch (slot) {
      HeroSlot.details ||
      HeroSlot.row => _rowTop + _rowHeight - _offset + _pull > hidden,
      HeroSlot.title =>
        _titleTravels || _titleTop + child.size.height - _offset > hidden,
      _ => true,
    };
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (geometry?.visible != true) return;
    final canvasRect = offset & Size(_width, _metrics.barBottom);
    _paintPart(context, offset, HeroSlot.details);
    _paintPart(context, offset, HeroSlot.row);
    if (!_titleTravels) _paintPart(context, offset, HeroSlot.title);
    if (_bar > 0) {
      final color = _surface.withValues(alpha: _surface.a * _bar);
      final fade = Rect.fromLTWH(
        canvasRect.left,
        canvasRect.bottom,
        canvasRect.width,
        HeroMetrics.barFade,
      );
      context.canvas
        ..drawRect(canvasRect, Paint()..color = color)
        ..drawRect(
          fade,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color, _surface.withValues(alpha: 0)],
            ).createShader(fade),
        );
    }
    _paintPicture(context, offset);
    if (_bar < 1) {
      // The clock and the icons beside it stay readable on any cover.
      final shade = offset & Size(_width, _metrics.statusBar + 28);
      context.canvas.drawRect(
        shade,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _surface.withValues(alpha: 0.56 * (1 - _bar)),
              _surface.withValues(alpha: 0),
            ],
          ).createShader(shade),
      );
    }
    if (_titleTravels) _paintPart(context, offset, HeroSlot.title);
    final barTitle = _part(HeroSlot.barTitle);
    if (barTitle != null && _shows(HeroSlot.barTitle, barTitle)) {
      final opacity = _dataOf(barTitle).opacity;
      if (opacity >= 1) {
        _barTitleFade.layer = null;
        _paintPart(context, offset, HeroSlot.barTitle);
      } else {
        _barTitleFade.layer = context.pushOpacity(
          offset,
          (opacity * 255).round(),
          (context, offset) => _paintPart(context, offset, HeroSlot.barTitle),
          oldLayer: _barTitleFade.layer,
        );
      }
    }
    _paintPart(context, offset, HeroSlot.leading);
    _paintPart(context, offset, HeroSlot.trailing);
    _paintPart(context, offset, HeroSlot.main);
  }

  void _paintPicture(PaintingContext context, Offset offset) {
    final path = _picturePath;
    if (path == null) {
      _pictureClip.layer = null;
      _paintPart(context, offset, HeroSlot.picture);
      return;
    }
    _pictureClip.layer = context.pushClipPath(
      needsCompositing,
      offset,
      _pictureRect.inflate(4),
      path,
      (context, offset) => _paintPart(context, offset, HeroSlot.picture),
      oldLayer: _pictureClip.layer,
    );
  }

  void _paintPart(PaintingContext context, Offset offset, HeroSlot slot) {
    final child = _part(slot);
    final handle = _transforms[slot] ??= LayerHandle<TransformLayer>();
    if (child == null || !_shows(slot, child)) {
      handle.layer = null;
      return;
    }
    handle.layer = context.pushTransform(
      needsCompositing,
      offset,
      _dataOf(child).transform,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: handle.layer,
    );
  }

  @override
  bool hitTestSelf({
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) => _bar > 0.5 && mainAxisPosition < _metrics.barBottom;

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final position = Offset(crossAxisPosition, mainAxisPosition);
    final wrapped = BoxHitTestResult.wrap(result);
    final underBar = _bar > 0.5 && mainAxisPosition < _metrics.barBottom;
    for (final slot in const [
      HeroSlot.main,
      HeroSlot.trailing,
      HeroSlot.leading,
      HeroSlot.picture,
      HeroSlot.title,
      HeroSlot.row,
      HeroSlot.details,
    ]) {
      final child = _part(slot);
      if (child == null || !_shows(slot, child)) continue;
      if (slot == HeroSlot.picture &&
          _picturePath != null &&
          !_picturePath!.contains(position)) {
        continue;
      }
      if (underBar && (slot == HeroSlot.row || slot == HeroSlot.details)) {
        continue;
      }
      final hit = wrapped.addWithPaintTransform(
        transform: _dataOf(child).transform,
        position: position,
        hitTest: (result, position) =>
            child.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void applyPaintTransform(covariant RenderBox child, Matrix4 transform) {
    transform.multiply(_dataOf(child).transform);
  }

  @override
  double childMainAxisPosition(covariant RenderBox child) =>
      _dataOf(child).transform.getTranslation().y;

  @override
  double childCrossAxisPosition(covariant RenderBox child) =>
      _dataOf(child).transform.getTranslation().x;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final slot in HeroSlot.values) {
      final child = _part(slot);
      if (child != null && _shows(slot, child)) visitor(child);
    }
  }

  /// Everything that can be reached is on screen already: focusing the back
  /// button must not scroll the page to its top.
  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {}
}
