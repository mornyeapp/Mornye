import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/settings/profile/profile_ring.dart';

/// Where everything on the profile stands, worked out from the size of its
/// page alone.
///
/// One column scrolls under the bar, or on a wide page the ring stays at the
/// start and what follows it scrolls beside.
class ProfilePlan {
  ProfilePlan._({
    required this.size,
    required this.beside,
    required this.rtl,
    required this.bar,
    required this.middle,
    required this.sum,
    required this.width,
    required this.nameSize,
    required this.textScale,
    required this.partsLeft,
    required this.partsMargin,
    required this.dense,
    required this.noteLines,
  });

  factory ProfilePlan(
    Size size, {
    required EdgeInsets padding,
    required double textScale,
    int noteLines = 1,
    bool computer = false,
    bool rtl = false,
    bool tells = true,
  }) {
    final beside = size.width >= 860 && size.height >= 520;
    final dense = beside && size.height - padding.bottom < 660;
    final words =
        ((dense ? _denseWords : _words) + (noteLines - 1) * _noteLine) *
            textScale +
        _betweenWords +
        (tells ? (dense ? 62 : 72) : 0);
    if (!beside) {
      final bar = padding.top + 32;
      final sum = math
          .min(size.width / 2 - 48, size.height * .178)
          .clamp(104.0, 206.0);
      final margin = size.width < 600 ? 16.0 : 32.0;
      return ProfilePlan._(
        size: size,
        beside: false,
        rtl: rtl,
        bar: bar,
        middle: Offset(size.width / 2, bar + sum + 47),
        sum: sum,
        width: math.min(size.width - margin * 2, 520),
        nameSize: size.width < 600 ? 34 : 38,
        textScale: textScale,
        partsLeft: margin,
        partsMargin: margin,
        dense: false,
        noteLines: noteLines,
      );
    }
    final bar = padding.top + (computer ? 36 : 38);
    final width = (size.width * .36).clamp(330.0, 460.0);
    final top = bar + 28;
    final room = size.height - padding.bottom - top;
    // The names of the hours stand outside the ring.
    final sum = math
        .min((room - words - 44) / 2, width / 2 - 12)
        .clamp(92.0, 202.0);
    final free = math.max(0.0, room - words - sum * 2);
    // On a very wide page both columns stay together in the middle.
    final margin = 28.0 + math.max(0.0, (size.width - _widest) / 2);
    final x = margin + width / 2;
    return ProfilePlan._(
      size: size,
      beside: true,
      rtl: rtl,
      bar: bar,
      middle: Offset(
        rtl ? size.width - x : x,
        top + math.max(28, free * .46) + sum,
      ),
      sum: sum,
      width: width,
      nameSize: dense ? 30 : 38,
      textScale: textScale,
      partsLeft: margin + width + (dense ? 26 : 40),
      partsMargin: margin,
      dense: dense,
      noteLines: noteLines,
    );
  }

  static const double _noteLine = 21;
  static const double _widest = 1640;
  static const double _words = 46 + 28 + _noteLine;
  static const double _denseWords = 38 + 28 + _noteLine;
  static const double _betweenWords = 26 + 7 + 1;

  final Size size;
  final bool beside;
  final bool rtl;

  /// The middle of the bar, from the top.
  final double bar;

  /// Where the photo is at rest.
  final Offset middle;

  /// From the middle of the photo to the end of the longest bead.
  final double sum;

  /// The widest the words under the ring run.
  final double width;
  final double nameSize;
  final double textScale;

  /// Where the parts begin, from the start of the page.
  final double partsLeft;
  final double partsMargin;

  /// Whether a low window has the words closer together.
  final bool dense;

  /// How many lines the longest note under a headline takes.
  final int noteLines;

  double get photo => sum * .565;
  RingSize get ring => (inner: sum * .677, reach: sum * .323);

  double get nameTop => middle.dy + sum + (dense ? 22 : 26);
  double get nameHeight => (dense ? 38 : 46) * textScale;
  double get titleTop => nameTop + nameHeight + 7;
  double get titleHeight => 28 * textScale;
  double get noteTop => titleTop + titleHeight + 1;
  double get noteHeight => _noteLine * noteLines * textScale;
  double get facesTop => noteTop + noteHeight + (dense ? 14 : 20);
  double get facesHeight => dense ? 42 : 46;

  /// Where the head ends, with the faces or without.
  double end({required bool tells}) =>
      tells ? facesTop + facesHeight : noteTop + noteHeight;

  /// Where the parts beside the ring begin.
  double get partsTop => bar + 28;

  /// The middle of the photo in the bar.
  Offset get small => Offset(_fromStart(_backSlot + 6 + smallPhoto), bar);
  static const double smallPhoto = 19;

  /// The room of the back button in the bar.
  static const double _backSlot = 64;

  /// Where the name in the bar begins.
  static const double smallName = _backSlot + 6 + smallPhoto * 2 + 11;

  double _fromStart(double x) => rtl ? size.width - x : x;

  /// How far the page is on its way under the bar once it moved by [scroll].
  double docked(double scroll) =>
      beside ? 0 : (scroll / (middle.dy - bar + 40)).clamp(0.0, 1.0);

  /// The photo and the ring at [scroll], [edited] of the way into editing:
  /// they go more slowly than the page and end in the bar.
  ({Offset at, double radius, double dock}) portrait(
    double scroll,
    double edited,
  ) {
    final dock = docked(math.max(0, scroll));
    final along = smooth(dock);
    final pulled = beside ? 0.0 : math.min(0.0, scroll) * -.35;
    final moved = beside ? 0.0 : math.max(0.0, scroll) * .6;
    return (
      at: Offset.lerp(middle.translate(0, pulled - moved), small, along)!,
      radius: mix(photo * (1 + .06 * edited), smallPhoto, along),
      dock: dock,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ProfilePlan &&
      other.size == size &&
      other.beside == beside &&
      other.rtl == rtl &&
      other.bar == bar &&
      other.middle == middle &&
      other.sum == sum &&
      other.width == width &&
      other.noteLines == noteLines &&
      other.textScale == textScale;

  @override
  int get hashCode => Object.hash(
    size,
    beside,
    rtl,
    bar,
    middle,
    sum,
    width,
    noteLines,
    textScale,
  );
}
