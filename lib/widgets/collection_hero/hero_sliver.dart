import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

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
  /// Lies unseen under the status bar and tells its icons their color.
  clock,
  details,
  row,
  figure,
  title,
  picture,
  barTitle,
  leading,
  trailing,
  main,
}

/// The sizes the wide cover is laid out with, from the leading edge.
@immutable
class HeroMetrics {
  const HeroMetrics({
    this.form = CollectionForm.over,
    required this.side,
    required this.left,
    required this.textStart,
    required this.textWidth,
    required this.statusBar,
    required this.edgeInset,
    required this.backSlot,
    this.pictureTop = 0,
    this.barStart = 0,
    this.barEnd = 0,
    this.songs = 0,
    this.under = 0,
    this.fades = true,
    this.figured = false,
    this.asideStart = 0,
    this.asideWidth = 0,
  });

  final CollectionForm form;

  /// The picture's side at rest, and where it starts.
  final double side;
  final double left;

  /// The room of the title, the details and the row of buttons.
  final double textStart;
  final double textWidth;

  /// The status bar's height, over which the picture runs.
  final double statusBar;

  /// The bar buttons' inset from the screen's edge.
  final double edgeInset;

  /// The room the back button takes at the start of the bar.
  final double backSlot;

  /// Where a picture narrower than the screen starts.
  final double pictureTop;

  /// The room before the bar's first button and after its last.
  final double barStart;
  final double barEnd;

  /// Where the songs start, in a column beside the cover.
  final double songs;

  /// What stays free under the texts of such a cover, as for the player.
  final double under;

  /// Whether the songs fade out under the bar. The names of a table's
  /// columns, pinned under it, do that themselves.
  final bool fades;

  /// Whether a figure, as the time a book has left, stands beside the whole
  /// cover, over the buttons.
  final bool figured;

  /// The room of that figure and the buttons on a phone.
  final double asideStart;
  final double asideWidth;

  static const barHeight = kToolbarHeight;

  /// The cover's side and the button's radius once they are in the bar.
  static const dockedPicture = 44.0;
  static const dockedButton = 23.0;

  static const margin = 20.0;
  static const corner = 44.0;
  static const barFade = 18.0;
  static const dockedTitleSize = 18.0;

  /// The radius of the bar's round buttons.
  static const barButton = 20.0;

  double get barBottom => statusBar + barHeight;
  double get barCenter => statusBar + barHeight / 2;
  bool get over => form == CollectionForm.over;

  /// Whether the picture runs across the screen.
  bool get spans => over && !figured;

  /// The button's radius at rest.
  double buttonRadius(HeroPictureKind kind) => figured
      ? over
            ? side * 42 / 232
            : math.max(40, side * 0.145)
      : over
      ? kind == HeroPictureKind.collage
            ? side * 62 / 412
            : math.min(52, side * 52 / 364)
      : switch (kind) {
          HeroPictureKind.collage => side * 0.156,
          HeroPictureKind.cover => math.max(40, side * 0.128),
          HeroPictureKind.portrait => math.max(40, side * 0.13),
        };

  /// The button's middle on the picture, as shares of its side.
  Offset buttonPlace(HeroPictureKind kind) => figured
      ? const Offset(0.9, 0.9)
      : switch (kind) {
          HeroPictureKind.cover => const Offset(0.84, 0.932),
          HeroPictureKind.collage => const Offset(0.84, 0.84),
          HeroPictureKind.portrait => const Offset(0.835, 0.857),
        };

  List<Object> get _all => [
    form,
    side,
    left,
    textStart,
    textWidth,
    statusBar,
    edgeInset,
    backSlot,
    pictureTop,
    barStart,
    barEnd,
    songs,
    under,
    fades,
    figured,
    asideStart,
    asideWidth,
  ];

  @override
  bool operator ==(Object other) =>
      other is HeroMetrics && listEquals(_all, other._all);

  @override
  int get hashCode => Object.hashAll(_all);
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
    required this.blur,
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

  /// Whether the bar frosts the list instead, as every other bar.
  final bool blur;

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
    blur: blur,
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
    ..blur = blur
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
    required bool blur,
    required double titleSize,
    required bool titleTravels,
    required TextDirection textDirection,
  }) : _metrics = metrics,
       _kind = kind,
       _mainPresence = mainPresence,
       _surface = surface,
       _blur = blur,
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

  bool _blur;
  set blur(bool value) {
    if (value == _blur) return;
    _blur = value;
    markNeedsCompositingBitsUpdate();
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
  final _fades = <HeroSlot, LayerHandle<OpacityLayer>>{};
  final _frost = BarFrostLayers();

  /// Whether the bar frosts what passes under it now.
  @visibleForTesting
  bool get frosted => _frost.filtering;

  @override
  bool get alwaysNeedsCompositing => _blur;

  double _width = 0;

  /// The picture's side at rest here, which a long title may make smaller.
  double _side = 0;
  double get _foot => _metrics.pictureTop + _side;

  /// Where the details and the buttons start; one line, or the buttons under
  /// the details.
  double _rowTop = 0;
  double _rowHeight = 0;
  bool _stacked = false;

  /// The least room for the details beside the buttons once they break.
  static const _besideMin = 170.0;
  double _detailsTop = 0;
  double _buttonsTop = 0;
  double _figureTop = 0;
  double _titleTop = 0;
  double _bar = 0;
  double _along = 0;
  double _ride = 0;
  Path? _picturePath;

  /// What [_picturePath] was made from.
  Object? _outline;

  @visibleForTesting
  Path? get picturePath => _picturePath;

  /// The corners the picture is cut with now, on the screen.
  BorderRadius get pictureCorners => _pictureCorners;
  BorderRadius _pictureCorners = BorderRadius.zero;

  /// The circle cut out of the picture around the main button now.
  ({Offset center, double radius})? get bite => _bite;
  ({Offset center, double radius})? _bite;

  /// The middles of the bar's buttons that lie on a picture across the
  /// screen.
  List<Offset> get barButtons {
    final m = _metrics;
    if (!m.spans || _bar > 0) return const [];
    const target = kMinInteractiveDimension;
    final inset = m.edgeInset + target / 2;
    final end = _width - m.barEnd;
    final trailing = _part(HeroSlot.trailing)?.size.width ?? 0;
    return [
      if (_part(HeroSlot.leading) != null)
        Offset(_mirror(m.barStart + inset, 0), m.barCenter),
      for (var x = end - inset; x > end - trailing; x -= target)
        Offset(_mirror(x, 0), m.barCenter),
    ];
  }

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
    _frost.clear();
    for (final handle in [..._transforms.values, ..._fades.values]) {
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
    _part(
      HeroSlot.clock,
    )?.layout(BoxConstraints.tight(Size(width, m.statusBar)));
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
    final title = _part(HeroSlot.title)
      ?..layout(
        BoxConstraints(maxWidth: math.max(0, m.textWidth)),
        parentUsesSize: true,
      );
    _layoutTexts();
    final maxExtent = _restTexts(title?.size ?? Size.zero);
    final minExtent = m.form == CollectionForm.pane ? maxExtent : m.barBottom;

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
      // A column beside the songs takes touches over its whole height.
      hitTestExtent: m.form == CollectionForm.pane
          ? constraints.viewportMainAxisExtent
          : null,
      cacheExtent: layoutExtent > 0
          ? -constraints.cacheOrigin + layoutExtent
          : layoutExtent,
      hasVisualOverflow: true,
    );
  }

  /// Lays the details out beside the buttons, or over them where a wide
  /// page's column would break their line.
  void _layoutTexts() {
    final m = _metrics;
    final aside = BoxConstraints(
      maxWidth: math.max(0, m.over ? m.asideWidth : m.textWidth),
    );
    final row = _part(HeroSlot.row)
      ?..layout(
        m.figured || m.form == CollectionForm.pane
            ? aside
            : BoxConstraints(maxWidth: _width),
        parentUsesSize: true,
      );
    final buttons = row?.size ?? Size.zero;
    if (m.figured) {
      _part(HeroSlot.figure)?.layout(aside, parentUsesSize: true);
      final details = _part(HeroSlot.details)
        ?..layout(
          BoxConstraints(maxWidth: math.max(0, m.textWidth)),
          parentUsesSize: true,
        );
      final text = details?.size.height ?? 0;
      _stacked = true;
      _rowHeight = m.form == CollectionForm.pane
          ? text + 12 + buttons.height
          : text;
      return;
    }
    final beside = buttons.isEmpty ? 0.0 : buttons.width + (m.over ? 24 : 16);
    final details = _part(HeroSlot.details);
    _stacked = false;
    if (details != null) {
      final narrow = math.max(0.0, m.textWidth - beside);
      // Asked, not laid out twice: a size that eases in there would start
      // over in every frame.
      if (!m.over && details.getMaxIntrinsicWidth(double.infinity) > narrow) {
        // One more line beside the buttons reads better than a row for them.
        // Without one the line would be cut.
        final text = details.getMaxIntrinsicHeight(narrow);
        final breaks = text > details.getMaxIntrinsicHeight(m.textWidth) + 1;
        _stacked = !breaks || narrow < _besideMin || text > buttons.height + 22;
      }
      details.layout(
        BoxConstraints(maxWidth: _stacked ? m.textWidth : narrow),
        parentUsesSize: true,
      );
    }
    final text = details?.size.height ?? 0;
    _rowHeight = _stacked
        ? text + 12 + buttons.height
        : math.max(text, buttons.height);
  }

  /// Sets where the texts rest, and returns the header's whole extent.
  double _restTexts(Size title) {
    final m = _metrics;
    _side = m.side;
    if (m.figured && m.form != CollectionForm.pane) {
      return _restBesideFigure(title);
    }
    final double extent;
    switch (m.form) {
      case CollectionForm.over:
        // The button hangs below a cover: a title that reaches it starts
        // under it.
        final reaches =
            _kind == HeroPictureKind.cover &&
            _part(HeroSlot.main) != null &&
            m.textStart + title.width >
                _mainRest.dx - m.buttonRadius(_kind) - 8;
        _titleTop = _foot + (reaches ? _buttonDrop + 2 : 12);
        _rowTop = _titleTop + title.height + 6;
        extent = _rowTop + _rowHeight + 16;
      case CollectionForm.side:
        _rowTop = _foot - 13 - _rowHeight;
        _titleTop = _rowTop - 12 - title.height;
        // Large texts grow downward, out of the bar.
        final shift = math.max(0.0, m.barBottom - _titleTop);
        _titleTop += shift;
        _rowTop += shift;
        extent = math.max(_foot + 40, _rowTop + _rowHeight + 28);
      case CollectionForm.pane:
        final portrait = _kind == HeroPictureKind.portrait;
        final before = portrait ? 14.0 : 26.0;
        final between = portrait ? 4.0 : 12.0;
        final texts = before + title.height + between + _rowHeight;
        final room =
            constraints.viewportMainAxisExtent - m.pictureTop - m.under - texts;
        _side = math.min(m.side, math.max(120, room));
        _titleTop = _foot + before;
        _rowTop = _titleTop + title.height + between;
        extent = m.pictureTop;
    }
    final text = _part(HeroSlot.details)?.size.height ?? 0;
    final buttons = _part(HeroSlot.row)?.size.height ?? 0;
    _detailsTop = _rowTop + (_stacked ? 0 : (_rowHeight - text) / 2);
    _buttonsTop = _rowTop + (_stacked ? text + 12 : (_rowHeight - buttons) / 2);
    return extent;
  }

  /// The same for a page with a figure: it and the buttons stand beside the
  /// cover, and on a phone the title and the details under it.
  double _restBesideFigure(Size title) {
    final m = _metrics;
    final figure = _part(HeroSlot.figure)?.size.height ?? 0;
    final buttons = _part(HeroSlot.row)?.size.height ?? 0;
    final text = _part(HeroSlot.details)?.size.height ?? 0;
    if (m.over) {
      _figureTop = m.pictureTop + 6;
      _buttonsTop = math.max(_foot - buttons, _figureTop + figure + 8);
      _titleTop = math.max(_foot + 20, _buttonsTop + buttons + 8);
      _rowTop = _detailsTop = _titleTop + title.height + 2;
      return _detailsTop + text + 4;
    }
    _titleTop = m.pictureTop + 4;
    _rowTop = _detailsTop = _titleTop + title.height + 4;
    _figureTop = math.max(
      _foot - buttons - 8 - figure,
      _detailsTop + text + 12,
    );
    _buttonsTop = _figureTop + figure + 8;
    return math.max(_foot, _buttonsTop + buttons) + 28;
  }

  /// How much of a part shows as it nears the bar, under which nothing but
  /// the songs passes.
  double _clearOfBar(double top) => segment(
    top + _pull - _offset,
    _metrics.barBottom - 30,
    _metrics.barBottom,
  );

  double _offset = 0;
  double _pull = 0;

  void _place(double offset, double pull) {
    final m = _metrics;
    // A cover in a column of its own stays while the songs scroll.
    final still = m.form == CollectionForm.pane;
    _offset = still ? 0 : offset;
    _pull = still ? 0 : pull;
    final undocked = _foot - m.barBottom;
    _bar = still
        ? segment(offset, 0, 14)
        : segment(offset, undocked - 20, undocked + 6);
    _placePicture();

    final scrolled = _pull - _offset;
    // Beside the cover the texts leave before the button crosses them.
    final shown = still || m.spans ? 1.0 : 1 - segment(_ride, 0.4, 0.58);
    // Beside a figure the title waits at the bar while the rest passes it.
    final beside = m.figured && !still;
    double clear(double top) =>
        beside ? math.min(shown, _clearOfBar(top)) : shown;
    final aside = m.figured && m.over ? m.asideStart : m.textStart;
    if (_part(HeroSlot.details) case final details?) {
      _put(details, m.textStart, _detailsTop + scrolled);
      _dataOf(details).opacity = m.over && beside
          ? _clearOfBar(_detailsTop)
          : clear(_detailsTop);
    }
    if (_part(HeroSlot.figure) case final figure?) {
      _put(figure, aside, _figureTop + scrolled);
      _dataOf(figure).opacity = clear(_figureTop);
    }
    if (_part(HeroSlot.row) case final row?) {
      _put(
        row,
        _stacked
            ? aside
            : m.textStart + m.textWidth + (m.over ? 4 : 0) - row.size.width,
        _buttonsTop + scrolled,
      );
      _dataOf(row).opacity = clear(_buttonsTop);
    }
    if (_part(HeroSlot.leading) case final leading?) {
      _put(leading, m.barStart, m.barCenter - leading.size.height / 2);
    }
    final trailing = _part(HeroSlot.trailing);
    if (trailing != null) {
      _put(
        trailing,
        _width - m.barEnd - trailing.size.width,
        m.barCenter - trailing.size.height / 2,
      );
    }
    _placeTitle();
    scroll.update(
      along: _along,
      ride: _part(HeroSlot.main) == null ? 0 : _ride,
      roll: offset * 0.004,
    );
  }

  double get _trailingWidth =>
      _part(HeroSlot.trailing)?.size.width ?? _metrics.edgeInset;

  void _placeTitle() {
    final m = _metrics;
    final scrolled = _pull - _offset;
    final still = m.form == CollectionForm.pane;
    final back = m.barStart + m.backSlot + 4;
    final start = still ? back + 4 : back + HeroMetrics.dockedPicture + 10;
    final end = still || _part(HeroSlot.main) == null
        ? _width - m.barEnd - _trailingWidth - 8
        : _mainDock.dx - HeroMetrics.dockedButton - 10;
    final room = math.max(0.0, end - start);
    var docked = 0.0;
    if (_part(HeroSlot.title) case final title?) {
      _dataOf(title).opacity = m.figured && !still && !_titleTravels
          ? _clearOfBar(_titleTop)
          : 1;
      if (still) {
        _put(title, m.textStart, _titleTop);
        docked = 1;
      } else if (_titleTravels) {
        final rest = _titleTop + title.size.height / 2;
        final run = rest - m.barCenter;
        // A title right under the bar has less of a way to go.
        final runway = math.max(1.0, math.min(_titleRun, run));
        docked = smooth((_offset - run + runway) / runway);
        final scale = mix(
          1,
          math.min(1, HeroMetrics.dockedTitleSize / _titleSize),
          docked,
        );
        title.layout(
          BoxConstraints(
            maxWidth: mix(math.max(0, m.textWidth), room / scale, docked),
          ),
          parentUsesSize: true,
        );
        final along = mix(m.textStart, start, docked);
        _put(
          title,
          m.over ? along : math.max(along, _pictureEnd + 10),
          math.max(m.barCenter, rest + scrolled) -
              title.size.height * scale / 2,
          scale: scale,
        );
      } else {
        _put(title, m.textStart, _titleTop + scrolled);
        final foot = _titleTop + title.size.height - _offset - m.barBottom;
        docked = smooth(1 - segment(foot, -10, 26));
      }
    }
    if (_part(HeroSlot.barTitle) case final barTitle?) {
      // Beside its title the picture is still on its way as the word comes in.
      final clear = m.over || still ? start : math.max(start, _pictureEnd + 10);
      barTitle.layout(
        BoxConstraints(maxWidth: math.max(0, room - (clear - start))),
        parentUsesSize: true,
      );
      _put(
        barTitle,
        clear,
        m.barCenter - barTitle.size.height / 2 + (1 - docked) * 10,
      );
      _dataOf(barTitle).opacity = docked;
    }
  }

  /// Where the button waits in the bar: on a phone in the place of the
  /// second last action, which gives way, else before them all.
  Offset get _mainDock => Offset(
    _width -
        (_metrics.over
            ? _metrics.edgeInset + 48
            : _metrics.barEnd + _trailingWidth) -
        8 -
        24,
    _metrics.barCenter,
  );

  /// How far the button hangs below a cover.
  static const _buttonDrop = 24.0;

  /// The button's middle at the top of the page.
  Offset get _mainRest {
    final m = _metrics;
    final left = m.left;
    if (!m.spans) {
      final place = m.buttonPlace(_kind);
      return Offset(left + _side * place.dx, m.pictureTop + _side * place.dy);
    }
    final radius = m.buttonRadius(_kind);
    return switch (_kind) {
      HeroPictureKind.cover => Offset(
        left + m.side - radius - 14,
        _foot - radius + _buttonDrop,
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

  /// Where the picture ends now, from the leading edge.
  double _pictureEnd = 0;

  void _placePicture() {
    final m = _metrics;
    final offset = _offset;
    final pull = _pull;
    final kind = _kind;
    const small = HeroMetrics.dockedPicture;

    final dockFoot = m.barCenter + small / 2;
    final along = _along = (offset / (_foot - dockFoot)).clamp(0.0, 1.0);
    // Pulled down, a cover across the screen grows; the others move.
    final grown = m.spans ? pull : 0.0;
    final top =
        mix(m.pictureTop, m.barCenter - small / 2, along) + pull - grown;
    final foot = math.max(dockFoot, _foot - offset + pull);
    final side = foot - top;
    // Beside its title it clears the back button before it reaches the bar.
    final across = m.spans ? along : 1 - math.pow(1 - along, 4).toDouble();
    final x = mix(m.left, m.barStart + m.backSlot + 4, across) - grown / 2;
    _pictureEnd = x + side;

    // The picture is cut around the button.
    final whole = m.buttonRadius(kind);
    final radius = whole * _side / m.side;
    final rest = _mainRest;
    final dock = _mainDock;
    final ride = _ride = (offset / (rest.dy - dock.dy)).clamp(0.0, 1.0);
    final Offset center;
    if (m.spans) {
      center = Offset(
        mix(rest.dx, dock.dx, smooth(ride)) + pull * 0.3,
        math.max(dock.dy, rest.dy - offset + pull),
      );
    } else {
      // It stays on the shrinking cover, then crosses to the bar's end.
      final place = m.buttonPlace(kind);
      final cross = smooth(segment(ride, 0.6, 1));
      center = Offset(
        mix(x + side * place.dx, dock.dx, cross),
        mix(top + side * place.dy, dock.dy, cross),
      );
    }
    final presence = _mainPresence.value;
    final size =
        (mix(radius, HeroMetrics.dockedButton, smooth(segment(ride, 0.3, 1))) +
            grown * 0.05) *
        presence;
    final main = _part(HeroSlot.main);
    if (main != null) {
      final scale = size / whole;
      _put(
        main,
        center.dx - size,
        center.dy - size,
        scale: math.max(scale, 1e-3),
        width: size * 2,
      );
      _dataOf(main).opacity = presence < 0.02 ? 0 : 1;
    }

    final picture = _part(HeroSlot.picture);
    _bite = null;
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
    final outline = (
      center: _pictureRect.center,
      half: cover ? side / 2 : side * 0.476,
      top: narrow ? corner : corner * segment(along, 0, 0.12),
      bottom: corner,
      melt: cover ? smooth(segment(along, 0.55, 1)) : 1.0,
      turn: along * (cover ? 1.4 : 1.6) + pull * 0.004,
      biteCenter: Offset(_mirror(center.dx, 0), center.dy),
      biteRadius: bite,
    );
    double round(double corner) => mix(corner, outline.half, outline.melt);
    _pictureCorners = BorderRadius.vertical(
      top: Radius.circular(round(outline.top)),
      bottom: Radius.circular(round(outline.bottom)),
    );
    _bite = (center: outline.biteCenter, radius: bite);
    // In the bar, or beside the songs, a scroll asks for the same one again.
    if (_picturePath != null && outline == _outline) return;
    _outline = outline;
    _picturePath = heroOutline(
      center: outline.center,
      half: outline.half,
      top: outline.top,
      bottom: outline.bottom,
      melt: outline.melt,
      shape: SoftShape.cookie9.radii,
      turn: outline.turn,
      biteCenter: outline.biteCenter,
      biteRadius: outline.biteRadius,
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
    // Under a frosted bar a part still shows, softly.
    final hidden = _bar > 0 && _frosts ? 0.0 : _metrics.barBottom;
    double foot(double top) => top + child.size.height - _offset + _pull;
    return switch (slot) {
      HeroSlot.details => foot(_detailsTop) > hidden,
      HeroSlot.row => foot(_buttonsTop) > hidden,
      HeroSlot.figure => foot(_figureTop) > hidden,
      HeroSlot.title =>
        _titleTravels || _titleTop + child.size.height - _offset > hidden,
      _ => true,
    };
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (geometry?.visible != true) return;
    _paintPart(context, offset, HeroSlot.clock);
    _paintPart(context, offset, HeroSlot.details);
    _paintPart(context, offset, HeroSlot.row);
    _paintPart(context, offset, HeroSlot.figure);
    if (!_titleTravels) _paintPart(context, offset, HeroSlot.title);
    if (_bar > 0) {
      _paintBar(context, offset);
    } else {
      _frost.clear();
    }
    _paintPicture(context, offset);
    paintShade(context.canvas, offset, _width);
    if (_titleTravels) _paintPart(context, offset, HeroSlot.title);
    _paintPart(context, offset, HeroSlot.barTitle);
    _paintPart(context, offset, HeroSlot.leading);
    _paintPart(context, offset, HeroSlot.trailing);
    _paintPart(context, offset, HeroSlot.main);
  }

  /// Shades the top of a cover across the screen, [width] wide, so the clock
  /// and the icons beside it stay readable on any cover. One on its way in or
  /// out has a part of it, [strength].
  void paintShade(
    Canvas canvas,
    Offset offset,
    double width, [
    double strength = 1,
  ]) {
    if (!_metrics.spans || _bar >= 1) return;
    final shade = offset & Size(width, _metrics.statusBar + 28);
    canvas.drawRect(
      shade,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _surface.withValues(alpha: 0.56 * (1 - _bar) * strength),
            _surface.withValues(alpha: 0),
          ],
        ).createShader(shade),
    );
  }

  /// The part of the bar the songs pass under, on the page's own colour.
  Rect get _barRect {
    final m = _metrics;
    if (m.form != CollectionForm.pane) {
      return Rect.fromLTWH(0, 0, _width, m.barBottom);
    }
    final start = m.songs - 12;
    final width = math.max(0.0, _width - start);
    return Rect.fromLTWH(
      _mirror(start, width),
      0,
      width,
      m.fades ? m.barBottom : m.pictureTop,
    );
  }

  /// Whether the bar frosts the songs. Over the names of a table's columns
  /// it stays solid, but for the pane, where the names frost it with them
  /// ([PaneHeadFrost]).
  bool get _frosts => _blur && _metrics.fades;

  void _paintBar(PaintingContext context, Offset offset) {
    if (_frosts) {
      _frost.paint(
        context,
        offset,
        _barRect,
        color: _surface,
        amount: _bar,
        needsCompositing: needsCompositing,
      );
      return;
    }
    _frost.clear();
    if (_blur && _metrics.form == CollectionForm.pane) return;
    _paintGround(context.canvas, offset);
  }

  /// The bar without blur.
  void _paintGround(Canvas canvas, Offset offset) {
    final bar = _barRect.shift(offset);
    final color = _surface.withValues(alpha: _surface.a * _bar);
    canvas.drawRect(bar, Paint()..color = color);
    if (!_metrics.fades) return;
    final fade = bar.bottomLeft & Size(bar.width, HeroMetrics.barFade);
    canvas.drawRect(
      fade,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color, _surface.withValues(alpha: 0)],
        ).createShader(fade),
    );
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
    final shows = child != null && _shows(slot, child);
    final opacity = shows ? _dataOf(child).opacity : 0.0;
    if (opacity > 0 && opacity < 1) {
      final fade = _fades[slot] ??= LayerHandle<OpacityLayer>();
      fade.layer = context.pushOpacity(
        offset,
        (opacity * 255).round(),
        (context, offset) => _paintChild(context, offset, slot, child),
        oldLayer: fade.layer,
      );
      return;
    }
    _fades[slot]?.layer = null;
    _paintChild(context, offset, slot, shows ? child : null);
  }

  void _paintChild(
    PaintingContext context,
    Offset offset,
    HeroSlot slot,
    RenderBox? child,
  ) {
    final handle = _transforms[slot] ??= LayerHandle<TransformLayer>();
    if (child == null) {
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
  }) =>
      _bar > 0.5 &&
      _barRect.contains(Offset(crossAxisPosition, mainAxisPosition));

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (_metrics.form == CollectionForm.pane) {
      config.addTagForChildren(RenderViewport.excludeFromScrolling);
    }
  }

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
