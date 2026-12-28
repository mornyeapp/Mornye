part of 'lock_player_layout.dart';

/// How the song stands on the card: with its small cover, in the middle under
/// a large one, or beside or under a large one on a wide page.
enum _CardOf { small, middle, plain }

/// The measures of an iPhone, 402 wide, on a page of 412.
const _z = 412 / 402;

/// The parts on a [card], [f] times as large as on a phone.
LockPlayerLayout _onCard({
  required double scale,
  required Size size,
  required LockPlayerStyle style,
  required _CardOf holds,
  required Rect card,
  required LockWords date,
  required LockDigit clock,
  required bool clockShown,
  required Rect cover,
  required double coverRadius,
  required Rect lines,
  required double lineSize,
  required Offset lock,
  double f = 1,
  double text = 1,
  bool buttons = true,
}) {
  final small = holds == _CardOf.small;
  final middle = holds == _CardOf.middle;
  final titleSize = (small || middle ? 16.9 : 18) * f * _mix(1, text, .8);
  final artistSize = titleSize * (small || middle ? 1 : .94);
  final aside =
      (small
          ? 90
          : middle
          ? 52
          : 26) *
      f;
  final titleTop =
      card.top +
      (small
              ? 25
              : middle
              ? 18
              : 22) *
          f;
  final titleRoom =
      card.width -
      (small
              ? 150
              : middle
              ? 104
              : 100) *
          f;
  // Larger words push down what is under them; the card has grown for it.
  final more = _cardGrowth(text) * f;
  final line =
      card.top +
      more +
      (!buttons
              ? (small ? 99.5 : 93.5)
              : middle
              ? 87.5
              : 103.5) *
          f;
  final from = card.left + 62 * f;
  final to = card.right - 62 * f;
  final times = 11.2 * f * _mix(1, text, .3);
  final row = card.bottom - 36 * f;
  final apart = math.min(82 * f, card.width * .205);
  final outer = card.width / 2 - 38 * f;
  Rect button(double x) => Rect.fromCenter(
    center: Offset(card.center.dx + x, buttons ? row : size.height + 60),
    width: 52 * f,
    height: 52 * f,
  );
  return LockPlayerLayout._(
    scale: scale,
    size: size,
    digits: List.filled(4, clock),
    colon: clock,
    colonShown: 1,
    window: card,
    windowShown: clockShown ? 1 : 0,
    date: date,
    cover: cover,
    coverRadius: coverRadius,
    edge: style == LockPlayerStyle.cover ? 1 : 0,
    lineStart: Offset(from, line),
    lineEnd: Offset(to, line),
    lineWeight: 7 * f,
    waveHeight: 0,
    waveLength: 1,
    played: (x: from - 9 * f, y: line - times * .6, width: 52 * f, size: times),
    length: (x: to + 9 * f, y: line - times * .6, width: 52 * f, size: times),
    timesBeside: 0,
    title: (
      x: card.left + aside,
      y: titleTop,
      width: titleRoom,
      size: titleSize,
    ),
    artist: (
      x: card.left + aside,
      y: titleTop + titleSize * 1.3,
      width: titleRoom,
      size: artistSize,
    ),
    previous: button(-apart),
    play: button(0),
    next: button(apart),
    lyrics: button(outer),
    favorite: button(-outer),
    lock: lock,
    controls: buttons ? 1 : 0,
    lines: lines,
    linesShown: style == LockPlayerStyle.lyrics ? 1 : 0,
    lineSize: lineSize,
    upright: false,
    card: card,
    cardRadius: 30 * f,
    centred: middle ? 1 : 0,
    level: Offset(
      card.right - 40 * f,
      card.top +
          (small
                  ? 32
                  : middle
                  ? 24
                  : 28) *
              f,
    ),
  );
}

double _cardGrowth(double text) => 16.9 * .8 * (text - 1) * 2.4;

LockPlayerLayout _mornyeUpright(
  Size page,
  LockPlayerStyle style,
  EdgeInsets padding,
  double text,
) {
  final scale = math.min(1.25, math.min(page.width / 412, page.height / 800));
  final w = page.width / scale;
  final h = page.height / scale;
  final big = style == LockPlayerStyle.cover;
  final wide = math.min(w - 28, 520.0);
  final left = (w - wide) / 2;
  final foot = h - math.max(92, padding.bottom / scale + 64);
  final high = (big ? 164 : 184) + _cardGrowth(text);
  final card = Rect.fromLTWH(left, foot - high, wide, high);
  final day = math.max(95.2 * _z, padding.top / scale + 42);
  final top = day + 28.4;
  final side = math.min(wide, card.top - top - 18);
  return _onCard(
    scale: scale,
    size: Size(w, h),
    style: style,
    holds: big ? _CardOf.middle : _CardOf.small,
    card: card,
    text: text,
    date: (x: w / 2, y: day, width: w - 32, size: 21.4 * _z),
    clock: (x: w / 2, y: day + 108.5 * _z, size: 120 * _z),
    clockShown: style == LockPlayerStyle.clock,
    cover: big
        ? Rect.fromLTWH(
            (w - side) / 2,
            top + (card.top - top - side) * .44,
            side,
            side,
          )
        : Rect.fromLTWH(left + 16, card.top + 16, 60, 60),
    coverRadius: big ? 26 : 10,
    lines: Rect.fromLTRB(left + 16, day + 40, left + wide - 16, card.top - 22),
    lineSize: 34 * _mix(1, text, .4),
    lock: Offset(w / 2, foot + 34),
  );
}

LockPlayerLayout _mornyeWide(Size page, LockPlayerStyle style, double text) {
  // As a tablet has it; a phone on its side has less height and keeps the
  // size of its words.
  final scale = math.max(
    math.min(page.width / 1280, page.height / 800),
    math.min(1.0, math.min(page.width / 860, page.height / 480)),
  );
  final w = page.width / scale;
  final h = page.height / scale;
  final tall = ((h - 480) / 320).clamp(0.0, 1.0);
  final high = 184 + _cardGrowth(text);
  final size = Size(w, h);
  final lock = Offset(w / 2, h - 30);
  // An open foldable is hardly wider than tall and has narrower edges.
  final broad = ((w - 860) / 420).clamp(0.0, 1.0);
  final edge = _mix(44, 92, tall);
  final rim = _mix(36, edge, broad);

  if (style == LockPlayerStyle.clock) {
    const wide = 430.0;
    final card = Rect.fromLTWH(
      (w - wide) / 2,
      h - high - _mix(26, 62, tall),
      wide,
      high,
    );
    final type = _mix(118, 172, tall);
    final day = _mix(42, 84, tall);
    return _onCard(
      scale: scale,
      size: size,
      style: style,
      holds: _CardOf.small,
      card: card,
      text: text,
      date: (x: w / 2, y: day, width: w - 64, size: _mix(20, 25, tall)),
      clock: (x: w / 2, y: day + type * .826, size: type),
      clockShown: true,
      cover: Rect.fromLTWH(card.left + 16, card.top + 16, 60, 60),
      coverRadius: 10,
      lines: Rect.fromLTWH(card.left, 200, wide, 200),
      lineSize: 40,
      lock: lock,
    );
  }
  if (style == LockPlayerStyle.cover) {
    final gap = _mix(44, 76, tall);
    // The card keeps its width.
    final side = math.min(math.min(496.0, h - 88), w - 2 * rim - gap - 340);
    final wide = math.min(524.0, w - 2 * edge - side - gap).clamp(340.0, 524.0);
    final left = (w - side - gap - wide) / 2;
    final top = (h - side) / 2 + 10 * tall;
    final right = left + side + gap;
    final card = Rect.fromLTWH(right, top + side - high, wide, high);
    return _onCard(
      scale: scale,
      size: size,
      style: style,
      holds: _CardOf.plain,
      card: card,
      text: text,
      date: (
        x: card.center.dx,
        y: top + side * .14 - 14,
        width: wide,
        size: 23,
      ),
      clock: (
        x: card.center.dx,
        y: top + side * .14 + _mix(96, 108, tall),
        size: _mix(118, 136, tall),
      ),
      clockShown: true,
      cover: Rect.fromLTWH(left, top, side, side),
      coverRadius: 28,
      lines: Rect.fromLTWH(right, top, wide, side - high - 40),
      lineSize: 40,
      lock: lock,
    );
  }
  // Where a cover over the card would be too small it lies on the card.
  final side = math.min(372.0, h - 224 - high);
  final roomy = side >= 300;
  final wide = roomy ? side : 340.0;
  final top = roomy ? (h - side - 20 - high) / 2 + 14 : (h - high) / 2 + 12;
  final foot = roomy ? top + side + 20 + high : h - 40;
  final card = Rect.fromLTWH(rim, roomy ? top + side + 20 : top, wide, high);
  final words = rim + wide + _mix(_mix(44, 64, broad), 100, tall * broad);
  final room = w - rim * .7 - words;
  final head = roomy ? top - 14 : 64.0;
  return _onCard(
    scale: scale,
    size: size,
    style: style,
    holds: roomy ? _CardOf.plain : _CardOf.small,
    card: card,
    text: text,
    date: (x: w / 2, y: _mix(34, 44, tall), width: w - 64, size: 21),
    clock: (x: w / 2, y: 150, size: 120),
    clockShown: false,
    cover: roomy
        ? Rect.fromLTWH(rim, top, side, side)
        : Rect.fromLTWH(card.left + 16, card.top + 16, 60, 60),
    coverRadius: roomy ? 24 : 10,
    lines: Rect.fromLTRB(words, head, words + room, foot + (roomy ? 14 : 0)),
    lineSize: math.min(_mix(34, 46, tall), room * .088),
    lock: lock,
  );
}

LockPlayerLayout _mornyeAlone(Size page, LockPlayerStyle style) {
  const f = 1.42;
  // An upright window keeps the same page, only smaller.
  final scale = math.min(page.width / 1920, page.height / 1080);
  final w = page.width / scale;
  final h = page.height / scale;
  final size = Size(w, h);
  const high = 124 * f;
  final lock = Offset(w / 2, h + 40);

  if (style == LockPlayerStyle.clock) {
    const wide = 430 * f;
    final card = Rect.fromLTWH((w - wide) / 2, h - high - 90, wide, high);
    return _onCard(
      scale: scale,
      size: size,
      style: style,
      holds: _CardOf.small,
      card: card,
      f: f,
      buttons: false,
      date: (x: w / 2, y: 84 * f, width: w - 200, size: 25 * f),
      clock: (x: w / 2, y: 226 * f, size: 172 * f),
      clockShown: true,
      cover: Rect.fromLTWH(
        card.left + 16 * f,
        card.top + 16 * f,
        60 * f,
        60 * f,
      ),
      coverRadius: 10 * f,
      lines: Rect.fromLTWH(card.left, 200 * f, wide, 200 * f),
      lineSize: 40 * f,
      lock: lock,
    );
  }
  final left = 150 + (w - 1920) / 2;
  if (style == LockPlayerStyle.cover) {
    const side = 640.0;
    const wide = 850.0;
    final top = (h - side) / 2;
    final right = left + side + 130;
    return _onCard(
      scale: scale,
      size: size,
      style: style,
      holds: _CardOf.plain,
      card: Rect.fromLTWH(right, top + side - high, wide, high),
      f: f,
      buttons: false,
      date: (
        x: right + wide / 2,
        y: top + side * .14 - 14 * f,
        width: wide,
        size: 23 * f,
      ),
      clock: (
        x: right + wide / 2,
        y: top + side * .14 + 108 * f,
        size: 136 * f,
      ),
      clockShown: true,
      cover: Rect.fromLTWH(left, top, side, side),
      coverRadius: 28 * f,
      lines: Rect.fromLTWH(right, top, wide, side - high - 40),
      lineSize: 40 * f,
      lock: lock,
    );
  }
  const side = 500.0;
  const gap = 20 * f;
  final top = (h - side - gap - high) / 2 + 14 * f;
  final words = left + side + 100 * f;
  return _onCard(
    scale: scale,
    size: size,
    style: style,
    holds: _CardOf.plain,
    card: Rect.fromLTWH(left, top + side + gap, side, high),
    f: f,
    buttons: false,
    date: (x: w / 2, y: 44 * f, width: w - 200, size: 21 * f),
    clock: (x: w / 2, y: 150 * f, size: 120 * f),
    clockShown: false,
    cover: Rect.fromLTWH(left, top, side, side),
    coverRadius: 24 * f,
    lines: Rect.fromLTWH(
      words,
      top - 14,
      w - words - left * .7,
      side + gap + high + 28,
    ),
    lineSize: 46 * f,
    lock: lock,
  );
}
