import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:mornye/screens/listening_rewind/opening_pages.dart';
import 'package:mornye/screens/listening_rewind/rewind_page.dart';

/// Twelve months on one wheel, each as large as its listening and with the
/// artist heard longest in it.
class MonthsPage extends RewindPage with RewindHeading {
  MonthsPage(super.tale);

  static const _start = .5;
  static const _step = .27;

  late final _biggest = rewind.biggestMonth! - 1;
  late final _most = rewind.monthlyMilliseconds[_biggest + 1]!;
  late final _names = [
    for (var month = 1; month <= 12; month++)
      DateFormat('LLLL', tale.locale).format(DateTime(2026, month)),
  ];
  late final _initials = [
    for (var month = 1; month <= 12; month++)
      DateFormat('LLLLL', tale.locale).format(DateTime(2026, month)),
  ];

  /// How far the biggest month has grown out of its row.
  final _pride = StageSpring(0, stiffness: 120, damping: .55);

  @override
  Color get color => const Color(0xFF0B6FD0);
  @override
  Color get onColor => const Color(0xFFEAF4FF);
  static const _quiet = Color(0xFFCFE5FF);
  static const _mark = Color(0xFFFFCB2F);
  @override
  double get seconds => 8;
  @override
  double get told => 7;
  @override
  List<ListeningTrack> get music =>
      tale.songsOf([?rewind.year!.monthlyTopArtists[_biggest + 1]]);

  @override
  String get spoken =>
      '${l10n.listeningRewindMonthsTitle}. '
      '${l10n.listeningRewindBiggestMonth(_names[_biggest])}, '
      '${tale.minutesOf(_most)}';

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(l10n.listeningRewindMonthsTitle),
  ];

  /// The water of the page before rises to the top.
  @override
  Path reveal(double f, RewindPage before) => before is MinutesPage
      ? waterPath(
          stage.size,
          mix(stage.height + 60, -60, f),
          stage.now,
          7 + 20 * math.sin(f * math.pi),
        )
      : sunrise(f);

  @override
  void enter(RewindPage? before) => _pride.jump(0);

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final Rect room;
    if (stage.wide) {
      room = stage.picture;
    } else {
      final picture = stage.picture;
      room = Rect.fromLTRB(
        picture.left + 10,
        underWords + 10,
        picture.right - 10,
        stage.height - stage.bottom,
      );
    }
    final wheel = math.min(room.shortestSide / 2 - 54, 230.0);
    final zoom = wheel / 156;
    final center = room.center;
    final at = stage.still ? 99 : ((t - _start) / _step).floor();
    final ended = at >= 13;
    final current = ended ? _biggest : at.clamp(0, 11);
    _pride
      ..target = ended ? 1 : 0
      ..step(stage.frame);
    final pride = _pride.value;

    void month(int i) {
      final time = rewind.monthlyMilliseconds[i + 1] ?? 0;
      final artist = rewind.year!.monthlyTopArtists[i + 1];
      final come = stage.rise(
        t,
        after: _start + i * _step,
        stiffness: 190,
        damping: .5,
      );
      if (come <= 0) return;
      final apart = i - _biggest;
      final near = apart.abs() == 1 || apart.abs() == 11
          ? .11
          : apart.abs() == 2 || apart.abs() == 10
          ? .04
          : 0.0;
      final aside = (apart.abs() > 6 ? -apart.sign : apart.sign) * near * pride;
      final angle = i / 12 * rewindTurn + aside;
      final out = Offset(math.sin(angle), -math.cos(angle));
      final grown = i == _biggest ? 1 + .32 * pride : 1 - .1 * pride;
      final radius = time <= 0 || artist == null
          ? 5 * zoom * come
          : mix(24, 49, math.pow(time / _most, .8).toDouble()) *
                zoom *
                grown *
                come;
      final spot = center + out * wheel;
      if (time <= 0 || artist == null) {
        brush.fill(
          _quiet.withValues(alpha: .4),
          SoftShape.circle,
          spot,
          radius,
        );
      } else {
        brush.shaped(
          tale.coverOf(artist),
          tale.shapeOf(artist),
          spot,
          radius,
          turn: stage.now * .1 + i,
          empty: _mark,
        );
      }
      if (come > .3) {
        brush.text(
          _initials[i],
          center + out * (wheel - radius - 13 * math.min(zoom, 1.2)),
          size: 14 * math.min(zoom, 1.3),
          color: i == _biggest ? _mark : _quiet,
          weight: FontWeight.w700,
          anchor: .5,
        );
      }
    }

    for (var i = 0; i < 12; i++) {
      if (i != _biggest) month(i);
    }
    month(_biggest);

    if (stage.still || t > _start - .1) {
      final shown = ended ? 1.0 : ((t - _start + .1) * 5).clamp(0.0, 1.0);
      final time = rewind.monthlyMilliseconds[current + 1] ?? 0;
      final artist = rewind.year!.monthlyTopArtists[current + 1];
      final inside = wheel * 1.12;
      brush.text(
        _names[current],
        center + Offset(0, artist == null ? 0 : -14 * zoom),
        size: 34 * zoom,
        least: 18,
        maxWidth: inside,
        color: ink,
        weight: FontWeight.w800,
        tracking: -.035,
        anchor: .5,
        opacity: shown,
      );
      if (artist != null) {
        brush
          ..text(
            artist,
            center + Offset(0, 17 * zoom),
            size: 16 * math.min(zoom, 1.35),
            maxWidth: inside,
            color: _quiet,
            anchor: .5,
            opacity: shown,
          )
          ..text(
            ended
                ? l10n.listeningRewindBiggestMonthLabel
                : tale.minutesOf(time),
            center + Offset(0, 39 * zoom),
            size: 14 * math.min(zoom, 1.3),
            maxWidth: inside * .86,
            color: ended ? _mark : _quiet,
            anchor: .5,
            opacity: shown * (ended ? pride.clamp(0.0, 1.0) : 1),
          );
      }
    }
    paintWords(brush, t);
  }
}

class _Day {
  _Day(this.month, this.day, this.heard, this.count, this.ahead);

  final int month;
  final int day;
  final bool heard;

  /// Days with the artist up to and with this one.
  final int count;
  final bool ahead;
}

/// The artist of the most days: a year of dots, one row a month.
class LoyalPage extends RewindPage with RewindHeading {
  LoyalPage(super.tale);

  late final _name = rewind.year!.loyalArtist!;
  late final int _total = rewind.year!.loyalArtistDays;
  late final _days = () {
    final heard = rewind.year!.loyalArtistDates;
    final last = rewind.range.lastDay;
    final days = <_Day>[];
    var count = 0;
    for (
      var date = DateTime(rewind.range.start.year);
      date.year == rewind.range.start.year;
      date = DateTime(date.year, date.month, date.day + 1)
    ) {
      final on = heard.contains(date);
      if (on) count++;
      days.add(_Day(date.month - 1, date.day, on, count, date.isAfter(last)));
    }
    return days;
  }();
  late final _initials = [
    for (var month = 1; month <= 12; month++)
      DateFormat('LLLLL', tale.locale).format(DateTime(2026, month)),
  ];

  int _count = 0;
  RewindWords? _caption;
  (Rect, bool, bool, bool)? _dotLayout;
  ui.Picture? _dots;

  @override
  Color get color => const Color(0xFF1D4A38);
  @override
  Color get onColor => const Color(0xFFE6F4EB);
  Color get _quiet => const Color(0xFFA9D3BB);
  Color get _off =>
      stage.mornye ? const Color(0x40FFFFFF) : const Color(0xFF4D8069);
  Color get _on =>
      stage.mornye ? const Color(0xFF7CE0AE) : const Color(0xFFE6F4EB);
  @override
  String? get picture => tale.coverOf(_name);
  @override
  List<ListeningTrack> get music => tale.songsOf([_name]);
  @override
  List<Color> get edges => const [Color(0xFFFBB308), Color(0xFFA5C4FB)];

  @override
  String get spoken =>
      '${l10n.listeningRewindLoyalTitle}. $_name. '
      '${l10n.listeningRewindLoyalBody(_total)}';

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(l10n.listeningRewindLoyalTitle),
  ];

  double get _face => 46 * math.min(stage.k, 1) + 4;

  RewindWords get _captionWords => _caption ??= RewindWords(stage, [
    RewindLine(
      _name,
      size: 28,
      weight: FontWeight.w700,
      tracking: -.03,
      after: .9,
      least: 19,
      lines: 2,
    ),
    RewindLine(
      l10n.listeningRewindLoyalBody(_total),
      live: () => l10n.listeningRewindLoyalBody(math.max(_count, 1)),
      size: 17,
      gap: 3,
      after: 1,
      lines: 2,
    ),
  ], color: ink);

  double get _captionWidth => stage.words.width - _face * 2 - 18;

  /// Where the artist stands: at the foot, or under the words beside it.
  Offset get _faceAt {
    final column = stage.words;
    final caption = _captionWords.layout(_captionWidth);
    final half = math.max(_face, caption / 2);
    final y = stage.wide
        ? underWords + 34 + half
        : column.bottom - 26 * stage.k - half;
    return Offset(stage.rtl ? column.right - _face : column.left + _face, y);
  }

  @override
  Offset get wordsAt {
    final at = super.wordsAt;
    return stage.wide ? at - Offset(0, _face) : at;
  }

  Rect get _grid {
    if (stage.wide) {
      final room = stage.picture;
      final height = math.min(room.height - 30, room.width * .86);
      return Rect.fromCenter(
        center: room.center,
        width: room.width,
        height: height,
      );
    }
    final column = stage.words;
    final top = underWords + 26 * stage.k;
    final foot = _faceAt.dy - _face - 26 * stage.k;
    return Rect.fromLTRB(
      column.left,
      top,
      column.right,
      math.min(foot, top + column.width * .98),
    );
  }

  Offset _place(Rect grid, int month, int day) {
    final x = grid.left + 24 + (day - 1) * (grid.width - 28) / 30;
    return Offset(
      stage.rtl ? grid.left + grid.right - x : x,
      grid.top + (month + .5) * grid.height / 12,
    );
  }

  late final _heard = _days.where((day) => day.heard).toList();

  /// Some of the artist's days all over the year, for the page they become.
  List<Offset> get seeds {
    final grid = _grid;
    if (_heard.isEmpty) return [grid.center];
    final step = math.max(1, _heard.length ~/ 18);
    return [
      for (var i = step ~/ 2; i < _heard.length; i += step)
        _place(grid, _heard[i].month, _heard[i].day),
    ];
  }

  @override
  Path reveal(double f, RewindPage before) {
    final turned = RewindPage.grow(f);
    final Size(:width, :height) = stage.size;
    Path puff(double x, double y, double radius, double turn) =>
        placePath(SoftShape.puff.path, x, y, math.max(radius, 0), turn);
    return Path.combine(
      PathOperation.union,
      puff(
        mix(width + 88, width * .72, f),
        height / 2,
        reach * 1.1 * turned,
        -f,
      ),
      puff(width + 58, height * .1, reach * .62 * turned, f * 2),
    );
  }

  void _paintDays(Canvas canvas, Rect grid, double t, double until) {
    final dot = math.min(grid.width / 31 * .43, grid.height / 12 * .32);
    final paint = Paint();
    for (final (i, day) in _days.indexed) {
      final come = stage.ramp(t, .2 + day.month * .025, .2);
      if (come <= 0) continue;
      final lit = !day.heard || i >= until
          ? 0.0
          : stage.rise((until - i) / 110, stiffness: 160, damping: .45);
      canvas.drawCircle(
        _place(grid, day.month, day.day),
        (day.ahead ? dot * .22 : mix(dot * .38, dot, lit)) * come,
        paint..color = lit > .05 ? _on : _off,
      );
    }
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final grid = _grid;
    final canvas = brush.canvas;
    final until = stage.still ? 367.0 : smooth((t - .5) / 2.6) * 367;
    for (var month = 0; month < 12; month++) {
      final from = _place(grid, month, 1);
      brush.text(
        _initials[month],
        Offset(stage.rtl ? grid.right - 4 : grid.left + 4, from.dy),
        size: 13,
        color: _quiet,
        weight: FontWeight.w700,
        anchor: .5,
        opacity: stage.ramp(t, .2 + month * .025, .2),
      );
    }
    final days = math.min(until.ceil(), _days.length);
    _count = days == 0 ? 0 : _days[days - 1].count;
    if (until < 367) {
      _paintDays(canvas, grid, t, until);
    } else {
      // The artist can keep turning without recording the whole year again.
      final layout = (grid, stage.rtl, stage.mornye, stage.still);
      if (_dotLayout != layout) {
        final recorder = ui.PictureRecorder();
        _paintDays(Canvas(recorder), grid, t, until);
        _dots?.dispose();
        _dots = recorder.endRecording();
        _dotLayout = layout;
      }
      canvas.drawPicture(_dots!);
    }
    final at = _faceAt;
    brush.shaped(
      tale.coverOf(_name),
      tale.shapeOf(_name),
      at,
      _face * stage.rise(t, after: .5, stiffness: 150, damping: .55),
      turn: stage.now * .12,
      empty: _quiet,
    );
    final caption = _captionWords;
    final height = caption.layout(_captionWidth);
    caption.paint(
      canvas,
      Offset(
        stage.rtl ? stage.words.left : at.dx + _face + 18,
        at.dy - height / 2,
      ),
      t,
    );
    paintWords(brush, t);
  }

  @override
  void forgetWords() {
    super.forgetWords();
    _caption?.dispose();
    _caption = null;
  }

  @override
  void dispose() {
    _dots?.dispose();
    super.dispose();
  }
}

/// The week as seven bars that keep time.
class WeekPage extends RewindPage with RewindHeading {
  WeekPage(super.tale);

  late final int _favorite = rewind.favoriteWeekday!;
  late final int _most = rewind.weekdayMilliseconds[_favorite]!;
  late final String _day = DateFormat.EEEE(
    tale.locale,
  ).format(DateTime(2024, 1, _favorite));
  late final _initials = [
    // 1 January 2024 was a Monday.
    for (var day = 1; day <= 7; day++)
      DateFormat('ccccc', tale.locale).format(DateTime(2024, 1, day)),
  ];
  late final _facts = [
    if (rewind.longestStreak > 1)
      (
        l10n.listeningRewindStreakDays(rewind.longestStreak),
        l10n.listeningRewindStreak,
      ),
    if (rewind.peakDay case final day?)
      (
        tale.day(day),
        '${l10n.listeningRewindPeakDay}, '
            '${tale.minutesOf(rewind.peakDayMilliseconds)}',
      ),
  ];
  List<RewindWords>? _factWords;

  @override
  Color get color => const Color(0xFF8EA6FF);
  @override
  Color get onColor => const Color(0xFF13214A);
  Color get _bar =>
      stage.mornye ? const Color(0x33FFFFFF) : const Color(0xFF1F3170);
  Color get _onBar => const Color(0xFFC9D4FF);
  static const _mark = Color(0xFFFFB0A5);
  @override
  List<Color> get edges => const [Color(0xFFFFCB80), _mark];

  @override
  String get spoken => [
    l10n.listeningRewindFavoriteDayTitle(_day),
    for (final (value, label) in _facts) '$label: $value',
  ].join('. ');

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(l10n.listeningRewindFavoriteDayTitle(_day)),
  ];

  List<RewindWords> get _factLines => _factWords ??= [
    for (final (i, (value, label)) in _facts.indexed)
      RewindWords(stage, [
        RewindLine(
          value,
          size: 24,
          weight: FontWeight.w700,
          tracking: -.03,
          after: 1.5 + i * .1,
          least: 17,
          lines: 2,
        ),
        RewindLine(label, size: 15, gap: 1, after: 1.55 + i * .1, lines: 2),
      ], color: ink),
  ];

  double get _factWidth => stage.wide
      ? stage.words.width
      : (stage.words.width - 16) / math.max(1, _facts.length);

  double get _factHeight => _factLines.fold(
    0,
    (height, words) => stage.wide
        ? height + words.layout(_factWidth) + 16
        : math.max(height, words.layout(_factWidth)),
  );

  @override
  Offset get wordsAt {
    final at = super.wordsAt;
    return stage.wide
        ? Offset(at.dx, math.max(stage.top + 8, at.dy - _factHeight / 2))
        : at;
  }

  double get _foot => stage.wide
      ? stage.picture.bottom - 8
      : stage.height - stage.bottom - 22 * stage.k - _factHeight - 22 * stage.k;

  /// The bar of weekday [i] from 0, full height.
  Rect bar(int i) {
    final room = stage.wide ? stage.picture : stage.words;
    final wide = math.min(room.width, 520.0);
    final step = wide / 7;
    final top = stage.wide ? stage.picture.top + 30 : underWords + 34 * stage.k;
    final least = rewind.weekdayMilliseconds.length < 7
        ? 0
        : rewind.weekdayMilliseconds.values.reduce(math.min) * .8;
    final share =
        ((rewind.weekdayMilliseconds[i + 1] ?? 0) - least) /
        math.max(1, _most - least);
    final height = (_foot - top) * mix(.3, 1, share.clamp(0.0, 1.0));
    final place = stage.rtl ? 6 - i : i;
    return Rect.fromLTWH(
      room.center.dx - wide / 2 + place * step + step * .035,
      _foot - height,
      step * .93,
      height,
    );
  }

  @override
  Path reveal(double f, RewindPage before) {
    final Size(:width, :height) = stage.size;
    final path = Path();
    const rows = 7;
    final row = height / rows;
    for (var i = 0; i < rows; i++) {
      final late = ((i * 3) % 7) * .055;
      final reached = (width + 230) * smooth(segment(f, late, late + .66));
      if (reached < 1) continue;
      final box = i.isOdd
          ? Rect.fromLTWH(-90, i * row - .6, reached, row + 1.2)
          : Rect.fromLTWH(
              width + 90 - reached,
              i * row - .6,
              reached,
              row + 1.2,
            );
      path.addRRect(
        RRect.fromRectAndRadius(
          box,
          Radius.circular(math.min(reached, row) / 2),
        ),
      );
    }
    return path;
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    // The favourite comes last.
    final order = [
      for (var i = 0; i < 7; i++)
        if (i != _favorite - 1) i,
      _favorite - 1,
    ];
    for (final (n, i) in order.indexed) {
      final box = bar(i);
      final first = i == _favorite - 1;
      final come = stage.rise(
        t,
        after: .28 + n * .09 + (first ? .35 : 0),
        stiffness: 120,
        damping: .5,
      );
      if (come <= 0) continue;
      final beat = stage.still
          ? 0.0
          : math.exp(-(((stage.now + i * .16) % .62) / .62) * 5) *
                (first ? .07 : .045) *
                (t - 1.4).clamp(0.0, 1.0);
      final height = math.max(box.width, box.height * come * (1 + beat));
      brush
        ..box(
          Rect.fromLTRB(box.left, _foot - height, box.right, _foot),
          box.width / 2,
          first ? _mark : _bar,
        )
        ..text(
          _initials[i],
          Offset(box.center.dx, _foot - box.width / 2),
          size: 17,
          color: first ? onColor : _onBar,
          weight: FontWeight.w700,
          anchor: .5,
          opacity: come.clamp(0.0, 1.0),
        );
    }
    paintWords(brush, t);
    final column = stage.words;
    var x = 0.0;
    var y = stage.wide ? underWords + 26 : _foot + 22 * stage.k;
    for (final words in _factLines) {
      final height = words.layout(_factWidth);
      words.paint(
        brush.canvas,
        Offset(stage.rtl ? column.right - x - _factWidth : column.left + x, y),
        t,
      );
      if (stage.wide) {
        y += height + 16;
      } else {
        x += _factWidth + 16;
      }
    }
  }

  @override
  void forgetWords() {
    super.forgetWords();
    for (final words in _factWords ?? const <RewindWords>[]) {
      words.dispose();
    }
    _factWords = null;
  }
}
