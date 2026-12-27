import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The words of the pairing page that take part in its measures.
@immutable
class DeskPairingWords {
  const DeskPairingWords({
    required this.title,
    required this.says,
    required this.connected,
    required this.joined,
    required this.foot,
    required this.scan,
    required this.style,
    required this.scaler,
    required this.direction,
  });

  final String title;

  /// Everything that can stand under [title]; the longest keeps the room.
  final List<String> says;
  final String connected;
  final String joined;
  final List<String> foot;
  final String scan;
  final TextStyle style;
  final TextScaler scaler;
  final TextDirection direction;

  Size measure(String text, TextStyle style, double width) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: this.style.merge(style)),
      textScaler: scaler,
      textDirection: direction,
    )..layout(maxWidth: math.max(1, width));
    final size = painter.size;
    painter.dispose();
    return size;
  }
}

/// Where everything on the pairing page stands, in units of [scale]. Where a
/// small window or large text leaves too little room, all of it gets smaller
/// together. Lengths from the left are mirrored in right-to-left languages.
class DeskPairingLayout {
  DeskPairingLayout._(this.scale, this.size);

  factory DeskPairingLayout(
    Size room,
    DeskPairingWords words, {
    required int modules,
    required double pixelRatio,
  }) {
    final narrow =
        room.width < 480 || room.width < 540 && room.height > room.width;
    late DeskPairingLayout layout;
    for (var scale = 1.0; scale > .42; scale -= .04) {
      layout = DeskPairingLayout._(scale, room / scale);
      final fits = narrow
          ? layout._upright(words, modules)
          : layout._beside(words, modules, pixelRatio);
      if (fits) break;
    }
    return layout;
  }

  final double scale;
  final Size size;

  /// The room the player keeps at the bottom.
  static const _player = 76.0;

  late final bool narrow;
  late final double titleSize;
  late final double connectedSize;
  late final double textSize;
  late final double footSize;
  late final Rect words;

  /// Where the words under the shapes begin.
  late final double footTop;
  late final Rect code;
  late final Rect scan;
  late final double radius;
  late final Offset _first;
  late final double _pitch;
  late final int _columns;

  TextStyle get title => _title(titleSize);
  TextStyle get connected => _title(connectedSize);
  static TextStyle _title(double size) => TextStyle(
    fontSize: size,
    height: size > 40 ? 1.05 : 1.125,
    fontWeight: FontWeight.w700,
    letterSpacing: -size * .03,
  );
  TextStyle get text => TextStyle(fontSize: textSize, height: 1.5);
  TextStyle get foot => TextStyle(fontSize: footSize, height: 1.47);

  /// The middle of the [i]th digit. A number reads from left to right in
  /// every language.
  Offset digit(int i) =>
      _first + Offset(i % _columns * _pitch, i ~/ _columns * _pitch);

  /// The radius of the phone where the code was.
  double get phone => code.width * .32;

  double _under(DeskPairingWords words, double width) {
    double of(String title, TextStyle style, Iterable<String> says) =>
        words.measure(title, style, width).height +
        (narrow ? 6 : 14) +
        says
            .map((text) => words.measure(text, this.text, width).height)
            .reduce(math.max);
    return math.max(
      of(words.title, title, words.says),
      of(words.connected, connected, [words.joined]),
    );
  }

  /// Room for the lines under the shapes, parts of which are bold, or for a
  /// button there.
  double _footHeight(DeskPairingWords words, double width) {
    final bold = foot.copyWith(fontWeight: FontWeight.w700);
    return math.max(
      48.0,
      words.foot.fold(
        4.0,
        (sum, line) => sum + words.measure(line, bold, width).height,
      ),
    );
  }

  /// The largest size up to [most] at which [text] stands in one line.
  static double _inOneLine(
    DeskPairingWords words,
    String text,
    double most,
    double width,
  ) {
    final wide = words.measure(text, _title(most), double.maxFinite).width;
    return wide <= width ? most : math.max(20, most * width / wide - .5);
  }

  bool _beside(DeskPairingWords words, int modules, double pixelRatio) {
    narrow = false;
    final Size(width: w, height: h) = size;
    final low = h < 520;
    final gap = w > 900 ? 84.0 : 48.0;
    final sides = w > 700 ? 152.0 : 104.0;
    final most = math.min(
      math.min(371.0, w * .38),
      low ? h - _player - 96 : h - 220,
    );
    // Even modules are easier to scan than a few more points of size.
    final step = pixelRatio * scale >= 1.5 ? .5 : 1.0;
    final module = math.max(3.0, (most / modules / step).floor() * step);
    final box = modules * module;
    final wide = math.min(430.0, w - box - gap - sides);
    if (wide < 180) return _nowhere();
    final tight = wide < 390;
    titleSize = _inOneLine(words, words.title, tight ? 44 : 54, wide);
    connectedSize = _inOneLine(words, words.connected, tight ? 34 : 48, wide);
    textSize = 17;
    footSize = 15;
    final scanHeight = words.measure(words.scan, foot, box).height;
    final digitsTop = _under(words, math.min(wide, 390)) + 28;
    final footHeight = _footHeight(words, wide);
    _columns = low ? 6 : 3;
    final rows = low ? 1 : 2;
    _pitch = low
        ? math.min(wide / 6, 84)
        : math
              .min(wide / 3, (h - _player - 50 - digitsTop - footHeight) / 2)
              .clamp(60.0, 120.0);
    radius = _pitch * .435;
    final shapes = (rows - 1) * _pitch + 2 * radius;
    final height = digitsTop + shapes + 30 + footHeight;
    final left = (w - wide - gap - box) / 2;
    final least = left < 76 ? 72.0 : 28.0;
    final top = math.max(least, (h - _player - height) / 2);
    final codeHeight = box + 20 + scanHeight;
    final codeTop = math.max(28.0, top + (height - codeHeight) / 2);
    this.words = _mirrored(Rect.fromLTWH(left, top, wide, height), words);
    footTop = top + digitsTop + shapes + 30;
    code = _mirrored(
      Rect.fromLTWH(left + wide + gap, codeTop, box, box),
      words,
    );
    scan = Rect.fromLTWH(code.left, code.bottom + 20, box, scanHeight);
    final across = (_columns - 1) * _pitch + 2 * radius;
    _first = Offset(
      words.direction == TextDirection.rtl
          ? this.words.right - across + radius
          : left + radius,
      top + digitsTop + radius,
    );
    final end = h - _player;
    return top + height <= end && scan.bottom <= end;
  }

  bool _upright(DeskPairingWords words, int modules) {
    narrow = true;
    final Size(width: w, height: h) = size;
    final wide = w - 44;
    titleSize = _inOneLine(words, words.title, 32, wide);
    connectedSize = _inOneLine(words, words.connected, 32, wide);
    textSize = 15;
    footSize = 13.5;
    const top = 62.0;
    final box = modules * (h > 560 ? 4.0 : 3.0);
    final codeTop = math.max(160.0, top + _under(words, wide) + 20);
    code = Rect.fromLTWH((w - box) / 2, codeTop, box, box);
    // The words above already say how to pair.
    scan = Rect.zero;
    _columns = 6;
    radius = math.min(26, (w - 40) / 13.6);
    _pitch = radius * 2.2;
    _first = Offset(w / 2 - 2.5 * _pitch, code.bottom + 22 + radius);
    footTop = code.bottom + 22 + radius * 2 + 16;
    final footHeight = _footHeight(words, wide);
    this.words = Rect.fromLTRB(22, top, w - 22, footTop + footHeight);
    return footTop + footHeight <= h - _player && box <= w - 48;
  }

  Rect _mirrored(Rect rect, DeskPairingWords words) =>
      words.direction == TextDirection.rtl
      ? Rect.fromLTWH(
          size.width - rect.right,
          rect.top,
          rect.width,
          rect.height,
        )
      : rect;

  /// Too little room to measure anything at this scale.
  bool _nowhere() {
    titleSize = connectedSize = 20;
    textSize = footSize = 13;
    words = code = scan = Rect.zero;
    footTop = radius = _pitch = 0;
    _first = Offset.zero;
    _columns = 6;
    return false;
  }
}
