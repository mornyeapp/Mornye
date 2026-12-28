import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/painting.dart' show EdgeInsets;
import 'package:mornye/models/lock_player_look.dart';

part 'lock_player_layout_mornye.dart';

double _mix(double a, double b, double t) => a + (b - a) * t;

/// A digit of the time: its middle, the top of its shape and its type size.
typedef LockDigit = ({double x, double y, double size});

/// A line of text from its left, or right, edge.
typedef LockWords = ({double x, double y, double width, double size});

/// The height of a digit over its type size, in Google Sans Flex.
const lockDigitHeight = .735;

/// The width a digit of the clock has over its height.
const _digitWidth = .856;

/// Where every part of the lock screen player stands, in units of [scale]
/// logical pixels. The looks share their parts, so one can turn into the
/// other ([lerp]).
class LockPlayerLayout {
  const LockPlayerLayout._({
    required this.scale,
    required this.size,
    required this.digits,
    required this.colon,
    required this.colonShown,
    required this.window,
    required this.windowShown,
    required this.date,
    required this.cover,
    required this.coverRadius,
    required this.edge,
    required this.lineStart,
    required this.lineEnd,
    required this.lineWeight,
    required this.waveHeight,
    required this.waveLength,
    required this.played,
    required this.length,
    required this.timesBeside,
    required this.title,
    required this.artist,
    required this.previous,
    required this.play,
    required this.next,
    required this.lyrics,
    required this.favorite,
    required this.lock,
    required this.controls,
    required this.lines,
    required this.linesShown,
    required this.lineSize,
    required this.upright,
    this.card = Rect.zero,
    this.cardRadius = 0,
    this.centred = 0,
    this.level = Offset.zero,
  });

  /// The parts for a page of [page] logical pixels. [padding] is what the
  /// system's bars take, [text] the person's text size. [leftAlone] is the
  /// page of a computer nobody uses: seen from afar and without buttons.
  factory LockPlayerLayout.of({
    required Size page,
    required LockPlayerStyle style,
    EdgeInsets padding = EdgeInsets.zero,
    double text = 1,
    bool leftAlone = false,
  }) {
    if (leftAlone) return _alone(page, style);
    return page.width > page.height
        ? _wide(page, style, text.clamp(1, 1.3))
        : _upright(page, style, padding, text.clamp(1, 1.3));
  }

  /// The same for the page in the Mornye style, whose parts lie on a card.
  factory LockPlayerLayout.mornye({
    required Size page,
    required LockPlayerStyle style,
    EdgeInsets padding = EdgeInsets.zero,
    double text = 1,
    bool leftAlone = false,
  }) {
    if (leftAlone) return _mornyeAlone(page, style);
    return page.width > page.height
        ? _mornyeWide(page, style, text.clamp(1, 1.3))
        : _mornyeUpright(page, style, padding, text.clamp(1, 1.3));
  }

  final double scale;
  final Size size;
  final List<LockDigit> digits;
  final LockDigit colon;
  final double colonShown;

  /// What the digits are holes in: the cover fills it.
  final Rect window;
  final double windowShown;
  final LockWords date;
  final Rect cover;
  final double coverRadius;

  /// 1 while the cover is the whole picture and the song runs on its edge.
  final double edge;
  final Offset lineStart;
  final Offset lineEnd;
  final double lineWeight;
  final double waveHeight;
  final double waveLength;
  final LockWords played;
  final LockWords length;

  /// 1 while the played time goes along beside an upright line.
  final double timesBeside;
  final LockWords title;
  final LockWords artist;
  final Rect previous;
  final Rect play;
  final Rect next;
  final Rect lyrics;
  final Rect favorite;
  final Offset lock;
  final double controls;
  final Rect lines;
  final double linesShown;
  final double lineSize;

  /// Whether the song runs down the side of the cover.
  final bool upright;

  /// The card of glass the song and its buttons lie on, in the Mornye style.
  final Rect card;
  final double cardRadius;

  /// 1 while the title stands in the middle of its room.
  final double centred;

  /// The corner of the bars that move to the song.
  final Offset level;

  /// The time in one row, from [x], in type of [size]. The clock's own digits
  /// are [heavy] and need more room.
  static (List<LockDigit>, LockDigit) _row(
    double x,
    double y,
    double size, {
    bool heavy = false,
  }) {
    final step = size * (heavy ? .655 : .605);
    final gap = size * .27;
    return (
      [
        for (var i = 0; i < 4; i++)
          (x: x + step * i + (i > 1 ? gap : 0) + step / 2, y: y, size: size),
      ],
      (x: x + step * 2 + gap / 2, y: y, size: size),
    );
  }

  /// The time in two rows of two, each digit [width] by [height].
  static (List<LockDigit>, LockDigit, Rect) _block(
    double x,
    double y,
    double width,
    double height,
    double gapX,
    double gapY,
  ) {
    final size = height / lockDigitHeight;
    return (
      [
        for (var i = 0; i < 4; i++)
          (
            x: x + (i % 2) * (width + gapX) + width / 2,
            y: y + (i > 1 ? height + gapY : 0),
            size: size,
          ),
      ],
      (x: x + width + gapX / 2, y: y + height, size: size / 2),
      Rect.fromLTWH(x, y, width * 2 + gapX, height * 2 + gapY),
    );
  }

  static LockPlayerLayout _upright(
    Size page,
    LockPlayerStyle style,
    EdgeInsets padding,
    double text,
  ) {
    final scale = math.min(1.25, math.min(page.width / 412, page.height / 800));
    final w = page.width / scale;
    final h = page.height / scale;
    final top = math.max(padding.top / scale, 24.0) + 26;
    final bottom = h - math.max(padding.bottom / scale + 9, 33);
    final right = w - 24;
    final wide = w - 48;

    final clock = style == LockPlayerStyle.clock;
    final picture = style == LockPlayerStyle.cover;

    // The clock's own block, as high as the room between date and song.
    final room = bottom - 340 - (top + 38);
    var high = (room - 14) / 2;
    var broad = high * _digitWidth;
    if (broad * 2 + 8 > wide) {
      broad = (wide - 8) / 2;
      high = broad / _digitWidth;
    }
    final spare = wide - broad * 2 - 8;
    // On a page about as wide as it is high one row is the larger clock.
    final rowType = math.min(wide / 2.89, room / lockDigitHeight);
    final inRow = clock && rowType * lockDigitHeight > high * 1.05;
    var (blockDigits, blockColon, window) = _block(
      24,
      top + 38 + (room - high * 2 - 14) / 2,
      broad,
      high,
      8 + math.min(spare, broad * .2),
      14,
    );
    if (inRow) {
      final rowHeight = rowType * lockDigitHeight;
      final y = top + 38 + (room - rowHeight) / 2;
      (blockDigits, blockColon) = _row(24, y, rowType, heavy: true);
      window = Rect.fromLTWH(24, y, rowType * 2.89, rowHeight);
    }

    // A short screen has a smaller clock under the cover, so that the cover
    // keeps most of its height.
    final under = bottom - 470;
    final tight = ((w - under) / 70).clamp(0.0, 1.0);
    final coverHeight = math.min(w, under + 34 * tight);
    final loose = math.max(0.0, under - w) / 2;
    final rowSize = math.min(_mix(138, 104, tight), (w - 40) / 2.69);
    final rowTop = coverHeight + _mix(66, 58, tight) + loose;

    final (digits, colon) = clock
        ? (blockDigits, blockColon)
        : picture
        ? _row(20, rowTop, rowSize)
        : _row(22, top - 2, 62);

    final names = bottom - 306;
    final titleTop = picture
        ? rowTop + rowSize * lockDigitHeight + _mix(50, 42, tight)
        : names + 4 - 10 * (text - 1);
    final titleLeft = picture ? 24.0 : 104.0;
    final titleSize = (picture ? 28.0 : 24.0) * _mix(1, text, .7);
    final artistSize = (picture ? 16.5 : 16.0) * _mix(1, text, .8);
    final line = bottom - 214;
    return LockPlayerLayout._(
      scale: scale,
      size: Size(w, h),
      digits: digits,
      colon: colon,
      colonShown: clock && !inRow ? 0 : 1,
      window: window,
      windowShown: clock ? 1 : 0,
      date: (
        x: 24,
        y: clock
            ? top
            : picture
            ? rowTop + rowSize * lockDigitHeight + 12
            : top + 56,
        width: wide,
        size:
            (clock
                ? 19
                : picture
                ? 18
                : 17) *
            text,
      ),
      cover: picture
          ? Rect.fromLTWH(0, 0, w, coverHeight)
          : Rect.fromLTWH(24, names, 64, 64),
      coverRadius: picture ? 0 : 18,
      edge: picture ? 1 : 0,
      lineStart: picture ? Offset(0, coverHeight) : Offset(24, line),
      lineEnd: picture ? Offset(w, coverHeight) : Offset(right, line),
      lineWeight: 1,
      waveHeight: picture ? 6.5 : 4.2,
      waveLength: picture ? 42 : 30,
      played: (
        x: 24,
        y: picture ? coverHeight + 20 : line + 16,
        width: 100,
        size: 14 * _mix(1, text, .5),
      ),
      length: (
        x: right,
        y: picture ? coverHeight + 20 : line + 16,
        width: 100,
        size: 14 * _mix(1, text, .5),
      ),
      timesBeside: 0,
      title: (
        x: titleLeft,
        y: titleTop,
        width: right - titleLeft,
        size: titleSize,
      ),
      artist: (
        x: titleLeft,
        y: titleTop + titleSize * 1.18 + 2,
        width: right - titleLeft,
        size: artistSize,
      ),
      previous: Rect.fromLTWH(24, bottom - 164, (wide - 154) / 2, 88),
      play: Rect.fromLTWH(24 + (wide - 138) / 2, bottom - 164, 138, 88),
      next: Rect.fromLTWH(
        right - (wide - 154) / 2,
        bottom - 164,
        (wide - 154) / 2,
        88,
      ),
      lyrics: Rect.fromLTWH(24, bottom - 52, 64, 52),
      favorite: Rect.fromLTWH(right - 64, bottom - 52, 64, 52),
      lock: Offset(w / 2, bottom - 26),
      controls: 1,
      lines: Rect.fromLTRB(24, top + 98, right, names - 20),
      linesShown: style == LockPlayerStyle.lyrics ? 1 : 0,
      lineSize: 39 * _mix(1, text, .4),
      upright: false,
    );
  }

  static LockPlayerLayout _wide(Size page, LockPlayerStyle style, double text) {
    final scale = math.min(page.width / 1280, page.height / 800);
    final w = page.width / scale;
    final h = page.height / scale;
    final clock = style == LockPlayerStyle.clock;
    final picture = style == LockPlayerStyle.cover;
    // What a page of another shape has more than 1280 by 800.
    final down = (h - 800) / 2;
    final aside = w - 1280;

    final (blockDigits, blockColon, window) = _block(
      56 + aside * .25,
      84 + down,
      286,
      303,
      12,
      22,
    );
    final coverWidth = math.min(h * .945, 756 + aside * .5);
    final left = picture
        ? coverWidth + 70
        : clock
        ? 716 + aside * .5
        : 788 + aside * .5;
    final right = w - 56 - (picture ? 0 : aside * .25);
    final wide = right - left;
    final (digits, colon) = clock
        ? (blockDigits, blockColon)
        : _row(left - 5, 92 + down, picture ? 150 : 164);

    final line = 548.0 + down;
    final small = picture
        ? 72.0
        : clock
        ? 72.0
        : 60.0;
    final inner = wide - 2 * (small + 12);
    final aid = (inner * .27).roundToDouble();
    Rect button(double x, double y, double width, double height) =>
        Rect.fromLTWH(x, y + down, width, height);
    final titleLeft = picture ? left : left + (clock ? 128 : 114);
    final titleSize =
        (picture
            ? 42.0
            : clock
            ? 40.0
            : 33.0) *
        _mix(1, text, .6);
    final titleTop =
        down +
        (picture
            ? 424
            : clock
            ? 386
            : 380);
    return LockPlayerLayout._(
      scale: scale,
      size: Size(w, h),
      digits: digits,
      colon: colon,
      colonShown: clock ? 0 : 1,
      window: window,
      windowShown: clock ? 1 : 0,
      date: (
        x: left,
        y:
            down +
            (clock
                ? 84
                : picture
                ? 222
                : 232),
        width: wide,
        size: (clock ? 27 : 23) * _mix(1, text, .7),
      ),
      cover: picture
          ? Rect.fromLTWH(0, 0, coverWidth, h)
          : clock
          ? Rect.fromLTWH(left, 372 + down, 108, 108)
          : Rect.fromLTWH(left, 372 + down, 96, 96),
      coverRadius: picture
          ? 0
          : clock
          ? 26
          : 24,
      edge: picture ? 1 : 0,
      lineStart: picture ? Offset(coverWidth, 0) : Offset(left, line),
      lineEnd: picture ? Offset(coverWidth, h) : Offset(right, line),
      lineWeight: 1.15,
      waveHeight: picture ? 8 : 4.8,
      waveLength: picture ? 54 : 34.5,
      played: (
        x: picture ? coverWidth + 24 : left,
        y: picture ? 0 : line + 20,
        width: 120,
        size: 15 * _mix(1, text, .6),
      ),
      length: (
        x: picture ? coverWidth + 24 : right,
        y: picture ? h - 32 : line + 20,
        width: 120,
        size: 15 * _mix(1, text, .6),
      ),
      timesBeside: picture ? 1 : 0,
      title: (
        x: titleLeft,
        y: titleTop,
        width: right - titleLeft,
        size: titleSize,
      ),
      artist: (
        x: titleLeft,
        y: titleTop + titleSize * 1.18 + 4,
        width: right - titleLeft,
        size: (picture ? 21 : 20) * _mix(1, text, .7),
      ),
      previous: picture
          ? button(left, 532, 116, 88)
          : button(left + small + 12, 622, aid, 88),
      play: picture
          ? button(left + 124, 532, wide - 248, 88)
          : button(left + small + 20 + aid, 622, inner - 2 * aid - 16, 88),
      next: picture
          ? button(right - 116, 532, 116, 88)
          : button(left + small + 12 + inner - aid, 622, aid, 88),
      lyrics: picture
          ? button(left, 634, 72, 64)
          : button(left, 634, small, 64),
      favorite: picture
          ? button(left + 84, 634, 72, 64)
          : button(right - small, 634, small, 64),
      lock: picture ? Offset(right - 30, 666 + down) : Offset(w / 2, h - 46),
      controls: 1,
      lines: Rect.fromLTRB(
        56 + aside * .25,
        72 + down,
        left - 72,
        h - 78 - down,
      ),
      linesShown: style == LockPlayerStyle.lyrics ? 1 : 0,
      lineSize: 58,
      upright: picture,
    );
  }

  static LockPlayerLayout _alone(Size page, LockPlayerStyle style) {
    // An upright window keeps the same page, only smaller.
    final scale = math.min(page.width / 1920, page.height / 1080);
    final w = page.width / scale;
    final h = page.height / scale;
    final clock = style == LockPlayerStyle.clock;
    final picture = style == LockPlayerStyle.cover;
    final down = (h - 1080) / 2;
    final aside = (w - 1920) / 2;
    final (blockDigits, blockColon, window) = _block(
      96 + aside,
      96 + down,
      410,
      428,
      16,
      32,
    );
    final coverWidth = 1040 + aside;
    final left =
        aside +
        (picture
            ? 1160
            : clock
            ? 1060
            : 1244);
    final right = 1824 + aside;
    final (digits, colon) = clock
        ? (blockDigits, blockColon)
        : _row(left - 10, 110 + down, picture ? 252 : 218);
    final line = 930.0 + down;
    final titleTop = down + (picture ? 838 : 758);
    final titleSize = picture
        ? 74.0
        : clock
        ? 68.0
        : 50.0;
    final gone = Rect.fromLTWH(left, 1000 + down, 90, 60);
    return LockPlayerLayout._(
      scale: scale,
      size: Size(w, h),
      digits: digits,
      colon: colon,
      colonShown: clock ? 0 : 1,
      window: window,
      windowShown: clock ? 1 : 0,
      date: (
        x: clock || picture ? left : left + 2,
        y:
            down +
            (clock
                ? 96
                : picture
                ? 322
                : 294),
        width: right - left,
        size: clock
            ? 40
            : picture
            ? 34
            : 32,
      ),
      cover: picture
          ? Rect.fromLTWH(0, 0, coverWidth, h)
          : clock
          ? Rect.fromLTWH(left, 458 + down, 256, 256)
          : Rect.fromLTWH(left, 546 + down, 176, 176),
      coverRadius: picture
          ? 0
          : clock
          ? 46
          : 32,
      edge: picture ? 1 : 0,
      lineStart: picture ? Offset(coverWidth, 0) : Offset(left, line),
      lineEnd: picture ? Offset(coverWidth, h) : Offset(right, line),
      lineWeight: 1.7,
      waveHeight: picture ? 12 : 7.1,
      waveLength: picture ? 84 : 51,
      played: (
        x: picture ? coverWidth + 32 : left,
        y: picture ? 0 : line + 26,
        width: 160,
        size: picture ? 21 : 20,
      ),
      length: (
        x: picture ? coverWidth + 32 : right,
        y: picture ? h - 44 : line + 26,
        width: 160,
        size: picture ? 21 : 20,
      ),
      timesBeside: picture ? 1 : 0,
      title: (x: left, y: titleTop, width: right - left, size: titleSize),
      artist: (
        x: left,
        y: titleTop + titleSize * 1.18 + 8,
        width: right - left,
        size: picture ? 32 : 28,
      ),
      previous: gone,
      play: gone,
      next: gone,
      lyrics: gone,
      favorite: gone,
      lock: Offset(w / 2, h + 40),
      controls: 0,
      lines: Rect.fromLTWH(96 + aside, 110 + down, 1040, 870),
      linesShown: style == LockPlayerStyle.lyrics ? 1 : 0,
      lineSize: 90,
      upright: picture,
    );
  }

  static LockDigit _digit(LockDigit a, LockDigit b, double t) => (
    x: _mix(a.x, b.x, t),
    y: _mix(a.y, b.y, t),
    size: math.max(1, _mix(a.size, b.size, t)),
  );

  static LockWords _words(LockWords a, LockWords b, double t) => (
    x: _mix(a.x, b.x, t),
    y: _mix(a.y, b.y, t),
    width: math.max(1, _mix(a.width, b.width, t)),
    size: math.max(1, _mix(a.size, b.size, t)),
  );

  /// Between [a] and [b]: the digits each have a [digitTurns] of their own,
  /// so they go one after the other. The cover may go at [coverTurn].
  static LockPlayerLayout lerp(
    LockPlayerLayout a,
    LockPlayerLayout b,
    double t,
    List<double> digitTurns, {
    double? coverTurn,
  }) {
    if (identical(a, b)) return b;
    final shown = t.clamp(0.0, 1.0);
    Rect rect(Rect a, Rect b) => Rect.lerp(a, b, t)!;
    double share(double a, double b) => _mix(a, b, shown);
    final digits = [
      for (var i = 0; i < 4; i++)
        _digit(a.digits[i], b.digits[i], digitTurns[i]),
    ];
    // The cover behind the time reaches as far as its digits have gone.
    var window = rect(a.window, b.window);
    for (final (:x, :y, :size) in digits) {
      final height = size * lockDigitHeight;
      final width = height * _digitWidth;
      window = window.expandToInclude(
        Rect.fromLTWH(x - width / 2, y, width, height),
      );
    }
    return LockPlayerLayout._(
      scale: b.scale,
      size: b.size,
      digits: digits,
      colon: _digit(a.colon, b.colon, t),
      colonShown: share(a.colonShown, b.colonShown),
      window: window,
      windowShown: share(a.windowShown, b.windowShown),
      date: _words(a.date, b.date, t),
      cover: Rect.lerp(a.cover, b.cover, coverTurn ?? t)!,
      coverRadius: math.max(
        0,
        _mix(a.coverRadius, b.coverRadius, coverTurn ?? t),
      ),
      edge: share(a.edge, b.edge),
      lineStart: Offset.lerp(a.lineStart, b.lineStart, t)!,
      lineEnd: Offset.lerp(a.lineEnd, b.lineEnd, t)!,
      lineWeight: b.lineWeight,
      waveHeight: share(a.waveHeight, b.waveHeight),
      waveLength: share(a.waveLength, b.waveLength),
      played: _words(a.played, b.played, t),
      length: _words(a.length, b.length, t),
      timesBeside: share(a.timesBeside, b.timesBeside),
      title: _words(a.title, b.title, t),
      artist: _words(a.artist, b.artist, t),
      previous: rect(a.previous, b.previous),
      play: rect(a.play, b.play),
      next: rect(a.next, b.next),
      lyrics: rect(a.lyrics, b.lyrics),
      favorite: rect(a.favorite, b.favorite),
      lock: Offset.lerp(a.lock, b.lock, t)!,
      controls: share(a.controls, b.controls),
      lines: b.lines,
      linesShown: share(a.linesShown, b.linesShown),
      lineSize: b.lineSize,
      upright: b.upright,
      card: rect(a.card, b.card),
      cardRadius: math.max(0, _mix(a.cardRadius, b.cardRadius, t)),
      centred: share(a.centred, b.centred),
      level: Offset.lerp(a.level, b.level, t)!,
    );
  }
}
