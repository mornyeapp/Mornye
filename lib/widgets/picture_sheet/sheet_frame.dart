import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/sheet_pages.dart'
    show SheetPageForm, SheetPageFrame;

/// How a sheet with a picture stands on this screen: on the edge of a phone
/// with the picture on top, or as a card with the picture beside the words.
@immutable
class PictureSheetShape {
  const PictureSheetShape._({
    required this.width,
    required this.stage,
    required this.maxHeight,
    required this.padding,
    this.minHeight = 0,
    this.beside = false,
    this.floats = false,
    this.stacks = false,
    this.compact = false,
  });

  final double width;

  /// How tall the picture is, or how wide [beside] the words.
  final double stage;
  final double minHeight;
  final double maxHeight;

  /// Around the words.
  final EdgeInsets padding;
  final bool beside;

  /// Whether it is a card, away from the edges.
  final bool floats;

  /// Whether the buttons take the whole width, one under the other.
  final bool stacks;

  /// The small card in the corner of a computer's window.
  final bool compact;

  /// The room beside a card in its window.
  static const margin = 24.0;

  /// The small card stands above the player's bar.
  static const cornerLift = 104.0;

  static PictureSheetShape corner(BuildContext context) => PictureSheetShape._(
    width: math.min(432, MediaQuery.sizeOf(context).width - margin * 2),
    stage: 132,
    minHeight: 148,
    maxHeight: 220,
    padding: const EdgeInsets.fromLTRB(18, 18, 14, 14),
    beside: true,
    floats: true,
    compact: true,
  );

  /// A [large] one has more to tell, such as what is new.
  static PictureSheetShape of(BuildContext context, {bool large = false}) {
    final screen = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    if (!isDesktopPlatform && screen.shortestSide < 600) {
      final foot = math.max(24.0, safe.bottom + 12);
      final width = math.min(screen.width, 640.0);
      final low = screen.height < 480;
      return PictureSheetShape._(
        width: width,
        stage: low ? width * .36 : (large ? 216 : 208),
        maxHeight: screen.height * .9,
        minHeight: low ? 240 : 0,
        padding: EdgeInsets.fromLTRB(24, 22, 24, foot),
        beside: low,
        stacks: !low,
      );
    }
    final room = Size(
      screen.width - safe.horizontal - margin * 2,
      screen.height - safe.vertical - margin * 2,
    );
    if (room.width < 620) {
      return PictureSheetShape._(
        width: math.min(room.width, 480),
        stage: large ? 216 : 208,
        maxHeight: room.height,
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
        floats: true,
        stacks: true,
      );
    }
    final upright = !isDesktopPlatform && screen.width < screen.height;
    final (width, stage) = switch ((upright, large)) {
      (true, true) => (740.0, 270.0),
      (true, false) => (700.0, 250.0),
      (false, true) => (860.0, 330.0),
      (false, false) => (700.0, 280.0),
    };
    final fitted = math.min(width, room.width);
    return PictureSheetShape._(
      width: fitted,
      stage: stage * fitted / width,
      minHeight: math.min(large ? 420 : 320, room.height),
      maxHeight: math.min(room.height, 640),
      padding: const EdgeInsets.fromLTRB(32, 34, 32, 28),
      beside: true,
      floats: true,
    );
  }

  /// As a page of a sheet that is open already, as wide as that one is. Only
  /// the words of a phone lying down have the picture beside them.
  static PictureSheetShape page(BuildContext context) {
    final form = SheetPageFrame.of(context);
    final screen = MediaQuery.sizeOf(context);
    if (form == SheetPageForm.sheet) {
      if (!isDesktopPlatform && screen.shortestSide < 600) return of(context);
      return PictureSheetShape._(
        width: math.min(screen.width, 640),
        stage: 208,
        maxHeight: screen.height * .9,
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
        stacks: true,
      );
    }
    final narrow = form != SheetPageForm.dialog;
    return PictureSheetShape._(
      width: narrow ? 420 : 640,
      stage: narrow ? 156 : 200,
      maxHeight: screen.height,
      padding: narrow
          ? const EdgeInsets.fromLTRB(20, 18, 20, 18)
          : const EdgeInsets.fromLTRB(28, 24, 28, 24),
      floats: true,
    );
  }

  /// The width the words have.
  double get wordsWidth =>
      (beside ? width - stage : width) - padding.horizontal;
}

/// Keeps a picture and the words together and eases the sheet to the size
/// they ask for. The buttons stay at its foot while it moves.
class PictureSheetFrame extends StatefulWidget {
  const PictureSheetFrame({
    super.key,
    required this.shape,
    required this.picture,
    required this.words,
    this.fills = false,
  });

  final PictureSheetShape shape;
  final Widget picture;
  final Widget words;

  /// Whether the words take all the height there is, on a phone the
  /// picture's too.
  final bool fills;

  @override
  State<PictureSheetFrame> createState() => _PictureSheetFrameState();
}

class _PictureSheetFrameState extends State<PictureSheetFrame>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker(_tick);
  late final _motion = _FrameMotion(_start);
  Duration? _last;

  void _start() {
    if (_ticker.isActive) return;
    _last = null;
    _ticker.start();
  }

  void _tick(Duration _) {
    // A later start must not count the time in between.
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _last;
    _last = now;
    if (last == null) return;
    final seconds =
        math.min(.05, (now - last).inMicroseconds / 1e6) / MotionPace.timeScale;
    if (_motion.step(seconds)) _ticker.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.eases = !MaterialMotionScope.reduced(context);
    if (!_motion.eases && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Frame(
    shape: widget.shape,
    fills: widget.fills,
    motion: _motion,
    textDirection: Directionality.of(context),
    children: [widget.picture, widget.words],
  );
}

/// The three lengths of the frame on their springs.
class _FrameMotion extends ChangeNotifier {
  _FrameMotion(this._start);

  final VoidCallback _start;
  final width = _spring();
  final height = _spring();
  final stage = _spring();
  bool eases = true;
  bool _placed = false;

  static StageSpring _spring() => StageSpring(0, stiffness: 230, damping: .87);

  bool get _resting => width.isResting && height.isResting && stage.isResting;

  /// Called while the frame lays out.
  void aim(double w, double h, double s) {
    if (!_placed || !eases) {
      _placed = true;
      width.jump(w);
      height.jump(h);
      stage.jump(s);
      return;
    }
    width.target = w;
    height.target = h;
    stage.target = s;
    if (!_resting) _start();
  }

  /// True once nothing moves.
  bool step(double seconds) {
    width.step(seconds);
    height.step(seconds);
    stage.step(seconds);
    notifyListeners();
    return _resting;
  }
}

class _Frame extends MultiChildRenderObjectWidget {
  const _Frame({
    required this.shape,
    required this.fills,
    required this.motion,
    required this.textDirection,
    required super.children,
  });

  final PictureSheetShape shape;
  final bool fills;
  final _FrameMotion motion;
  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFrame(motion, shape, fills, textDirection);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderFrame).update(shape, fills, textDirection);
}

class _FrameData extends ContainerBoxParentData<RenderBox> {}

class _RenderFrame extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FrameData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FrameData> {
  _RenderFrame(this._motion, this._shape, this._fills, this._direction);

  final _FrameMotion _motion;
  PictureSheetShape _shape;
  bool _fills;
  TextDirection _direction;
  final _clip = LayerHandle<ClipRectLayer>();

  // Less than this and the buttons would not fit while it opens.
  static const _least = 120.0;

  void update(PictureSheetShape shape, bool fills, TextDirection direction) {
    _shape = shape;
    _fills = fills;
    _direction = direction;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FrameData) child.parentData = _FrameData();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _motion.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    final picture = firstChild!;
    final words = lastChild!;
    final beside = _shape.beside;
    final width = math.min(_shape.width, constraints.maxWidth);
    final limit = math.min(_shape.maxHeight, constraints.maxHeight);
    var stage = _fills && !beside ? 0.0 : _shape.stage;
    final wordsWidth = beside ? width - stage : width;
    // Its own size never depends on how far the frame has come.
    final wanted = _fills ? limit : words.getMaxIntrinsicHeight(wordsWidth);
    // Long words on a low screen take some of the picture's room.
    if (!beside && !_fills) {
      stage = clampDouble(limit - wanted, math.min(stage, 112), stage);
    }
    final height = clampDouble(
      beside || _fills ? wanted : wanted + stage,
      math.min(_shape.minHeight, limit),
      limit,
    );
    _motion.aim(width, height, stage);

    final shown = math.max(0.0, _motion.stage.value);
    size = constraints.constrain(
      Size(_motion.width.value, _motion.height.value),
    );
    picture.layout(
      BoxConstraints.tight(
        beside ? Size(shown, size.height) : Size(size.width, shown),
      ),
    );
    words.layout(
      BoxConstraints.tight(
        Size(
          wordsWidth,
          math.max(_least, beside ? size.height : size.height - shown),
        ),
      ),
    );
    final rtl = _direction == TextDirection.rtl;
    (picture.parentData! as _FrameData).offset = beside && rtl
        ? Offset(size.width - shown, 0)
        : Offset.zero;
    (words.parentData! as _FrameData).offset = !beside
        ? Offset(0, shown)
        : rtl
        ? Offset(size.width - shown - wordsWidth, 0)
        : Offset(shown, 0);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      defaultPaint,
      oldLayer: _clip.layer,
    );
  }
}
