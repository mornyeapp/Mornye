import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/listening_rewind/rewind_page.dart';

class _Door {
  const _Door(this.artist, this.box);

  final String artist;
  final Rect box;
}

/// New artists, each behind a door that swings open.
class DiscoveriesPage extends RewindPage with RewindHeading {
  DiscoveriesPage(super.tale);

  static const _colors = [
    Color(0xFF7C4DFF),
    Color(0xFFFFD9A8),
    Color(0xFFFF9100),
  ];
  static const _heights = [.86, 1.0, .8];

  late final int _total = rewind.newArtists.length;
  late final List<String> _shown = rewind.newArtists.take(3).toList();
  int _count = 0;

  @override
  Color get color => const Color(0xFF00B89F);
  @override
  Color get onColor => const Color(0xFF03231F);
  Color get _floor =>
      stage.mornye ? const Color(0x24FFFFFF) : const Color(0xFF009A85);
  static const _inside = Color(0xFF053B33);
  static const _light = Color(0xFF0A5A4E);
  @override
  String? get picture => tale.coverOf(_shown.first);
  @override
  List<ListeningTrack> get music => tale.songsOf(_shown);
  @override
  List<Color> get edges => const [Color(0xFF7C4DFF), Color(0xFFFFD9A8)];

  @override
  String get spoken =>
      '${l10n.listeningRewindNewArtistsBody(_total)}: ${_shown.join(', ')}';

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(
      l10n.listeningRewindNewArtistsBody(_total),
      live: () => l10n.listeningRewindNewArtistsBody(math.max(1, _count)),
      after: .25,
      lines: 3,
    ),
  ];

  List<_Door> get _doors {
    final count = _shown.length;
    final Rect room;
    if (stage.wide) {
      final picture = stage.picture;
      room = Rect.fromLTRB(
        picture.left,
        picture.top + 24,
        picture.right,
        stage.height - math.max(stage.bottom, 24) - 78,
      );
    } else {
      final column = stage.words;
      room = Rect.fromLTRB(
        column.left - 2,
        underWords + 30 * stage.k,
        column.right + 2,
        stage.height - stage.bottom - 96 * stage.k,
      );
    }
    final step = math.min(room.width / math.max(count, 2), 210.0);
    final wide = step * .92;
    final tallest = math.min(room.height, wide * 3.6);
    return [
      for (final (i, artist) in _shown.indexed)
        _Door(
          artist,
          Rect.fromLTWH(
            stage.flip(room.center.dx + (i - (count - 1) / 2) * step) -
                wide / 2,
            room.bottom - tallest * _heights[count == 1 ? 1 : i],
            wide,
            tallest * _heights[count == 1 ? 1 : i],
          ),
        ),
    ];
  }

  /// The door the page after this one opens.
  Rect get middleDoor {
    final doors = _doors;
    return doors[doors.length ~/ 2].box;
  }

  static Path arch(Rect box) => Path()
    ..addRRect(
      RRect.fromRectAndCorners(
        box,
        topLeft: Radius.circular(box.width / 2),
        topRight: Radius.circular(box.width / 2),
      ),
    );

  @override
  Path reveal(double f, RewindPage before) {
    final Size(:width, :height) = stage.size;
    final path = Path();
    const late = [.12, .0, .22];
    final third = width / 3;
    for (var i = 0; i < 3; i++) {
      final up =
          (height + third * .6) * smooth(segment(f, late[i], late[i] + .76));
      if (up < 1) continue;
      path.addPath(
        arch(Rect.fromLTWH(i * third - .5, height - up, third + 1, up + 30)),
        Offset.zero,
      );
    }
    return path;
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    _count = (_total * (stage.still ? 1 : easeOut((t - .3) / 1.9))).round();
    layoutWords();
    final canvas = brush.canvas;
    final doors = _doors;
    final Size(:width, :height) = stage.size;
    final floor = doors.first.box.bottom;
    canvas.drawRect(
      Rect.fromLTRB(0, floor, width, height),
      Paint()..color = _floor,
    );
    for (final (i, door) in doors.indexed) {
      final box = door.box;
      final at = 1 + i * .55;
      final open = stage.rise(t, after: at, stiffness: 52, damping: .6) * 1.3;
      final outline = arch(box);
      canvas
        ..save()
        ..clipPath(outline)
        ..drawRect(box, Paint()..color = _inside)
        // The light that falls in from the room.
        ..drawPath(
          Path()
            ..moveTo(box.left, floor)
            ..lineTo(box.left + 26, floor - 34)
            ..lineTo(box.right + 30, floor - 34)
            ..lineTo(box.right + 30, floor)
            ..close(),
          Paint()..color = _light,
        );
      final jump = stage.rise(t, after: at + .22, stiffness: 130, damping: .5);
      final size = box.width * .4;
      final hop = stage.still
          ? 0.0
          : math.sin((stage.now + i * .4) * 2.6).abs() *
                9 *
                (t - at - 1).clamp(0.0, 1.0);
      brush.shaped(
        tale.coverOf(door.artist),
        tale.shapeOf(door.artist),
        Offset(box.center.dx + 5, floor - 14 - size * jump - hop),
        size * jump.clamp(0.0, 1.3),
        turn: math.sin(stage.now * 1.3 + i) * .12,
        empty: _colors[i],
      );
      _leaf(canvas, box, open, _colors[i]);
      canvas.restore();
      final shown = stage.ramp(t, at + .3, .34);
      if (shown > 0) {
        final name = stage.text(
          door.artist,
          size: 15.5 * math.min(stage.textScale, 1.15),
          color: ink,
          weight: FontWeight.w700,
          maxWidth: box.width + 6,
          maxLines: 2,
          align: TextAlign.center,
        );
        final from = Offset(
          box.center.dx - name.width / 2,
          floor + 14 + (1 - easeOut(shown)) * 12,
        );
        if (shown < .99) {
          canvas.saveLayer(
            from & name.size,
            Paint()..color = Color.fromRGBO(0, 0, 0, shown),
          );
        }
        name.paint(canvas, from);
        if (shown < .99) canvas.restore();
      }
    }
    paintWords(brush, t);
  }

  /// The leaf of a door, turned [open] away around its left edge.
  void _leaf(Canvas canvas, Rect box, double open, Color color) {
    final cos = math.cos(open);
    final sin = math.sin(open);
    final eye = box.top + box.height * .62;
    final radius = box.width / 2;
    Offset map(double x, double y) {
      final far = 1 - x / box.width * sin * .2;
      return Offset(box.left + x * cos * far, eye + (y - eye) * far);
    }

    final leaf = Path();
    for (var i = 0; i <= 24; i++) {
      final angle = math.pi + i / 24 * math.pi;
      final point = map(
        radius + math.cos(angle) * radius,
        box.top + radius + math.sin(angle) * radius,
      );
      i == 0
          ? leaf.moveTo(point.dx, point.dy)
          : leaf.lineTo(point.dx, point.dy);
    }
    final foot = map(box.width, box.bottom);
    final hinge = map(0, box.bottom);
    leaf
      ..lineTo(foot.dx, foot.dy)
      ..lineTo(hinge.dx, hinge.dy)
      ..close();
    final knob = map(box.width * .82, box.top + box.height * .6);
    canvas
      ..drawPath(leaf, Paint()..color = color)
      ..drawPath(
        leaf,
        Paint()..color = Color.fromRGBO(3, 35, 31, .42 * sin.clamp(0.0, 1.0)),
      )
      ..drawOval(
        Rect.fromCenter(
          center: knob,
          width: math.max(.2, 12 * cos.abs()),
          height: 12,
        ),
        Paint()..color = const Color(0xFF03231F),
      );
  }
}

/// The colours of one artist in the ranking and on the artist's own page.
mixin _ArtistTones on RewindPage {
  static const _fallback = [
    Color(0xFFB03060),
    Color(0xFFFFB45A),
    Color(0xFF38DCF8),
    Color(0xFFFBD54F),
    Color(0xFF7FB9A5),
  ];

  CoverHue hueOf(int rank) {
    final cover = tale.coverOf(rewind.topArtists[rank].key);
    final hue = tale.hue(cover, _fallback[rank]);
    // Two neighbours with one hue would melt into one band.
    if (rank == 0) return hue;
    final before = hueOf(rank - 1);
    final apart = ((hue.hue - before.hue + 540) % 360 - 180).abs();
    return apart < 24 ? CoverHue(hue.hue + 42, hue.chroma) : hue;
  }

  Color bandOf(int rank) => rank == 0
      ? hueOf(0).at(20, chroma: 48)
      : hueOf(rank).at(rank.isEven ? 76 : 84, chroma: 56);
  Color onBandOf(int rank) =>
      rank == 0 ? hueOf(0).at(94, chroma: 14) : hueOf(rank).at(13, chroma: 26);

  /// What covers the first artist until its page, and marks it there.
  Color get gold => hueOf(0).at(79, chroma: 72, turn: 62);

  /// The first artist's shape, still covered until [shown].
  void paintFirst(RewindBrush brush, Offset at, double radius, double shown) {
    final name = rewind.topArtists.first.key;
    final beat = stage.still
        ? 0.0
        : math.exp(-((stage.now % .55) / .55) * 5) * .06 * (1 - shown);
    final size = radius * (1 + beat);
    final turn = stage.now * .35;
    final shape = tale.shapeOf(name);
    brush.fill(gold, shape, at, size, turn);
    if (shown <= 0) return;
    final canvas = brush.canvas..save();
    if (shown < 1) {
      canvas.clipPath(
        Path()
          ..addOval(Rect.fromCircle(center: at, radius: size * 1.2 * shown)),
      );
    }
    brush.shaped(
      tale.coverOf(name),
      shape,
      at,
      size,
      turn: turn,
      empty: gold,
      width: RewindCovers.large,
    );
    canvas.restore();
  }
}

/// The artists from the fifth up to the first, who stays covered.
class ArtistsPage extends RewindPage with RewindHeading, _ArtistTones {
  ArtistsPage(super.tale);

  late final int _count = math.min(5, rewind.topArtists.length);

  @override
  Color get color => const Color(0xFF1D1A2B);
  @override
  Color get onColor => const Color(0xFFF7F2FF);
  @override
  Color get forwardInk {
    if (!stage.wide) return rowInk;
    final middle = stage.height / 2;
    for (var rank = 0; rank < _count; rank++) {
      if (band(rank).top <= middle) return onBandOf(rank);
    }
    return rowInk;
  }

  @override
  String? get picture => tale.coverOf(rewind.topArtists[1].key);
  // The first artist has the next page.
  @override
  List<ListeningTrack> get music => tale.songsOf([
    for (final artist in rewind.topArtists.take(_count).skip(1)) artist.key,
  ]);
  @override
  List<Color> get edges => const [Color(0xFFFFD9A8), Color(0xFF7C4DFF)];

  @override
  String get spoken => [
    l10n.listeningRewindArtistsTitle,
    for (var i = _count - 1; i > 0; i--)
      '${i + 1}. ${rewind.topArtists[i].key}',
  ].join('. ');

  @override
  List<RewindLine> get lines => [
    RewindLine.headline(l10n.listeningRewindArtistsTitle),
  ];

  /// The band of the artist at [rank], from the first at the foot.
  Rect band(int rank) {
    const shares = [.36, .19, .165, .15, .135];
    final from = stage.wide ? (stage.rtl ? 0.0 : stage.picture.left) : 0.0;
    final to = stage.wide && stage.rtl ? stage.picture.right : stage.width;
    final top = stage.wide ? stage.top + 14 : underWords + 26 * stage.k;
    final room = stage.height - top;
    final sum = shares.take(_count).fold(0.0, (sum, share) => sum + share);
    var y = top;
    for (var i = _count - 1; i > rank; i--) {
      y += room * shares[i] / sum;
    }
    return Rect.fromLTRB(from, y, to, y + room * shares[rank] / sum);
  }

  Offset faceOf(int rank) {
    final box = band(rank);
    // Beside the arrow of a computer's window, not under it.
    final wanted = rank == 0 || stage.arrows > 0
        ? math.max(102.0, stage.arrows + 46)
        : 52.0;
    final inset = math.min(wanted, box.width * .28);
    return Offset(
      stage.rtl ? box.left + inset : box.right - inset,
      box.center.dy - (rank == 0 ? stage.bottom * .3 : 0),
    );
  }

  double get firstRadius => math.min(band(0).height * .37, 150);

  @override
  bool opensFrom(RewindPage before) => before is DiscoveriesPage;

  @override
  Path reveal(double f, RewindPage before) {
    if (before is! DiscoveriesPage) return sunrise(f);
    // Through the open door in the middle.
    final door = before.middleDoor;
    final along = smooth(f);
    final Size(:width, :height) = stage.size;
    return DiscoveriesPage.arch(
      Rect.fromLTRB(
        mix(door.left, -24, along),
        mix(door.top, -width * .52, along),
        mix(door.right, width + 24, along),
        mix(door.bottom, height + 60, along),
      ),
    );
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    final canvas = brush.canvas;
    for (var rank = _count - 1; rank >= 0; rank--) {
      final order = _count - 1 - rank;
      final come = stage.rise(
        t,
        after: .36 + order * .4 + (rank == 0 ? .25 : 0),
        stiffness: 120,
        damping: .72,
      );
      if (come <= 0) continue;
      final box = band(rank);
      final side = order.isOdd && !stage.wide ? -1.0 : 1.0;
      final away = (1 - come) * (box.width + 60) * side * (stage.rtl ? -1 : 1);
      canvas
        ..save()
        ..translate(away, 0);
      final full = Rect.fromLTRB(
        box.left - (stage.wide && !stage.rtl ? 0 : 60),
        box.top - .5,
        box.right + (stage.wide && stage.rtl ? 0 : 60),
        box.bottom + (rank == 0 ? 60 : .5),
      );
      // In a wide window the bands end round, like a stack of tabs.
      stage.wide
          ? canvas.drawRRect(
              RRect.fromRectAndCorners(
                full,
                topLeft: Radius.circular(!stage.rtl && order == 0 ? 34 : 0),
                topRight: Radius.circular(stage.rtl && order == 0 ? 34 : 0),
              ),
              Paint()..color = bandOf(rank),
            )
          : canvas.drawRect(full, Paint()..color = bandOf(rank));
      final face = faceOf(rank);
      final ink = onBandOf(rank);
      final start = stage.wide ? 28.0 : stage.words.left;
      final left = stage.wide ? box.left + start : start;
      final x = stage.rtl
          ? (stage.wide ? box.right - start : stage.words.right)
          : left;
      if (rank == 0) {
        final size = math.min(box.height * .66, 150.0);
        brush.text(
          '1',
          Offset(x, face.dy),
          size: size,
          color: ink,
          weight: FontWeight.w900,
          tracking: 0,
        );
        paintFirst(brush, face, firstRadius, 0);
      } else {
        final size = mix(28, 22, (rank - 1) / 3) * math.min(1, stage.k * 1.05);
        final radius = math.min(box.height * .38, 46.0);
        final indent = 38.0;
        brush
          ..text(
            '${rank + 1}',
            Offset(x + away * .15, box.center.dy),
            size: size,
            color: ink,
            weight: FontWeight.w800,
          )
          ..text(
            rewind.topArtists[rank].key,
            Offset(
              x + (stage.rtl ? -indent : indent) + away * .3,
              box.center.dy,
            ),
            size: size,
            least: 16,
            maxWidth: math.max(60, (face.dx - x).abs() - indent - radius - 12),
            color: ink,
            weight: FontWeight.w700,
            tracking: -.03,
          )
          ..shaped(
            tale.coverOf(rewind.topArtists[rank].key),
            tale.shapeOf(rewind.topArtists[rank].key),
            face + Offset(away * .5, 0),
            radius,
            turn: (order.isOdd ? -1 : 1) * stage.now * .25,
            empty: ink.withValues(alpha: .3),
          );
      }
      canvas.restore();
    }
    paintWords(brush, t);
  }
}

/// The first artist, out from under the cover.
class TopArtistPage extends RewindPage with RewindHeading, _ArtistTones {
  TopArtistPage(super.tale);

  late final _artist = rewind.topArtists.first;
  final _move = StageSpring(0, stiffness: 62, damping: .72);
  final _share = StageSpring(0, stiffness: 24, damping: .9);
  ({Offset at, double radius})? _from;

  @override
  Color get color => bandOf(0);
  @override
  Color get onColor => onBandOf(0);
  @override
  String? get picture => tale.coverOf(_artist.key);
  @override
  List<ListeningTrack> get music => tale.songsOf([_artist.key]);
  @override
  double get seconds => 6;
  @override
  double get told => 4;

  @override
  String get spoken =>
      '${l10n.listeningRewindTopArtistTitle}: ${_artist.key}. '
      '${l10n.listeningRewindArtistShare(rewind.topArtistShare)}, '
      '${tale.minutesOf(_artist.value)}';

  @override
  List<RewindLine> get lines => [
    RewindLine(l10n.listeningRewindTopArtistTitle, size: 18, after: .5),
    RewindLine(
      _artist.key,
      size: stage.wide ? 72 : 80,
      least: 30,
      lines: 3,
      weight: FontWeight.w800,
      height: .94,
      tracking: -.04,
      gap: 4,
      after: .58,
    ),
    RewindLine(
      l10n.listeningRewindArtistShare(rewind.topArtistShare),
      size: 18,
      gap: 58,
      after: 1.2,
      lines: 2,
    ),
    RewindLine(
      tale.minutesOf(_artist.value),
      size: 18,
      weight: FontWeight.w500,
      gap: 2,
      after: 1.29,
    ),
  ];

  @override
  Offset get wordsAt => stage.wide
      ? super.wordsAt
      : Offset(
          stage.words.left,
          stage.height - stage.bottom - 28 * stage.k - wordsHeight,
        );

  /// The foot of the name, over the share.
  double get _underName => underWords - words.heightFrom(2) - 58;

  @override
  bool opensFrom(RewindPage before) => before is ArtistsPage;

  @override
  Path reveal(double f, RewindPage before) {
    if (before is! ArtistsPage) return sunrise(f);
    final box = before.band(0);
    final along = smooth(f);
    return Path()..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          mix(box.left, -1, along),
          mix(box.top, -1, along),
          mix(box.right, stage.width + 1, along),
          stage.height + 1,
        ),
        Radius.circular(stage.wide ? 34 * (1 - along) : 0),
      ),
    );
  }

  @override
  void enter(RewindPage? before) {
    // Where the page before left the artist.
    _from = before is ArtistsPage
        ? (at: before.faceOf(0), radius: before.firstRadius)
        : null;
    _move.jump(0);
    _share.jump(0);
  }

  @override
  void paint(RewindBrush brush, double t, double entered) {
    layoutWords();
    _move
      ..target = 1
      ..step(stage.frame);
    _share
      ..target = t > .9 || stage.still ? rewind.topArtistShare / 100 : 0
      ..step(stage.frame);
    final Offset to;
    final double radius;
    if (stage.wide) {
      final room = stage.picture;
      to = room.center;
      radius = math.min(room.shortestSide / 2 - 4, 270);
    } else {
      final room = wordsAt.dy - 20 - stage.top;
      radius = math.min(math.min(room / 2, stage.width * .56), 290);
      to = Offset(
        stage.width - math.min(stage.width * .5, radius * .86),
        stage.top + room / 2,
      );
    }
    final from =
        _from ?? (at: to + Offset(0, radius * .4), radius: radius * .3);
    paintFirst(
      brush,
      Offset.lerp(from.at, to, _move.value)!,
      mix(from.radius, radius, _move.value),
      stage.still ? 1 : smooth((t - .22) / .7),
    );
    final shown = stage.ramp(t, .5, .34);
    if (shown > 0) {
      final column = stage.words;
      final y = _underName + 30;
      final canvas = brush.canvas..save();
      if (stage.rtl) {
        canvas
          ..translate(column.left + column.right, 0)
          ..scale(-1, 1);
      }
      brush.wave(
        Rect.fromLTRB(column.left + 3, y - 4, column.right - 3, y + 4),
        math.max(.02, _share.value),
        gold.withValues(alpha: shown),
        ink.withValues(alpha: .25 * shown),
      );
      canvas.restore();
    }
    paintWords(brush, t);
  }
}
