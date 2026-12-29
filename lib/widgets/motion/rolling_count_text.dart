import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// A line of text holding a count, such as "26 songs" or "3 selected",
/// whose changed digits roll to their new value: up when the count grows,
/// down when it shrinks. The words around them change in place.
///
/// Only the Material style rolls, at every size but TV, and not under
/// reduced motion or off screen. Elsewhere, and at rest, it builds the plain
/// [Text]. The line takes its new size at once and only paint moves.
class RollingCountText extends StatefulWidget {
  const RollingCountText(
    this.data, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  /// The changed parts of [from] and [to] that roll, as ranges of each, or
  /// null when the two do not hold the same numbers in the same order, or a
  /// number's digit count changes.
  @visibleForTesting
  static List<({TextRange from, TextRange to})>? changes(
    String from,
    String to,
  ) {
    final a = _number.allMatches(from).toList();
    final b = _number.allMatches(to).toList();
    if (a.isEmpty || a.length != b.length) return null;
    final changes = <({TextRange from, TextRange to})>[];
    for (var i = 0; i < a.length; i++) {
      final x = a[i].group(0)!;
      final y = b[i].group(0)!;
      if (x == y) continue;
      // A number that gains or loses a digit moves its neighbours: the line
      // changes in place, so old and new never show at different widths.
      if (x.length != y.length) return null;
      // Otherwise only the characters that changed, in runs.
      var j = 0;
      while (j < x.length) {
        if (x[j] == y[j]) {
          j++;
          continue;
        }
        final start = j;
        while (j < x.length && x[j] != y[j]) {
          j++;
        }
        changes.add((
          from: TextRange(start: a[i].start + start, end: a[i].start + j),
          to: TextRange(start: b[i].start + start, end: b[i].start + j),
        ));
      }
    }
    return changes.isEmpty ? null : changes;
  }

  /// Whether the first number that differs grew from [from] to [to].
  static bool _grew(String from, String to) {
    final a = _number.allMatches(from).toList();
    final b = _number.allMatches(to).toList();
    for (var i = 0; i < a.length && i < b.length; i++) {
      final x = int.tryParse(a[i].group(0)!.replaceAll(_separators, ''));
      final y = int.tryParse(b[i].group(0)!.replaceAll(_separators, ''));
      if (x == null || y == null || x == y) continue;
      return y > x;
    }
    return true;
  }

  // Digits, with the group separators a count may carry.
  static final _number = RegExp(r'\d(?:[\d,.\u00a0\u202f]*\d)?');
  static final _separators = RegExp(r'[,.\u00a0\u202f]');

  @override
  State<RollingCountText> createState() => _RollingCountTextState();
}

class _RollingCountTextState extends State<RollingCountText>
    with SingleTickerProviderStateMixin {
  // Lands quickly: a slow tail leaves the new digits off the baseline.
  static final _roll = SpringCurve.standardFast;

  AnimationController? _controller;
  late final _progress = _controller!.drive(CurveTween(curve: _roll));
  String? _from;
  List<({TextRange from, TextRange to})>? _changes;
  bool _up = true;

  bool get _moves =>
      TickerMode.valuesOf(context).enabled &&
      MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
      materialRefreshedLayout(context);

  void _finish() {
    _controller?.stop();
    _from = null;
    _changes = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_changes != null && !_moves) _finish();
  }

  @override
  void didUpdateWidget(RollingCountText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data == widget.data) return;
    final changes = _moves
        ? RollingCountText.changes(oldWidget.data, widget.data)
        : null;
    if (changes == null) {
      _finish();
      return;
    }
    _from = oldWidget.data;
    _changes = changes;
    _up = RollingCountText._grew(oldWidget.data, widget.data);
    final controller = _controller ??= AnimationController(vsync: this)
      ..addStatusListener(_onStatus);
    controller
      ..duration = MotionPace.duration(_roll.duration)
      ..forward(from: 0);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(_finish);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      widget.data,
      style: widget.style,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      textAlign: widget.textAlign,
    );
    final changes = _changes;
    final from = _from;
    if (changes == null || from == null) return text;
    return _RollingDigits(
      from: from,
      changes: changes,
      up: _up,
      progress: _progress,
      child: text,
    );
  }
}

class _RollingDigits extends SingleChildRenderObjectWidget {
  const _RollingDigits({
    required this.from,
    required this.changes,
    required this.up,
    required this.progress,
    super.child,
  });

  final String from;
  final List<({TextRange from, TextRange to})> changes;
  final bool up;
  final Animation<double> progress;

  @override
  _RenderRollingDigits createRenderObject(BuildContext context) =>
      _RenderRollingDigits(from, changes, up, progress);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderRollingDigits renderObject,
  ) {
    renderObject.update(from, changes, up, progress);
  }
}

class _RenderRollingDigits extends RenderProxyBox {
  _RenderRollingDigits(this._from, this._changes, this._up, this._progress);

  String _from;
  List<({TextRange from, TextRange to})> _changes;
  bool _up;
  Animation<double> _progress;

  TextPainter? _old;
  TextPainter? _new;
  Color? _ink;
  final _columns = <({Rect from, Rect to, Offset shift})>[];
  Path? _rest;

  // The digits roll without repainting the bar or header around them.
  @override
  bool get isRepaintBoundary => true;

  void update(
    String from,
    List<({TextRange from, TextRange to})> changes,
    bool up,
    Animation<double> progress,
  ) {
    if (!identical(progress, _progress)) {
      if (attached) {
        _progress.removeListener(markNeedsPaint);
        progress.addListener(markNeedsPaint);
      }
      _progress = progress;
    }
    if (from != _from || changes != _changes) markNeedsLayout();
    _from = from;
    _changes = changes;
    _up = up;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _progress.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _old?.dispose();
    _new?.dispose();
    super.dispose();
  }

  TextPainter _painter(RenderParagraph paragraph, InlineSpan text) =>
      TextPainter(
        text: text,
        textAlign: paragraph.textAlign,
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
        maxLines: paragraph.maxLines,
        ellipsis: paragraph.overflow == TextOverflow.ellipsis ? '\u2026' : null,
        locale: paragraph.locale,
        strutStyle: paragraph.strutStyle,
        textWidthBasis: paragraph.textWidthBasis,
        textHeightBehavior: paragraph.textHeightBehavior,
      );

  @override
  void performLayout() {
    super.performLayout();
    _old?.dispose();
    _new?.dispose();
    _old = null;
    _new = null;
    _columns.clear();
    _rest = null;
    final paragraph = child;
    if (paragraph is! RenderParagraph) return;
    final style = paragraph.text.style;
    _ink = style?.color;
    // Laid out as the paragraph is, so the glyphs land where it draws them.
    final fresh = _painter(paragraph, paragraph.text)
      ..layout(minWidth: constraints.minWidth, maxWidth: constraints.maxWidth);
    final old = _painter(paragraph, TextSpan(text: _from, style: style))
      ..layout(minWidth: constraints.minWidth, maxWidth: constraints.maxWidth);
    // A shortened line would cut the digits: it changes in place.
    if (fresh.didExceedMaxLines || old.didExceedMaxLines) {
      fresh.dispose();
      old.dispose();
      return;
    }
    _new = fresh;
    _old = old;

    // The glyph bounds and the clip around the stationary part of the line
    // depend on layout alone. Only the fades and offsets change each tick.
    final rest = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    for (final change in _changes) {
      final to = _bounds(fresh, change.to);
      final from = _bounds(old, change.from);
      if (to == null || from == null) return;
      // Align the old digits with the end of the new ones.
      final shift = Offset(to.right - from.right, 0);
      final column = Rect.fromLTRB(to.left, 0, to.right, size.height);
      _columns.add((
        from: Rect.fromLTRB(from.left + shift.dx, 0, to.right, size.height),
        to: column,
        shift: shift,
      ));
      rest.addRect(column);
    }
    _rest = rest;
  }

  static Rect? _bounds(TextPainter painter, TextRange range) {
    Rect? bounds;
    for (final box in painter.getBoxesForSelection(
      TextSelection(baseOffset: range.start, extentOffset: range.end),
    )) {
      final rect = box.toRect();
      bounds = bounds?.expandToInclude(rect) ?? rect;
    }
    return bounds;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final fresh = _new;
    final old = _old;
    final rest = _rest;
    final t = _progress.value;
    final child = this.child;
    if (child == null) return;
    if (fresh == null ||
        old == null ||
        rest == null ||
        _ink == null ||
        t >= 1) {
      context.paintChild(child, offset);
      return;
    }

    final canvas = context.canvas;
    // The line with the new digits left out.
    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..save()
      ..clipPath(rest);
    fresh.paint(canvas, Offset.zero);
    canvas.restore();

    // Each column: the old digits leave one way as the new arrive.
    final travel = size.height * 0.7 * (_up ? -1 : 1);
    final settled = t.clamp(0.0, 1.0);
    final out = (1 - settled * 1.4).clamp(0.0, 1.0);
    final inward = ((settled - 0.15) / 0.85).clamp(0.0, 1.0);
    final leaving = out > 0 ? (Paint()..color = _alpha(out)) : null;
    final arriving = inward > 0 ? (Paint()..color = _alpha(inward)) : null;
    // Each run clipped to itself, so no sliver of a neighbour rolls with it.
    for (final column in _columns) {
      if (leaving != null) {
        canvas
          ..save()
          ..clipRect(column.from)
          ..saveLayer(column.from, leaving);
        old.paint(canvas, column.shift + Offset(0, travel * t));
        canvas
          ..restore()
          ..restore();
      }
      if (arriving != null) {
        canvas
          ..save()
          ..clipRect(column.to)
          ..saveLayer(column.to, arriving);
        fresh.paint(canvas, Offset(0, -travel * (1 - t)));
        canvas
          ..restore()
          ..restore();
      }
    }
    canvas.restore();
  }

  // A layer's opacity, as the alpha of the paint that composites it; only
  // the alpha counts, so the text's own colour carries it.
  Color _alpha(double opacity) =>
      _ink!.withValues(alpha: opacity.clamp(0.0, 1.0));
}
