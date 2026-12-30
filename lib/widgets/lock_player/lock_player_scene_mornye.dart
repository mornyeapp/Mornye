part of 'lock_player_scene.dart';

const _white = Color(0xffffffff);
const _black = Color(0xff000000);

/// What white words that matter less are drawn in.
const _soft = .74;

/// A picture of glass, made for a clock or a card in one place.
class _Glass {
  _Glass(this.image, this.at, {this.text = '', this.size = 0});

  final ui.Image image;

  /// Where it lies, in units: the clock's around the left end of its baseline.
  final Rect at;
  final String text;
  final double size;
}

/// The glass at one place of the page. New glass comes in over the old.
class _Pane {
  _Glass? now;
  _Glass? before;
  final turn = LockSpring(1, 70, 1);

  void take(_Glass? glass, {required bool jump}) {
    if (identical(glass, now)) return;
    before = now;
    now = glass;
    if (jump) {
      turn.jump(1);
    } else {
      turn
        ..jump(0)
        ..target = 1;
    }
  }

  bool shows(_Glass glass) => identical(glass, now) || identical(glass, before);

  void step(double elapsed) {
    turn.step(elapsed);
    if (turn.rests) before = null;
  }
}

/// Glass that is wanted: [make] draws it, once for each [key].
typedef _GlassOrder = ({Object key, Future<_Glass> Function() make});

/// How a line of lyrics lies in the depth of the page, and its text blurred.
class _DeepLine {
  final depth = LockSpring(0, 90, 1);

  /// The text in white, and the row each word lies in.
  TextPainter? white;
  List<Rect>? words;
  final blurred = <int, ui.Image>{};

  void dispose() {
    white?.dispose();
    white = null;
    words = null;
    clearBlurred();
  }

  void clearBlurred() {
    for (final image in blurred.values) {
      image.dispose();
    }
    blurred.clear();
  }
}

/// The page after the lock screen of an iPhone: a clock of glass over the
/// cover, and the song on one card of glass. Its three looks share their parts.
class _MornyeScene extends LockPlayerScene {
  _MornyeScene({super.reduced, super.calm});

  final _clockPane = _Pane();
  final _cardPane = _Pane();
  final _glasses = <Object, _Glass?>{};
  bool _making = false;
  bool _gone = false;

  /// The covers that will never come.
  var _unreadable = <String>{};

  /// Whether the clock's glass had its time: after it the clock is white.
  bool _late = false;
  Timer? _patience;

  String _clock = '';
  final _clockIn = LockSpring(0, 60, 1);
  final _love = LockSpring(0, 300, .5);
  final _deep = Expando<_DeepLine>();
  double _since = 0;

  @override
  List<LockPainting> get _paintsUnder => [
    (back, paintBack),
    (digits, (canvas, _) => paintDigits(canvas)),
    (edge, (canvas, _) => paintEdge(canvas)),
    (cover, (canvas, _) => paintCover(canvas)),
  ];
  @override
  List<LockPainting> get _paintsOver => [
    (line, (canvas, _) => paintLine(canvas)),
    (words, (canvas, _) => paintWords(canvas)),
    (buttons, (canvas, _) => paintButtons(canvas)),
    (lyrics, (canvas, _) => paintLyrics(canvas)),
  ];

  @override
  LockPlayerLayout layoutOf({
    required Size page,
    required LockPlayerStyle style,
    required EdgeInsets padding,
    required double text,
    required bool leftAlone,
  }) => LockPlayerLayout.mornye(
    page: page,
    style: style,
    padding: padding,
    text: text,
    leftAlone: leftAlone,
  );

  /// In the look with the clock the cover fills the page.
  @override
  double coverLength(LockPlayerLayout layout) => _sharpOf(layout) > 0
      ? layout.size.longestSide * _wall
      : super.coverLength(layout);

  @override
  (Rect, double) filmPlace(LockPlayerLayout layout) =>
      (layout.cover, layout.coverRadius);

  @override
  bool get darkIcons => false;
  @override
  bool get darkEnd => false;

  // The page is as dark as its cover needs it.
  @override
  void setLight(bool light) {}

  @override
  bool get moves =>
      super.moves ||
      !_clockPane.turn.rests ||
      !_cardPane.turn.rests ||
      !_clockIn.rests ||
      !_love.rests;

  // ---- what is shown

  @override
  void _finishMotion() {
    for (final pane in [_clockPane, _cardPane]) {
      pane.turn.jump(1);
      pane.before = null;
    }
    _clockIn.jump(_clockIn.target);
    _love.jump(_love.target);
    super._finishMotion();
    _sweep();
  }

  @override
  void setLayout(LockPlayerLayout layout, {bool jump = false}) {
    super.setLayout(layout, jump: jump);
    if (layout.windowShown == 1 && _clockPane.now == null) _waitForGlass();
    _wantGlass();
  }

  @override
  void setTime(String hours, String minutes, String date) {
    super.setTime(hours, minutes, date);
    final clock = '$hours:$minutes';
    if (clock == _clock) return;
    _clock = clock;
    words.mark();
    _wantGlass();
  }

  @override
  bool setState(LockPlayerState state, {double? seconds}) {
    final first = _state.song == null;
    if (!super.setState(state, seconds: seconds)) return false;
    _love.target = state.loved ? 1 : 0;
    if (first || reduced || holdsStill) _love.jump(_love.target);
    _wantGlass();
    return true;
  }

  @override
  void setCovers(Map<String, LockCover?> covers) {
    super.setCovers(covers);
    _unreadable = {
      for (final MapEntry(:key, :value) in covers.entries)
        if (value == null) key,
    };
    _wantGlass();
  }

  @override
  bool skip(int way, {required int at}) {
    final skips = super.skip(way, at: at);
    if (skips) _love.jump(_state.loved ? 1 : 0);
    return skips;
  }

  @override
  void sleep() {
    super.sleep();
    _waitForGlass();
  }

  @override
  void wake() {
    super.wake();
    _waitForGlass();
    _wantGlass();
  }

  @override
  void step(double elapsed, double seconds) {
    if (_to == null) return;
    final moved =
        !_clockPane.turn.rests || !_cardPane.turn.rests || !_clockIn.rests;
    _clockPane.step(elapsed);
    _cardPane.step(elapsed);
    _clockIn.step(elapsed);
    if (moved) {
      digits.mark();
      edge.mark();
      if (_clockPane.turn.rests && _cardPane.turn.rests) _sweep();
    }
    if (!_love.rests) {
      _love.step(elapsed);
      buttons.mark();
    }
    super.step(elapsed, seconds);
  }

  @override
  void _markPictures(
    double elapsed, {
    required bool all,
    required bool runs,
    required bool flows,
    required bool moved,
    required bool ticks,
  }) {
    if (all) {
      cover.mark();
      edge.mark();
      digits.mark();
    }
    // The soft covers move so slowly that half the frames will do.
    _since += elapsed;
    if (flows && _since > .06 && _sharpOf(_now!) < 1) {
      _since = 0;
      back.mark();
    }
  }

  @override
  LockPlayerLayout _between(LockPlayerLayout from, LockPlayerLayout to) =>
      LockPlayerLayout.lerp(from, to, _turn.value, [
        for (final turn in _digitTurns) turn.value,
      ], coverTurn: _digitTurns[1].value);

  @override
  void dispose() {
    _gone = true;
    _patience?.cancel();
    for (final glass in _glasses.values) {
      glass?.image.dispose();
    }
    _glasses.clear();
    super.dispose();
  }

  // ---- the glass

  /// How much of the page is the cover itself, not soft ones.
  static double _sharpOf(LockPlayerLayout layout) =>
      (1 - layout.edge - layout.linesShown).clamp(0.0, 1.0);

  bool get _seesGlass => !holdsStill && _wake.target > 0;

  /// The glass of [pane] with the song at [place], or null while the page
  /// has none there or does not know the cover yet.
  _GlassOrder? _orderOf(_Pane pane, int place) {
    final to = _to;
    final stop = _stops[place];
    if (to == null || stop == null || !_seesGlass || !_isKnown(stop)) {
      return null;
    }
    final sharp = _sharpOf(to) == 1;
    if (identical(pane, _cardPane)) return sharp ? _cardOrder(stop, to) : null;
    return to.windowShown == 1 && _clock.isNotEmpty
        ? _clockOrder(stop, to, sharp)
        : null;
  }

  /// All the glass wanted, that of the song shown first. The next song's is
  /// ready before anyone asks for it.
  Iterable<_GlassOrder> get _orders => [
    for (final place in [_place, if (!calm && !reduced) _place + 1])
      for (final pane in [_clockPane, _cardPane]) ?_orderOf(pane, place),
  ];

  /// Whether the cover is there, or there is none. Glass made before a slow
  /// cover would lie grey on it; until then the clock is white.
  bool _isKnown(_Stop stop) =>
      stop.cover != null ||
      stop.song.cover.isEmpty ||
      _unreadable.contains(stop.song.cover);

  _GlassOrder _clockOrder(_Stop stop, LockPlayerLayout to, bool sharp) {
    final text = _clock;
    final place = to.digits.first;
    final sharpness = math.min(
      3.0,
      math.min(to.scale * pixelRatio, 520 / place.size),
    );
    return (
      key: ('clock', stop.cover ?? stop.before, text, place, sharp, sharpness),
      make: () async {
        final (:room, :pixel) = lockClockRoom(text, place.size);
        final left = place.x - lockTimeWidth(text, place.size) / 2;
        final tone = stop.cover?.ground?.tone;
        final (pixels, width) = await _pixelsOf(
          stop,
          to,
          room.shift(Offset(left, place.y)),
          pixel,
          sharp: sharp,
        );
        final made = await _clockOfGlass((
          text: text,
          size: place.size,
          sharpness: sharpness,
          behind: pixels,
          width: width,
          hue: tone?.hue ?? 0,
          strength: tone?.strength ?? 0,
        ));
        return _Glass(
          await lockImage(made.pixels, made.width, made.height),
          Rect.fromLTWH(
            made.left,
            made.top,
            made.width / sharpness,
            made.height / sharpness,
          ),
          text: text,
          size: place.size,
        );
      },
    );
  }

  _GlassOrder _cardOrder(_Stop stop, LockPlayerLayout to) => (
    key: ('card', stop.cover ?? stop.before, to.card, to.size),
    make: () async {
      final (pixels, width) = await _pixelsOf(
        stop,
        to,
        to.card,
        1,
        sharp: true,
      );
      final made = await _cardOfGlass((
        behind: pixels,
        width: width,
        radius: to.cardRadius,
      ));
      return _Glass(
        await lockImage(made, width, made.length ~/ 4 ~/ width),
        to.card,
      );
    },
  );

  // On their own, so that nothing of the page goes along to the isolate.
  static Future<LockGlassPicture> _clockOfGlass(LockClockOrder order) =>
      Isolate.run(() => drawLockClock(order));
  static Future<Uint8List> _cardOfGlass(LockCardOrder order) =>
      Isolate.run(() => drawLockCard(order));

  /// The page behind [room], [pixel] units to a pixel, and how many of them
  /// are in a row.
  Future<(Uint8List, int)> _pixelsOf(
    _Stop stop,
    LockPlayerLayout to,
    Rect room,
    double pixel, {
    required bool sharp,
  }) async {
    final recorder = ui.PictureRecorder();
    final page = Offset.zero & to.size;
    final canvas = Canvas(recorder)
      ..scale(1 / pixel)
      ..translate(-room.left, -room.top)
      ..drawRect(room, Paint()..color = _black);
    if (stop.cover case LockCover(:final picture, :final ground?)) {
      _paintSquare(
        canvas,
        sharp ? picture : ground.whole,
        page.center,
        page.longestSide * (sharp ? _wall : 1.3),
      );
      // Over the ends of the page too, for glass that lies close to one.
      canvas.drawRect(
        room.expandToInclude(page),
        _shadePaint(page, lockShade(ground.tone, sharp ? 1 : 0)),
      );
    } else {
      _paintPlain(canvas, page, stop, 1);
    }
    final width = (room.width / pixel).ceil();
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, (room.height / pixel).ceil());
    picture.dispose();
    final data = await image.toByteData();
    image.dispose();
    return (data!.buffer.asUint8List(), width);
  }

  /// Gives the glass of a clock nobody sees yet a moment to come.
  void _waitForGlass() {
    _patience?.cancel();
    _late = false;
    _clockIn.jump(0);
    if (!_seesGlass) return;
    _patience = Timer(const Duration(milliseconds: 500), () {
      _late = true;
      _wantGlass();
      onChange?.call();
    });
  }

  /// Shows the glass that is there and has the missing one made.
  void _wantGlass() {
    if (_gone) return;
    final unseen = reduced || _wake.value < .05;
    if (_orderOf(_cardPane, _place)?.key case final key?) {
      if (_glasses[key] case final glass?) _cardPane.take(glass, jump: unseen);
    }
    if (_orderOf(_clockPane, _place)?.key case final key?) {
      final old = _clockPane.now;
      final hidden = unseen || (_now?.windowShown ?? 0) < .05;
      if (_glasses.containsKey(key)) {
        _clockPane.take(
          _glasses[key],
          jump: unseen || old == null && _clockIn.value < .05,
        );
      } else if (old != null && old.text != _clock && hidden) {
        // Nobody sees the time it was when the clock went away.
        _clockPane.take(null, jump: true);
        _waitForGlass();
      }
    }
    _clockIn.target = _clockPane.now != null || _late ? 1 : 0;
    if (reduced) _clockIn.jump(_clockIn.target);
    digits.mark();
    edge.mark();
    unawaited(_makeGlass());
  }

  Future<void> _makeGlass() async {
    if (_making) return;
    _making = true;
    try {
      while (!_gone) {
        final order = _orders
            .where((order) => !_glasses.containsKey(order.key))
            .firstOrNull;
        if (order == null) return;
        _Glass? glass;
        try {
          glass = await order.make();
        } on Object {
          // Without it the clock is white and the card a shade darker.
        }
        if (_gone) {
          glass?.image.dispose();
          return;
        }
        _glasses[order.key] = glass;
        _sweep();
        _wantGlass();
        onChange?.call();
      }
    } finally {
      _making = false;
    }
  }

  /// Lets go of glass that is neither shown nor wanted.
  void _sweep() {
    final wanted = {for (final order in _orders) order.key};
    _glasses.removeWhere((key, glass) {
      if (wanted.contains(key)) return false;
      if (glass == null) return true;
      if (_clockPane.shows(glass) || _cardPane.shows(glass)) return false;
      glass.image.dispose();
      return true;
    });
  }

  // ---- behind everything

  /// The cover over the whole page is this much longer than its longest side.
  static const _wall = 1.06;

  @override
  void paintBack(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _black);
    final seen = _smooth(_part(_wake.value, 0, .5));
    if (seen <= 0) return;
    _scaled(canvas, (now) {
      final page = Offset.zero & now.size;
      final sharp = _smooth(_sharpOf(now));
      final (from, to, t) = _crossing;
      // The song before stays until the new one covers it.
      if (from != null) _paintGround(canvas, page, from, sharp, 1);
      if (to != null && t > 0) _paintGround(canvas, page, to, sharp, t);
      final shade = _shadeAt(sharp);
      canvas.drawRect(
        page,
        _shadePaint(page, [
          for (final color in shade) Color.lerp(_black, color, seen)!,
        ]),
      );
    });
  }

  /// The two songs the page is between, and how far it is on the way.
  (_Stop?, _Stop?, double) get _crossing {
    final at = _slide.value;
    final first = at.floor();
    return (_stops[first], _stops[first + 1], at - first);
  }

  List<Color> _shadeAt(double sharp) {
    final (from, to, t) = _crossing;
    List<Color> of(_Stop? stop) {
      final tone = stop?.cover?.ground?.tone;
      if (tone == null) return List.filled(lockShadeStops.length, _white);
      final shown = stop!.shown.value.clamp(0.0, 1.0);
      return [
        for (final color in lockShade(tone, sharp))
          Color.lerp(_white, color, shown)!,
      ];
    }

    final a = of(from ?? to);
    if (t == 0 || to == null) return a;
    final b = of(to);
    return [for (var i = 0; i < a.length; i++) Color.lerp(a[i], b[i], t)!];
  }

  static Paint _shadePaint(Rect page, List<Color> colors) => Paint()
    ..blendMode = BlendMode.modulate
    ..shader = ui.Gradient.linear(
      page.topCenter,
      page.bottomCenter,
      colors,
      lockShadeStops,
    );

  void _paintSquare(
    Canvas canvas,
    ui.Image image,
    Offset center,
    double side, {
    double alpha = 1,
    double turn = 0,
  }) {
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(turn)
      ..drawImageRect(
        image,
        lockCoverSquare(image),
        Rect.fromCenter(center: Offset.zero, width: side, height: side),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, alpha),
      )
      ..restore();
  }

  /// The page without a cover: the quiet colour it had before.
  void _paintPlain(Canvas canvas, Rect page, _Stop stop, double alpha) {
    final colors = _plainOf(stop);
    canvas.drawRect(
      page,
      Paint()
        ..shader = ui.Gradient.linear(page.topCenter, page.bottomCenter, [
          colors.container.withValues(alpha: alpha),
          colors.page.withValues(alpha: alpha),
        ]),
    );
  }

  static LockColours _plainOf(_Stop stop) =>
      LockColours.between(stop.before, stop.before, 0, light: false);

  void _paintGround(
    Canvas canvas,
    Rect page,
    _Stop stop,
    double sharp,
    double alpha,
  ) {
    final cover = stop.cover;
    final ground = cover?.ground;
    final shown = ground == null ? 0.0 : stop.shown.value.clamp(0.0, 1.0);
    if (shown < 1) _paintPlain(canvas, page, stop, alpha);
    if (cover == null || ground == null) return;
    final seen = alpha * shown;
    final long = page.longestSide;
    if (sharp < .996) {
      // Soft covers that turn and wander, once around in a minute.
      final a = _drift * 2 * math.pi / 60 + stop.song.id.hashCode % 63 / 10;
      final reach = page.shortestSide;
      final high = page.height;
      _paintSquare(
        canvas,
        ground.whole,
        page.center,
        long * 1.5,
        alpha: seen,
        turn: a * .5,
      );
      _paintSquare(
        canvas,
        ground.disc,
        page.center.translate(
          math.cos(a) * reach * .42,
          math.sin(a) * high * .3 - high * .1,
        ),
        long * 1.05 * lockDiscRoom,
        alpha: seen,
        turn: -a,
      );
      _paintSquare(
        canvas,
        ground.disc,
        page.center.translate(
          math.cos(2 - a * 2) * reach * .4,
          math.sin(a + 2.5) * high * .32 + high * .12,
        ),
        long * .95 * lockDiscRoom,
        alpha: seen,
        turn: a + 2.1,
      );
    }
    if (sharp > .004) {
      _paintSquare(
        canvas,
        cover.picture,
        page.center,
        long * _wall,
        alpha: seen * sharp,
      );
    }
  }

  // ---- the clock

  @override
  void paintDigits(Canvas canvas) => _scaled(canvas, (now) {
    final large = _smooth(now.windowShown);
    final there = holdsStill ? 1.0 : _clockIn.value.clamp(0.0, 1.0);
    final alpha = _smooth(large * 1.4 - .4) * there * _wakeFirst;
    if (alpha <= .004 || _clock.isEmpty) return;
    final place = now.digits.first;
    final size = place.size * _mix(.4, 1, large);
    final up = (1 - large) * 14 - (1 - there) * 6;
    final rests = identical(now, _to) && up == 0;
    final pixel = now.scale * pixelRatio;
    double snapped(double at) => rests ? (at * pixel).round() / pixel : at;

    final pane = _clockPane;
    final glass = pane.now;
    final before = pane.before;
    final turn = pane.turn.value.clamp(0.0, 1.0);
    // The same time changes only its colour: the old one stays under it.
    final same = before != null && before.text == glass?.text;
    void draw(_Glass glass, double alpha) {
      final k = size / glass.size;
      final left = place.x - lockTimeWidth(glass.text, size) / 2;
      canvas.drawImageRect(
        glass.image,
        Offset.zero &
            Size(glass.image.width.toDouble(), glass.image.height.toDouble()),
        Rect.fromLTWH(
          snapped(left + glass.at.left * k),
          snapped(place.y - up + glass.at.top * k),
          glass.at.width * k,
          glass.at.height * k,
        ),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, alpha),
      );
    }

    if (before != null && turn < 1) {
      draw(before, alpha * (same ? 1 : 1 - _smooth(_part(turn, .4, 1))));
    }
    if (glass != null) {
      draw(glass, alpha * (same ? turn : _smooth(_part(turn, 0, .6))));
    }
    // White where there is no glass: too late, or a picture for Settings.
    final plain = glass == null
        ? 1.0
        : before == null
        ? 1 - turn
        : 0.0;
    if (plain > 0) {
      final outline = Path()..fillType = PathFillType.evenOdd;
      lockTimeOutline(
        _clock,
        size,
        move: outline.moveTo,
        curve: outline.cubicTo,
      );
      canvas.drawPath(
        outline.shift(
          Offset(place.x - lockTimeWidth(_clock, size) / 2, place.y - up),
        ),
        Paint()..color = _white.withValues(alpha: .88 * alpha * plain),
      );
    }
  });

  // ---- the card

  static const _rim = [0.0, .14, .4, .6, .86, 1.0];
  static const _rimAlpha = [.77, .15, .02, .02, .15, .69];

  @override
  void paintEdge(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = _wakeSecond;
    if (alpha <= 0) return;
    final card = now.card.translate(0, (1 - alpha) * 14);
    final f = now.cardRadius / 30;
    final outline = RRect.fromRectAndRadius(
      card,
      Radius.circular(now.cardRadius),
    );
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(card.inflate(80 * f))
          ..addRRect(outline),
      )
      ..drawRRect(
        outline.shift(Offset(0, 10 * f)),
        Paint()
          ..color = _black.withValues(alpha: .12 * alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 17 * f),
      )
      ..drawRRect(
        outline.inflate(.6),
        Paint()..color = _black.withValues(alpha: .24 * alpha),
      )
      ..restore();

    final sharp = _smooth(_sharpOf(now)) * alpha;
    if (sharp > .004) {
      final pane = _cardPane;
      final turn = pane.turn.value.clamp(0.0, 1.0);
      canvas
        ..save()
        ..clipRRect(outline);
      if (pane.now == null || pane.before == null && turn < 1) {
        // Darker instead, so that the words on it are readable.
        canvas.drawRect(
          card,
          Paint()..color = _black.withValues(alpha: .3 * sharp),
        );
      }
      for (final (glass, seen) in [(pane.before, 1.0), (pane.now, turn)]) {
        if (glass == null || seen <= 0) continue;
        canvas.drawImageRect(
          glass.image,
          Offset.zero &
              Size(glass.image.width.toDouble(), glass.image.height.toDouble()),
          card,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(0, 0, 0, sharp * seen),
        );
      }
      canvas.restore();
    }
    Paint down(List<(double, Color)> colors) =>
        Paint()
          ..shader = ui.Gradient.linear(
            card.topCenter,
            card.bottomCenter,
            [for (final (_, color) in colors) color],
            [for (final (stop, _) in colors) stop],
          );
    Color ink(Color color, double seen) =>
        color.withValues(alpha: seen * alpha);
    canvas
      ..drawRRect(outline, down([(0, ink(_black, .07)), (1, ink(_black, .15))]))
      ..drawRRect(
        outline,
        down([
          (0, ink(_white, .12)),
          (.5, ink(_white, .07)),
          (1, ink(_white, .1)),
        ]),
      )
      ..drawDRRect(
        outline,
        outline.deflate(1),
        down([
          for (var i = 0; i < _rim.length; i++)
            (_rim[i], ink(_white, _rimAlpha[i])),
        ]),
      );
  });

  @override
  void paintCover(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = _wakeSecond;
    if (alpha <= 0) return;
    final f = now.cardRadius / 30;
    final place = now.cover.translate(0, (1 - alpha) * 14);
    final side = place.width;
    final radius = Radius.circular(now.coverRadius);
    final big = ((side - 60 * f) / (200 * f)).clamp(0.0, 1.0);
    void draw(_Stop stop, double shift, double seen) {
      if (seen <= .004) return;
      final outline = RRect.fromRectAndRadius(
        place.translate(shift, 0),
        radius,
      );
      if (big > .01) {
        canvas.drawRRect(
          outline.shift(Offset(0, 18 * big * f)),
          Paint()
            ..color = _black.withValues(alpha: .3 * big * seen)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 25 * big * f),
        );
      }
      canvas
        ..drawRRect(
          outline.shift(Offset(0, (3 + big) * f)),
          Paint()
            ..color = _black.withValues(alpha: .18 * seen)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, (5 + 2 * big) * f),
        )
        ..save()
        ..clipRRect(outline);
      final shown = stop.shown.value.clamp(0.0, 1.0);
      final cover = stop.cover;
      if (cover == null || shown < 1) {
        canvas.drawRRect(
          outline,
          Paint()
            ..color = Color.alphaBlend(
              _white.withValues(alpha: .1),
              _plainOf(stop).container,
            ).withValues(alpha: seen),
        );
      }
      if (cover == null && _isKnown(stop)) {
        _paintIcon(
          canvas,
          CupertinoIcons.music_note,
          outline.center,
          side * .4,
          _white.withValues(alpha: .5 * seen),
        );
      }
      if (cover != null && shown > 0) {
        canvas.drawImageRect(
          cover.picture,
          lockCoverSquare(cover.picture),
          outline.outerRect,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(0, 0, 0, seen * shown),
        );
      }
      canvas.restore();
    }

    final (from, to, t) = _crossing;
    if (from != null) {
      draw(from, -t * side * .16, alpha * (1 - _smooth(_part(t, .35, 1))));
    }
    if (to != null && t > 0) {
      draw(to, (1 - t) * side * .16, alpha * _smooth(_part(t, 0, .65)));
    }
  });

  // ---- the song on the card

  @override
  void paintLine(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = _wakeLast;
    if (alpha <= 0) return;
    final down = (1 - alpha) * 14;
    final y = now.lineStart.dy + down;
    // Under a finger the bar is thicker and brighter.
    final hold = _grab.value.clamp(0.0, 1.2);
    final thick = now.lineWeight * (1 + .6 * hold);
    final give = _lineGive(now);
    final bar = Rect.fromLTRB(
      now.lineStart.dx + give,
      y - thick / 2,
      now.lineEnd.dx - give,
      y + thick / 2,
    );
    final track = RRect.fromRectAndRadius(bar, Radius.circular(bar.height / 2));
    final played = _length > 0 ? _playedPart : 1.0;
    canvas
      ..drawRRect(track, Paint()..color = _white.withValues(alpha: .18 * alpha))
      ..save()
      ..clipRRect(track)
      ..drawRect(
        Rect.fromLTRB(
          bar.left,
          bar.top,
          bar.left + bar.width * played,
          bar.bottom,
        ),
        Paint()
          ..color = _white.withValues(
            alpha: (.69 + .31 * math.min(1, hold)) * alpha,
          ),
      )
      ..restore();
    if (_length > 0) {
      final shown = _scrub ?? _seconds;
      final ink = _white.withValues(
        alpha: _mix(_soft, 1, math.min(1, hold)) * alpha,
      );
      final gone = _timeOf(LockPlayerScene._clockOf(shown), ink);
      final left = _timeOf(
        '\u2212${LockPlayerScene._clockOf(math.max(0, _length - shown))}',
        ink,
      );
      gone.paint(
        canvas,
        Offset(now.played.x + give - gone.width, y - gone.height / 2),
      );
      left.paint(canvas, Offset(now.length.x - give, y - left.height / 2));
    }
    _paintLevel(
      canvas,
      now.level.translate(0, down),
      now.cardRadius / 30,
      alpha,
    );
  });

  TextPainter _timeOf(String text, Color ink) => _text(
    text,
    size: _to!.played.size,
    weight: 500,
    spacing: .045,
    color: ink,
    figures: true,
  );

  @override
  double partAt(Offset point) {
    final now = _now!;
    final give = _lineGive(now);
    final length = now.lineEnd.dx - now.lineStart.dx - give * 2;
    if (length <= 0) return 0;
    return (point.dx - now.lineStart.dx - give) / length;
  }

  /// How much shorter the bar is at each end, for the times of a long song.
  double _lineGive(LockPlayerLayout now) {
    if (_length < 3600) return 0;
    final widest = _timeOf(
      '\u2212${LockPlayerScene._clockOf(_length)}',
      _white,
    ).width;
    final room = now.card.right - now.cardRadius * .5 - now.length.x;
    return math.max(0, widest - room);
  }

  /// Five bars that move while the song plays.
  void _paintLevel(Canvas canvas, Offset at, double f, double alpha) {
    final run = _run.value.clamp(0.0, 1.0);
    final high = 16 * f;
    final paint = Paint()..color = _white.withValues(alpha: .82 * alpha);
    for (var i = 0; i < 5; i++) {
      final wave =
          .5 +
          .5 *
              math.sin(_drift * (5.1 + i * 1.7) + i * 1.9) *
              math.sin(_drift * (2.3 + i * .6) + i);
      final tall = high * _mix(.18, .26 + .7 * wave, run);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: at + Offset((1.3 + i * 4.85) * f, high / 2),
            width: 2.6 * f,
            height: tall,
          ),
          Radius.circular(1.3 * f),
        ),
        paint,
      );
    }
  }

  @override
  void paintWords(Canvas canvas) => _scaled(canvas, (now) {
    _paintDay(canvas, now);
    final alpha = _wakeSecond;
    if (alpha <= 0) return;
    final (from, to, t) = _crossing;
    for (final (stop, side, seen) in [
      (from, -t, _smooth(1 - _part(t, 0, .5))),
      (to, 1 - t, _smooth(_part(t, .5, 1))),
    ]) {
      if (stop == null || seen * alpha <= .004) continue;
      final song = stop.song;
      final down = (1 - alpha) * 14;
      for (final (text, words, target, weight, ink) in [
        (song.title, now.title, _to!.title, 600.0, 1.0),
        (song.artist, now.artist, _to!.artist, 400.0, _soft),
      ]) {
        if (text.isEmpty) continue;
        TextPainter painter(double alpha) => _text(
          text,
          size: target.size,
          weight: weight,
          spacing: .001,
          color: _white.withValues(alpha: (alpha * 50).round() / 50),
          width: target.width,
        );
        final k = words.size / target.size;
        final wide = painter(ink).width * k;
        final at = Offset(
          words.x + (words.width - wide) / 2 * now.centred + side * 30,
          words.y + down,
        );
        final opacity = ink * alpha * seen * _clearOf(now, at, wide);
        if (opacity <= .004) continue;
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..scale(k);
        painter(opacity).paint(canvas, Offset.zero);
        canvas.restore();
      }
    }
  });

  /// Words are not seen while the cover flies over them.
  double _clearOf(LockPlayerLayout now, Offset at, double wide) {
    if (identical(now, _to)) return 1;
    final f = now.cardRadius / 30;
    final cover = now.cover;
    final over = math.min(
      cover.right - at.dx,
      math.min(cover.bottom - at.dy, at.dy + now.title.size * 1.6 - cover.top),
    );
    return 1 - _smooth((over + 6 * f) / (14 * f));
  }

  /// The date, and the time in small beside it where there is no large one.
  void _paintDay(Canvas canvas, LockPlayerLayout now) {
    final alpha = _wakeFirst;
    if (alpha <= 0) return;
    final size = _to!.date.size;
    final small = _smooth(1 - now.windowShown);
    final day = _text(
      _date,
      size: size,
      weight: 600,
      spacing: -.006,
      color: _white.withValues(alpha: .94 * alpha),
      width: now.date.width,
    );
    final time = _text(
      _clock,
      size: size,
      weight: 740,
      spacing: -.006,
      color: _white.withValues(
        alpha: (_smooth(_part(small, .6, 1)) * alpha * 50).round() / 50,
      ),
    );
    final before = time.width + (_date.isEmpty ? 0 : size * .62);
    final wide = day.width + before * small;
    final left = now.date.x - wide / 2;
    final y = now.date.y - day.height / 2;
    // It waits until the date has made room.
    if (small > .6) time.paint(canvas, Offset(left, y));
    if (_date.isNotEmpty) day.paint(canvas, Offset(left + before * small, y));
  }

  @override
  void paintButtons(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = now.controls * _wakeLast;
    if (alpha <= 0) return;
    final f = now.play.width / 52;
    final down = (1 - _wakeLast) * 14;
    void button(
      LockTarget target,
      Rect rect,
      IconData icon,
      double size,
      double seen, {
      double grown = 1,
    }) {
      final press = _presses[target]!.value;
      _paintIcon(
        canvas,
        icon,
        rect.center.translate(0, down),
        size * f,
        _white.withValues(alpha: seen * alpha),
        scale: (1 - .16 * press) * grown,
      );
    }

    button(
      LockTarget.previous,
      now.previous,
      CupertinoIcons.backward_fill,
      33,
      1,
    );
    button(
      LockTarget.play,
      now.play,
      _state.playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
      39,
      1,
    );
    button(LockTarget.next, now.next, CupertinoIcons.forward_fill, 33, 1);
    final sings = _lyricsOn && hasLyrics;
    button(
      LockTarget.lyrics,
      now.lyrics,
      sings ? CupertinoIcons.quote_bubble_fill : CupertinoIcons.quote_bubble,
      23,
      !hasLyrics
          ? .3
          : sings
          ? 1
          : .72,
    );
    if (_state.canLove) {
      button(
        LockTarget.favorite,
        now.favorite,
        _state.loved ? CupertinoIcons.star_fill : CupertinoIcons.star,
        23,
        _mix(.72, 1, _love.value.clamp(0.0, 1.0)),
        // It jumps a little as it fills.
        grown: 1 + .015 * math.max(0, _love.speed),
      );
    }
    if (hint.isNotEmpty && now.size.height > now.size.width) {
      final up = rise.value.clamp(0.0, 1.0);
      final ink = _white.withValues(alpha: .65 * alpha * (1 - _smooth(up * 3)));
      final text = _text(
        hint,
        size: 13,
        weight: 550,
        spacing: -.005,
        color: ink,
      );
      final wide = 17 + text.width;
      final at = now.lock.translate(-wide / 2, -up * 40);
      _paintIcon(canvas, CupertinoIcons.lock_fill, at.translate(5, 0), 12, ink);
      text.paint(canvas, at.translate(17, -text.height / 2));
    }
  });

  void _paintIcon(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color, {
    double scale = 1,
  }) {
    final painter = _texts.of(
      (icon, size, color.toARGB32()),
      () => TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: size,
            height: 1,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale);
    // The icons of this font stand a little high in their squares.
    painter.paint(
      canvas,
      Offset(-painter.width / 2, -painter.height / 2 + size * .05),
    );
    canvas.restore();
  }

  // ---- lyrics

  @override
  double get _lineGap => .62;
  @override
  double get _rowHeight => 1.17;
  @override
  double get _lineSpacing => -.026;
  @override
  double _shownAhead(int ahead) => ahead == 0 ? 1 : 0;

  _DeepLine _deepOf(_SungLine line) => _deep[line] ??= _DeepLine();

  @override
  void _releaseLine(_SungLine line) {
    _deep[line]?.dispose();
    _deep[line] = null;
    super._releaseLine(line);
  }

  @override
  bool _lineMoves(_SungLine line) =>
      super._lineMoves(line) || !_deepOf(line).depth.rests;

  @override
  void _stepLine(_SungLine line, double elapsed) {
    super._stepLine(line, elapsed);
    _deepOf(line).depth.step(elapsed);
  }

  @override
  void _aimLine(_SungLine line, {required bool jump}) {
    super._aimLine(line, jump: jump);
    final depth = _deepOf(line).depth;
    depth.target = (line.index - _sung).abs().toDouble();
    if (jump) depth.jump(depth.target);
  }

  static const _levels = 5;

  /// The text in white, at its balanced width.
  TextPainter _whiteOf(_SungLine line, double size, double width) =>
      _deepOf(line).white ??= _linePainter(
        line,
        size,
        line.balanced ??= _balancedWidth(line, size, width),
        [(0, line.line.text.length, 1)],
      );

  @override
  TextPainter _linePainter(
    _SungLine line,
    double size,
    double width,
    List<(int, int, double)> parts,
  ) {
    final text = line.line.text;
    return TextPainter(
      textDirection: LockPlayerScene._directionOf(text),
      text: TextSpan(
        style: _style(size, 740, spacing: _lineSpacing, height: _rowHeight),
        children: [
          for (final (from, to, alpha) in parts)
            TextSpan(
              text: text.substring(from, to),
              style: TextStyle(color: _white.withValues(alpha: alpha)),
            ),
        ],
      ),
    )..layout(maxWidth: width);
  }

  /// The line as soft as one [level] lines away is, from a picture of it.
  void _paintBlurred(
    Canvas canvas,
    _SungLine line,
    int level,
    double size,
    double width,
    double alpha,
  ) {
    final sharp = 42.5 / size;
    final room = _blurRoom(size);
    final image = _deepOf(line).blurred[level] ??= _blurred(
      _whiteOf(line, size, width),
      _blurOf(level) * size / 34,
      sharp,
      room,
    );
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(-room, -room, image.width / sharp, image.height / sharp),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, alpha),
    );
  }

  static ui.Image _blurred(
    TextPainter white,
    double by,
    double sharp,
    double room,
  ) {
    return lockSoftPicture(
      ((white.width + 2 * room) * sharp).ceil(),
      ((white.height + 2 * room) * sharp).ceil(),
      by * sharp,
      TileMode.decal,
      (canvas) => white.paint(canvas..scale(sharp), Offset(room, room)),
    );
  }

  static double _blurOf(int level) => math.min(1.1 + level * .75, 4.2);

  /// The room the blur needs around a line.
  static double _blurRoom(double size) => size * .4;

  @override
  void paintLyrics(Canvas canvas) => _scaled(canvas, (now) {
    final alpha = _smooth(now.linesShown * 1.3 - .3) * _wakeSecond;
    if (alpha <= .004 || _lines.isEmpty) return;
    final zone = now.lines;
    final size = now.lineSize;
    final aside = _blurRoom(size);
    final top = zone.top + size * .8 - _scroll.value + (1 - alpha) * 30;
    // Only where the lines go out at the end they need a layer of their own.
    final fades = zone.bottom - size * 2.4;
    void lines(double from, double to) {
      for (final line in _rows) {
        final y = top + line.top;
        if (y - aside > to) break;
        if (y + line.height + aside < from) continue;
        _paintSung(
          canvas,
          line.index,
          Offset(zone.left, y),
          size,
          zone.width,
          alpha,
        );
      }
    }

    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(zone.left - aside, zone.top, zone.right + aside, fades),
      );
    lines(zone.top, fades);
    canvas.restore();
    final end = Rect.fromLTRB(
      zone.left - aside,
      fades,
      zone.right + aside,
      zone.bottom,
    );
    canvas
      ..saveLayer(end, Paint())
      ..clipRect(end);
    lines(fades, zone.bottom);
    canvas
      ..drawRect(
        end,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(end.topCenter, end.bottomCenter, [
            _white,
            const Color(0x00ffffff),
          ]),
      )
      ..restore();
  });

  void _paintSung(
    Canvas canvas,
    int i,
    Offset at,
    double size,
    double width,
    double alpha,
  ) {
    final line = _lines[i];
    final v = line.shown.value.clamp(0.0, 1.0);
    final passed = i < _sung;
    if (passed && v < .01) return;
    final white = _whiteOf(line, size, width);
    final fromRight = white.textDirection == TextDirection.rtl;
    final k = _mix(.965, 1, v);
    canvas
      ..save()
      ..translate(fromRight ? at.dx + width : at.dx, at.dy + line.height / 2)
      ..scale(k)
      ..translate(fromRight ? -white.width : 0, -line.height / 2);
    if (passed) {
      // Sung to its end, it goes out as it is.
      _paintFaint(canvas, line, size, width, _smooth(v * 1.2) * alpha);
    } else {
      if (calm || !RasterSnapshots.ready) {
        _paintFaint(canvas, line, size, width, _mix(.36, .42, v) * alpha);
      } else {
        final depth = _deepOf(line).depth.value.clamp(1.0, _levels * 1.0);
        final low = math.min(_levels - 1, depth.floor());
        for (final (level, seen) in [
          (low, low + 1 - depth),
          (low + 1, depth - low),
        ]) {
          final share = seen * (1 - v) * .36 * alpha;
          if (share > .004) {
            _paintBlurred(canvas, line, level, size, width, share);
          }
        }
        _paintFaint(canvas, line, size, width, .42 * v * alpha);
      }
      if (v > .01) _paintSweep(canvas, i, white, v * alpha);
    }
    canvas.restore();
  }

  /// The line at [alpha], in steps too small to see.
  void _paintFaint(
    Canvas canvas,
    _SungLine line,
    double size,
    double width,
    double alpha,
  ) {
    final step = (alpha * 50).round() / 50;
    if (step <= 0) return;
    if (line.painter == null || line.look != step) {
      line.painter?.dispose();
      line
        ..look = step
        ..painter = _linePainter(
          line,
          size,
          line.balanced ??= _balancedWidth(line, size, width),
          [(0, line.line.text.length, step)],
        );
    }
    line.painter!.paint(canvas, Offset.zero);
  }

  /// The words that are sung, in white: whole ones row by row, and the one
  /// being sung up to a soft edge.
  void _paintSweep(Canvas canvas, int i, TextPainter white, double alpha) {
    final line = _lines[i].line;
    final words = line.words;
    if (words.isEmpty) {
      final sung = _smooth(_part(_seconds, line.start - .1, line.start + .3));
      _paintIn(canvas, white, Offset.zero & white.size, sung * alpha);
      return;
    }
    final boxes = _deepOf(_lines[i]).words ??= [
      for (var w = 0; w < words.length; w++)
        _boxOf(
          white,
          words[w].$2,
          w + 1 < words.length ? words[w + 1].$2 : line.text.length,
        ),
    ];
    final after = i + 1 < _lines.length ? _lines[i + 1].line.start : null;
    Rect? row;
    void whole() {
      if (row case final done?) _paintIn(canvas, white, done, alpha);
      row = null;
    }

    for (var w = 0; w < words.length; w++) {
      final start = words[w].$1;
      if (_seconds < start) break;
      final box = boxes[w];
      if (box.isEmpty) continue;
      final end = w + 1 < words.length
          ? words[w + 1].$1
          : math.min(after ?? start + 1, start + 1.2);
      final p = _part(_seconds, start, math.max(start + .08, end));
      if (p >= 1) {
        final now = row;
        if (now != null && (now.top - box.top).abs() < 1) {
          row = now.expandToInclude(box);
        } else {
          whole();
          row = box;
        }
        continue;
      }
      whole();
      final fromRight = white.textDirection == TextDirection.rtl;
      final at = p * 1.16;
      final (from, to) = fromRight
          ? (box.centerRight, box.centerLeft)
          : (box.centerLeft, box.centerRight);
      canvas
        ..saveLayer(box, Paint())
        ..clipRect(box);
      white.paint(canvas, Offset.zero);
      canvas
        ..drawRect(
          box,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = ui.Gradient.linear(
              Offset.lerp(from, to, at - .16)!,
              Offset.lerp(from, to, math.max(at, .001))!,
              [_white.withValues(alpha: alpha), const Color(0x00ffffff)],
            ),
        )
        ..restore();
    }
    whole();
  }

  /// Draws what of [painter] lies in [room].
  void _paintIn(Canvas canvas, TextPainter painter, Rect room, double alpha) {
    if (alpha <= .004) return;
    canvas.save();
    if (alpha < .996) {
      canvas.saveLayer(room, Paint()..color = _black.withValues(alpha: alpha));
    }
    canvas.clipRect(room);
    painter.paint(canvas, Offset.zero);
    if (alpha < .996) canvas.restore();
    canvas.restore();
  }

  /// The room of a word, with that of its letters that reach out of it.
  Rect _boxOf(TextPainter painter, int from, int to) {
    final boxes = painter.getBoxesForSelection(
      TextSelection(baseOffset: from, extentOffset: to),
      boxHeightStyle: ui.BoxHeightStyle.max,
    );
    return boxes.isEmpty
        ? Rect.zero
        : boxes
              .map((box) => box.toRect())
              .reduce((a, b) => a.expandToInclude(b));
  }

  // ---- text

  @override
  TextStyle _style(
    double size,
    double weight, {
    double spacing = 0,
    double? height,
    Color? color,
    bool figures = false,
  }) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    height: height,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: size * spacing,
    fontWeight: FontWeight.values[(weight / 100).round().clamp(1, 9) - 1],
    fontVariations: [ui.FontVariation('wght', weight)],
    fontFeatures: figures ? const [ui.FontFeature.tabularFigures()] : null,
    color: color,
  );
}
