import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:mornye/screens/listening_rewind/calendar_pages.dart';
import 'package:mornye/screens/listening_rewind/rewind_page.dart';
import 'package:mornye/services/listening_rewind.dart';

typedef _Tile = ({
  Rect box,
  Offset from,
  Color color,
  Color ink,
  void Function(RewindBrush brush, Size size, Color ink) draw,
});

/// The numbers of the whole story come back together, over the buttons that
/// play, keep and share it.
class ClosingPage extends RewindPage with RewindHeading {
  ClosingPage(super.tale);

  /// The room the buttons take, in stage units. The story sets it.
  double actions = 72;

  static const _gap = 8.0;
  static const _factColors = [
    (Color(0xFF0B6FD0), Color(0xFFEAF4FF)),
    (Color(0xFF8EA6FF), Color(0xFF13214A)),
    (Color(0xFF1D4A38), Color(0xFFE6F4EB)),
  ];

  @override
  Color get color => const Color(0xFFFBF1DC);
  @override
  Color get onColor => const Color(0xFF2A1F12);
  Color get _quiet =>
      stage.mornye ? const Color(0xB3FFFFFF) : const Color(0xFF6B5A41);
  @override
  List<Color> get edges => const [Color(0xFFFFB0A5), Color(0xFFFF6A3D)];
  @override
  double get seconds => double.infinity;
  @override
  double get told => 4;
  @override
  List<ListeningTrack> get music => [
    for (final song in rewind.summary.tracks.take(1)) song.track,
  ];

  @override
  String get spoken => [
    _headline,
    '$_minuteCount $_unit',
    if (rewind.topArtists.firstOrNull case final artist?)
      '${l10n.listeningRewindTopArtistTitle}: ${artist.key}',
    if (rewind.summary.tracks.firstOrNull case final song?)
      '${l10n.listeningRewindTopTrackTitle}: ${song.track.title}',
    for (final (value, label) in _facts) '$label: $value',
    for (final (value, label) in _totals) '$label: $value',
  ].join('. ');

  String get _headline => tale.period == ListeningRewindPeriod.year
      ? l10n.listeningRewindYearOutroTitle('${rewind.range.start.year}')
      : l10n.listeningRewindOutroTitle;

  @override
  List<RewindLine> get lines => [RewindLine.headline(_headline, size: 48)];

  late final _facts = [
    if (tale.period == ListeningRewindPeriod.year &&
        rewind.biggestMonth != null)
      (
        DateFormat(
          'LLLL',
          tale.locale,
        ).format(DateTime(2026, rewind.biggestMonth!)),
        l10n.listeningRewindBiggestMonthLabel,
      )
    else if (rewind.peakDay case final day?)
      (tale.day(day), l10n.listeningRewindPeakDay),
    if (rewind.longestStreak > 1)
      (
        l10n.listeningStatsDays(rewind.longestStreak),
        l10n.listeningRewindStreak,
      ),
    (tale.number(rewind.activeDays), l10n.listeningRewindDaysLabel),
  ];

  late final _totals = [
    (tale.number(rewind.summary.tracks.length), l10n.listeningRewindSongsLabel),
    (tale.number(rewind.topArtists.length), l10n.listeningRewindArtistsLabel),
    (tale.number(rewind.topAlbums.length), l10n.listeningRewindAlbumsLabel),
  ];
  late final _minuteCount = tale.number(rewind.minutes);
  late final _unit = l10n.listeningRewindMinutesUnit(rewind.minutes);
  (Rect, bool, CoverHue, CoverHue)? _tileLayout;
  late List<_Tile> _placed;

  /// Where the buttons stand.
  Rect get actionsAt {
    layoutWords();
    final column = stage.words;
    final top = stage.wide
        ? underWords + 78
        : stage.height - stage.bottom - 10 - actions;
    return Rect.fromLTWH(column.left, top, column.width, actions);
  }

  @override
  Offset get wordsAt {
    final column = stage.words;
    if (!stage.wide) return super.wordsAt;
    // The totals and the buttons follow the headline.
    final height = wordsHeight + 78 + actions;
    return Offset(
      column.left,
      math.max(column.top + 8, column.center.dy - height / 2 - 8),
    );
  }

  List<_Tile> get _tiles {
    final Rect room;
    if (stage.wide) {
      final picture = stage.picture;
      final height = math.min(picture.height - 12, picture.width * 1.02);
      room = Rect.fromCenter(
        center: picture.center,
        width: math.min(picture.width, 640),
        height: height,
      );
    } else {
      final column = stage.words.inflate(6);
      final top = underWords + 20 * stage.k;
      final foot = actionsAt.top - 22 - (_showsTotals ? 58 : 0);
      room = Rect.fromLTRB(
        column.left,
        top,
        column.right,
        math.min(foot, top + column.width * 1.42),
      );
    }
    final artist = rewind.topArtists.firstOrNull;
    final song = rewind.summary.tracks.firstOrNull?.track;
    final wine = tale.hue(tale.coverOf(artist?.key), const Color(0xFFB03060));
    final violet = tale.hue(song?.artwork, const Color(0xFF6B52D6));
    final layout = (room, stage.rtl, wine, violet);
    if (_tileLayout == layout) return _placed;
    _tileLayout = layout;
    final rows = room.height - _gap * 2;
    final first = rows * .265;
    final second = rows * .49;
    final third = rows - first - second;
    final half = (room.width - _gap) / 2;
    final y = room.top + first + _gap;
    final facts = _facts.length;
    final each = (room.width - _gap * (facts - 1)) / facts;
    Rect side(double x, double y, double width, double height) => Rect.fromLTWH(
      stage.rtl ? room.right - x - width : room.left + x,
      y,
      width,
      height,
    );
    return _placed = [
      (
        box: Rect.fromLTWH(room.left, room.top, room.width, first),
        from: const Offset(-430, 70),
        color: const Color(0xFFFFCB2F),
        ink: const Color(0xFF2B2205),
        draw: _minutes,
      ),
      if (artist != null)
        (
          box: side(0, y, song == null ? room.width : half, second),
          from: const Offset(-300, 160),
          color: wine.at(22, chroma: 46),
          ink: wine.at(94, chroma: 12),
          draw: (brush, size, ink) => _artist(brush, size, ink, artist.key),
        ),
      if (song != null)
        (
          box: artist == null
              ? side(0, y, room.width, second)
              : side(half + _gap, y, half, second),
          from: const Offset(300, 120),
          color: violet.at(43, chroma: 58),
          ink: violet.at(96, chroma: 8),
          draw: (brush, size, ink) => _song(brush, size, ink, violet),
        ),
      for (final (i, (value, label)) in _facts.indexed)
        (
          box: side(i * (each + _gap), y + second + _gap, each, third),
          from: Offset((i - (facts - 1) / 2) * 200, 360),
          color: _factColors[i].$1,
          ink: _factColors[i].$2,
          draw: (brush, size, ink) => _fact(brush, size, ink, value, label),
        ),
    ];
  }

  bool get _showsTotals => stage.wide || stage.height > 760;

  void _minutes(RewindBrush brush, Size size, Color ink) {
    final small = math.min(22.0, size.height * .24);
    final word = brush.stage.text(
      _unit,
      size: small,
      color: ink,
      weight: FontWeight.w700,
      tracking: -.02,
      maxWidth: size.width * .42,
    );
    final room = size.width - word.width - 58;
    final large = stage.fit(
      _minuteCount,
      size: math.min(84, size.height * .66),
      least: 26,
      width: room,
      weight: FontWeight.w900,
      tracking: -.05,
    );
    final start = _start(size, 20);
    brush.text(
      _minuteCount,
      Offset(start, large * .345),
      size: large,
      color: ink,
      weight: FontWeight.w900,
      tracking: -.05,
      onBaseline: true,
    );
    brush.text(
      _unit,
      Offset(-start, large * .345),
      size: small,
      color: ink,
      weight: FontWeight.w700,
      tracking: -.02,
      anchor: 1,
      maxWidth: size.width * .42,
      onBaseline: true,
    );
  }

  double _start(Size size, double inset) =>
      (stage.rtl ? 1 : -1) * (size.width / 2 - inset);

  void _caption(
    RewindBrush brush,
    Size size,
    Color ink,
    String value,
    String label,
  ) {
    final room = size.width - 34;
    brush
      ..text(
        value,
        Offset(_start(size, 18), size.height / 2 - 38),
        size: 22,
        least: 15,
        maxWidth: room,
        color: ink,
        weight: FontWeight.w700,
        tracking: -.03,
        onBaseline: true,
      )
      ..text(
        label,
        Offset(_start(size, 18), size.height / 2 - 17),
        size: 14,
        least: 11,
        maxWidth: room,
        color: ink.withValues(alpha: .8),
        weight: FontWeight.w500,
        onBaseline: true,
      );
  }

  void _artist(RewindBrush brush, Size size, Color ink, String name) {
    final radius = math.min(size.height * .36, size.width * .42);
    brush.shaped(
      tale.coverOf(name),
      tale.shapeOf(name),
      Offset(0, -size.height / 2 + radius * .96 + 8),
      radius,
      turn: stage.now * .2,
      empty: ink.withValues(alpha: .3),
    );
    _caption(brush, size, ink, name, l10n.listeningRewindTopArtistTitle);
  }

  void _song(RewindBrush brush, Size size, Color ink, CoverHue hue) {
    final song = rewind.summary.tracks.first.track;
    final radius = math.min(size.height * .29, size.width * .33);
    final at = Offset(0, -size.height / 2 + radius + 20);
    final canvas = brush.canvas;
    final foot = size.height / 2 - 64;
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(-size.width / 2, -size.height / 2, size.width / 2, foot),
      );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final ring = stage.mornye
        ? const Color(0x4DFFFFFF)
        : hue.at(72, chroma: 46);
    final accent = stage.mornye ? ring : hue.at(74, chroma: 62, turn: 74);
    for (var j = 0; j < 18; j++) {
      canvas.drawCircle(
        at,
        radius + 6 + j * 6.5,
        line..color = j % 5 == 4 ? accent : ring,
      );
    }
    canvas.restore();
    brush.square(
      song.artwork,
      at,
      radius * 2,
      empty: ink.withValues(alpha: .4),
      corner: radius,
      lean: stage.now * .2,
    );
    _caption(brush, size, ink, song.title, l10n.listeningRewindTopTrackTitle);
  }

  void _fact(
    RewindBrush brush,
    Size size,
    Color ink,
    String value,
    String label,
  ) {
    final room = size.width - 26;
    brush.text(
      value,
      Offset(_start(size, 14), -10),
      size: math.min(26, size.height * .3),
      least: 14,
      maxWidth: room,
      color: ink,
      weight: FontWeight.w800,
      tracking: -.035,
    );
    final caption = stage.text(
      label,
      size: 13,
      color: ink,
      weight: FontWeight.w600,
      height: 1.1,
      maxWidth: room,
      maxLines: 2,
    );
    caption.paint(
      brush.canvas,
      Offset(
        stage.rtl ? size.width / 2 - 14 - caption.width : 14 - size.width / 2,
        math.min(8, size.height / 2 - 10 - caption.height),
      ),
    );
  }

  /// The bars of the week grow until they stand side by side.
  @override
  Path reveal(double f, RewindPage before) {
    final Size(:width, :height) = stage.size;
    final path = Path();
    final wide = width / 7;
    for (var i = 0; i < 7; i++) {
      final bar = before is WeekPage
          ? before.bar(i)
          : Rect.fromLTWH(
              i * wide + wide * .14,
              height,
              wide * .72,
              height * .1,
            );
      final late = (i - 4).abs() * .05;
      final up = smooth(segment(f, late, late + .7));
      if (f <= .001 || up <= 0) continue;
      final across = mix(bar.width, width / 4, smooth(up * 1.6 - .5));
      final place = stage.rtl && before is WeekPage ? 6 - i : i;
      final middle = mix(bar.center.dx, (place + .5) * wide, up);
      path.addRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(
            middle - across / 2,
            mix(bar.bottom, -90, up),
            middle + across / 2,
            mix(bar.bottom, height + 60, smooth(up * 3)),
          ),
          topLeft: Radius.circular(across / 2),
          topRight: Radius.circular(across / 2),
          bottomLeft: Radius.circular(across / 2 * (1 - up)),
          bottomRight: Radius.circular(across / 2 * (1 - up)),
        ),
      );
    }
    return path;
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final canvas = brush.canvas;
    final tiles = _tiles;
    for (final (i, tile) in tiles.indexed) {
      final come = stage.rise(
        t,
        after: .26 + i * .13,
        stiffness: 100,
        damping: .74,
      );
      if (come <= 0) continue;
      final box = tile.box;
      final from = Offset(tile.from.dx * (stage.rtl ? -1 : 1), tile.from.dy);
      canvas
        ..save()
        ..translate(
          box.center.dx + from.dx * (1 - come),
          box.center.dy + from.dy * (1 - come),
        )
        ..rotate((1 - come) * (i.isOdd ? .3 : -.3))
        ..scale(mix(1.5, 1, come));
      final shape = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: box.width,
          height: box.height,
        ),
        Radius.circular(stage.mornye ? 20 : 28),
      );
      canvas
        ..clipRRect(shape)
        ..drawRRect(
          shape,
          Paint()..color = stage.mornye ? const Color(0x29FFFFFF) : tile.color,
        );
      tile.draw(
        brush,
        box.size,
        stage.mornye ? const Color(0xFFFFFFFF) : tile.ink,
      );
      canvas.restore();
    }
    if (_showsTotals) {
      final shown = stage.ramp(t, 1.5, .4);
      final column = stage.words;
      final top = stage.wide ? underWords + 18 : actionsAt.top - 22 - 42;
      final step = math.min(column.width / 3, 130.0);
      final from = stage.wide ? 0.0 : (column.width - step * 3) / 2 + step / 2;
      for (final (i, (value, label)) in _totals.indexed) {
        final x = from + i * step;
        final at = stage.rtl ? column.right - x : column.left + x;
        final anchor = stage.wide ? 0.0 : .5;
        brush
          ..text(
            value,
            Offset(at, top + 10),
            size: 20,
            color: ink,
            weight: FontWeight.w800,
            tracking: -.03,
            anchor: anchor,
            opacity: shown,
          )
          ..text(
            label,
            Offset(at, top + 32),
            size: 13.5,
            least: 11,
            maxWidth: step - 8,
            color: _quiet,
            weight: FontWeight.w500,
            anchor: anchor,
            opacity: shown,
          );
      }
    }
    paintWords(brush, t);
  }
}
