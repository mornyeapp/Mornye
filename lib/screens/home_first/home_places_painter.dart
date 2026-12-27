part of 'home_places.dart';

/// Draws the places, their covers and the way to the shelves.
class HomePlacesPainter extends CustomPainter {
  HomePlacesPainter({
    required this.places,
    required this.area,
    required this.slot,
    required this.toLocal,
    required this.miniPlayer,
    required this.colors,
    required this.describe,
    required this.onTap,
    this.takesShapesOnly = false,
    required super.repaint,
  });

  final HomePlaces places;

  /// Where the grid may be, in the painter's own coordinates.
  final Rect Function() area;
  final HomePlaceSlot? Function(int index) slot;

  /// A rect of the screen in the painter's own coordinates.
  final Rect Function(Rect rect) toLocal;

  /// The middle of the small player's cover.
  final Offset Function(Size size) miniPlayer;
  final HomePlaceColors colors;

  /// What a place offers or holds, null for one that does nothing yet.
  final String? Function(HomePlace place) describe;
  final ValueChanged<HomePlace> onTap;

  /// Whether the pointer passes through between the places, as to a window's
  /// title bar.
  final bool takesShapesOnly;

  // The endpoints keep their outlines throughout a flight. A resize can
  // change a shelf's size or corners, so retain just its latest outline.
  final _ends = <int, (BorderRadius, Size, List<double>)>{};
  static final _mini = _corners(
    BorderRadius.circular(11),
    const Size.square(23),
  );

  List<double> _end(int index, BorderRadius radius, Size half) {
    final old = _ends[index];
    if (old != null && old.$1 == radius && old.$2 == half) return old.$3;
    final values = _corners(radius, half);
    _ends[index] = (radius, half, values);
    return values;
  }

  @override
  bool? hitTest(Offset position) =>
      !takesShapesOnly || places.placeAt(position) != null;

  @override
  void paint(Canvas canvas, Size size) {
    places.layOut(area());
    for (final place in places.places) {
      _paintPlace(canvas, place);
    }
    for (final place in places.places) {
      if (place._from != null) _paintComing(canvas, place);
    }
    if (places._landing != null) _paintFlight(canvas, size);
  }

  /// How a folder held over the window moves the place at [middle], and how
  /// it scales and turns it.
  (Offset, double, double) _lean(HomePlace place, Offset middle) {
    final held = places._held.value;
    if (held < .001) return (Offset.zero, 1, 0);
    final point = Offset(places._heldX.value, places._heldY.value);
    final center = places._grid.center;
    // All of them move alike, so that none runs into its neighbour.
    final way = point - center;
    final far = math.max(0, way.distance - places._pitch * 1.35);
    final near = .34 * math.exp(-far / 420) + .06;
    final most = places._pitch * .2;
    final leant =
        Offset.lerp(center, middle, .84)! +
        Offset(
          (way.dx * near).clamp(-most, most),
          (way.dy * near).clamp(-most * .7, most * .7),
        );
    final lit = place.lit.value.clamp(0.0, 1.0);
    return (
      (leant - middle) * held,
      mix(1, mix(.83, .85, lit), held),
      ((point.dx - middle.dx) / 420).clamp(-1.0, 1.0) * .34 * held * (1 - lit),
    );
  }

  void _paintPlace(Canvas canvas, HomePlace place) {
    final flown = place.fly.value;
    if (!places.isShown(place) && flown < .001) return;
    final along = flown.clamp(0.0, 1.06);
    final slot = this.slot(places.slotOf[place.index]);
    if (place.landed &&
        (slot?.arrived ?? true) &&
        (!(slot?.dissolves ?? false) || place.faded.value > .98)) {
      return;
    }
    final target = switch (flown > 0 ? slot?.rect : null) {
      final rect? => toLocal(rect),
      null => null,
    };
    var middle = places.middleOf(place);
    var half = Size.square(places._radius);
    if (target != null) {
      middle = Offset.lerp(middle, target.center, along)!;
      half = Size.lerp(half, target.size / 2, along)!;
    }
    final (leant, leanScale, leanTurn) = _lean(place, middle);
    middle +=
        leant +
        Offset(
          place.dx.value,
          place.dy.value - math.sin(flown.clamp(0.0, 1.0) * math.pi) * 16,
        );
    var scale =
        math.max(0.0, place.pop.value) *
        leanScale *
        (1 + place.kick.value * .2) *
        (1 + .1 * place.lit.value);
    // Without a cover to become, the place closes where it is.
    if (target == null) scale *= 1 - flown.clamp(0.0, 1.0);
    if (!places.isShown(place)) scale *= (flown * 1.4).clamp(0.0, 1.0);
    half *= scale;
    final radius = half.shortestSide;
    if (radius < .5) return;

    final toward = target == null ? 0.0 : along.clamp(0.0, 1.0);
    final SoftOutline outline = toward == 0
        ? place.morph
        : SoftRadii(
            _mixed(
              place.morph.radii,
              slot!.shape?.radii ??
                  _end(place.index, slot.radius, target!.size / 2),
              toward,
            ),
          );
    final turn = mix(place.turn.value + leanTurn, 0, toward);
    final path = _placed(outline.path, middle, half, turn);
    // Its cover is still on the way.
    final art = place._from == null ? place.art : null;
    final full = art == null ? 0.0 : place.full.value.clamp(0.0, 1.2);
    final opacity = 1 - place.faded.value.clamp(0.0, 1.0);
    // The shelf may show another song by now: it takes over on the way, and
    // leaves nothing of the old one to shine through as the place fades.
    final next = flown > .2 ? slot?.art : null;
    final over = next != null && next.id != art?.id && next.picture != null
        ? smooth(segment(flown, .2, .75))
        : 0.0;
    if (over < 1 && (art?.picture == null || full < 1)) {
      final tone = colors.tones[(place.index * 2 + place.index ~/ 5) % 3];
      final lit = place.lit.value.clamp(0.0, 1.0);
      final ground = Color.lerp(tone, colors.lit, lit)!;
      canvas.drawPath(
        path,
        Paint()..color = ground.withValues(alpha: ground.a * opacity),
      );
      final quiet = places.quiet.value.clamp(0.0, 1.0) * .62;
      final (glyph, color, shown) = art != null && art.picture == null
          ? (art.icon, colors.mark, math.min(1.0, full) * opacity)
          : place.art == null && (place.showsGlyph || quiet > 0)
          ? (
              place.glyph,
              Color.lerp(colors.mark, colors.onLit, lit)!,
              place.showsGlyph ? 1.0 : math.max(lit, quiet),
            )
          : (place.glyph, colors.onLit, lit);
      // A folder held over the window speaks for itself.
      final said = shown * (1 - places._held.value.clamp(0.0, 1.0));
      if (glyph != null && said > .02) {
        _paintGlyph(canvas, glyph, color, middle, radius, said);
      }
    }
    if (places.ringed == place) {
      canvas.drawPath(
        _placed(outline.path, middle, Size.square(half.width + 7), turn),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = colors.ring,
      );
    }
    if (art?.picture case final picture? when full > .01 && over < 1) {
      _paintCover(
        canvas,
        picture,
        outline,
        middle,
        half,
        turn,
        full,
        toward,
        opacity,
      );
    }
    if (over > 0) {
      _paintCover(
        canvas,
        next!.picture!,
        outline,
        middle,
        half,
        turn,
        1,
        toward,
        over * opacity,
      );
    }
  }

  /// [path] with its unit stretched to [half], as a strip is no square.
  static Path _placed(Path path, Offset middle, Size half, double turn) {
    if (half.width == half.height) {
      return placePath(path, middle.dx, middle.dy, half.width, turn);
    }
    final matrix = Matrix4.translationValues(middle.dx, middle.dy, 0)
      ..rotateZ(turn)
      ..scaleByDouble(half.width, half.height, 1, 1);
    return path.transform(matrix.storage);
  }

  /// A cover grows inside its place, in the shape of the place. One that is
  /// no square shows the middle of its picture.
  void _paintCover(
    Canvas canvas,
    ui.Image picture,
    SoftOutline outline,
    Offset middle,
    Size half,
    double turn,
    double full,
    double toward, [
    double opacity = 1,
  ]) {
    final grown = math.min(1.02, full);
    final side =
        half.longestSide *
        2 *
        mix(1.12, 1, toward) *
        mix(1.5, 1, math.min(1, full));
    final crop = math.min(picture.width, picture.height).toDouble();
    canvas
      ..save()
      ..clipPath(_placed(outline.path, middle, half * grown, turn))
      ..translate(middle.dx, middle.dy)
      ..rotate(turn * .1 * (1 - toward))
      ..drawImageRect(
        picture,
        Rect.fromCenter(
          center: Offset(picture.width / 2, picture.height / 2),
          width: crop,
          height: crop,
        ),
        Rect.fromCenter(center: Offset.zero, width: side, height: side),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, opacity),
      )
      ..restore();
  }

  /// A cover of the dropped folder on its way from the pointer to its place.
  void _paintComing(Canvas canvas, HomePlace place) {
    final art = place.art!;
    final along = place.come.value.clamp(0.0, 1.03);
    if (along < .004) return;
    final from = place._from!;
    final way = places.middleOf(place) - from;
    final bow = math.sin(along.clamp(0.0, 1.0) * math.pi) * .12;
    final middle =
        from +
        way * along +
        Offset(-way.dy, way.dx) * (way.dx < 0 ? -bow : bow);
    final half = Size.square(mix(16, places._radius, along));
    final turn = place.turn.value + (1 - along) * (way.dx < 0 ? -.8 : .8);
    if (art.picture case final picture?) {
      _paintCover(canvas, picture, place.morph, middle, half, turn, 1, 0);
      return;
    }
    canvas.drawPath(
      _placed(place.morph.path, middle, half, turn),
      Paint()..color = colors.tones.first,
    );
    _paintGlyph(canvas, art.icon, colors.mark, middle, half.width, 1);
  }

  /// The cover that was just found comes out of the small player.
  void _paintFlight(Canvas canvas, Size size) {
    final art = places._landingArt!;
    final place = places._landing!;
    final along = places._flight.value.clamp(0.0, 1.03);
    final eased = smooth(along);
    final from = miniPlayer(size);
    final to = places.middleOf(place);
    final arc = math.sin(along.clamp(0.0, 1.0) * math.pi);
    final middle = Offset(
      mix(from.dx, to.dx, eased) - arc * 30,
      mix(from.dy, to.dy, easeOut(along) * .35 + eased * .65),
    );
    final radius = mix(23, places._radius, eased) * (1 + .22 * arc);
    final outline = SoftRadii(
      _mixed(_mini, place.morph.radii, smooth(segment(along, .3, 1))),
    );
    final turn = mix(-.7, 0, eased) + place.turn.value * eased;
    if (art.picture case final picture?) {
      final half = Size.square(radius);
      _paintCover(canvas, picture, outline, middle, half, turn, 1, 0);
      return;
    }
    canvas.drawPath(
      placePath(outline.path, middle.dx, middle.dy, radius, turn),
      Paint()..color = colors.tones.first,
    );
    _paintGlyph(canvas, art.icon, colors.mark, middle, radius, 1);
  }

  void _paintGlyph(
    Canvas canvas,
    IconData glyph,
    Color color,
    Offset middle,
    double radius,
    double shown,
  ) => places._glyphs.paint(
    canvas,
    glyph,
    color.withValues(alpha: color.a * shown.clamp(0.0, 1.0)),
    middle,
    radius * .86 * mix(.5, 1, shown),
  );

  static List<double> _mixed(List<double> a, List<double> b, double t) {
    if (t == 0) return a;
    if (t == 1) return b;
    final radii = Float64List(a.length);
    for (var i = 0; i < radii.length; i++) {
      radii[i] = mix(a[i], b[i], t);
    }
    return radii;
  }

  /// A box with rounded corners as distances from its middle, one unit to
  /// each side: stretched to [half], its corners are round again.
  static List<double> _corners(BorderRadius radius, Size half) {
    final points = SoftShape.circle.radii.length;
    (double, double) part(Radius corner) {
      final round = math.min(corner.x, half.shortestSide);
      return (round / half.width, round / half.height);
    }

    final (topRight, bottomRight, bottomLeft, topLeft) = (
      part(radius.topRight),
      part(radius.bottomRight),
      part(radius.bottomLeft),
      part(radius.topLeft),
    );
    return [
      for (var i = 0; i < points; i++)
        () {
          final angle = i / points * math.pi * 2;
          final right = math.sin(angle);
          final down = -math.cos(angle);
          final (across, along) = right >= 0
              ? (down < 0 ? topRight : bottomRight)
              : (down < 0 ? topLeft : bottomLeft);
          final (x, y) = (right.abs(), down.abs());
          final side = 1 / math.max(x, y);
          if (across == 0 || x * side <= 1 - across || y * side <= 1 - along) {
            return side;
          }
          // Where the way out meets the corner's ellipse.
          final (u, v) = (x / across, y / along);
          final (p, q) = ((1 - across) / across, (1 - along) / along);
          final a = u * u + v * v;
          final b = u * p + v * q;
          return (b + math.sqrt(math.max(0, b * b - a * (p * p + q * q - 1)))) /
              a;
        }(),
    ];
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (_) => [
        if (places.sinceSettled == null && places._pitch > 0)
          for (final place in places.shown)
            if (describe(place) case final label?)
              CustomPainterSemantics(
                key: ValueKey(place.index),
                rect: places.rectOf(place),
                properties: SemanticsProperties(
                  button: true,
                  label: label,
                  textDirection: TextDirection.ltr,
                  onTap: () => onTap(place),
                ),
              ),
      ];

  @override
  bool shouldRepaint(HomePlacesPainter oldDelegate) => true;
}
