import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/listening_rewind/rewind_page.dart';
import 'package:mornye/services/listening_rewind.dart';

/// Where the digits of the card that opened the story stood, in stage units.
typedef DigitPlace = ({Offset at, double size});

/// The number the Rewind goes by, as large as the window lets it be.
class IntroPage extends RewindPage with RewindHeading {
  IntroPage(super.tale, this.number, this.periodLabel);

  RewindNumber number;
  final String periodLabel;
  late final _look = RewindLook.of(tale.period);

  /// How far the story has opened out of its card, and the card's digits.
  double opened = 1;
  List<DigitPlace> from = const [];

  /// On the way back to the card the words go before the page does.
  bool closing = false;

  bool get _yearly => tale.period == ListeningRewindPeriod.year;

  @override
  Color get color => _look.color;
  @override
  Color get onColor => _look.ink;
  @override
  String? get picture => number.digits.first.covers.first;
  @override
  double get seconds => 5.5;
  @override
  double get told => 3;

  @override
  List<ListeningTrack> get music => [
    for (final total in rewind.summary.tracks.take(60)) total.track,
  ];

  @override
  String get spoken => '$_eyebrow. $_headline';

  String get _eyebrow =>
      _yearly ? l10n.listeningRewindYearEyebrow : l10n.listeningRewind;
  String get _headline =>
      _yearly ? l10n.listeningRewindYearHeadline : periodLabel;

  @override
  List<RewindLine> get lines => [
    RewindLine(_eyebrow, size: 17, after: .3),
    RewindLine.headline(
      _headline,
      size: stage.wide ? 66 : 54,
      gap: 8,
      after: .38,
    ),
  ];

  double get _wordsWidth => stage.wide && number.digits.length > 1
      ? stage.width * .62
      : stage.words.width;

  @override
  Offset get wordsAt {
    final column = stage.words;
    return Offset(
      stage.rtl ? column.right - _wordsWidth : column.left,
      column.bottom - 28 * stage.k - words.layout(_wordsWidth),
    );
  }

  /// The place of digit [i] once the page has opened.
  DigitPlace placeOf(int i) {
    final count = number.digits.length;
    final top = stage.top + (stage.wide ? 0 : 12);
    final Size(:width) = stage.size;
    if (count == 1) {
      if (stage.wide) {
        final room = stage.picture;
        final size = math.min(room.width / .62, (room.height - 8) / .74);
        return (at: room.center, size: size);
      }
      final room = wordsAt.dy - 28 - top;
      final size = math.min((width - 48) / .62, room / .74);
      return (at: Offset(width / 2, top + room / 2), size: size);
    }
    if (stage.wide) {
      final room = wordsAt.dy - 16 - top;
      final size = math.min(
        (width - 96) / (.62 * count),
        math.max(room, 80) / .74,
      );
      return (
        at: Offset(
          width / 2 + (i - (count - 1) / 2) * size * .62,
          top + room / 2,
        ),
        size: size,
      );
    }
    final rows = (count / 2).ceil();
    final room = wordsAt.dy - 24 - top;
    final size = math.min((width - 36) / 1.21, room / (.74 + .81 * (rows - 1)));
    return (
      at: Offset(
        width / 2 + (i.isOdd ? .295 : -.295) * size,
        top + room / 2 + (i ~/ 2 - (rows - 1) / 2) * size * .81,
      ),
      size: size,
    );
  }

  @override
  Path reveal(double f, RewindPage before) => sunrise(f);

  @override
  void paint(RewindBrush brush, double t, double entered) {
    final empty = Color.lerp(page, ink, .28)!;
    for (final (i, digit) in number.digits.indexed) {
      final to = placeOf(i);
      var (:at, :size) = to;
      var turn = 0.0;
      if (opened < 1 && i < from.length) {
        // Each digit sets off a moment after the one before it.
        final along = (opened * 1.1 - i * .03).clamp(0.0, 1.2);
        at = Offset.lerp(from[i].at, to.at, along)!;
        size = mix(from[i].size, to.size, along);
        turn = math.sin(along.clamp(0.0, 1.0) * math.pi) * (i.isOdd ? .1 : -.1);
      }
      digit.paint(
        brush,
        at,
        size * digit.growth,
        turn: turn,
        page: page,
        empty: empty,
      );
    }
    final shown = closing ? (opened * 2.6 - 1.6).clamp(0.0, 1.0) : 1.0;
    if (shown <= 0) return;
    final at = wordsAt;
    final canvas = brush.canvas;
    if (shown < 1) {
      final size = Size(_wordsWidth, words.layout(_wordsWidth));
      canvas.saveLayer(
        (at & size).inflate(64),
        Paint()..color = Color.fromRGBO(0, 0, 0, shown),
      );
    }
    words.paint(canvas, at, t);
    if (shown < 1) canvas.restore();
  }
}

/// The first song of the year. Its cover comes up like a morning.
class FirstSongPage extends RewindPage with RewindHeading {
  FirstSongPage(super.tale);

  late final _first = rewind.year!.firstPlay!;
  CoverHue get _hue => tale.hue(_first.track.artwork, const Color(0xFF50CDDD));

  @override
  Color get color => _hue.at(15, chroma: 24);
  @override
  Color get onColor => _hue.at(95, chroma: 12);
  Color get _light => _hue.at(78, chroma: 56);
  @override
  String? get picture => _first.track.artwork;
  @override
  List<Color> get edges => [_light, _hue.at(86, chroma: 60, turn: 70)];
  @override
  double get told => 4;
  @override
  List<ListeningTrack> get music => [_first.track];

  @override
  String get spoken =>
      '${l10n.listeningRewindFirstSongTitle}. ${_first.track.title}, '
      '${_first.track.artist}. '
      '${l10n.listeningRewindFirstSongBody(tale.day(_first.day))}';

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(l10n.listeningRewindFirstSongTitle),
    RewindLine(
      _first.track.title,
      size: 25,
      weight: FontWeight.w700,
      color: _light,
      gap: 14,
      after: .7,
      least: 19,
      lines: 2,
    ),
    RewindLine(_first.track.artist, size: 17, gap: 4, after: .78),
    RewindLine(
      l10n.listeningRewindFirstSongBody(tale.day(_first.day)),
      size: 15,
      weight: FontWeight.w500,
      gap: 4,
      after: .86,
      lines: 3,
    ),
  ];

  @override
  Path reveal(double f, RewindPage before) => sunrise(f);

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final up = stage.still ? 1.0 : 1 - math.exp(-t * 2.1) * (1 + t * 2.1);
    final Size(:width, :height) = stage.size;
    final double radius;
    final Offset at;
    if (stage.wide) {
      final room = stage.picture;
      radius = math.min(room.width, height * .8) / 2;
      at = Offset(
        room.center.dx,
        height + radius + 20 - up * (height * .48 + radius + 20),
      );
    } else {
      radius = math.min(
        math.min(width * .565, 300),
        (height - underWords - 46) / 1.74,
      );
      at = Offset(width / 2, height + 20 + radius - up * (radius * 1.74 + 20));
    }
    const glow = [.07, .13, .22];
    for (var ring = 3; ring >= 1; ring--) {
      final breath = math.sin(stage.now * 1.5 - ring * .8) * 5;
      brush.fill(
        _light.withValues(alpha: glow[3 - ring]),
        SoftShape.circle,
        at,
        (radius + ring * 38 * up + breath) / .94,
      );
    }
    brush.shaped(
      _first.track.artwork,
      SoftShape.circle,
      at,
      radius / .94,
      empty: _light,
      width: RewindCovers.large,
    );
    paintWords(brush, t);
  }
}

/// The minutes come up with the water.
class MinutesPage extends RewindPage with RewindHeading {
  MinutesPage(super.tale);

  static const _water = Color(0xFF0B6FD0);

  /// What becomes the next page.
  Color get water => stage.mornye ? const Color(0xFF0A5CAD) : _water;
  static const _onWater = Color(0xFFEAF4FF);

  late final int _minutes = rewind.minutes;
  late final int _hours = (_minutes / 60).round();
  late final _whole = tale.number(_minutes);

  @override
  Color get color => const Color(0xFFFFCB2F);
  @override
  Color get onColor => const Color(0xFF2B2205);
  @override
  List<Color> get edges => const [Color(0xFF50CDDD), Color(0xFFFF6A3D)];

  late final _unit = l10n.listeningRewindMinutesUnit(_minutes);

  /// Days read best once there are a few of them.
  late final _length = _hours >= 60
      ? l10n.listeningRewindFullDays((_hours / 24).round())
      : _hours >= 1
      ? l10n.listeningRewindHours(_hours)
      : null;

  late final String? _change = () {
    final change = rewind.changePercent;
    if (change == null) return null;
    if (change.abs() < 5) return l10n.listeningRewindSame;
    return change > 0
        ? l10n.listeningRewindMore(change)
        : l10n.listeningRewindLess(-change);
  }();

  @override
  String get spoken => [
    '${l10n.listeningRewindMinutesTitle} $_whole $_unit',
    ?_length,
    ?_change,
  ].join('. ');

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(l10n.listeningRewindMinutesTitle, size: 34, lines: 2),
  ];

  @override
  Offset get wordsAt => Offset(stage.words.left, stage.top + 14 * stage.k);

  /// The water stands over the edge of the page as it comes in from above.
  @override
  Path reveal(double f, RewindPage before) {
    final size = stage.size;
    final level = mix(-60, size.height + 60, f);
    final path = Path()..moveTo(-4, -60);
    for (var x = -4.0; x <= size.width + 8; x += 8) {
      path.lineTo(
        x,
        level + math.sin(x / 64 + f * 5.5) * 34 * math.sin(f * math.pi),
      );
    }
    return path
      ..lineTo(size.width + 8, -60)
      ..close();
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    final canvas = brush.canvas;
    final Size(:width, :height) = stage.size;
    final rest = height * (stage.wide ? .5 : .47);
    final up = stage.still
        ? 1.0
        : smooth(t / 2.7) * .985 + .015 * (t / 4).clamp(0.0, 1.0);
    final level = mix(height + 70, rest, up);
    final swell = stage.still
        ? 7.0
        : 7 + 13 * math.exp(-math.max(0, t - 1.4) * .9);
    final value = (_minutes * (stage.still ? 1 : easeOut(t / 2.8))).round();
    final counted = value == _minutes ? _whole : tale.number(value);
    final size = stage.fit(
      _whole,
      size: math.min(260, height * .36),
      least: 48,
      width: math.min(width, 900) - 44,
      weight: FontWeight.w900,
      tracking: -.05,
    );
    final baseline = Offset(width / 2, level + size * .36);
    void count(Color color) => brush.text(
      counted,
      baseline,
      size: size,
      color: color,
      weight: FontWeight.w900,
      tracking: -.05,
      anchor: .5,
      onBaseline: true,
      counts: value != _minutes,
    );
    paintWords(brush, t);
    count(ink);
    canvas
      ..save()
      ..clipPath(
        waterPath(stage.size, level, stage.still ? 0 : stage.now, swell),
      )
      ..drawRect(Offset.zero & stage.size, Paint()..color = water);
    count(_onWater);
    // Clear of the comma, which hangs under a large number.
    var y = baseline.dy + math.max(24 * stage.k, size * .22);
    final room = math.min(width - 48, 640.0);
    void line(String text, double size, FontWeight weight, double opacity) {
      final painter = stage.text(
        text,
        size: size,
        color: _onWater,
        weight: weight,
        tracking: -.02,
        maxWidth: room,
        maxLines: 2,
        align: TextAlign.center,
      );
      final at = Offset((width - painter.width) / 2, y);
      if (opacity < .99) {
        canvas.saveLayer(
          (at & painter.size).inflate(size),
          Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
        );
      }
      painter.paint(canvas, at);
      if (opacity < .99) canvas.restore();
      y += painter.height;
    }

    line(_unit, 40, FontWeight.w800, 1);
    y += 18 * stage.k;
    if (_length case final length?) {
      line(length, 21 * stage.textScale, FontWeight.w600, 1);
    }
    if (_change case final change?) {
      final late = stage.ramp(t, 2.3, .33);
      y = math.max(y + 14, height - stage.bottom - 34 - 20 * stage.textScale);
      if (late > .01) line(change, 16 * stage.textScale, FontWeight.w600, late);
    }
    canvas.restore();
  }
}
