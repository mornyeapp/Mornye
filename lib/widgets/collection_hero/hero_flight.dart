import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/collection_hero/hero_sliver.dart';

/// A cover on its way between a list row and a page's wide header. It flies
/// above the page, so it is cut around the header's buttons: they show
/// through from below instead of jumping out as it lands.
class HeroCoverFlight extends SingleChildRenderObjectWidget {
  const HeroCoverFlight({
    super.key,
    required this.header,
    required this.along,
    required this.corners,
    required this.leaving,
    required super.child,
  });

  final RenderHeroSliver header;

  /// At 1 where the cover rests in the header, both ways.
  final Animation<double> along;
  final Animation<BorderRadius?> corners;

  /// Whether the cover goes back to its row.
  final bool leaving;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCoverFlight(header, along, corners, leaving);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderCoverFlight renderObject,
  ) {
    renderObject
      ..header = header
      ..along = along
      ..corners = corners
      ..leaving = leaving
      ..markNeedsPaint();
  }
}

class _RenderCoverFlight extends RenderProxyBox {
  _RenderCoverFlight(this.header, this._along, this.corners, this.leaving);

  RenderHeroSliver header;
  Animation<BorderRadius?> corners;
  bool leaving;

  Animation<double> _along;
  set along(Animation<double> value) {
    if (value == _along) return;
    if (attached) {
      _along.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _along = value;
  }

  final _clip = LayerHandle<ClipPathLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _along.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _along.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  /// From the header, on its moving page, to this cover.
  Matrix4? _fromHeader() => header.attached && header.geometry != null
      ? (Matrix4.tryInvert(getTransformTo(null))
          ?..multiply(header.getTransformTo(null)))
      : null;

  Path _outline(Matrix4? page, double open) {
    final bounds = Offset.zero & size;
    final round = corners.value ?? BorderRadius.zero;
    (Offset, double) place(Offset center, double radius) {
      final middle = MatrixUtils.transformPoint(page!, center);
      final edge = MatrixUtils.transformPoint(page, center + Offset(radius, 0));
      return (middle, (edge - middle).distance);
    }

    final bite = page == null ? null : header.bite;
    final (at, wide) = bite == null
        ? (Offset.zero, 0.0)
        : place(bite.center, bite.radius * (leaving ? open : 1));
    final Path path;
    if ((size.width - size.height).abs() < 1) {
      path = heroOutline(
        center: bounds.center,
        half: size.width / 2,
        top: round.topLeft.x,
        bottom: round.bottomLeft.x,
        biteCenter: at,
        biteRadius: wide,
      );
    } else {
      path = Path()..addRRect(round.toRRect(bounds));
      if (wide > 1) path.addOval(Rect.fromCircle(center: at, radius: wide));
    }
    path.fillType = PathFillType.evenOdd;
    if (page != null && open > 0.2) {
      for (final button in header.barButtons) {
        final (center, radius) = place(button, _barButton * open);
        path.addOval(Rect.fromCircle(center: center, radius: radius));
      }
    }
    return path;
  }

  /// Just inside a bar button's edge, which then covers the cut's.
  static const _barButton = HeroMetrics.barButton - 0.5;

  @override
  void paint(PaintingContext context, Offset offset) {
    final page = _fromHeader();
    final open = segment(_along.value, 0.8, 0.98);
    // The shade belongs to the top of the screen, so it waits for the cover
    // to be there.
    final shade = segment(_along.value, 0.93, 1);
    _clip.layer = context.pushClipPath(
      needsCompositing,
      offset,
      Offset.zero & size,
      _outline(page, open),
      (context, offset) {
        super.paint(context, offset);
        if (page != null && shade > 0) {
          header.paintShade(context.canvas, offset, size.width, shade);
        }
      },
      oldLayer: _clip.layer,
    );
  }
}
