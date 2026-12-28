import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart'
    show SoftShape;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/home_stage/cover_kick.dart';

/// Marks a section of Home that folds into a row of the list that arranges
/// it.
class FoldSection extends InheritedWidget {
  const FoldSection({super.key, required this.id, required super.child});

  final HomeSection id;

  static HomeSection? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FoldSection>()?.id;

  @override
  bool updateShouldNotify(FoldSection oldWidget) => id != oldWidget.id;
}

/// Marks the [words] that name a [FoldSection], which its row takes over.
class FoldTitle extends StatelessWidget {
  const FoldTitle({super.key, required this.words, required this.child});

  final String words;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// What shows of a picture on the page, and the square of it that becomes the
/// small cover in the row.
typedef FoldPart = ({Rect whole, Rect heart});

/// Marks a picture that flies into its section's row, as a [KickedCover]
/// does. [part] is told how large its box is.
class FoldCover extends StatelessWidget {
  const FoldCover({
    super.key,
    required this.part,
    this.shape,
    required this.child,
  });

  final FoldPart Function(Size size) part;

  /// The shape its largest cover is cut to, null for one that fills the box.
  final SoftShape? shape;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Where a section stood on the page.
class FoldedSection {
  FoldedSection(this.rect);

  final Rect rect;
  Rect? title;
  final covers = <FoldPart>[];
}

/// A page as it looked when it began to fold: its picture, and where its
/// sections stood in it.
class FoldedPage {
  FoldedPage._(this.image, this.ratio, this.size, this.bar, this.sections);

  final ui.Image image;
  final double ratio;
  final Size size;

  /// How far down the page's header lay over the sections.
  final double bar;
  final Map<HomeSection, FoldedSection> sections;

  /// The most covers of a section that fly.
  static const flights = 3;

  /// The page in [boundary]. A row only takes over a heading that says what
  /// [nameOf] its section says.
  static FoldedPage? of(
    GlobalKey boundary, {
    required String Function(HomeSection section) nameOf,
  }) {
    final context = boundary.currentContext;
    final page = context?.findRenderObject();
    if (context == null ||
        page is! RenderRepaintBoundary ||
        !page.hasSize ||
        page.size.isEmpty ||
        !page.size.isFinite ||
        !WidgetsBinding.instance.framesEnabled ||
        !RasterSnapshots.ready ||
        !TickerMode.getValuesNotifier(context).value.enabled ||
        !MaterialMotionScope.allows(
          context,
          MaterialMotionTier.high,
          MotionArea.pages,
        )) {
      return null;
    }
    final tier = MaterialMotionScope.deviceOf(context);
    final ratio = tier.snapshotRatio(
      page.size,
      View.of(context).devicePixelRatio,
    );
    final limit = tier == MaterialMotionTier.flagship ? flights : 1;
    var bar = 0.0;
    final sections = <HomeSection, FoldedSection>{};
    FoldedSection? section;
    HomeSection? id;

    // What a list keeps alive off the page has no place on it.
    Rect? rectOf(Element element, [Rect? part]) {
      final box = element.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return null;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(page),
        part ?? Offset.zero & box.size,
      );
      return rect.isFinite && !rect.isEmpty ? rect : null;
    }

    FoldPart? coverOf(Element element, Rect seen) {
      final widget = element.widget;
      final box = element.findRenderObject();
      final part = widget is FoldCover && box is RenderBox && box.hasSize
          ? widget.part(box.size)
          : null;
      final whole = rectOf(element, part?.whole)?.intersect(seen);
      if (whole == null || whole.width <= 16 || whole.height <= 16) return null;
      final heart = rectOf(element, part?.heart)?.intersect(whole) ?? Rect.zero;
      final side = heart.shortestSide;
      if (side <= 8) return null;
      return (
        whole: whole,
        heart: Rect.fromCenter(center: heart.center, width: side, height: side),
      );
    }

    void visit(Element element) {
      final widget = element.widget;
      if (widget is AppSliverHeader) {
        if (element.findRenderObject() case final RenderSliver header) {
          bar = header.geometry?.paintExtent ?? 0;
        }
        return;
      }
      if (widget is FoldSection) {
        final rect = rectOf(element);
        if (rect == null) return;
        final part = sections[widget.id] = FoldedSection(rect);
        if (rect.bottom <= bar || rect.top >= page.size.height) return;
        id = widget.id;
        section = part;
        element.visitChildren(visit);
        section = null;
        return;
      }
      if (section case final section?) {
        if (section.title != null && section.covers.length >= limit) return;
        if (widget is FoldTitle && widget.words == nameOf(id!)) {
          final rect = rectOf(element);
          if (rect != null && rect.top >= bar - 1) section.title = rect;
        }
        if (widget is FoldCover || widget is KickedCover) {
          if (section.covers.length < limit) {
            final seen = Rect.fromLTRB(
              0,
              bar,
              page.size.width,
              page.size.height,
            );
            if (coverOf(element, seen) case final cover?) {
              section.covers.add(cover);
            }
          }
          return;
        }
      }
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    final ui.Image image;
    try {
      image = page.toImageSync(pixelRatio: ratio);
    } catch (_) {
      // The list can still open if the surface was lost during this frame.
      return null;
    }
    return FoldedPage._(image, ratio, page.size, bar, sections);
  }

  /// Draws what stood at [from] on the page to [to], but not what the header
  /// covered unless [whole].
  void draw(
    Canvas canvas,
    Rect from,
    Rect to,
    Paint paint, {
    bool whole = false,
  }) {
    final seen = from.intersect(
      Rect.fromLTRB(0, whole ? 0 : bar, size.width, size.height),
    );
    if (seen.width <= 0 || seen.height <= 0) return;
    final across = to.width / from.width;
    final down = to.height / from.height;
    canvas.drawImageRect(
      image,
      Rect.fromLTRB(
        seen.left * ratio,
        seen.top * ratio,
        seen.right * ratio,
        seen.bottom * ratio,
      ),
      Rect.fromLTWH(
        to.left + (seen.left - from.left) * across,
        to.top + (seen.top - from.top) * down,
        seen.width * across,
        seen.height * down,
      ),
      paint,
    );
  }

  void dispose() => image.dispose();
}

/// The measures of the list a page folds into.
@immutable
class FoldForm {
  const FoldForm._({
    required this.height,
    required this.thumbs,
    required this.spacing,
    required this.outer,
  });

  factory FoldForm.of(
    double width, {
    required double textScale,
    required double outer,
  }) {
    final narrow = width < 340;
    return FoldForm._(
      height: math.max(68, 2 * nameSize * 1.25 * textScale + 20),
      thumbs: narrow ? 2 : FoldedPage.flights,
      spacing: narrow ? 24 : 30,
      outer: outer,
    );
  }

  static const maxWidth = 620.0;
  static const gap = 3.0;
  static const inner = 8.0;
  static const nameSize = 16.0;

  /// Where a row's name starts, and the side of its covers.
  static const nameStart = 56.0;
  static const thumb = 31.0;

  /// From a row's end to its switch, and to the middle of its last cover.
  static const switchEnd = 20.0;
  static const thumbEnd = 102.0;

  /// How far the page is folded once its title is gone and the list's may
  /// come.
  static const titleTurn = 0.2;

  final double height;
  final int thumbs;
  final double spacing;

  /// The corners at the ends of the list.
  final double outer;

  double get pitch => height + gap;

  /// The room a name has in a row this wide beside [marks] covers or icons.
  double nameWidth(double width, int marks) =>
      width - nameStart - thumbEnd - (marks - 1) * spacing - thumb / 2 - 8;

  /// From a row's end to the middle of cover [index] of [count].
  double thumbAt(int index, int count) =>
      thumbEnd + (count - 1 - index) * spacing;

  @override
  bool operator ==(Object other) =>
      other is FoldForm &&
      height == other.height &&
      thumbs == other.thumbs &&
      outer == other.outer;

  @override
  int get hashCode => Object.hash(height, thumbs, outer);
}

class _FoldRow {
  final y = StageSpring(0, stiffness: 300, damping: 0.84);
  final lift = StageSpring(0, stiffness: 320, damping: 0.8);

  /// Comes in where a change brings a row to the list.
  final shown = StageSpring(1, stiffness: 300, damping: 1);

  /// Its box as last drawn, in the list.
  Rect rect = Rect.zero;

  /// Whether its name takes more lines than its heading on the page.
  bool wraps = false;

  late final springs = [y, lift, shown];
}

/// Folds a page's sections into rows and back, and lets a row be dragged to
/// another place.
class FoldMotion extends ChangeNotifier with WidgetsBindingObserver {
  FoldMotion(
    TickerProvider vsync, {
    required FoldForm form,
    required List<HomeSection> order,
    required this.onClosed,
    this.onFrame,
    bool still = false,
  }) : _form = form,
       _still = still,
       _order = [...order] {
    _ticker = vsync.createTicker(_tick);
    for (final (index, section) in _order.indexed) {
      _rows[section] = _FoldRow()..y.jump(index * form.pitch);
    }
  }

  final VoidCallback onClosed;

  /// Scrolls a held row at the edge. True requests another frame.
  final bool Function(double seconds)? onFrame;

  /// Reduced motion folds in one step.
  bool _still;
  bool get still => _still;

  set still(bool value) {
    if (_still == value) return;
    _still = value;
    if (value && _ticker.isActive) _run();
  }

  late final Ticker _ticker;
  Duration _last = Duration.zero;

  final _fold = StageSpring(0, stiffness: 170, damping: 0.9);
  final _transition = ValueNotifier(0);
  final _rows = <HomeSection, _FoldRow>{};
  FoldedPage? _page;
  Map<HomeSection, Rect> _starts = const {};
  FoldForm _form;
  List<HomeSection> _order;
  HomeSection? _held;

  /// The rows from the top.
  List<HomeSection> get order => List.unmodifiable(_order);

  /// The row a finger holds.
  HomeSection? get held => _held;

  /// The header and the fade change only while folding or unfolding.
  Listenable get transition => _transition;

  /// Without a picture the list fades in at its final size.
  double get open => _page == null ? 1 : _fold.value.clamp(0.0, 1.0);
  bool get closes => _fold.target == 0;
  bool get takesTouch => !closes && _fold.value > 0.6;

  /// The list as a whole gives way to the page under it at the very end.
  double get cover => _page == null
      ? _fold.value.clamp(0.0, 1.0)
      : closes
      ? segment(open, 0, 0.02)
      : 1;

  /// Where a row's top belongs in the list.
  double topOf(HomeSection section) => _rows[section]?.y.value ?? 0;

  /// Follows a change to which rows the list has, or to their order.
  void arrange(List<HomeSection> next) {
    _order = [...next];
    _rows.removeWhere((section, _) => !next.contains(section));
    for (final (index, section) in next.indexed) {
      _rows[section] ??= _FoldRow()
        ..y.jump(index * _form.pitch)
        ..shown.value = 0;
    }
    if (!_rows.containsKey(_held)) _held = null;
    _aim();
    _run();
  }

  /// Takes on other measures at once, as the window's size changes. Told
  /// while the list is built, so nobody is notified.
  void resize(FoldForm form) {
    if (form == _form) return;
    _form = form;
    _aim();
    for (final row in _rows.values) {
      row.y.jump(row.y.target);
    }
  }

  void _aim() {
    for (final (index, section) in _order.indexed) {
      if (section != _held) _rows[section]!.y.target = index * _form.pitch;
    }
  }

  void fold(FoldedPage? page) {
    _take(page);
    _fold
      ..target = 1
      ..value = math.max(_fold.value, 0.001);
    _run();
  }

  void unfold(FoldedPage? page) {
    drop();
    _take(page);
    _fold.target = 0;
    _run();
  }

  void _take(FoldedPage? page) {
    if (identical(_page, page)) return;
    if (_page == null) {
      WidgetsBinding.instance.addObserver(this);
      RasterSnapshots.readiness.addListener(_checkSurface);
    } else if (page == null) {
      WidgetsBinding.instance.removeObserver(this);
      RasterSnapshots.readiness.removeListener(_checkSurface);
    }
    _page?.dispose();
    _page = page;
    _starts = page == null ? const {} : _startsOn(page);
  }

  // The surface may disappear and return between two frames. Continue
  // with the simple fade, keeping the edit and its rows in place.
  void _discardPicture() {
    if (_page == null) return;
    _take(null);
    _transition.value++;
    notifyListeners();
  }

  void _checkSurface() {
    if (!RasterSnapshots.ready) _discardPicture();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _discardPicture();
    }
  }

  @override
  void didHaveMemoryPressure() => _discardPicture();

  /// Where each row comes from: its section, or beside the nearest one where
  /// the section was out of sight or hidden.
  Map<HomeSection, Rect> _startsOn(FoldedPage page) {
    final starts = <HomeSection, Rect>{};
    final any = page.sections.values.firstOrNull?.rect;
    final left = any?.left ?? 0;
    final width = any?.width ?? page.size.width;
    final first = _order.indexWhere(page.sections.containsKey);
    var y = first < 0
        ? page.size.height * 0.3
        : page.sections[_order[first]]!.rect.top;
    for (var i = first - 1; i >= 0; i--) {
      y -= _form.pitch * 2;
      starts[_order[i]] = Rect.fromLTWH(left, y, width, _form.height);
    }
    for (final section in _order.skip(math.max(0, first))) {
      final part = page.sections[section]?.rect;
      if (part != null) y = part.bottom;
      starts[section] = part ?? Rect.fromLTWH(left, y, width, 0);
    }
    return starts;
  }

  void hold(HomeSection section, double top) {
    final row = _rows[section];
    if (row == null || closes) return;
    _held = section;
    row.lift.target = 1;
    move(top);
  }

  /// Puts the held row's top at [top], and says whether it passed another.
  bool move(double top) {
    final held = _held;
    if (held == null) return false;
    final pitch = _form.pitch;
    final at = top.clamp(-20.0, (_order.length - 1) * pitch + 20);
    _rows[held]!.y.jump(at);
    return place(held, (at / pitch).round());
  }

  /// Gives [section] place [to] in the list, and says whether that is
  /// another one.
  bool place(HomeSection section, int to) {
    final at = to.clamp(0, _order.length - 1);
    final moves = at != _order.indexOf(section);
    if (moves) {
      _order
        ..remove(section)
        ..insert(at, section);
      _aim();
    }
    _run();
    return moves;
  }

  void drop() {
    final held = _held;
    if (held == null) return;
    _held = null;
    _rows[held]!.lift.target = 0;
    _aim();
    _run();
  }

  void _run() {
    if (still) _step(double.infinity, scrolling: _held != null);
    if (!_ticker.isActive && (!still || _held != null)) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final seconds = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    final scrolling = _held != null && (onFrame?.call(seconds) ?? false);
    _step(
      still ? double.infinity : seconds / MotionPace.timeScale,
      scrolling: scrolling,
    );
  }

  void _step(double seconds, {required bool scrolling}) {
    final folding = !_fold.isResting;
    _fold.step(seconds);
    // Unfold takes a fresh picture after edits. The first one is no longer
    // used once the list has settled, even while a row is being dragged.
    if (_page != null && !closes && _fold.isResting) _take(null);
    var rests = _fold.isResting;
    for (final row in _rows.values) {
      for (final spring in row.springs) {
        spring.step(seconds);
        rests &= spring.isResting;
      }
    }
    final closed = closes && _fold.value <= 0.001;
    if (closed) _fold.jump(0);
    if (closed || (rests && !scrolling)) _ticker.stop();
    if (folding) _transition.value++;
    notifyListeners();
    if (closed) onClosed();
  }

  /// How much a row's upper and lower corners are the list's own: they round
  /// as it comes to an end of the list.
  (double, double) _ends(_FoldRow row) {
    final at = row.y.value / _form.pitch;
    return (
      (1 - at).clamp(0.0, 1.0),
      (at - (_order.length - 2)).clamp(0.0, 1.0),
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _transition.dispose();
    _take(null);
    super.dispose();
  }
}

/// What a row of the list is made of. [name] is laid out at its size in the
/// row and comes from its heading; the others are as large as the row.
/// [covers] is how many small covers [thumbs] has, and [marks] how many of
/// them or of the icons in their place the name makes room for.
typedef FoldRowParts = ({
  HomeSection section,
  int covers,
  int marks,
  Widget name,
  Widget thumbs,
  Widget controls,
});

/// The rows of a folding page.
class FoldList extends StatelessWidget {
  const FoldList({
    super.key,
    required this.motion,
    required this.form,
    required this.rows,
    required this.headingSize,
    required this.ground,
    required this.lifted,
    required this.originOf,
  });

  final FoldMotion motion;
  final FoldForm form;

  /// In an order that stays the same; [FoldMotion.order] says where they
  /// stand.
  final List<FoldRowParts> rows;

  /// The size of a section's name on the page.
  final double headingSize;
  final Color ground;
  final Color lifted;

  /// The list's place on the page.
  final Offset Function() originOf;

  @override
  Widget build(BuildContext context) {
    final mirrored = Directionality.of(context) == TextDirection.rtl;
    return SizedBox(
      height: math.max(0, rows.length * form.pitch - FoldForm.gap),
      // The rows draw where the list places them, all in one layer.
      child: Flow.unwrapped(
        clipBehavior: Clip.none,
        delegate: _FoldFlow(
          motion: motion,
          form: form,
          sections: [for (final row in rows) row.section],
          covers: [for (final row in rows) row.covers],
          marks: [for (final row in rows) row.marks],
          headingScale: headingSize / FoldForm.nameSize,
          originOf: originOf,
          mirrored: mirrored,
        ),
        children: [
          for (final row in rows) ...[
            CustomPaint(
              key: ValueKey((row.section, 0)),
              painter: _FoldGround(
                motion: motion,
                section: row.section,
                thumbs: row.covers,
                form: form,
                ground: ground,
                lifted: lifted,
                mirrored: mirrored,
              ),
            ),
            KeyedSubtree(key: ValueKey((row.section, 1)), child: row.name),
            RepaintBoundary(key: ValueKey((row.section, 2)), child: row.thumbs),
            KeyedSubtree(key: ValueKey((row.section, 3)), child: row.controls),
          ],
        ],
      ),
    );
  }
}

class _FoldFlow extends FlowDelegate {
  _FoldFlow({
    required this.motion,
    required this.form,
    required this.sections,
    required this.covers,
    required this.marks,
    required this.headingScale,
    required this.originOf,
    required this.mirrored,
  }) : super(repaint: motion);

  final FoldMotion motion;
  final FoldForm form;
  final List<HomeSection> sections;
  final List<int> covers;
  final List<int> marks;
  final double headingScale;
  final Offset Function() originOf;
  final bool mirrored;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      i % 4 == 1
      ? BoxConstraints(
          maxWidth: math.max(
            0,
            form.nameWidth(constraints.maxWidth, marks[i ~/ 4]),
          ),
          maxHeight: form.height,
        )
      : BoxConstraints.tight(Size(constraints.maxWidth, form.height));

  @override
  void paintChildren(FlowPaintingContext context) {
    final open = motion.open;
    final origin = open < 1 ? originOf() : Offset.zero;
    // The held row and one on its way down stay above the others.
    List<int>? raised;
    for (var i = 0; i < sections.length; i++) {
      final row = motion._rows[sections[i]];
      if (row == null) continue;
      if (row.lift.value > 0.001) {
        (raised ??= []).add(i);
      } else {
        _row(context, i, open, origin);
      }
    }
    if (raised == null) return;
    if (raised.length > 1) {
      double lift(int i) => motion._rows[sections[i]]!.lift.value;
      raised.sort(
        (a, b) => sections[a] == motion._held
            ? 1
            : sections[b] == motion._held
            ? -1
            : lift(a).compareTo(lift(b)),
      );
    }
    for (final i in raised) {
      _row(context, i, open, origin);
    }
  }

  void _row(FlowPaintingContext context, int i, double open, Offset origin) {
    final section = sections[i];
    final row = motion._rows[section]!;
    final width = context.size.width;
    final slot = Rect.fromLTWH(0, row.y.value, width, form.height);
    final start = motion._starts[section]?.shift(-origin) ?? slot;
    // It has its width before its handle and switch show.
    final across = smooth(segment(open, 0, 0.6));
    final rect = open < 1
        ? Rect.fromLTRB(
            mix(start.left, slot.left, across),
            mix(start.top, slot.top, open),
            mix(start.right, slot.right, across),
            mix(start.bottom, slot.bottom, open),
          )
        : slot;
    row.rect = rect;
    final shown = row.shown.value.clamp(0.0, 1.0);
    if (shown < 0.01) return;

    void put(int part, Offset at, double scale, double opacity) {
      if (opacity < 0.01) return;
      final grow = 1 + 0.025 * row.lift.value;
      final middle = rect.center;
      context.paintChild(
        i * 4 + part,
        opacity: opacity * shown,
        transform: Matrix4.identity()
          ..translateByDouble(middle.dx, middle.dy, 0, 1)
          ..scaleByDouble(grow, grow, 1, 1)
          ..translateByDouble(at.dx - middle.dx, at.dy - middle.dy, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1),
      );
    }

    // The name leaves its heading for the row, past the handle before that
    // one shows. A section without a heading gets its name in place.
    final part = motion._page?.sections[section];
    final name = context.getChildSize(i * 4 + 1)!;
    // One that needs another line in its row cannot stand in for the heading
    // at once; the two dissolve.
    row.wraps =
        part?.title != null &&
        name.height * headingScale > part!.title!.height * 1.5;

    put(0, rect.topLeft, 1, 1);

    var scale = 1.0;
    var x = FoldForm.nameStart;
    var y = rect.height / 2;
    final title = part?.title;
    if (part != null && title != null) {
      final from = mirrored
          ? part.rect.right - title.right
          : title.left - part.rect.left;
      scale = mix(headingScale, 1, open);
      x = mix(from, x, smooth(segment(open, 0, 0.7)));
      y = mix(
        title.center.dy - part.rect.top,
        y,
        smooth(segment(open, 0.1, 0.8)),
      );
    }
    put(
      1,
      Offset(
        mirrored ? rect.right - x - name.width * scale : rect.left + x,
        rect.top + y - name.height * scale / 2,
      ),
      scale,
      title == null
          ? segment(open, 0.6, 1)
          : row.wraps
          ? segment(open, 0.15, 0.55)
          : 1,
    );

    final box = Offset(
      mirrored ? rect.left : rect.right - width,
      rect.center.dy - form.height / 2,
    );
    final flies = covers[i] > 0 && (part?.covers.isNotEmpty ?? false);
    put(2, box, 1, flies ? segment(open, 0.8, 0.96) : segment(open, 0.6, 1));
    put(3, box, 1, segment(open, 0.6, 1));
  }

  @override
  bool shouldRelayout(_FoldFlow oldDelegate) =>
      form != oldDelegate.form || !listEquals(marks, oldDelegate.marks);

  @override
  bool shouldRepaint(_FoldFlow oldDelegate) => true;
}

/// A row's surface, with what its section showed fading into it and the
/// covers on their way to their places.
class _FoldGround extends CustomPainter {
  _FoldGround({
    required this.motion,
    required this.section,
    required this.thumbs,
    required this.form,
    required this.ground,
    required this.lifted,
    required this.mirrored,
  }) : super(repaint: motion);

  final FoldMotion motion;
  final HomeSection section;
  final int thumbs;
  final FoldForm form;
  final Color ground;
  final Color lifted;
  final bool mirrored;

  /// How far Play and a pressed cover reach out of their section.
  static const _reach = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    final row = motion._rows[section];
    if (row == null) return;
    final open = motion.open;
    final box = Offset.zero & row.rect.size;
    final lift = row.lift.value.clamp(0.0, 1.0);
    final (first, last) = motion._ends(row);
    Radius corner(double end) => Radius.circular(
      mix(
        mix(FoldForm.inner, form.outer, end),
        form.outer,
        math.max(lift, 1 - open),
      ),
    );
    final outline = RRect.fromRectAndCorners(
      box,
      topLeft: corner(first),
      topRight: corner(first),
      bottomLeft: corner(last),
      bottomRight: corner(last),
    );
    if (lift > 0.02) {
      canvas.drawRRect(
        outline.shift(const Offset(0, 6)),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, 0.32 * lift)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }
    final color = Color.lerp(ground, lifted, lift)!;
    canvas.drawRRect(
      outline,
      Paint()
        ..color = color.withValues(
          alpha: color.a * smooth(segment(open, 0.02, 0.4)),
        ),
    );
    final page = motion._page;
    final part = page?.sections[section];
    if (page == null || part == null || open >= 1) return;
    // What was on the page keeps its distance to the edge it is read from.
    final from =
        Offset(mirrored ? box.width - part.rect.width : 0, 0) -
        part.rect.topLeft;
    final covers = part.covers.length <= thumbs
        ? part.covers
        : part.covers.sublist(0, thumbs);
    _content(canvas, page, part, covers, box, from, open, wraps: row.wraps);
    _covers(canvas, page, covers, box, from, open);
  }

  void _content(
    Canvas canvas,
    FoldedPage page,
    FoldedSection part,
    List<FoldPart> covers,
    Rect box,
    Offset from,
    double open, {
    required bool wraps,
  }) {
    final shows = 1 - smooth(segment(open, 0.05, 0.6));
    if (shows < 0.01) return;
    final out = _reach * (1 - segment(open, 0, 0.5));
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(
          box.inflate(out),
          Radius.circular(form.outer * segment(open, 0, 0.1)),
        ),
      );
    // Its name and the flying covers have left it.
    for (final gone in [
      if (!wraps) ?part.title,
      for (final cover in covers) cover.whole,
    ]) {
      canvas.clipRect(
        gone.shift(from).inflate(1.5),
        clipOp: ui.ClipOp.difference,
      );
    }
    final whole = part.rect.inflate(_reach);
    page.draw(
      canvas,
      whole,
      whole.shift(from),
      Paint()..color = Color.fromRGBO(0, 0, 0, shows),
    );
    canvas.restore();
  }

  void _covers(
    Canvas canvas,
    FoldedPage page,
    List<FoldPart> covers,
    Rect box,
    Offset from,
    double open,
  ) {
    final shows = 1 - segment(open, 0.88, 1);
    if (shows < 0.01) return;
    for (final (index, cover) in covers.indexed) {
      final along = segment(open, 0.03 * index, 0.94 + 0.03 * index);
      final source = Rect.lerp(
        cover.whole,
        cover.heart,
        smooth(segment(along, 0, 0.5)),
      )!;
      final end = form.thumbAt(index, thumbs);
      final start = source.center + from;
      // Sideways first, out of the way of the name.
      final center = Offset(
        mix(
          start.dx,
          mirrored ? end : box.width - end,
          smooth(segment(along, 0, 0.8)),
        ),
        mix(start.dy, box.height / 2, along),
      );
      final scale = mix(1, FoldForm.thumb / cover.heart.width, along);
      final to = Rect.fromCenter(
        center: center,
        width: source.width * scale,
        height: source.height * scale,
      );
      // The picture has its own corners until it is cut.
      final corner = math.min(
        14.0 * segment(along, 0, 0.12),
        to.shortestSide / 2,
      );
      canvas.save();
      if (along < 0.5) {
        canvas.clipRRect(RRect.fromRectAndRadius(to, Radius.circular(corner)));
      } else {
        canvas.clipPath(
          heroOutline(
            center: center,
            half: to.shortestSide / 2,
            top: corner,
            bottom: corner,
            melt: segment(along, 0.5, 0.95),
            shape: SoftShape.cookie9.radii,
          ),
        );
      }
      page.draw(
        canvas,
        source,
        to,
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, shows)
          ..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_FoldGround oldDelegate) => true;
}

/// What stands on a folding page beside its sections, its greeting and its
/// end, which fade.
class FoldRest extends StatelessWidget {
  const FoldRest({super.key, required this.motion});

  final FoldMotion motion;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _RestPainter(motion), size: Size.infinite);
}

class _RestPainter extends CustomPainter {
  _RestPainter(this.motion) : super(repaint: motion.transition);

  final FoldMotion motion;

  @override
  void paint(Canvas canvas, Size size) {
    final page = motion._page;
    final shows = 1 - segment(motion.open, 0, FoldForm.titleTurn);
    if (page == null || shows < 0.01) return;
    var top = page.size.height;
    var bottom = 0.0;
    for (final section in page.sections.values) {
      top = math.min(top, section.rect.top);
      bottom = math.max(bottom, section.rect.bottom);
    }
    top = math.max(top, page.bar);
    final paint = Paint()..color = Color.fromRGBO(0, 0, 0, shows);
    void part(double from, double to) {
      if (to <= from) return;
      final rect = Rect.fromLTRB(0, from, page.size.width, to);
      page.draw(canvas, rect, rect, paint, whole: true);
    }

    part(0, top);
    part(math.max(top, bottom + _FoldGround._reach), page.size.height);
  }

  @override
  bool shouldRepaint(_RestPainter oldDelegate) => true;
}
