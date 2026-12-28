import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;

/// The colours of Up next, taken from the cover that plays. They move to
/// the next song's by themselves.
@immutable
class UpNextColors {
  const UpNextColors({
    required this.page,
    required this.row,
    required this.held,
    required this.card,
    required this.onCard,
    required this.onCardQuiet,
    required this.accent,
    required this.onAccent,
    required this.text,
    required this.quiet,
    required this.off,
    required this.track,
    required this.noCover,
    required this.remove,
    required this.onRemove,
  });

  factory UpNextColors.of(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = settingsGroupColor(context);
    return UpNextColors(
      page: scheme.surface,
      row: row,
      held: Color.alphaBlend(scheme.primary.withValues(alpha: .16), row),
      card: scheme.primaryContainer,
      onCard: scheme.onPrimaryContainer,
      onCardQuiet: Color.lerp(
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        .8,
      )!,
      accent: scheme.primary,
      onAccent: scheme.onPrimary,
      text: scheme.onSurface,
      quiet: scheme.onSurfaceVariant,
      off: Color.alphaBlend(scheme.onSurface.withValues(alpha: .16), row),
      track: scheme.secondaryContainer,
      noCover: scheme.surfaceContainerHighest,
      remove: scheme.error,
      onRemove: scheme.onError,
    );
  }

  final Color page;
  final Color row;

  /// A row under a finger.
  final Color held;
  final Color card;
  final Color onCard;
  final Color onCardQuiet;
  final Color accent;
  final Color onAccent;
  final Color text;
  final Color quiet;
  final Color off;

  /// The rest of the player's seek track.
  final Color track;

  /// Behind the note of a song without a cover, as in `PlayerArtwork`.
  final Color noCover;
  final Color remove;
  final Color onRemove;

  static UpNextColors lerp(UpNextColors a, UpNextColors b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    Color mix(Color from, Color to) => Color.lerp(from, to, t)!;
    final card = mix(a.card, b.card);
    return UpNextColors(
      page: mix(a.page, b.page),
      row: mix(a.row, b.row),
      held: mix(a.held, b.held),
      card: card,
      onCard: inkOn(card, a.onCard, b.onCard, t),
      onCardQuiet: inkOn(card, a.onCardQuiet, b.onCardQuiet, t),
      accent: mix(a.accent, b.accent),
      onAccent: mix(a.onAccent, b.onAccent),
      text: mix(a.text, b.text),
      quiet: mix(a.quiet, b.quiet),
      off: mix(a.off, b.off),
      track: mix(a.track, b.track),
      noCover: mix(a.noCover, b.noCover),
      remove: mix(a.remove, b.remove),
      onRemove: mix(a.onRemove, b.onRemove),
    );
  }

  List<Color> get _all => [
    page, row, held, card, onCard, onCardQuiet, accent, onAccent, text, //
    quiet, off, noCover, remove, onRemove,
  ];

  @override
  bool operator ==(Object other) =>
      other is UpNextColors && _same(other._all, _all);

  static bool _same(List<Color> a, List<Color> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_all);
}

/// [from] turning into [to] on [ground], which changes too. A light and a
/// dark ink swap where the ground crosses over, so neither fades into it.
Color inkOn(Color ground, Color from, Color to, double t) {
  if (t <= 0) return from;
  if (t >= 1) return to;
  final light = ground.computeLuminance();
  double contrast(double ink) =>
      (math.max(ink, light) + .05) / (math.min(ink, light) + .05);
  final (a, b) = (from.computeLuminance(), to.computeLuminance());
  if ((a - b).abs() < .3) return Color.lerp(from, to, t)!;
  final lead = math.log(contrast(b) / contrast(a));
  return Color.lerp(from, to, (.5 + lead * 4).clamp(0.0, 1.0))!;
}

/// Which end of a text sits at the place it is drawn at.
enum TextSide { start, middle, end }

/// Draws the page's texts on a canvas whose x axis runs in the reading
/// direction, and keeps the ones it laid out lately.
class UpNextText {
  static const _most = 200;

  /// Sizes in between are scaled, so a growing title is laid out once.
  static const _steps = [10.0, 14.0, 17.0, 22.0, 28.0, 40.0];

  final _laid = <Object, TextPainter>{};
  TextStyle _style = const TextStyle();
  TextDirection _direction = TextDirection.ltr;
  bool _bold = false;

  void dress(TextStyle style, TextDirection direction, {required bool bold}) {
    if (style == _style && direction == _direction && bold == _bold) return;
    _style = style;
    _direction = direction;
    _bold = bold;
    _clear();
  }

  TextPainter _layOut(
    String text,
    double size,
    FontWeight weight,
    Color color,
    double maxWidth,
    bool tabular, {
    TextStyle? own,
    double share = 0,
    int lines = 1,
  }) {
    final key = (
      (text, size, weight, color.toARGB32(), maxWidth, tabular),
      share > 0 ? own : null,
      share,
      lines,
    );
    final known = _laid.remove(key);
    if (known != null) return _laid[key] = known;
    if (_laid.length >= _most) {
      _laid.remove(_laid.keys.first)!.dispose();
    }
    var style = _style.copyWith(
      fontSize: size,
      fontWeight: _bold ? FontWeight.w800 : weight,
      color: color,
      height: 1.2,
      letterSpacing: size > 19 ? -.012 * size : 0,
      fontFeatures: tabular ? const [ui.FontFeature.tabularFigures()] : null,
    );
    if (own != null && share > 0) {
      final leaves = own.copyWith(
        fontSize: size,
        fontWeight: _bold ? FontWeight.w700 : null,
        color: color,
        letterSpacing: (own.letterSpacing ?? 0) * size / (own.fontSize ?? size),
      );
      style = TextStyle.lerp(style, leaves, share)!;
    }
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: _direction,
      maxLines: lines,
      ellipsis: '\u2026',
    )..layout(maxWidth: maxWidth);
    return _laid[key] = painter;
  }

  /// The width of [text] drawn at [size].
  double measure(String text, double size, FontWeight weight) {
    final step = _stepOf(size);
    return _layOut(
          text,
          step,
          weight,
          const Color(0xFF000000),
          double.infinity,
          false,
        ).width *
        size /
        step;
  }

  static double _stepOf(double size) {
    for (final step in _steps) {
      if (size <= step * 1.12) return step;
    }
    return _steps.last;
  }

  /// Draws a title that has two lines in the player, [lineWidth] wide, on
  /// its way into the one line of the card: the first line keeps its light,
  /// the second leaves with [second], and what follows the first in the card
  /// comes in with [rest]. [paintLine] draws the card's line.
  void paintFolding(
    Canvas canvas,
    String text,
    Offset at,
    double size,
    Color color,
    TextStyle own, {
    required double lineWidth,
    required double ownSize,
    required double second,
    required double rest,
    required void Function(double alpha) paintLine,
  }) {
    final painter = _layOut(
      text,
      ownSize,
      FontWeight.w700,
      color.withValues(alpha: color.a * second),
      lineWidth,
      false,
      own: own,
      share: 1,
      lines: 2,
    );
    final scale = size / ownSize;
    final lines = painter.computeLineMetrics();
    final rtl = _direction == TextDirection.rtl;
    final first = lines.first;
    final edge = at.dx + first.width * scale;
    const far = 1e4;
    void clipped(Rect area, VoidCallback draw) {
      canvas
        ..save()
        ..clipRect(area);
      draw();
      canvas.restore();
    }

    if (lines.length < 2) return paintLine(1);
    clipped(Rect.fromLTRB(-far, -far, edge, far), () => paintLine(1));
    if (rest > 0) {
      clipped(Rect.fromLTRB(edge, -far, far, far), () => paintLine(rest));
    }
    if (second <= 0) return;
    final top = at.dy - first.baseline * scale;
    final foot = (first.baseline + first.descent) * scale;
    clipped(Rect.fromLTRB(-far, top + foot, far, far), () {
      canvas.translate(at.dx + (rtl ? painter.width * scale : 0), top);
      canvas.scale(rtl ? -scale : scale, scale);
      painter.paint(canvas, Offset.zero);
    });
  }

  /// Draws [text] with its baseline at [at] and returns its width. With
  /// [share] it still wears that much of its [own] style.
  double paint(
    Canvas canvas,
    String text,
    Offset at,
    double size,
    FontWeight weight,
    Color color, {
    double maxWidth = double.infinity,
    TextSide side = TextSide.start,
    bool tabular = false,
    TextStyle? own,
    double share = 0,
  }) {
    if (text.isEmpty || size < 1 || color.a < .01) return 0;
    final step = _stepOf(size);
    final scale = size / step;
    // Rounded, so a width in motion does not lay out on every frame.
    final room = maxWidth.isFinite
        ? (maxWidth / scale / 3).ceilToDouble() * 3
        : maxWidth;
    if (room <= 0) return 0;
    final painter = _layOut(
      text,
      step,
      weight,
      color,
      room,
      tabular,
      own: own,
      share: share,
    );
    final width = painter.width * scale;
    final start =
        at.dx -
        switch (side) {
          TextSide.start => 0,
          TextSide.middle => width / 2,
          TextSide.end => width,
        };
    final top =
        at.dy -
        painter.computeDistanceToActualBaseline(TextBaseline.alphabetic) *
            scale;
    canvas.save();
    if (_direction == TextDirection.rtl) {
      // The canvas is mirrored; the letters are not.
      canvas
        ..translate(start + width, top)
        ..scale(-scale, scale);
    } else {
      canvas
        ..translate(start, top)
        ..scale(scale);
    }
    painter.paint(canvas, Offset.zero);
    canvas.restore();
    return width;
  }

  void _clear() {
    for (final painter in _laid.values) {
      painter.dispose();
    }
    _laid.clear();
  }

  void dispose() => _clear();
}

/// A text that changes only where it differs: the old words leave upwards
/// and the new ones follow from below.
class RollingText {
  String _now = '';
  String _before = '';
  double _along = 1;

  String get text => _now;

  bool get isResting => _along >= 1;

  /// Shows [text], at once with [snap].
  void show(String text, {bool snap = false}) {
    if (text == _now) return;
    _before = _now;
    _now = text;
    _along = snap || _before.isEmpty ? 1 : 0;
  }

  void step(double seconds) {
    if (_along < 1) _along += seconds / .34;
  }

  double paint(
    UpNextText texts,
    Canvas canvas,
    Offset at,
    double size,
    FontWeight weight,
    Color color, {
    double maxWidth = double.infinity,
    TextSide side = TextSide.start,
  }) {
    double draw(String text, Offset at, double alpha, {TextSide? from}) =>
        texts.paint(
          canvas,
          text,
          at,
          size,
          weight,
          color.withValues(alpha: color.a * alpha.clamp(0.0, 1.0)),
          maxWidth: maxWidth,
          side: from ?? side,
          tabular: true,
        );
    if (_along >= 1) return draw(_now, at, 1);
    final rise = 1 - (1 - _along) * (1 - _along) * (1 - _along);
    final leaving = 1 - _along * 2.4;
    final coming = _along * 1.9 - .55;
    final old = _before.split(' ');
    final words = _now.split(' ');
    final width = texts.measure(_now, size, weight);
    if (old.length != words.length || width > maxWidth) {
      draw(_before, at, leaving);
      return draw(_now, at, coming);
    }
    var x =
        at.dx -
        switch (side) {
          TextSide.start => 0,
          TextSide.middle => width / 2,
          TextSide.end => width,
        };
    for (var i = 0; i < words.length; i++) {
      final place = Offset(x, at.dy);
      if (old[i] == words[i]) {
        draw(words[i], place, 1, from: TextSide.start);
      } else {
        draw(
          old[i],
          place - Offset(0, 11 * rise),
          leaving,
          from: TextSide.start,
        );
        draw(
          words[i],
          place + Offset(0, 11 * (1 - rise)),
          coming,
          from: TextSide.start,
        );
      }
      x += texts.measure('${words[i]} ', size, weight);
    }
    return width;
  }
}
