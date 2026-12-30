import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/player_panel_transition.dart';

/// Tells [extent] how far the screen goes on under the top of the player's
/// footer: the footer's height plus [below]. Mornye's lyrics run that far
/// behind the footer while it is hidden.
class PlayerFooterExtent extends SingleChildRenderObjectWidget {
  const PlayerFooterExtent({
    super.key,
    required this.extent,
    this.below = 0,
    required Widget super.child,
  });

  final ValueNotifier<double> extent;

  /// The room under the footer, down to the edge of the screen.
  final double below;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPlayerFooterExtent(extent, below);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderPlayerFooterExtent)
        ..extent = extent
        ..below = below;
}

class _RenderPlayerFooterExtent extends RenderProxyBox {
  _RenderPlayerFooterExtent(this.extent, this._below);

  ValueNotifier<double> extent;
  double _below;
  bool _scheduled = false;

  set below(double value) {
    if (_below == value) return;
    _below = value;
    _report();
  }

  @override
  void performLayout() {
    super.performLayout();
    _report();
  }

  // Listeners lay themselves out again, which has to wait for this frame.
  void _report() {
    if (_scheduled || !hasSize || extent.value == size.height + _below) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (attached && hasSize) extent.value = size.height + _below;
    });
  }
}

/// Material's immersive lyrics: fades the controls and folds their height
/// away, sliding them down, so the lyrics take the room they leave. The
/// controls stay mounted, keeping their state.
class PlayerLyricsControlsCollapse extends StatelessWidget {
  const PlayerLyricsControlsCollapse({
    super.key,
    required this.hidden,
    required this.child,
  });

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // The same bounded progress folds the row and fades its contents.
    final motion = AppMotion.spatialSlow(
      context,
      AppMotionSpec(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 350),
        Curves.easeInOutCubic,
      ),
    );
    return IgnorePointer(
      ignoring: hidden,
      child: ExcludeSemantics(
        excluding: hidden,
        child: PlayerPanelTransition(
          open: !hidden,
          motion: motion,
          builder: (context, shown) => AnimatedBuilder(
            animation: shown,
            builder: (context, child) => ClipRect(
              // Only while it folds: an opening player moves the controls
              // through this box's edges.
              clipBehavior: shown.value < 1 ? Clip.hardEdge : Clip.none,
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: shown.value,
                child: child,
              ),
            ),
            child: FadeTransition(
              opacity: shown,
              child: TickerMode(enabled: !hidden, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades controls without changing the lyric viewport or active scroll gesture.
///
/// Hidden controls stay mounted but stop animating: the time labels would
/// otherwise roll their digits every second, a frame at a time, unseen.
class PlayerLyricsControlsVisibility extends StatelessWidget {
  const PlayerLyricsControlsVisibility({
    super.key,
    required this.hidden,
    required this.child,
    this.fade,
  });

  final bool hidden;
  final Widget child;

  /// Another fade than [motion], for controls that trade places with others.
  final AppMotionSpec? fade;

  /// The fade, on the style's effects spring; reduced motion cuts.
  static AppMotionSpec motion(BuildContext context) => AppMotion.effects(
    context,
    const AppMotionSpec(Duration.zero, Curves.linear),
    mornye: MornyeMotion.effects,
  );

  @override
  Widget build(BuildContext context) {
    final fade = this.fade ?? motion(context);
    return IgnorePointer(
      ignoring: hidden,
      child: ExcludeSemantics(
        excluding: hidden,
        child: PlayerPanelTransition(
          open: !hidden,
          motion: fade,
          builder: (context, shown) => FadeTransition(
            opacity: shown,
            child: TickerMode(enabled: !hidden, child: child),
          ),
        ),
      ),
    );
  }
}
