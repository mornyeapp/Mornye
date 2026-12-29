import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';

/// Work on many songs: each cover passes through the middle once and leaves
/// it with a tick.
class SongsPicture extends SheetPicture {
  const SongsPicture({required this.current, required this.total});

  /// The song in hand, from 0.
  final int current;
  final int total;

  // Without the one that is mostly as the ground it would lie on.
  static const _colours = [6, 0, 5, 3, 1, 4];

  static int _coverOf(int song) =>
      _colours[song % _colours.length] + 7 * (song ~/ _colours.length % 5);

  @override
  void paint(SheetPen pen, Rect room) {
    final done = pen.moment == SheetMoment.done;
    final fans = pen.spring('fans', done ? 1 : 0, stiffness: 130, damping: .66);
    final fan = clamped(fans);
    final songs = math.max(1, total);
    final at = pen.spring(
      'song',
      (done ? songs - 1 : current.clamp(0, songs - 1)).toDouble(),
      stiffness: 120,
      damping: .92,
    );
    final scale = math.min(1.25, room.height / 216);
    final cx = room.center.dx;
    final cy = room.top + room.height * (pen.phone ? .54 : .48);
    final side = pen.isRtl ? -1 : 1;
    final shown = pen.arrival(.12, 190, .62);
    // Where the last three stand once all are done.
    final middle = (math.min(3, songs) - 1) / 2;

    final near = at.round();
    final covers = [
      for (var i = near - 5; i <= near + 5; i++)
        if (i >= 0 && i < songs) (song: i, away: i - at),
    ]..sort((a, b) => b.away.abs().compareTo(a.away.abs()));
    for (final (:song, :away) in covers) {
      final front = clamped(1 - away.abs());
      final eased = smooth(front);
      final passing = (away * 56 + clamped(away, -1) * 38) * scale;
      final x = cx + mix(passing, (away + middle) * 40 * scale, fan) * side;
      final half =
          mix(mix(23, 60, eased), 44, fan) * scale * math.max(0.0, shown);
      pen.faded(away.abs() < 2.5 ? 1 : 1 - fan, () {
        pen.placed(
          x,
          cy,
          () => pen.cover(
            _coverOf(song),
            0,
            0,
            half,
            corner: mix(12, 22, front) * scale,
            round: eased * (1 - fan),
            turn: pen.now * .25,
          ),
          turn: (away + middle) * .1 * fan * side,
        );
        if (away >= -.5 || fan >= .5) return;
        final markX = x + half * .82 * side;
        final markY = cy + half * .82;
        pen.faded(clamped((-away - .5) * 2) * (1 - fan * 2), () {
          pen
            ..dot(markX, markY, 9.5 * scale, pen.ground)
            ..dot(markX, markY, 7.6 * scale, pen.accent)
            ..tick(markX, markY, 10.5 * scale, 1, pen.onAccent, width: 4);
        });
      });
    }

    if (fans <= .02) return;
    final grown = clamped(fans, 0, 1.2);
    final x = cx + 78 * scale * side;
    final y = cy + 40 * scale;
    final turn = pen.now * .1;
    pen
      ..shape(SoftShape.cookie9, x, y, 31 * scale * grown, pen.ground, turn)
      ..shape(SoftShape.cookie9, x, y, 26 * scale * grown, pen.accent, turn)
      ..tick(x, y, 32 * scale, clamped((pen.since - .35) / .3), pen.onAccent);
  }
}
