import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/player_artwork.dart';

/// Album artwork rendered as the center label of a spinning record.
class VinylPlayerArtwork extends StatefulWidget {
  const VinylPlayerArtwork({
    super.key,
    required this.artUri,
    required this.colorScheme,
    required this.playing,
  });

  final String? artUri;
  final ColorScheme colorScheme;
  final bool playing;

  @override
  State<VinylPlayerArtwork> createState() => _VinylPlayerArtworkState();
}

class _VinylPlayerArtworkState extends State<VinylPlayerArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant VinylPlayerArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncRotation();
  }

  void _syncRotation() {
    final shouldSpin =
        widget.playing && !MediaQuery.disableAnimationsOf(context);
    if (shouldSpin && !_rotation.isAnimating) {
      _rotation.repeat();
    } else if (!shouldSpin && _rotation.isAnimating) {
      _rotation.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = math.min(constraints.maxWidth, constraints.maxHeight);
      if (!side.isFinite || side <= 0) return const SizedBox.shrink();

      final discSide = side * 0.9;
      final record = SizedBox.square(
        dimension: discSide,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 20,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              CustomPaint(
                painter: VinylRecordPainter(colorScheme: widget.colorScheme),
              ),
              Center(
                child: SizedBox.square(
                  dimension: discSide * 0.48,
                  child: ClipOval(
                    child: PlayerArtwork(
                      artUri: widget.artUri,
                      colorScheme: widget.colorScheme,
                      cacheWidth: PlayerArtwork.transitionCacheWidth(context),
                    ),
                  ),
                ),
              ),
              Center(
                child: Container(
                  width: discSide * 0.022,
                  height: discSide * 0.022,
                  decoration: BoxDecoration(
                    color: const Color(0xffe5e1d8),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xff383a3d)),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      return Semantics(
        image: true,
        label: 'Vinyl record artwork',
        child: Center(
          child: SizedBox.square(
            dimension: side,
            child: Stack(
              fit: StackFit.expand,
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Center(
                  child: RotationTransition(turns: _rotation, child: record),
                ),
                CustomPaint(
                  painter: VinylTonearmPainter(
                    color: widget.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class VinylRecordPainter extends CustomPainter {
  const VinylRecordPainter({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.48;
    final bounds = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xff303238),
            Color(0xff17191d),
            Color(0xff08090b),
          ],
          stops: [0, 0.58, 1],
        ).createShader(bounds),
    );

    for (var index = 0; index < 24; index++) {
      final fraction = index / 23;
      final grooveRadius = radius * (0.55 + fraction * 0.41);
      canvas.drawCircle(
        center,
        grooveRadius,
        Paint()
          ..color = Colors.white.withValues(
            alpha: index.isEven ? 0.17 : 0.055,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.008,
      );
    }

    canvas.drawCircle(
      center,
      radius * 0.985,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.018,
    );

    final sheen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.06
      ..shader = const SweepGradient(
        colors: [
          Color(0x00ffffff),
          Color(0x18ffffff),
          Color(0x00ffffff),
          Color(0x08ffffff),
        ],
        stops: [0, 0.22, 0.48, 1],
      ).createShader(bounds);
    canvas.drawArc(bounds, -2.25, 1.2, false, sheen);

    final labelRing = Paint()
      ..color = colorScheme.primary.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.018;
    canvas.drawCircle(center, radius * 0.535, labelRing);
  }

  @override
  bool shouldRepaint(covariant VinylRecordPainter oldDelegate) =>
      oldDelegate.colorScheme != colorScheme;
}

class VinylTonearmPainter extends CustomPainter {
  const VinylTonearmPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height);
    final pivot = Offset(size.width * 0.83, size.height * 0.13);
    final elbow = Offset(size.width * 0.79, size.height * 0.22);
    final stylus = Offset(size.width * 0.68, size.height * 0.34);
    final arm = Path()
      ..moveTo(pivot.dx, pivot.dy)
      ..lineTo(elbow.dx, elbow.dy)
      ..lineTo(stylus.dx, stylus.dy);

    canvas.drawPath(
      arm,
      Paint()
        ..color = const Color(0x99000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = scale * 0.034
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      arm,
      Paint()
        ..color = color.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = scale * 0.016
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(
      pivot,
      scale * 0.043,
      Paint()..color = const Color(0xff32353b),
    );
    canvas.drawCircle(
      pivot,
      scale * 0.026,
      Paint()..color = color.withValues(alpha: 0.92),
    );
    canvas.drawCircle(
      stylus,
      scale * 0.014,
      Paint()..color = const Color(0xfff2e7d7),
    );
  }

  @override
  bool shouldRepaint(covariant VinylTonearmPainter oldDelegate) =>
      oldDelegate.color != color;
}
