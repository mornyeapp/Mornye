import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/repainting_scale_transition.dart';

/// Swaps a Mornye glyph for another when the key of [child] changes: the old
/// one shrinks away and the new one grows in with a bounce, as play turning
/// to pause or a star filling. A child under [loadingKey] fades instead, and
/// so does every child under reduced motion.
class MornyeGlyphReplace extends StatefulWidget {
  const MornyeGlyphReplace({super.key, required this.child});

  static const loadingKey = ValueKey('mornye-glyph-loading');

  final Widget child;

  @override
  State<MornyeGlyphReplace> createState() => _MornyeGlyphReplaceState();
}

class _MornyeGlyphReplaceState extends State<MornyeGlyphReplace>
    with TickerProviderStateMixin {
  /// The old glyph shrinks away in 100 ms.
  static const _out = Duration(milliseconds: 100);
  static const _full = AlwaysStoppedAnimation(1.0);

  // Preserve paint order on a reversal. A slow song can have Play, the
  // spinner and Pause on screen together, but never two copies of Play.
  final _faces = <_Face>[];
  late _Face _current;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _current = _Face(widget.child);
    _faces.add(_current);
  }

  void _settle() {
    for (final face in _faces) {
      face.dispose();
    }
    _current = _Face(widget.child);
    _faces
      ..clear()
      ..add(_current);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MaterialMotionScope.reduced(context);
    if (!TickerMode.valuesOf(context).enabled || reduced != _reduced) {
      _settle();
    }
    _reduced = reduced;
  }

  @override
  void didUpdateWidget(MornyeGlyphReplace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (Widget.canUpdate(_current.child, widget.child)) {
      _current.child = widget.child;
      return;
    }
    if (!TickerMode.valuesOf(context).enabled) {
      _settle();
      return;
    }

    // Keep the actual spring value, including overshoot. Reversing the
    // elapsed fraction here would shrink an almost full glyph in one frame.
    final departing = _current;
    final motion = _reduced ? MornyeMotion.effects : MornyeMotion.replace;
    final exit = departing
        .drive(this, 1)
        .animateBack(
          0,
          duration: _reduced ? motion.duration : MotionPace.duration(_out),
          curve: _reduced ? motion.curve : Curves.linear,
        );
    // Taking the glyph back cancels its exit and this removal.
    exit.then((_) {
      if (!mounted || departing == _current) return;
      setState(() {
        if (_faces.remove(departing)) departing.dispose();
      });
    });
    final returning = _faces
        .where((face) => Widget.canUpdate(face.child, widget.child))
        .firstOrNull;
    if (returning == null) {
      if (_faces.length == 3) {
        final faintest = _faces.reduce(
          (a, b) => a.opacity.value < b.opacity.value ? a : b,
        );
        _faces.remove(faintest);
        faintest.dispose();
      }
      _current = _Face(widget.child);
      _faces.add(_current);
    } else {
      _current = returning..child = widget.child;
    }
    _current
        .drive(this, 0)
        .animateTo(1, duration: motion.duration, curve: motion.curve);
  }

  @override
  void dispose() {
    for (final face in _faces) {
      face.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      for (final face in _faces)
        FadeTransition(
          key: ValueKey((face.child.runtimeType, face.child.key)),
          opacity: face.opacity,
          alwaysIncludeSemantics: face == _current,
          child: RepaintingScaleTransition(
            scale: _reduced || face.child.key == MornyeGlyphReplace.loadingKey
                ? _full
                : face.level ?? _full,
            child: ExcludeSemantics(
              excluding: face != _current,
              child: IgnorePointer(
                ignoring: face != _current,
                child: face.child,
              ),
            ),
          ),
        ),
    ],
  );
}

class _Face {
  _Face(this.child);

  Widget child;
  AnimationController? level;
  Animation<double> opacity = const AlwaysStoppedAnimation(1.0);

  AnimationController drive(TickerProvider vsync, double initial) {
    if (level != null) return level!;
    final controller = AnimationController.unbounded(
      vsync: vsync,
      value: initial,
    );
    opacity = controller.drive(
      Animatable<double>.fromCallback((v) => v.clamp(0.0, 1.0)),
    );
    return level = controller;
  }

  void dispose() => level?.dispose();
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
