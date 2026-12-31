import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/listening_rewind/calendar_pages.dart';
import 'package:mornye/screens/listening_rewind/rewind_page.dart';

/// Five songs, dropped onto a pile with the first on top.
class SongsPage extends RewindPage with RewindHeading {
  SongsPage(super.tale);

  static const _sides = [130.0, 96.0, 82.0, 70.0, 60.0];
  static const _gap = 9.0;

  late final _songs = rewind.summary.tracks.take(5).toList();

  @override
  Color get color => const Color(0xFFFFB4CB);
  @override
  Color get onColor => const Color(0xFF2A1A5E);
  Color get _quiet =>
      stage.mornye ? const Color(0xB3FFFFFF) : const Color(0xFF6B3F7D);
  @override
  List<Color> get edges => const [Color(0xFFEAE1FA), Color(0xFF6B52D6)];
  // The first song has the next page.
  @override
  List<ListeningTrack> get music => [
    for (final song in _songs.skip(1)) song.track,
  ];

  @override
  String get spoken => [
    l10n.listeningRewindTracksTitle,
    for (final (i, song) in _songs.indexed)
      '${i + 1}. ${song.track.title}, ${song.track.artist}',
  ].join('. ');

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(l10n.listeningRewindTracksTitle, after: .25),
  ];

  Rect get _room {
    if (stage.wide) return stage.picture;
    final column = stage.words;
    return Rect.fromLTRB(
      column.left,
      underWords + 24 * stage.k,
      column.right,
      column.bottom - 24 * stage.k,
    );
  }

  /// The cover of song [i] where it comes to lie.
  Rect cover(int i) {
    final room = _room;
    final count = _songs.length;
    final sides = _sides.take(count).fold(0.0, (sum, side) => sum + side);
    final fit = ((room.height - _gap * (count - 1)) / sides).clamp(.4, 1.12);
    final whole = sides * fit + _gap * (count - 1);
    var bottom = stage.wide ? room.center.dy + whole / 2 : room.bottom;
    for (var j = count - 1; j > i; j--) {
      bottom -= _sides[j] * fit + _gap;
    }
    final side = _sides[i] * fit;
    return Rect.fromLTWH(
      stage.rtl ? room.right - side : room.left,
      bottom - side,
      side,
      side,
    );
  }

  double get _corner => stage.mornye ? .1 : .17;

  /// The year of dots swells until its days meet.
  @override
  Path reveal(double f, RewindPage before) {
    final Size(:width, :height) = stage.size;
    final seeds = before is LoyalPage
        ? before.seeds
        : [
            for (var i = 0; i < 18; i++)
              Offset((i * 7 % 18 + .5) / 18 * width, (i + .5) / 18 * height),
          ];
    final grown = math.pow(f, 1.7).toDouble();
    final path = Path();
    for (final (i, seed) in seeds.indexed) {
      final share = i % 5 == 0 ? 1.0 : .26 + (i % 3) * .06;
      path.addOval(
        Rect.fromCircle(center: seed, radius: 4 + reach * share * grown),
      );
    }
    return path;
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final canvas = brush.canvas;
    final last = _songs.length - 1;
    double land(int i) => .62 + (last - i) * .28;
    for (var i = last; i >= 0; i--) {
      final lands = land(i);
      if (!stage.still && t < lands - .42) continue;
      final box = cover(i);
      final side = box.width;
      final fallen = stage.still || t >= lands
          ? 1.0
          : 1 - math.pow((lands - t) / .42, 2).toDouble();
      // Every song that lands shakes the ones under it a little.
      var squash = 0.0;
      if (!stage.still) {
        for (var k = 0; k <= i; k++) {
          final since = t - land(k) - (i - k) * .012;
          if (since <= 0) continue;
          squash +=
              math.exp(-since * 9) *
              math.sin(since * 26 + (k == i ? .9 : 0)) *
              (k == i ? .16 : .05);
        }
      }
      final shown = stage.still ? 1.0 : easeOut((t - lands + .42) / .2);
      final top = mix(
        math.min(box.top - 40, stage.wide ? stage.top : underWords - 20),
        box.top,
        fallen,
      );
      final high = side * (1 - squash) * shown;
      final across = side * (1 + squash * .7) * shown;
      final lying = Rect.fromLTWH(
        box.center.dx - across / 2,
        top + side - high,
        across,
        high,
      );
      canvas
        ..save()
        ..clipRRect(
          RRect.fromRectAndRadius(
            lying,
            Radius.circular(side * _corner * shown),
          ),
        );
      brush.cover(
        _songs[i].track.artwork,
        lying,
        empty: _quiet,
        width: i == 0 ? RewindCovers.large : RewindCovers.small,
      );
      canvas.restore();

      final come = stage.rise(
        t,
        after: lands + .02,
        stiffness: 170,
        damping: .72,
      );
      if (come <= 0) continue;
      final from = side + 18 + (1 - come) * 60;
      final x = stage.rtl ? box.right - from : box.left + from;
      final size =
          const [28.0, 22.0, 20.0, 18.5, 17.5][i] *
          math.min(1.15, math.max(.86, side / _sides[i]));
      final small = (i == 0 ? 17.0 : 14.5) * math.min(stage.textScale, 1.2);
      final room = _room.width - side - 18;
      final opacity = (come * 1.4).clamp(0.0, 1.0);
      brush
        ..text(
          _songs[i].track.title,
          Offset(x, box.center.dy - small * .72),
          size: size,
          least: 15,
          maxWidth: room,
          color: ink,
          weight: FontWeight.w700,
          tracking: -.03,
          opacity: opacity,
        )
        ..text(
          _songs[i].track.artist,
          Offset(x, box.center.dy + size * .66),
          size: small,
          maxWidth: room,
          color: _quiet,
          weight: FontWeight.w500,
          opacity: opacity,
        );
    }
    paintWords(brush, t);
  }
}

/// The song played most, with a ring for every play.
class TopSongPage extends RewindPage with RewindHeading {
  TopSongPage(super.tale);

  late final _song = rewind.summary.tracks.first;
  final _move = StageSpring(0, stiffness: 88, damping: .74);
  final _rise = StageSpring(0, stiffness: 120, damping: .82);
  Rect? _from;
  int _count = 0;

  /// More rings than this would melt into one another.
  static const _most = 150;
  late final int _each = (_song.plays / _most).ceil();
  late final int _rings = (_song.plays / _each).ceil();

  CoverHue get _hue => tale.hue(_song.track.artwork, const Color(0xFF6B52D6));
  @override
  Color get color => _hue.at(43, chroma: 58);
  @override
  Color get onColor =>
      stage.mornye ? const Color(0xFFFFFFFF) : _hue.at(19, chroma: 40);
  @override
  Color get rowInk =>
      stage.mornye ? const Color(0xFFFFFFFF) : _hue.at(96, chroma: 8);
  @override
  Color get backInk => ink;
  Color get _panel => stage.mornye
      ? Color.lerp(page, const Color(0xFFFFFFFF), .1)!
      : _hue.at(91, chroma: 16);
  Color get _ring =>
      stage.mornye ? const Color(0x80FFFFFF) : _hue.at(72, chroma: 46);
  Color get _tenth => stage.mornye
      ? const Color(0xFFFFFFFF)
      : _hue.at(74, chroma: 62, turn: 74);
  @override
  String? get picture => _song.track.artwork;
  @override
  List<ListeningTrack> get music => [_song.track];

  @override
  String get spoken =>
      '${l10n.listeningRewindTopTrackTitle}: ${_song.track.title}, '
      '${_song.track.artist}. ${l10n.listeningRewindPlays(_song.plays)}';

  @override
  List<RewindLine> get lines => [
    RewindLine(l10n.listeningRewindTopTrackTitle, size: 17, after: .55),
    RewindLine.headline(
      _song.track.title,
      size: 46,
      gap: 4,
      after: .62,
      lines: 3,
    ),
    RewindLine(_song.track.artist, size: 19, gap: 4, after: .72),
    RewindLine(
      l10n.listeningRewindPlays(_song.plays),
      live: () => l10n.listeningRewindPlays(math.max(1, _count)),
      size: 24,
      weight: FontWeight.w800,
      tracking: -.03,
      gap: 18,
      after: .85,
    ),
    if (_each == 1)
      RewindLine(
        l10n.listeningRewindRings,
        size: 15,
        weight: FontWeight.w500,
        gap: 1,
        after: .93,
        lines: 2,
      ),
  ];

  double get _sheet => wordsHeight + 58 * stage.k + stage.bottom;

  @override
  Offset get wordsAt => stage.wide
      ? super.wordsAt
      : Offset(
          stage.words.left,
          stage.height - stage.bottom - 32 * stage.k - wordsHeight,
        );

  double get _radius => stage.wide
      ? math.min(stage.picture.shortestSide * .24, 130)
      : (92 * stage.k).clamp(70.0, 110.0);

  /// The middle of the rings.
  Offset get middle {
    layoutWords();
    return stage.wide
        ? stage.picture.center
        : Offset(
            stage.width / 2,
            stage.top + (stage.height - _sheet - stage.top) * .5,
          );
  }

  @override
  bool opensFrom(RewindPage before) => before is SongsPage;

  /// The first song's cover grows until it is the page.
  @override
  Path reveal(double f, RewindPage before) {
    if (before is! SongsPage) return sunrise(f);
    final box = before.cover(0);
    final grown = math.pow(f, 1.6).toDouble();
    final side = mix(box.width, reach * 1.6, grown);
    final at = Offset.lerp(box.center, middle, smooth(f))!;
    return Path()..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: at, width: side, height: side),
        Radius.circular(box.width * .17 + 120 * grown),
      ),
    );
  }

  @override
  void enter(RewindPage? before) {
    _from = before is SongsPage ? before.cover(0) : null;
    _move.jump(0);
    _rise.jump(0);
  }

  /// How much further than the ring inside it a ring is turned.
  static const _twist = .014;
  static const _leastBend = .012;
  static const _bendStep = .0006;

  /// Rings a little out of round, each form bent a trace more than the last.
  static final _outlines = List<Path>.generate(70, (form) {
    final bend = _leastBend + form * _bendStep;
    Offset at(double i) {
      final angle = i / 72 * rewindTurn;
      final r = 1 + bend * math.cos(9 * angle);
      return Offset(math.sin(angle) * r, -math.cos(angle) * r);
    }

    // Curves between the points: a wide ring must not show corners.
    final start = Offset.lerp(at(-1), at(0), .5)!;
    final path = Path()..moveTo(start.dx, start.dy);
    for (var i = 0; i < 72; i++) {
      final point = at(i.toDouble());
      final next = Offset.lerp(point, at(i + 1), .5)!;
      path.quadraticBezierTo(point.dx, point.dy, next.dx, next.dy);
    }
    return path..close();
  });

  /// The form of ring [j] at [r]: rings [step] apart never cross.
  static Path _outline(int j, double r, double step) {
    final wanted = _leastBend + j / _most * .042;
    final bend = math.min(wanted, .6 * step / (9 * _twist) / r);
    final form = ((bend - _leastBend) / _bendStep).round();
    return _outlines[form.clamp(0, _outlines.length - 1)];
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final canvas = brush.canvas;
    final Size(:width, :height) = stage.size;
    final moved = (_move..target = 1).step(stage.frame);
    final risen = (_rise..target = t > .3 || stage.still ? 1 : 0).step(
      stage.frame,
    );
    final radius = _radius;
    final to = middle;
    final from = _from ?? Rect.fromCircle(center: to, radius: radius * .5);
    final at = Offset.lerp(from.center, to, moved)!;
    final size = mix(from.width / 2, radius, moved);

    final counted = stage.still ? 1.0 : easeOut((t - .75) / 2.9);
    _count = (_song.plays * counted).round();
    final drawn = _rings * counted;
    // Few plays spread out to the edge; many lie close together.
    final far = Offset(
      math.max(to.dx, width - to.dx),
      math.max(to.dy, height - to.dy),
    ).distance;
    final step = ((far - radius) / _rings).clamp(2.75, 15.0);
    final line = Paint()..style = PaintingStyle.stroke;
    final thick = mix(1.05, 2.6, ((step - 2.75) / 12).clamp(0.0, 1.0));
    canvas
      ..save()
      ..translate(at.dx, at.dy);
    for (var j = 0; j < drawn.ceil(); j++) {
      final shown = (drawn - j).clamp(0.0, 1.0);
      final wobble = stage.still ? 0 : math.sin(j * .3 - stage.now * 3.4) * 1.5;
      final r = radius + 9 + j * step + wobble - (1 - shown) * 10;
      final tenth = j % 10 == 9;
      final color = tenth ? _tenth : _ring;
      line
        ..color = color.withValues(alpha: color.a * shown * (tenth ? 1 : .8))
        ..strokeWidth = (tenth ? thick * 1.8 : thick) / r;
      canvas
        ..save()
        ..rotate(j * _twist + stage.now * .05)
        ..scale(r);
      if (stage.mornye) {
        canvas.drawCircle(Offset.zero, 1, line);
      } else {
        canvas.drawPath(_outline(j, r, step), line);
      }
      canvas.restore();
    }
    canvas.restore();
    // The row at the top stays readable over the rings.
    final row = Rect.fromLTRB(0, 0, width, stage.top + 26);
    canvas.drawRect(
      row,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, stage.top - 24),
          Offset(0, stage.top + 26),
          [page, page.withValues(alpha: 0)],
        ),
    );
    brush.square(
      _song.track.artwork,
      at,
      size * 2,
      empty: _ring,
      corner: mix(from.width * .17, size, moved.clamp(0.0, 1.0)),
      lean: stage.now * .22 * moved,
      width: RewindCovers.large,
    );

    // The words come with the sheet they are on.
    canvas.save();
    if (stage.wide) {
      // The phone's sheet, out of the side the words are on.
      final column = stage.words;
      final away = (1 - risen) * (column.width + 160) * (stage.rtl ? 1 : -1);
      final at = wordsAt.dy;
      canvas.translate(away, 0);
      brush.box(
        Rect.fromLTRB(
          stage.rtl ? column.left - 36 : -80,
          at - 44,
          stage.rtl ? width + 80 : column.right + 36,
          at + wordsHeight + 44,
        ),
        40,
        _panel,
      );
    } else {
      final top = height - _sheet;
      canvas.translate(0, _sheet * (1 - risen));
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(0, top, width, height + 80),
          topLeft: const Radius.circular(34),
          topRight: const Radius.circular(34),
        ),
        Paint()..color = _panel,
      );
    }
    paintWords(brush, t);
    canvas.restore();
  }
}

/// The song of one day's most plays: a tunnel of its own cover.
class ReplayPage extends RewindPage with RewindHeading {
  ReplayPage(super.tale);

  late final _replay = rewind.replay!;
  CoverHue get _hue => tale.hue(_replay.track.artwork, const Color(0xFFFF4FA3));

  @override
  Color get color => _hue.at(11, chroma: 30, turn: -24);
  @override
  Color get onColor => _hue.at(94, chroma: 12);
  Color get _accent => _hue.at(74, chroma: 62);
  Color get _edge => stage.mornye
      ? const Color(0x59FFFFFF)
      : _hue.at(82, chroma: 58, turn: 150);
  @override
  String? get picture => _replay.track.artwork;
  @override
  List<ListeningTrack> get music => [_replay.track];
  @override
  List<Color> get edges => [_edge, _accent];

  @override
  String get spoken =>
      '${l10n.listeningRewindReplayTitle}: ${_replay.track.title}, '
      '${_replay.track.artist}. '
      '${l10n.listeningRewindReplayBody(_replay.plays, tale.day(_replay.day))}';

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(l10n.listeningRewindReplayTitle, after: .25),
    RewindLine(
      _replay.track.title,
      size: 25,
      weight: FontWeight.w700,
      color: _accent,
      gap: 14,
      after: .6,
      least: 19,
      lines: 2,
    ),
    RewindLine(
      l10n.listeningRewindReplayBody(_replay.plays, tale.day(_replay.day)),
      size: 17,
      gap: 3,
      after: .7,
      lines: 3,
    ),
  ];

  /// The tunnel's opening.
  Rect get _mouth {
    final Size(:width, :height) = stage.size;
    if (stage.wide) {
      final room = stage.picture;
      return Rect.fromLTRB(room.left, stage.top + 8, room.right, height + 60);
    }
    return Rect.fromLTRB(
      0,
      math.max(height * .345, underWords + 26 * stage.k),
      width,
      height + 60,
    );
  }

  Offset get _center {
    final mouth = _mouth;
    return Offset(mouth.center.dx, mix(mouth.top, stage.height, .5));
  }

  /// The far end of the tunnel, which the next page comes out of.
  Offset get middle {
    layoutWords();
    return _center;
  }

  @override
  Path reveal(double f, RewindPage before) {
    if (before is! TopSongPage) return sunrise(f);
    final at = before.middle;
    final shape = stage.mornye ? SoftShape.circle : SoftShape.burst;
    return placePath(
      shape.path,
      at.dx,
      at.dy,
      reach * 1.4 * RewindPage.grow(f),
      f * 1.2,
    );
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final canvas = brush.canvas;
    final height = stage.height;
    final mouth = _mouth;
    final up = stage.rise(t, after: .12, stiffness: 95, damping: .8);
    final speed = stage.still ? 0.0 : t * 1.05;
    final top = mouth.top + (1 - up) * (height - mouth.top);
    final center = _center + Offset(0, (1 - up) * 200);
    final radius = math.min(mouth.width / 2, (height - mouth.top) * .8);
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(mouth.left, top, mouth.right, mouth.bottom),
          topLeft: Radius.circular(radius),
          topRight: Radius.circular(radius),
        ),
      )
      ..drawRect(mouth.inflate(60), Paint()..color = _hue.at(60, chroma: 60));
    final largest = math.max(mouth.width, height - mouth.top) * 1.55;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = _edge;
    for (var k = 0; k < 16; k++) {
      final deep = k - speed % 1;
      final side = largest * math.pow(.77, deep);
      if (side < 10) break;
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..rotate((deep * .17 + speed * .06) * (stage.rtl ? -1 : 1));
      final box = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: side, height: side),
        Radius.circular(side * .12),
      );
      canvas
        ..save()
        ..clipRRect(box);
      brush.cover(
        _replay.track.artwork,
        box.outerRect,
        empty: Color.lerp(_accent, page, .1 + (k % 3) * .18)!,
        width: RewindCovers.large,
      );
      canvas
        ..restore()
        ..drawRRect(box, line..strokeWidth = side * .012)
        ..restore();
    }
    canvas.restore();

    final plays = _replay.plays;
    final passed = speed * math.max(1, plays / 4.4);
    final count = stage.still
        ? plays
        : passed.floor().clamp(1, math.max(1, plays));
    final beat = stage.still || count >= plays
        ? 0.0
        : .12 * math.exp(-(passed % 1) * 5);
    final come = stage.rise(t, after: .7, stiffness: 190, damping: .5);
    final badge = (stage.wide ? 72.0 : 64.0) * come;
    brush
      ..fill(
        stage.mornye ? const Color(0xFFFFFFFF) : onColor,
        SoftShape.cookie12,
        center,
        badge * (1 + beat),
        stage.now * .3,
      )
      ..zoomed(
        '${tale.number(count)}×',
        center,
        badge * (plays > 99 ? .56 : .72),
        drawn: 46,
        color: color,
        opacity: come.clamp(0.0, 1.0),
      );
    paintWords(brush, t);
  }
}

/// The album of the most time swings away and always comes back.
class AlbumPage extends RewindPage with RewindHeading {
  AlbumPage(super.tale);

  late final _album = rewind.topAlbums.first;

  /// A replay from this album would give both pages one colour.
  double get _turn =>
      rewind.replay?.track.artwork == _album.artwork ||
          rewind.summary.tracks.first.track.artwork == _album.artwork
      ? 48
      : 0;
  CoverHue get _hue => tale.hue(_album.artwork, const Color(0xFF00604F));

  @override
  Color get color => _hue.at(33, chroma: 42, turn: _turn);
  @override
  Color get onColor => _hue.at(95, chroma: 10, turn: _turn);
  Color get _accent => _hue.at(84, chroma: 54, turn: _turn - 82);
  @override
  String? get picture => _album.artwork;
  @override
  List<ListeningTrack> get music => [
    for (final total in rewind.summary.tracks)
      if (_album.holds(total.track)) total.track,
  ];
  @override
  List<Color> get edges => [
    _hue.at(66, chroma: 66, turn: _turn + 160),
    _accent,
  ];
  @override
  double get told => 6;

  @override
  String get spoken =>
      '${l10n.listeningRewindTopAlbumTitle}: ${_album.album}, '
      '${_album.artist}, ${tale.minutesOf(_album.milliseconds)}';

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(
      l10n.listeningRewindTopAlbumTitle,
      size: 43,
      after: .5,
      lines: 4,
    ),
    RewindLine(
      _album.album,
      size: 25,
      weight: FontWeight.w700,
      color: _accent,
      gap: 14,
      after: .8,
      least: 19,
      lines: 2,
    ),
    RewindLine(_album.artist, size: 17, gap: 3, after: .88),
    RewindLine(
      tale.minutesOf(_album.milliseconds),
      size: 17,
      weight: FontWeight.w500,
      gap: 1,
      after: .94,
    ),
  ];

  @override
  Offset get wordsAt => stage.wide
      ? super.wordsAt
      : Offset(
          stage.words.left,
          stage.height - stage.bottom - 26 * stage.k - wordsHeight,
        );

  @override
  Path reveal(double f, RewindPage before) {
    final at = before is ReplayPage
        ? before.middle
        : Offset(stage.width / 2, stage.height * .6);
    final side = reach * 1.6 * math.pow(f, 1.6) + 60 * f;
    return placePath(_sleeve, at.dx, at.dy, side, -.9 * (1 - f));
  }

  static final _sleeve = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-.5, -.5, .5, .5),
        const Radius.circular(.16),
      ),
    );

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final Offset at;
    final double side;
    if (stage.wide) {
      final room = stage.picture;
      side = math.min(math.min(room.width, room.height - 8), 460);
      at = room.center;
    } else {
      final room = wordsAt.dy - 26 * stage.k - stage.top;
      side = math.min(math.min(room, stage.width - 32), 460);
      at = Offset(stage.width / 2, stage.top + room / 2);
    }
    final far = (stage.width - at.dx + side / 2) * 1.12;
    double away(double t) => stage.still
        ? 0
        : t < 0
        ? far
        : far * math.exp(-.62 * t) * (.5 + .5 * math.cos(t * 3.9));
    const trail = [(.34, .22), (.22, .4), (.11, .65), (.0, 1.0)];
    final now = away(t - .1);
    for (final (late, opacity) in trail) {
      final x = away(t - .1 - late);
      // The trail goes as the sleeve slows down.
      final seen = late == 0
          ? 1.0
          : (((x - now).abs() - 8) / 40).clamp(0.0, 1.0);
      if (seen <= 0) continue;
      brush.square(
        _album.artwork,
        at + Offset(stage.rtl ? -x : x, 0),
        side,
        empty: _accent,
        corner: stage.mornye ? 20 : 34,
        lean: x * .00028 * (stage.rtl ? -1 : 1),
        opacity: opacity * seen,
        width: RewindCovers.large,
      );
    }
    paintWords(brush, t);
  }
}
