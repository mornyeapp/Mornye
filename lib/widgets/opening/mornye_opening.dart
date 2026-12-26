part of 'app_opening.dart';

/// How the Mornye style opens. The mark's icon lifts off the field and grows
/// into the page, as an app grows out of its icon. On Home its covers first
/// stand in a turned row behind the icon; they turn to the front on the way
/// to their places.
class _MornyeOpening extends _Opening {
  _MornyeOpening(super.icon) : super(quiet: false);

  static const _corner = 44.0;

  @override
  double get _circle => .3;

  @override
  double get leaves => _bare ? .16 : .32;

  @override
  double get _end => leaves + (_bare ? .84 : 1.0);

  /// A spring without a bounce, [length] seconds long to the eye.
  static double settle(double t, double length) {
    if (t <= 0) return 0;
    final x = math.pi * 2 / length * t;
    return 1 - (1 + x) * math.exp(-x);
  }

  static double iconSide(double mark) => mark * 1.5;

  /// How far the icon is off the field, and how much of the page's size it
  /// has.
  double get lifted => smooth(circled / .22);
  double get grown => settle(at - leaves, .56);

  /// How far a cover, [step] places from the icon, is on its way to the page.
  double flight(int step, double length) =>
      settle(at - leaves - step * .02, length);

  /// How far the page's own [cover] has taken over from the one that flew.
  /// One under the glass bar does so earlier, so that it does not lie on it.
  double landed(OpeningCover cover) => cover.underBar
      ? segment(at, leaves + .52, leaves + .68)
      : segment(at, leaves + .78, leaves + .94);

  RRect window(Size size, double mark) {
    final side = iconSide(mark);
    final p = grown;
    final corner = mix(
      mix(AppIconMark.cornerRadius(side), _corner, segment(p, 0, .5)),
      0,
      smooth(segment(p, .9, 1)),
    );
    return RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: mix(side, size.width, p),
        height: mix(side, size.height, p),
      ),
      Radius.circular(corner),
    );
  }

  /// The page fills the icon it grows out of, from its top down.
  @override
  _PageMove move(Size size, double mark) {
    if (!_opens || !_bare) return _pageRests;
    // A little over its edge, which would show as a dark line.
    final over = math.min(1.0, (1 - grown) * 100);
    final window = this.window(size, mark).inflate(over);
    final scale = math.max(
      window.width / size.width,
      window.height / size.height,
    );
    return (scale: scale, down: window.top - size.height / 2 * (1 - scale));
  }

  @override
  double get ground =>
      _bare ? 0 : 1 - smooth(segment(at, leaves + .24, leaves + .56));

  @override
  bool coversBar(Size size) =>
      !_opens || window(size, _OpeningPainter._markHeight).top > 24;

  @override
  bool holdsBack(Size size, Offset position) =>
      time == null || (_bare ? grown < .5 : ground > .5);
}

class _MornyeOpeningPainter extends CustomPainter {
  _MornyeOpeningPainter(this.opening) : super(repaint: opening);

  final _MornyeOpening opening;

  static double get _markHeight => _OpeningPainter._markHeight;

  /// How far the covers of the row are turned to the middle.
  static const _turn = 58 / 180 * math.pi;

  Size _size = Size.zero;

  @override
  bool? hitTest(Offset position) => opening.holdsBack(_size, position);

  @override
  void paint(Canvas canvas, Size size) {
    _size = size;
    final page = Offset.zero & size;
    final field = opening.icon.background;
    if (opening.time == null) {
      canvas.drawRect(page, Paint()..color = field);
      _paintMark(canvas, page.center);
      return;
    }
    final surface = PageGround.shown.value?.color ?? opening.scheme.surface;
    if (opening.ground > 0) {
      canvas.drawRect(
        page,
        Paint()..color = surface.withValues(alpha: opening.ground),
      );
    }
    // The page's own covers stay hidden until these have come to their places.
    for (final cover in opening.covers) {
      if (opening.landed(cover) > 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(cover.rect, Radius.circular(cover.corner)),
        Paint()..color = surface,
      );
    }
    final window = opening.window(size, _markHeight);
    if (opening.grown < .9985) {
      canvas.drawDRRect(
        RRect.fromRectAndRadius(page, Radius.zero),
        _within(window, page),
        Paint()..color = field,
      );
    }
    final count = math.max(opening.kept.length, opening.covers.length);
    for (var index = count - 1; index >= 0; index--) {
      _paintCover(canvas, size, index);
    }
    _paintIcon(canvas, window);
    _paintMark(canvas, page.center);
  }

  /// The hole may not reach over the edge of the field.
  static RRect _within(RRect window, Rect page) =>
      page.contains(window.outerRect.topLeft) &&
          page.contains(window.outerRect.bottomRight)
      ? window
      : RRect.fromRectAndCorners(
          window.outerRect.intersect(page),
          topLeft: window.tlRadius,
          topRight: window.trRadius,
          bottomLeft: window.blRadius,
          bottomRight: window.brRadius,
        );

  /// The icon on top of the row, which fades as it becomes the page.
  void _paintIcon(Canvas canvas, RRect window) {
    final p = opening.grown;
    final lifted = opening.lifted;
    final shade = lifted * (1 - smooth(segment(p, .2, .9)));
    if (shade > 0) {
      canvas
        ..save()
        ..clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(window.outerRect.inflate(90))
            ..addRRect(window),
        )
        ..drawRRect(
          window.shift(const Offset(0, 12)),
          Paint()
            ..color = Colors.black.withValues(alpha: .34 * shade)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
        )
        ..restore();
    }
    final shown = 1 - smooth(segment(p, .03, .45));
    if (shown <= 0) return;
    final field = opening.icon.background;
    // A little lighter than a dark field, lit from above.
    final light = field.computeLuminance() > .6 ? 0.0 : lifted;
    Color tone(double by) =>
        Color.lerp(field, Colors.white, by * light)!.withValues(alpha: shown);
    canvas.drawRRect(
      window,
      Paint()
        ..shader = ui.Gradient.linear(
          window.outerRect.topCenter,
          window.outerRect.bottomCenter,
          [tone(.17), tone(.07)],
        ),
    );
  }

  void _paintMark(Canvas canvas, Offset middle) {
    final p = opening.grown;
    final shown = 1 - smooth(segment(p, .02, .34));
    if (shown <= 0) return;
    paintPlayingMark(
      canvas,
      middle,
      _markHeight * (1 - .1 * opening.lifted) * (1 + 1.1 * p),
      opening.icon.mark.withValues(alpha: opening.icon.mark.a * shown),
      OpeningBeat.at(opening.beat, 1 - smooth(opening.ready / .2)),
    );
  }

  void _paintCover(Canvas canvas, Size size, int index) {
    final kept = opening.kept.elementAtOrNull(index);
    final cover = opening.covers.elementAtOrNull(index);
    // The first two stand next to the icon, the others behind them.
    final hand = index.isEven ? -1.0 : 1.0;
    final step = index ~/ 2;
    // One that was not kept comes out once the page is ready.
    final since = kept != null || opening.kept.isEmpty
        ? opening.circled
        : opening.ready;
    final out = _MornyeOpening.settle(since - .02 - step * .045, .46);
    if (out <= 0) return;
    // One that the page does not have goes back behind the icon.
    final stays = cover == null
        ? 1 - smooth(segment(opening.ready, 0, .3))
        : 1.0;
    final landed = cover == null ? 0.0 : smooth(opening.landed(cover));
    final shown = (stays * 2).clamp(0.0, 1.0) * (1 - landed);
    if (shown <= 0) return;

    final wide = size.shortestSide >= 600;
    final side = wide ? 176.0 : 132 * math.min(1.0, size.shortestSide / 393);
    final icon = _MornyeOpening.iconSide(_markHeight);
    final away =
        icon * .5 +
        side * (.3 + step * .42) * (1 + .06 * smooth(opening.circled / 1.4));
    final row = Offset(
      size.width / 2 + hand * away * out * stays,
      size.height / 2,
    );
    final small = side * (1 - .06 * step) * (.8 + .2 * out);
    // One under the glass bar is there sooner, as it has to go sooner.
    final pace = cover?.underBar ?? false ? .74 : 1.0;
    final p = cover == null ? 0.0 : opening.flight(step, .5 * pace);
    final to = cover?.rect ?? Rect.zero;
    final box = Rect.fromCenter(
      center: Offset.zero,
      width: mix(small, to.width, p),
      height: mix(small, to.height, p),
    );
    final center = cover == null
        ? row
        : Offset(
            mix(row.dx, to.center.dx, p),
            mix(row.dy, to.center.dy, opening.flight(step, .54 * pace)),
          );
    final turned = cover == null ? 1.0 : 1 - opening.flight(step, .42 * pace);
    final outline = RRect.fromRectAndRadius(
      box,
      Radius.circular(mix(12, cover?.corner ?? 12, p)),
    );
    // Each is seen from right in front of it, so both sides look alike.
    final view = Matrix4.translationValues(center.dx, center.dy, 0)
      ..multiply(
        Matrix4.identity()
          ..setEntry(3, 2, .0024)
          ..rotateY(hand * _turn * turned),
      );
    canvas
      ..save()
      ..transform(view.storage);
    final rests = 1 - p;
    if (rests > .01) {
      canvas.drawRRect(
        outline.shift(const Offset(0, 8)),
        Paint()
          ..color = Colors.black.withValues(alpha: .3 * rests * shown)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
    }
    canvas.clipRRect(outline);
    // The page's own picture takes over from the small kept one on the way.
    final own = kept == null ? 1.0 : smooth(segment(p, .05, .5));
    if (kept != null && own < 1) _picture(canvas, kept, box, shown);
    if (cover != null && own > 0) {
      _picture(canvas, cover.image, box, shown * own);
    }
    // Those further back stand in the shade of the ones before them.
    if (rests > .01) {
      canvas.drawRect(
        box,
        Paint()
          ..color = Colors.black.withValues(
            alpha: (.08 + .12 * step) * rests * shown,
          ),
      );
    }
    canvas.restore();
  }

  static void _picture(Canvas canvas, ui.Image image, Rect box, double shown) {
    final whole = Size(image.width.toDouble(), image.height.toDouble());
    final part = applyBoxFit(BoxFit.cover, whole, box.size).source;
    canvas.drawImageRect(
      image,
      Alignment.center.inscribe(part, Offset.zero & whole),
      box,
      Paint()
        ..color = Colors.black.withValues(alpha: shown)
        ..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_MornyeOpeningPainter oldDelegate) =>
      opening != oldDelegate.opening;
}
