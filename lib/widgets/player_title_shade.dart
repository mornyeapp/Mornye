import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/widgets/mornye_player_background.dart';

/// Turns a full-screen cover into the page's colour behind the title, so the
/// title reads on any picture. The cover above it stays as it is.
@immutable
class PlayerTitleShade {
  const PlayerTitleShade({required this.titleTop, required this.color});

  /// Where the title starts, from the top of the page and of the cover.
  final ValueListenable<double?> titleTop;
  final Color color;

  /// The share of the picture left behind the title: 4.5:1 for the title on
  /// a white or a black cover, and too faint for its details to run into the
  /// letters.
  static const _left = 0.12;

  /// How far above the title the shade is whole, and the share of the
  /// cover's height it takes to come in.
  static const _clear = 8.0;
  static const _ramp = 0.34;

  /// Paints over [cover], drawn as a cover of [height] that starts to fade
  /// out at [fadeStart] of it. Only what the fade leaves too strong behind
  /// the title is shaded: nothing where the title lies under the cover.
  void paint(
    Canvas canvas,
    Rect cover, {
    required double height,
    required double fadeStart,
    double strength = 1,
  }) {
    final top = titleTop.value;
    if (top == null || height <= 0 || cover.isEmpty) return;
    final whole = (top - _clear) / height;
    final fade = math.max(0.01, 1 - fadeStart);
    final shown = 1 - mornyeEase((whole - fadeStart) / fade);
    if (shown <= _left) return;
    final alpha = (1 - _left / shown) * strength.clamp(0.0, 1.0);
    final area = Rect.fromLTRB(
      cover.left,
      cover.top + math.max(0, whole - _ramp) * cover.height,
      cover.right,
      cover.bottom,
    );
    canvas.drawRect(
      area,
      Paint()
        ..shader =
            mornyeEasedGradient(
              color.withValues(alpha: 0),
              color.withValues(alpha: alpha),
            ).createShader(
              Rect.fromLTRB(
                area.left,
                cover.top + (whole - _ramp) * cover.height,
                area.right,
                cover.top + whole * cover.height,
              ),
            ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerTitleShade &&
      other.titleTop == titleTop &&
      other.color == color;

  @override
  int get hashCode => Object.hash(titleTop, color);
}

/// [child], a cover the size of its box, under [shade]. While the player
/// grows out of the mini player the title is not on the cover yet, so the
/// shade comes in with the second half of the way, in a layer of its own:
/// the cover is not painted again for it.
class PlayerTitleShaded extends StatelessWidget {
  const PlayerTitleShaded({
    super.key,
    required this.shade,
    required this.fadeStart,
    required this.child,
  });

  final PlayerTitleShade shade;
  final double fadeStart;
  final Widget child;

  static final _landing = Animation<double>.fromValueListenable(
    NowPlayingRoute.growth,
    // None stands for an open player as well.
    transformer: (open) => open <= 0 ? 1 : mornyeEase((open - 0.5) / 0.5),
  );

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned.fill(
        child: FadeTransition(
          opacity: _landing,
          child: CustomPaint(painter: _ShadePainter(shade, fadeStart)),
        ),
      ),
    ],
  );
}

class _ShadePainter extends CustomPainter {
  _ShadePainter(this.shade, this.fadeStart) : super(repaint: shade.titleTop);

  final PlayerTitleShade shade;
  final double fadeStart;

  @override
  void paint(Canvas canvas, Size size) => shade.paint(
    canvas,
    Offset.zero & size,
    height: size.height,
    fadeStart: fadeStart,
  );

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_ShadePainter oldDelegate) =>
      shade != oldDelegate.shade || fadeStart != oldDelegate.fadeStart;
}

/// Tells [titleTop] where the title starts, [gap] below the foot of [child],
/// whose top lies [above] below the page's. It does so while they are laid
/// out, so the shade is painted in its place in the same frame.
class PlayerTitleTopFinder extends SingleChildRenderObjectWidget {
  const PlayerTitleTopFinder({
    super.key,
    required this.titleTop,
    required this.above,
    required this.gap,
    super.child,
  });

  final ValueNotifier<double?> titleTop;
  final double above;
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTitleTopFinder(titleTop, above + gap);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderTitleTopFinder)
    ..titleTop = titleTop
    ..offset = above + gap;
}

class _RenderTitleTopFinder extends RenderProxyBox {
  _RenderTitleTopFinder(this._titleTop, this._offset);

  ValueNotifier<double?> _titleTop;
  set titleTop(ValueNotifier<double?> value) {
    if (value == _titleTop) return;
    _titleTop = value;
    markNeedsLayout();
  }

  double _offset;
  set offset(double value) {
    if (value == _offset) return;
    _offset = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    _titleTop.value = size.height + _offset;
  }
}
