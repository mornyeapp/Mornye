import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// Moves the pill of a floating navigation bar between its places: the edge
/// it runs towards springs ahead of the other one. The bar tells it where
/// the pill rests ([rest]) and lays out by [pill] and [weights].
class NavigationPillMotion {
  NavigationPillMotion(
    TickerProvider vsync, {
    required int count,
    required int selected,
  }) : _from = _oneHot(count, selected) {
    _controller = AnimationController(
      vsync: SteadyStartTicks(vsync, smoothGaps: true),
      value: 1,
    )..addListener(_followLead);
  }

  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  static List<double> _oneHot(int count, int selected) => [
    for (var i = 0; i < count; i++) i == selected ? 1.0 : 0.0,
  ];

  late final AnimationController _controller;

  // The leading edge drives the places and their labels. Evaluate its
  // spring once per tick, and let the trailing edge finish on its own.
  final _leadProgress = ValueNotifier(1.0);
  late final _weight = Animation<double>.fromValueListenable(_leadProgress);
  Curve _leadCurve = Curves.linear;
  Curve _trailCurve = Curves.linear;

  /// The selection weights the move started from, one per place.
  List<double> _from;

  /// The pill's edges the move started from.
  (double, double)? _fromPill;

  /// The settled pill's edges, along the bar.
  (double, double)? rest;

  /// Ticks while the pill moves.
  Animation<double> get motion => _controller;

  double get _lead => _leadProgress.value;
  double get _trail => _trailCurve.transform(_controller.value);

  void _followLead() {
    _leadProgress.value = _leadCurve.transform(_controller.value);
  }

  /// The pill's edges now.
  (double, double)? get pill {
    final to = rest;
    final from = _fromPill;
    if (to == null || from == null) return to;
    // A second tap may choose an earlier tab that is still ahead of us.
    // Compare the visible and destination centres along the bar.
    final forward = to.$1 + to.$2 > from.$1 + from.$2;
    return (
      lerpDouble(from.$1, to.$1, forward ? _trail : _lead)!,
      lerpDouble(from.$2, to.$2, forward ? _lead : _trail)!,
    );
  }

  /// Ends a move where it was going.
  void settle() {
    if (_controller.isAnimating) _controller.value = 1;
  }

  /// Rests on [selected] of [count] places at once.
  void reset({required int count, required int selected}) {
    _controller.value = 1;
    _from = _oneHot(count, selected);
    _fromPill = null;
  }

  /// Sends the pill from [previous] to [selected], from where it is now.
  void move(
    BuildContext context, {
    required int previous,
    required int selected,
  }) {
    _from = [
      for (final (i, from) in _from.indexed)
        lerpDouble(from, i == previous ? 1 : 0, _lead)!,
    ];
    _fromPill = pill;
    final lead = AppMotion.surface(context);
    final trail = AppMotion.spatial(context, _still);
    final total = lead.duration > trail.duration
        ? lead.duration
        : trail.duration;
    if (total == Duration.zero) {
      _controller.value = 1;
      return;
    }
    double part(Duration duration) =>
        duration.inMicroseconds / total.inMicroseconds;
    _leadCurve = Interval(0, part(lead.duration), curve: lead.curve);
    _trailCurve = Interval(0, part(trail.duration), curve: trail.curve);
    _controller
      ..duration = total
      ..forward(from: 0);
  }

  /// How far the pill has reached each place, 0 to 1. Only places gaining or
  /// losing it move; a quick return may have more than two in flight.
  List<Animation<double>> weights(int selected) => [
    for (final (i, from) in _from.indexed)
      if (from == 0 && i != selected)
        kAlwaysDismissedAnimation
      else if (!_controller.isAnimating)
        i == selected ? kAlwaysCompleteAnimation : kAlwaysDismissedAnimation
      else
        _weight.drive(Tween<double>(begin: from, end: i == selected ? 1 : 0)),
  ];

  void dispose() {
    _controller.dispose();
    _leadProgress.dispose();
  }
}

/// Opens a bar out of its pill to its whole shape, once [opening] runs.
class NavigationBarOpening extends CustomClipper<RRect> {
  NavigationBarOpening({
    required this.opening,
    required this.radius,
    required this.pill,
    required this.bar,
    Listenable? moves,
  }) : super(reclip: Listenable.merge([opening, ?moves]));

  final Animation<double> opening;
  final double radius;

  /// The bar around its pill alone, and all of it, in the clipped box.
  final Rect Function(Size size) pill;
  final Rect Function(Size size) bar;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
    Rect.lerp(pill(size), bar(size), opening.value.clamp(0.0, 1.0))!,
    Radius.circular(radius),
  );

  @override
  bool shouldReclip(NavigationBarOpening oldClipper) => true;
}

/// How wide a bar's [label] is on one line.
double navigationLabelWidth(
  String label, {
  required TextStyle style,
  required TextScaler scaler,
  required TextDirection direction,
}) {
  final painter = TextPainter(
    text: TextSpan(text: label, style: style),
    textDirection: direction,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}
