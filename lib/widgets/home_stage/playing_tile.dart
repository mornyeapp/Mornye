import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/progress_wave.dart';

/// Takes a tile from its resting look to that of the song on air, in the
/// colours of its cover.
class PlayingTile extends StatefulWidget {
  const PlayingTile({
    super.key,
    required this.current,
    required this.cover,
    required this.builder,
  });

  final bool current;

  /// The song's cover, as a link or a file.
  final String? cover;

  /// Builds the tile. `on` goes from 0 to 1 and may pass either a little.
  final Widget Function(BuildContext context, double on) builder;

  @override
  State<PlayingTile> createState() => _PlayingTileState();
}

class _PlayingTileState extends State<PlayingTile> {
  /// Its cover's colours stay until the tile is back at rest.
  late bool _coloured = widget.current;

  @override
  void didUpdateWidget(PlayingTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.current) _coloured = true;
  }

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return PlayerArtworkTheme(
      artUri: _coloured ? widget.cover : null,
      animates: false,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.current ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        onEnd: () {
          if (!widget.current && _coloured) setState(() => _coloured = false);
        },
        builder: (context, on, _) => widget.builder(context, on),
      ),
    );
  }
}

/// The cover of a [PlayingTile]: a square that turns into a slowly turning
/// cookie while its song is on air, with Play over it while it waits.
class PlayingTileCover extends StatefulWidget {
  const PlayingTileCover({
    super.key,
    required this.on,
    required this.playing,
    required this.loading,
    required this.side,
    this.corner = 0,
    this.lit = false,
    required this.child,
  });

  final double on;
  final bool playing;
  final bool loading;

  /// How wide the cookie gets.
  final double side;

  /// The square's corners.
  final double corner;

  /// Shows what a press does, under a mouse or the keyboard.
  final bool lit;
  final Widget child;

  @override
  State<PlayingTileCover> createState() => _PlayingTileCoverState();
}

class _PlayingTileCoverState extends State<PlayingTileCover> {
  bool _turns = false;

  void _turn(bool turns) {
    if (_turns == turns) return;
    _turns = turns;
    turns
        ? PlayingPhase.retain(wave: false)
        : PlayingPhase.release(wave: false);
  }

  @override
  void dispose() {
    _turn(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = widget.on.clamp(0.0, 1.0);
    _turn(
      widget.playing &&
          on > 0 &&
          TickerMode.valuesOf(context).enabled &&
          MaterialMotionScope.allows(context, MaterialMotionTier.high),
    );
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final asks = on > 0.5 && (widget.lit || widget.loading || !widget.playing);
    final asksToPlay = on <= 0.5 && widget.lit;
    final disc = widget.side * 0.62;
    return Stack(
      alignment: Alignment.center,
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: ClipPath(
            clipper: _TileCoverClipper(
              on: widget.on,
              side: widget.side,
              corner: widget.corner,
              turns: _turns,
            ),
            clipBehavior: on == 0 && widget.corner == 0
                ? Clip.none
                : Clip.antiAlias,
            child: widget.child,
          ),
        ),
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: asks || asksToPlay ? 1 : 0,
            duration: fade.duration,
            curve: fade.curve,
            child: Center(
              child: Container(
                width: disc,
                height: disc,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on > 0.5
                      ? scheme.primaryContainer.withValues(alpha: 0.76)
                      : Colors.black.withValues(alpha: 0.45),
                ),
                child: widget.loading
                    ? AppLoadingIndicator(
                        size: disc * 0.6,
                        strokeWidth: 2.5,
                        color: scheme.onPrimaryContainer,
                      )
                    : GlyphSwap(
                        value: widget.playing,
                        child: Icon(
                          widget.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: disc * 0.72,
                          color: on > 0.5
                              ? scheme.onPrimaryContainer
                              : Colors.white,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TileCoverClipper extends CustomClipper<Path> {
  _TileCoverClipper({
    required this.on,
    required this.side,
    required this.corner,
    required this.turns,
  }) : super(reclip: turns ? PlayingPhase.turn : null);

  final double on;
  final double side;
  final double corner;
  final bool turns;

  @override
  Path getClip(Size size) {
    final half = mix(size.shortestSide, side, on) / 2;
    final center = size.center(Offset.zero);
    final turn = PlayingPhase.turn.value * math.pi * 2;
    if (on == 1) {
      return placePath(
        SoftShape.cookie9.path,
        center.dx,
        center.dy,
        half,
        turn,
      );
    }
    return heroOutline(
      center: center,
      half: half,
      top: corner,
      bottom: corner,
      melt: on.clamp(0.0, 1.0),
      shape: SoftShape.cookie9.radii,
      turn: turn,
    );
  }

  @override
  bool shouldReclip(_TileCoverClipper oldClipper) =>
      on != oldClipper.on ||
      side != oldClipper.side ||
      corner != oldClipper.corner ||
      turns != oldClipper.turns;
}

/// What a press on the tile of the song on air does, for a screen reader.
String playingTileHint(BuildContext context, {required bool playing}) =>
    playing ? context.l10n.actionPause : context.l10n.tooltipPlay;
