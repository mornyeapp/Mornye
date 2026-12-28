import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// Swaps a Mornye glyph for another when the key of [child] changes: the old
/// one shrinks away and the new one grows in with a bounce, as play turning
/// to pause or a star filling. A child under [loadingKey] fades instead, and
/// so does every child under reduced motion.
class MornyeGlyphReplace extends StatelessWidget {
  const MornyeGlyphReplace({super.key, required this.child});

  static const loadingKey = ValueKey('mornye-glyph-loading');

  final Widget child;

  /// The old glyph shrinks away in 100 ms.
  static const _out = Duration(milliseconds: 100);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      final fade = MornyeMotion.effects;
      return AnimatedSwitcher(
        duration: fade.duration,
        switchInCurve: fade.curve,
        switchOutCurve: fade.leaving,
        child: child,
      );
    }
    final motion = MornyeMotion.replace;
    return AnimatedSwitcher(
      duration: motion.duration,
      reverseDuration: MotionPace.duration(_out),
      transitionBuilder: _transition,
      child: child,
    );
  }

  static Widget _transition(Widget child, Animation<double> animation) {
    final curve = MornyeMotion.replace.curve;
    final grows = child.key != loadingKey;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final leaving = animation.status == AnimationStatus.reverse;
        final shown = leaving
            ? animation.value
            : curve.transform(animation.value);
        return Opacity(
          opacity: shown.clamp(0.0, 1.0),
          child: Transform.scale(scale: grows ? shown : 1, child: child),
        );
      },
    );
  }
}

/// A play or pause glyph with the [spinner] of a song that takes a while.
/// One that starts at once would only blink it between the two glyphs.
class MornyeTransportGlyph extends StatefulWidget {
  const MornyeTransportGlyph({
    super.key,
    required this.loading,
    required this.spinner,
    required this.glyph,
  });

  static const wait = Duration(milliseconds: 400);

  final bool loading;
  final Widget spinner;

  /// Keyed by what it shows, for [MornyeGlyphReplace].
  final Widget glyph;

  @override
  State<MornyeTransportGlyph> createState() => _MornyeTransportGlyphState();
}

class _MornyeTransportGlyphState extends State<MornyeTransportGlyph> {
  Timer? _due;
  bool _spins = false;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(MornyeTransportGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loading != oldWidget.loading) _follow();
  }

  void _follow() {
    _due?.cancel();
    _spins = false;
    if (widget.loading) {
      _due = Timer(MornyeTransportGlyph.wait, () {
        setState(() => _spins = true);
      });
    }
  }

  @override
  void dispose() {
    _due?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MornyeGlyphReplace(
    child: _spins
        ? KeyedSubtree(
            key: MornyeGlyphReplace.loadingKey,
            child: widget.spinner,
          )
        : widget.glyph,
  );
}
