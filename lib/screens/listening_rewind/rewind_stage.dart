import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/listening_rewind/rewind_covers.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';

const double rewindTurn = math.pi * 2;

/// The clock, the size and the fonts every page of a Rewind shares. Painters
/// repaint with it, so a frame builds no widgets.
///
/// Pages are drawn in stage units. An upright window is at least 412 of them
/// wide and 740 high, a wide one 640 high (a phone on its side 540), so a
/// page has the same proportions on a phone, a tablet and a computer.
class RewindStage extends ChangeNotifier {
  RewindStage(this.covers) {
    covers.addListener(notifyListeners);
  }

  final RewindCovers covers;

  /// Seconds since the story opened, and the length of this frame.
  double now = 0;
  double frame = 0;

  /// Reduced motion: springs land at once and nothing drifts.
  bool still = false;

  /// Mornye keeps circles and square covers, on dark, soft pictures.
  bool mornye = false;
  bool rtl = false;
  double textScale = 1;

  Size size = const Size(412, 892);
  double scale = 1;

  /// Words beside the picture, in a window wider than it is high.
  bool wide = false;

  /// The room the bars of the window and the story's own row take.
  double top = 64;
  double bottom = 24;

  /// How far from the sides the words start.
  double edge = 24;

  /// What the arrows of a computer's window take of each side.
  double arrows = 0;

  final _texts = <Object, TextPainter>{};
  final _fits = <Object, double>{};
  TextStyle _heading = const TextStyle();
  TextStyle _body = const TextStyle();
  int _fontRevision = 0;

  double get width => size.width;
  double get height => size.height;

  /// How roomy the window is upright, next to the 892 a phone has.
  double get k => (height / 892).clamp(.76, 1.1);

  /// Fits the pages to [view]. [bar] is the height of the row with the
  /// progress and Close, [side] what the arrows beside the page take.
  void layout(
    Size view,
    EdgeInsets padding, {
    double bar = 52,
    double side = 0,
  }) {
    wide = view.width > view.height * 1.12;
    scale = wide
        ? math.max(view.height / 640, math.min(view.width / 900, .76))
        : math.min(view.width / 412, view.height / 740);
    if (scale <= 0) scale = 1;
    size = view / scale;
    top = (padding.top + bar) / scale;
    bottom = math.max(padding.bottom / scale, wide ? 24 : 16);
    arrows = side / scale;
    edge = wide
        ? math.max(56, (math.max(padding.left, padding.right) + side) / scale)
        : math.max(24, side / scale);
  }

  /// The column the words stand in.
  Rect get words {
    if (!wide) {
      final inset = math.max(edge, (width - 560) / 2);
      return Rect.fromLTRB(inset, top, width - inset, height - bottom);
    }
    final column = (width * .36).clamp(264.0, 420.0);
    return _sided(edge, edge + column);
  }

  /// The room beside the words, or below them in an upright window.
  Rect get picture {
    if (!wide) {
      final inset = math.max(0.0, (width - 600) / 2);
      return Rect.fromLTRB(inset, top, width - inset, height);
    }
    final column = (width * .36).clamp(264.0, 420.0);
    return _sided(edge + column + 36, width - edge);
  }

  Rect _sided(double from, double to) => Rect.fromLTRB(
    rtl ? width - to : from,
    top,
    rtl ? width - from : to,
    height - bottom,
  );

  /// [x] as it stands in the reading direction of the page.
  double flip(double x) => rtl ? width - x : x;

  void advance(double seconds) {
    frame = still ? double.infinity : seconds;
    now += still ? 0 : seconds;
  }

  void repaint() => notifyListeners();

  /// A spring from 0 to 1 that started [after] seconds into [t].
  double rise(
    double t, {
    double after = 0,
    double stiffness = 260,
    double damping = .62,
  }) => still ? 1 : springAt(t - after, stiffness: stiffness, damping: damping);

  /// How far something that takes [length] seconds is, [after] its start.
  double ramp(double t, double after, double length) =>
      still ? 1 : ((t - after) / length).clamp(0.0, 1.0);

  /// The app's heading and reading fonts.
  void setFonts(TextStyle heading, TextStyle body) {
    bool same(TextStyle a, TextStyle b) =>
        a.fontFamily == b.fontFamily &&
        listEquals(a.fontFamilyFallback, b.fontFamilyFallback) &&
        listEquals(a.fontVariations, b.fontVariations);
    if (same(heading, _heading) && same(body, _body)) return;
    TextStyle plain(TextStyle style) => TextStyle(
      fontFamily: style.fontFamily,
      fontFamilyFallback: style.fontFamilyFallback,
      fontVariations: style.fontVariations,
    );
    _heading = plain(heading);
    _body = plain(body);
    _fontRevision++;
    clearTexts();
  }

  /// Lays out a text the caller keeps and disposes of. Headings are the
  /// texts of 24 and up.
  TextPainter layOut(
    String text, {
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
    double tracking = -.01,
    double? height,
    double maxWidth = double.infinity,
    int? maxLines = 1,
    TextAlign align = TextAlign.start,
    Paint? foreground,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: (size >= 24 ? _heading : _body).copyWith(
        fontSize: size,
        fontWeight: weight,
        color: foreground == null ? color : null,
        foreground: foreground,
        letterSpacing: tracking * size,
        height: height,
      ),
    ),
    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
    textAlign: align,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  )..layout(maxWidth: maxWidth);

  /// A laid out text, kept for the next frame.
  TextPainter text(
    String text, {
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
    double tracking = -.01,
    double? height,
    double maxWidth = double.infinity,
    int? maxLines = 1,
    TextAlign align = TextAlign.start,
  }) {
    return _texts[(
      text,
      size,
      color,
      weight,
      tracking,
      height,
      maxWidth,
      maxLines,
      align,
      rtl,
    )] ??= layOut(
      text,
      size: size,
      color: color,
      weight: weight,
      tracking: tracking,
      height: height,
      maxWidth: maxWidth,
      maxLines: maxLines,
      align: align,
    );
  }

  /// The largest size from [size] down to [least] at which [text] takes no
  /// more than [width] and [lines], without a word cut in two.
  double fit(
    String text, {
    required double size,
    required double least,
    required double width,
    int lines = 1,
    FontWeight weight = FontWeight.w700,
    double tracking = -.02,
    double? height,
  }) {
    // Pages that count up fit the final number on every frame.
    final key = (
      text,
      size,
      least,
      width,
      lines,
      weight,
      tracking,
      height,
      rtl,
    );
    if (_fits[key] case final fit?) return fit;
    if (_fits.length >= 128) _fits.clear();
    for (var s = size; s > least; s -= size > 60 ? 4 : 2) {
      final painter = layOut(
        text,
        size: s,
        color: const Color(0xFF000000),
        weight: weight,
        tracking: tracking,
        height: height,
        maxWidth: width,
        maxLines: lines,
      );
      final fits =
          !painter.didExceedMaxLines && painter.minIntrinsicWidth <= width + .5;
      painter.dispose();
      if (fits) return _fits[key] = s;
    }
    return _fits[key] = least;
  }

  void clearTexts() {
    for (final painter in _texts.values) {
      painter.dispose();
    }
    _texts.clear();
    _fits.clear();
  }

  @override
  void dispose() {
    covers.removeListener(notifyListeners);
    clearTexts();
    super.dispose();
  }
}

/// Draws the shapes, covers and texts of a page.
class RewindBrush {
  RewindBrush(this.canvas, this.stage);

  final Canvas canvas;
  final RewindStage stage;

  /// Mornye has no shapes but the circle.
  SoftOutline _shape(SoftOutline shape) =>
      stage.mornye && shape is SoftShape && shape != SoftShape.arch
      ? SoftShape.circle
      : shape;

  void fill(
    Color color,
    SoftOutline shape,
    Offset at,
    double radius, [
    double turn = 0,
  ]) {
    if (radius <= .2) return;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(turn)
      ..scale(radius)
      ..drawPath(_shape(shape).path, Paint()..color = color)
      ..restore();
  }

  Path outline(
    SoftOutline shape,
    Offset at,
    double radius, [
    double turn = 0,
  ]) => placePath(_shape(shape).path, at.dx, at.dy, radius, turn);

  /// [uri]'s cover cut to [shape], which turns while the picture stays
  /// upright. [empty] stands in for a cover that is not there.
  void shaped(
    String? uri,
    SoftOutline shape,
    Offset at,
    double radius, {
    double turn = 0,
    double lean = 0,
    required Color empty,
    int width = RewindCovers.small,
  }) {
    if (radius < .6) return;
    canvas
      ..save()
      ..clipPath(outline(shape, at, radius, turn));
    square(uri, at, radius * 2.12, empty: empty, lean: lean, width: width);
    canvas.restore();
  }

  /// [uri]'s cover as a square around [at]. A null [corner] leaves it to
  /// the clip around it.
  void square(
    String? uri,
    Offset at,
    double side, {
    required Color empty,
    double? corner,
    double lean = 0,
    double opacity = 1,
    int width = RewindCovers.small,
  }) {
    if (side < .6 || opacity <= .01) return;
    final box = Rect.fromCenter(center: Offset.zero, width: side, height: side);
    canvas
      ..save()
      ..translate(at.dx, at.dy);
    if (lean != 0) canvas.rotate(lean);
    if (corner != null) {
      canvas.clipRRect(RRect.fromRectAndRadius(box, Radius.circular(corner)));
    }
    cover(uri, box, empty: empty, opacity: opacity, width: width);
    canvas.restore();
  }

  /// The middle of [uri]'s cover over [box].
  void cover(
    String? uri,
    Rect box, {
    required Color empty,
    double opacity = 1,
    int width = RewindCovers.small,
    BlendMode blend = BlendMode.srcOver,
  }) {
    final covers = stage.covers;
    final picture =
        covers.of(uri, width) ??
        (width == RewindCovers.small ? null : covers.of(uri));
    if (picture == null) {
      canvas.drawRect(
        box,
        Paint()
          ..blendMode = blend
          ..color = empty.withValues(alpha: empty.a * opacity),
      );
      return;
    }
    final crop = math.min(picture.width, picture.height).toDouble();
    canvas.drawImageRect(
      picture,
      Rect.fromCenter(
        center: Offset(picture.width / 2, picture.height / 2),
        width: crop,
        height: crop,
      ),
      box,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..blendMode = blend
        ..color = Color.fromRGBO(0, 0, 0, opacity),
    );
  }

  /// [uri]'s colours over the whole page, darkened for the words on it.
  void backdrop(String? uri, Color page) {
    final Size(:width, :height) = stage.size;
    final whole = Offset.zero & stage.size;
    canvas.drawRect(whole, Paint()..color = page);
    final soft = stage.covers.blurred(uri);
    if (soft == null) return;
    final side = math.max(width, height) * 1.1;
    canvas
      ..drawImageRect(
        soft,
        Rect.fromLTWH(0, 0, soft.width.toDouble(), soft.height.toDouble()),
        Rect.fromCenter(center: whole.center, width: side, height: side),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..drawRect(whole, Paint()..color = const Color(0x85000000));
  }

  /// One line of text at [at], its baseline there with [onBaseline] and
  /// else its middle. [anchor] is where along the text [at] lies.
  void text(
    String text,
    Offset at, {
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
    double tracking = -.01,
    double maxWidth = double.infinity,
    double least = 0,
    double anchor = 0,
    double opacity = 1,
    bool onBaseline = false,
    bool counts = false,
  }) {
    if (opacity <= .01 || size < 1) return;
    // A number that changes on every frame is not worth keeping.
    var painter = (counts ? stage.layOut : stage.text)(
      text,
      size: size,
      color: color,
      weight: weight,
      tracking: tracking,
      maxWidth: maxWidth,
    );
    if (painter.didExceedMaxLines && least > 0) {
      for (var s = size - 1; s >= least && painter.didExceedMaxLines; s--) {
        painter = stage.text(
          text,
          size: s,
          color: color,
          weight: weight,
          tracking: tracking,
          maxWidth: maxWidth,
        );
      }
    }
    final from =
        at -
        Offset(
          painter.width * (stage.rtl ? 1 - anchor : anchor),
          onBaseline
              ? painter.computeDistanceToActualBaseline(TextBaseline.alphabetic)
              : painter.height / 2,
        );
    _faded(from & painter.size, opacity, () => painter.paint(canvas, from));
    if (counts) painter.dispose();
  }

  /// A text whose size changes on every frame: drawn once and scaled.
  void zoomed(
    String text,
    Offset at,
    double size, {
    required double drawn,
    required Color color,
    FontWeight weight = FontWeight.w800,
    double tracking = -.04,
    double opacity = 1,
  }) {
    if (opacity <= .01 || size < 1) return;
    final painter = stage.text(
      text,
      size: drawn,
      color: color,
      weight: weight,
      tracking: tracking,
    );
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(size / drawn);
    final from = Offset(-painter.width / 2, -painter.height / 2);
    _faded(from & painter.size, opacity, () => painter.paint(canvas, from));
    canvas.restore();
  }

  void _faded(Rect bounds, double opacity, VoidCallback paint) {
    if (opacity >= .995) return paint();
    canvas.saveLayer(
      bounds.inflate(4),
      Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
    );
    paint();
    canvas.restore();
  }

  void box(Rect rect, double radius, Color color) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      rect,
      Radius.circular(math.min(radius, rect.shortestSide / 2)),
    ),
    Paint()..color = color,
  );

  /// A played line with waves and the rest of it straight.
  void wave(Rect rect, double fraction, Color color, Color rest) {
    const stroke = 6.0;
    final end = mix(rect.left, rect.right, fraction.clamp(0.0, 1.0));
    final middle = rect.center.dy;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (end < rect.right - stroke * 2) {
      canvas.drawLine(
        Offset(end + stroke * 2.2, middle),
        Offset(rect.right, middle),
        paint..color = rest,
      );
    }
    final line = Path()..moveTo(rect.left, middle);
    final height = stage.mornye ? 0.0 : 5.0;
    for (var x = rect.left; x <= end; x += 1.6) {
      final ends = math.min(1, math.min((x - rect.left) / 9, (end - x) / 9));
      line.lineTo(
        x,
        middle +
            math.sin((x - stage.now * 24) / 26 * rewindTurn) * height * ends,
      );
    }
    line.lineTo(math.max(end, rect.left + .1), middle);
    canvas.drawPath(line, paint..color = color);
  }
}

/// One text of a page. Its lines rise out of their own edge.
class RewindLine {
  const RewindLine(
    this.text, {
    required this.size,
    this.live,
    this.color,
    this.weight = FontWeight.w600,
    this.gap = 0,
    this.after = .3,
    this.least,
    this.lines = 1,
    this.height,
    this.tracking = -.01,
  });

  /// The headline of a page.
  const RewindLine.headline(
    this.text, {
    this.size = 52,
    this.live,
    this.color,
    this.gap = 0,
    this.after = .3,
    this.lines = 2,
  }) : weight = FontWeight.w800,
       least = 30,
       height = 1.02,
       tracking = -.036;

  final String text;

  /// The text as it is now, for one that counts up to [text].
  final String Function()? live;
  final double size;
  final double? least;
  final Color? color;
  final FontWeight weight;

  /// The space above it.
  final double gap;

  /// Seconds into the page at which it comes.
  final double after;
  final int lines;
  final double? height;
  final double tracking;
}

/// The words of a page, laid out in one column.
class RewindWords {
  RewindWords(this.stage, this.lines, {required this.color});

  final RewindStage stage;
  final List<RewindLine> lines;
  final Color color;

  var _placed = <_Placed>[];
  final _live = <RewindLine, (String, _Rows)>{};
  (double, double, double, int, bool)? _laidOut;
  double _height = 0;
  double _width = 0;

  /// Lays the words out [width] wide and returns their height.
  double layout(double width) {
    final key = (
      width,
      stage.textScale,
      stage.scale,
      stage._fontRevision,
      stage.rtl,
    );
    if (key == _laidOut) return _height;
    dispose();
    _laidOut = key;
    _width = width;
    var y = 0.0;
    final placed = <_Placed>[];
    for (final line in lines) {
      // Small text follows the reader's size; a headline is large as it is.
      final wanted = line.size < 30 ? line.size * stage.textScale : line.size;
      final size = stage.fit(
        line.text,
        size: wanted,
        least: line.least ?? math.min(wanted, 14),
        width: width,
        lines: line.lines,
        weight: line.weight,
        tracking: line.tracking,
        height: line.height,
      );
      final painter = _painter(line, line.text, size, width);
      var most = width;
      // No word stands alone on the last line.
      if (painter.computeLineMetrics().length case final rows when rows > 1) {
        var least = painter.minIntrinsicWidth;
        while (most - least > 6) {
          final middle = (least + most) / 2;
          painter.layout(maxWidth: middle);
          painter.didExceedMaxLines ||
                  painter.computeLineMetrics().length > rows
              ? least = middle
              : most = middle;
        }
        painter.layout(maxWidth: most);
      }
      if (y > 0) y += line.gap;
      placed.add((
        line: line,
        rows: _Rows(this, line, painter, size),
        y: y,
        size: size,
        width: most,
      ));
      y += painter.height;
    }
    _placed = placed;
    return _height = y;
  }

  /// The height from the top of line [index] to the foot of the last one.
  double heightFrom(int index) => _height - _placed[index].y;

  TextPainter _painter(
    RewindLine line,
    String text,
    double size,
    double width, {
    int? lines,
  }) => stage.layOut(
    text,
    size: size,
    color: line.color ?? color,
    weight: line.weight,
    tracking: line.tracking,
    height: line.height,
    maxWidth: width,
    maxLines: lines ?? line.lines,
  );

  /// Paints the words with their start and top at [at], [t] seconds after
  /// their page came. Each row comes up from behind its own foot.
  void paint(Canvas canvas, Offset at, double t) {
    for (final (:line, rows: whole, :y, :size, :width) in _placed) {
      if (!stage.still && t <= line.after - .13) continue;
      var rows = whole;
      if (line.live case final live?) {
        final text = live();
        final last = _live[line];
        if (last?.$1 == text) {
          rows = last!.$2;
        } else {
          last?.$2.dispose();
          rows = whole.of(text, width);
          _live[line] = (text, rows);
        }
      }
      final painter = rows.whole;
      final from = Offset(
        stage.rtl ? at.dx + _width - painter.width : at.dx,
        at.dy + y,
      );
      // Once the last row's spring is within .001, every row paints as one.
      if (stage.still || t >= line.after + .7 + (rows.count - 1) * .09) {
        painter.paint(canvas, from);
        continue;
      }
      final risen = [
        for (var i = 0; i < rows.count; i++)
          stage.rise(
            t,
            after: line.after - .13 + i * .09,
            stiffness: 175,
            damping: .84,
          ),
      ];
      if (risen.every((come) => (come - 1).abs() < .001)) {
        painter.paint(canvas, from);
        continue;
      }
      var top = from.dy;
      for (final (i, row) in rows.each.indexed) {
        // Room for what hangs under the row, such as a g.
        final foot = top + row.height + size * .12;
        if (risen[i] > 0) {
          canvas
            ..save()
            ..clipRect(
              Rect.fromLTRB(
                at.dx - size,
                top - size * .3,
                at.dx + _width + size,
                foot,
              ),
            );
          row.paint(
            canvas,
            Offset(
              stage.rtl ? at.dx + _width - row.width : at.dx,
              top + (1 - risen[i]) * (foot - top) * 1.12,
            ),
          );
          canvas.restore();
        }
        top += row.height;
      }
    }
  }

  void dispose() {
    for (final placed in _placed) {
      placed.rows.dispose();
    }
    for (final (_, rows) in _live.values) {
      rows.dispose();
    }
    _live.clear();
    _placed = [];
    _laidOut = null;
  }
}

typedef _Placed = ({
  RewindLine line,
  _Rows rows,
  double y,
  double size,
  double width,
});

/// A text, and each of its rows by itself while they come in.
class _Rows {
  _Rows(this.words, this.line, this.whole, this.size, [this._texts]);

  final RewindWords words;
  final RewindLine line;
  final TextPainter whole;
  final double size;

  /// What each row says, for a text broken like another one.
  final List<String>? _texts;

  /// The rows of [text], this text with a smaller number in it. They break
  /// where these do, so no word changes its row while the number counts.
  _Rows of(String text, double width) {
    final texts = count == 1 ? null : _brokenAlike(text);
    return _Rows(
      words,
      line,
      words._painter(
        line,
        texts?.join('\n') ?? text,
        size,
        texts == null ? width : double.infinity,
      ),
      size,
      texts,
    );
  }

  /// [text] in as many rows as this one, or null if it reads differently.
  List<String>? _brokenAlike(String text) {
    final full = whole.text!.toPlainText();
    final sameWords =
        ' '.allMatches(full).length == ' '.allMatches(text).length;
    final rows = <String>[];
    var from = 0;
    for (final at in _starts.skip(1)) {
      final before = full.substring(0, at);
      final int to;
      if (sameWords && before.endsWith(' ')) {
        to = ' '
            .allMatches(text)
            .elementAt(' '.allMatches(before).length - 1)
            .end;
      } else if (text.endsWith(full.substring(at))) {
        to = text.length - (full.length - at);
      } else if (text.startsWith(before)) {
        to = at;
      } else {
        return null;
      }
      if (to <= from) return null;
      rows.add(text.substring(from, to).trim());
      from = to;
    }
    return rows..add(text.substring(from).trim());
  }

  late final int count = whole.computeLineMetrics().length;
  List<TextPainter>? _each;

  List<TextPainter> get each => _each ??= _split();

  /// Where each row starts in a text that wrapped by itself.
  late final List<int> _starts = () {
    final starts = [0];
    while (starts.length < count) {
      final at = starts.last;
      starts.add(
        math.max(at + 1, whole.getLineBoundary(TextPosition(offset: at)).end),
      );
    }
    return starts;
  }();

  List<TextPainter> _split() {
    if (count == 1) return [whole];
    final text = whole.text!.toPlainText();
    final texts =
        _texts ??
        [
          for (final (i, at) in _starts.indexed)
            text.substring(at, i == count - 1 ? null : _starts[i + 1]).trim(),
        ];
    return [
      for (final row in texts)
        words._painter(
          line,
          row,
          size,
          _texts == null ? words._width : double.infinity,
          lines: 1,
        ),
    ];
  }

  void dispose() {
    if (count > 1) {
      for (final row in _each ?? const <TextPainter>[]) {
        row.dispose();
      }
    }
    whole.dispose();
  }
}

/// The upper edge of moving water, and all that lies below it.
Path waterPath(Size size, double level, double t, double swell) {
  final path = Path()..moveTo(-4, size.height + 60);
  for (var x = -4.0; x <= size.width + 8; x += 8) {
    path.lineTo(
      x,
      level +
          math.sin(x / 64 + t * 2.3) * swell +
          math.sin(x / 31 - t * 1.7) * swell * .35,
    );
  }
  return path
    ..lineTo(size.width + 8, size.height + 60)
    ..close();
}

/// Draws [picture] onto the screen while the widgets around it stay as they
/// are.
class RewindPainter extends CustomPainter {
  RewindPainter(this.stage, this.draw) : super(repaint: stage);

  final RewindStage stage;
  final void Function(ui.Canvas canvas, Size size) draw;

  @override
  void paint(Canvas canvas, Size size) {
    // Do not dispose of a painter while this frame still holds it.
    if (stage._texts.length > 500) stage.clearTexts();
    stage.covers.beginPaint();
    try {
      draw(canvas, size);
    } finally {
      stage.covers.endPaint();
    }
  }

  /// What it draws can be new whenever the widget is built again.
  @override
  bool shouldRepaint(RewindPainter oldDelegate) => true;
}
