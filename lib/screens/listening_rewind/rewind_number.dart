import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/listening_rewind/rewind_covers.dart';
import 'package:mornye/screens/listening_rewind/rewind_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/services/listening_rewind.dart';

/// What tells one Rewind from another everywhere it shows: its colour and
/// its number.
enum RewindLook {
  year(Color(0xFFFF6A3D), Color(0xFF2A0C04)),
  weeks(Color(0xFF8EA6FF), Color(0xFF13214A)),
  quarter(Color(0xFFFFCB2F), Color(0xFF2B2205)),
  halfYear(Color(0xFFFFB4CB), Color(0xFF4A0F2B));

  const RewindLook(this.color, this.ink);

  factory RewindLook.of(ListeningRewindPeriod period) => switch (period) {
    ListeningRewindPeriod.weeks => weeks,
    ListeningRewindPeriod.quarter => quarter,
    ListeningRewindPeriod.halfYear => halfYear,
    ListeningRewindPeriod.year => year,
  };

  final Color color;
  final Color ink;

  /// Mornye's page and card under a cover's soft colours.
  static const dark = Color(0xFF1C1C1E);

  static String digitsOf(ListeningRewindPeriod period, DateTime now) =>
      switch (period) {
        ListeningRewindPeriod.weeks => '4',
        ListeningRewindPeriod.quarter => '3',
        ListeningRewindPeriod.halfYear => '6',
        ListeningRewindPeriod.year => '${now.year}',
      };
}

/// The number of a Rewind. Each digit is a window onto covers that roll by
/// behind it. The card hands its number to the story it opens.
class RewindNumber {
  RewindNumber(String digits, List<String> covers, {bool staticCard = false})
    : digits = [
        for (var i = 0; i < digits.length; i++)
          RewindDigit(digits[i], [
            if (covers.isEmpty)
              null
            else
              for (var j = 0; j < math.max(1, 6 ~/ digits.length + 1); j++)
                covers[(i + j * digits.length) % covers.length],
            // A shared number can borrow any ready picture of the period,
            // even if every picture assigned to its digit has disappeared.
            if (staticCard) ...covers,
          ]),
      ];

  final List<RewindDigit> digits;

  bool get isResting => digits.every((digit) => digit.isResting);

  void step(double seconds) {
    for (final digit in digits) {
      digit.step(seconds);
    }
  }
}

class RewindDigit {
  RewindDigit(this.glyph, List<String?> covers)
    : covers = covers.toSet().toList();

  final String glyph;
  final List<String?> covers;
  final _roll = StageSpring(0, stiffness: 90, damping: .74);
  final _grow = StageSpring(1, stiffness: 300, damping: .6);

  bool get isResting => _roll.isResting && _grow.isResting;

  /// How much larger it is while a pointer is near.
  double get growth => _grow.value;
  set growth(double value) => _grow.target = value;

  // Keep the story's opening picture and preload order stable if a picture
  // is still missing when the digit turns.
  late final _faces = covers.toList(growable: false);

  int _coverWidth(double size) =>
      size > 240 ? RewindCovers.digit : RewindCovers.small;

  bool canRoll(RewindCovers pictures) =>
      pictures.nextReady(_faces, _roll.target.round(), RewindCovers.digit) !=
      null;

  /// Advance by one face even if the next available cover is further away.
  /// Skipped faces stay in the cycle in case they finish loading later.
  bool rollIfReady(RewindCovers pictures, {double? cardSize}) {
    final from = _roll.target.round();
    final ready = pictures.nextReady(
      _faces,
      from,
      cardSize == null ? RewindCovers.digit : _coverWidth(cardSize),
      prepare: cardSize != null,
    );
    if (ready == null) return false;
    final next = (from + 1) % _faces.length;
    if (ready != next) {
      final pending = _faces[next];
      _faces[next] = _faces[ready];
      _faces[ready] = pending;
    }
    _roll.target = from + 1.0;
    return true;
  }

  void step(double seconds) {
    _roll.step(seconds);
    _grow.step(seconds);
  }

  /// Paints the digit [size] large, the middle of its height at [at], on
  /// [page].
  void paint(
    RewindBrush brush,
    Offset at,
    double size, {
    double turn = 0,
    required Color page,
    required Color empty,
  }) {
    if (size < 1) return;
    const drawn = 200.0;
    final canvas = brush.canvas;
    final text = brush.stage.text(
      glyph,
      size: drawn,
      color: const Color(0xFF000000),
      weight: FontWeight.w900,
      tracking: 0,
    );
    final box = Rect.fromCenter(
      center: Offset.zero,
      width: drawn,
      height: drawn,
    );
    canvas
      ..save()
      ..translate(at.dx, at.dy);
    if (turn != 0) canvas.rotate(turn);
    canvas
      ..scale(size / drawn)
      // The digit is drawn first and then keeps only its own covers.
      ..saveLayer(box, Paint());
    text.paint(
      canvas,
      Offset(
        -text.width / 2,
        drawn * .345 -
            text.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
    const side = drawn * .93;
    final width = _coverWidth(size);
    final first = _roll.value.floor();
    for (var i = first - 1; i <= first + 1; i++) {
      final top = (i - _roll.value) * side - side / 2;
      final slot = i % _faces.length;
      var cover = _faces[slot];
      if (top >= side / 2 || top <= -side * 1.5) {
        // The next one is ready before it rolls in.
        brush.stage.covers.of(cover, i > first ? width : RewindCovers.small);
        continue;
      }
      // A static card cannot roll past a broken first picture.
      final pictures = brush.stage.covers;
      if (brush.stage.still && pictures.of(cover, width) == null) {
        final ready = pictures.nextReady(_faces, slot, width, prepare: true);
        if (ready != null) cover = _faces[ready];
      }
      final box = Rect.fromLTWH(-side / 2, top, side, side + .6);
      brush.cover(
        cover,
        box,
        empty: empty,
        blend: BlendMode.srcATop,
        width: width,
      );
      // A digit must not melt into its page: Mornye's dark one swallows the
      // dark parts of a cover, Material's the ones in its own colour.
      final tint = brush.stage.mornye
          ? const Color(0x24FFFFFF)
          : brush.stage.covers.looksLike(cover, page)
          ? empty.withValues(alpha: .62)
          : null;
      if (tint != null) {
        canvas.drawRect(
          box,
          Paint()
            ..blendMode = BlendMode.srcATop
            ..color = tint,
        );
      }
    }
    canvas
      ..restore()
      ..restore();
  }
}
