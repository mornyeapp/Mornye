import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';

/// Folders, servers, other devices and spoken audio.
class LibraryPictures {
  LibraryPictures(this.kit);

  final PictureCanvas kit;

  PictureFacts get _facts => kit.facts;

  // ---- folders

  int? _count;
  double _last = 0;
  double _drift = 0;

  /// The Library's covers in rows that pass each other. A scan runs over them
  /// as a wave, and songs that were added pop up.
  void folders(Rect room, double open) {
    const gap = 8.0;
    final size = clamped(room.height / 2.25, 48, 112);
    final cell = size + gap;
    final columns = (room.width / cell).ceil() + 2;
    // A row runs through the tile's centre. The open picture centres
    // the gap between two rows. Bring more rows in from beyond the edges.
    final origin = room.center.dy - (1 + open * .5) * cell;
    final firstRow = ((room.top - size / 2 - origin) / cell).ceil();
    final lastRow = ((room.bottom + size / 2 - origin) / cell).floor();

    // Keep the distance in cells. A resize mustn't reapply all the
    // seconds of drift so far at a different cover size.
    if (_last != kit.now) {
      _drift =
          (_drift + (kit.now - _last) * 7 / cell) %
          (PictureCanvas.coverCount * 3);
      _last = kit.now;
    }

    final added = kit.spring('songs added', 0, stiffness: 120, damping: .5);
    final count = _facts.songCount;
    if (count != null && _count != null && count > _count!) {
      kit.nudge('songs added', 1);
    }
    _count = count ?? _count;

    final scanning = clamped(kit.flag('scanning', _facts.scanning));
    final sweep = mix(-60, room.width + 60, kit.now % 1.8 / 1.6);
    for (var row = firstRow; row <= lastRow; row++) {
      final y = origin + row * cell;
      final moved = row.isOdd ? _drift : -_drift;
      final first = (-moved).floor();
      for (var i = -1; i < columns; i++) {
        final column = i + first;
        final x = room.left + (column + moved) * cell + size / 2;
        if (x + cell / 2 < room.left || x - cell / 2 > room.right) continue;
        final away = (x - room.left - sweep) / 46;
        final wave = scanning * math.exp(-away * away);
        final pop = (column + row) % 3 == 0 ? added : 0;
        kit.cover(
          (column * 5 + row * 7) % PictureCanvas.coverCount,
          x,
          y,
          size / 2 * (1 + .1 * wave - .6 * pop),
          corner: mix(14, 26, wave),
        );
      }
    }
    if (count != null) {
      final words = _facts.words;
      kit.caption(
        room,
        open,
        'songs',
        '${words.songs(count)} · ${words.allSources}',
      );
    }
  }

  // ---- network

  /// A server at home that sends songs to this device; without one saved its
  /// lights are off.
  void network(Rect room, double open) {
    final scheme = kit.scheme;
    final y = room.top + room.height * .47;
    final size = math.min(room.height * .2, room.width * .135);
    final server = room.left + room.width * .24;
    final own = room.left + room.width * .75;
    final running = clamped(kit.flag('server', _facts.servers > 0));
    final phone = !kit.look.computer;
    final from = server + size * 1.3;
    final to = own - size * (phone ? .9 : 1.5);
    final small = _dotScale(size, to - from);
    final dots = _dotsIn(to - from, small, 9);
    for (var i = 0; i < dots && running > .01; i++) {
      final along = (i / dots + kit.now * .16) % 1;
      kit.dot(
        mix(from, to, along),
        y + math.sin(along * fullTurn * 1.5 + kit.now * 2) * 7 * small,
        (4 * math.sin(along * math.pi) + 1.5) * running * small,
        scheme.primary,
      );
    }
    for (var i = 0; i < 3; i++) {
      final top = y - size + i * size * .7;
      final lit = running > .5 && math.sin(kit.now * 5 + i * 2) > -.2;
      kit
        ..box(
          server - size,
          top,
          size * 2,
          size * .58,
          size * .2,
          scheme.surface,
        )
        ..dot(
          server - size * .68,
          top + size * .29,
          size * .1,
          lit ? scheme.primary : scheme.outlineVariant,
        )
        ..box(
          server - size * .4,
          top + size * .23,
          size * 1.1,
          size * .12,
          4,
          scheme.outlineVariant,
        );
    }
    _device(own, y, size, phone: phone);
  }

  /// Dots shrink with a tile's drawing and with the [way] they have.
  static double _dotScale(double size, double way) =>
      clamped(math.min(size / 40, way / 70), .4, 1);

  /// How many dots stay apart on the [way], [most] at the most.
  static int _dotsIn(double way, double scale, int most) =>
      clamped((way / (12 * scale)).floorToDouble(), 2, most.toDouble()).toInt();

  void _device(double x, double y, double size, {required bool phone}) {
    final scheme = kit.scheme;
    void lines(double left, double top, double long, double short) => kit
      ..box(left, top, size * long, size * .14, 4, scheme.onSurface)
      ..box(
        left,
        top + size * .24,
        size * short,
        size * .1,
        4,
        scheme.outlineVariant,
      );
    if (phone) {
      kit
        ..box(
          x - size * .56,
          y - size * 1.08,
          size * 1.12,
          size * 2.16,
          size * .24,
          scheme.surface,
        )
        ..cover(2, x, y - size * .3, size * .42, corner: size * .14);
      lines(x - size * .42, y + size * .32, .6, .4);
      return;
    }
    kit
      ..box(
        x - size * 1.12,
        y - size * .8,
        size * 2.24,
        size * 1.5,
        size * .18,
        scheme.surface,
      )
      ..box(
        x - size * 1.4,
        y + size * .78,
        size * 2.8,
        size * .16,
        8,
        scheme.surface,
      )
      ..cover(2, x - size * .5, y - size * .05, size * .42, corner: size * .12);
    lines(x + size * .1, y - size * .28, .8, .5);
  }

  // ---- devices

  /// This device and the other one. While they are connected a song goes from
  /// one to the other. On a computer this is the tile alone: the open page
  /// shows the devices themselves.
  void devices(Rect room, double open) => kit.faded(
    kit.look.computer ? 1 - segment(open, .35, .8) : 1,
    () => _devices(room, open),
  );

  void _devices(Rect room, double open) {
    final scheme = kit.scheme;
    final y = room.top + room.height * mix(.53, .47, open);
    final here = kit.look.computer;
    final connected = clamped(kit.flag('connected', _facts.deviceConnected));
    final paired = clamped(kit.flag('paired', _facts.devices > 0));
    final other = paired > .01 && _facts.deviceIsPhone;
    final leftPhone = !here && other;
    final rightPhone = !here || _facts.devices == 0 || other;
    // Two computers are wide, so they stand further apart and are smaller.
    final wide = !leftPhone && !rightPhone;
    final size = math.min(
      math.min(
        room.height * mix(.34, .24, open),
        room.width * (wide ? .115 : mix(.155, .13, open)),
      ),
      66.0,
    );
    final left = room.left + room.width * (wide ? .23 : .3);
    final right = room.left + room.width * (wide ? .77 : .76);
    final start = left + size * (leftPhone ? .8 : 1.5);
    final end = right - size * (rightPhone ? .8 : 1.5);
    final small = _dotScale(size, end - start);
    final dots = _dotsIn(end - start, small, 5);
    kit.faded(connected, () {
      for (var i = 0; i < dots; i++) {
        final along = (i / dots + kit.now * .22) % 1;
        kit.dot(
          mix(start, end, along),
          y - math.sin(along * math.pi) * 16 * small,
          (3.5 * math.sin(along * math.pi) + 1.5) * small,
          scheme.primary,
        );
      }
    });
    // A computer stands on the left, whichever of the two this is.
    void device(double x, {required bool own, required bool phone}) =>
        kit.faded(
          own ? 1 : mix(.4, 1, paired),
          () => _device(x, y, size, phone: phone),
        );
    device(left, own: here, phone: leftPhone);
    device(right, own: !here, phone: rightPhone);
    if (connected < .02) return;
    final along = smooth((math.sin(kit.now * 1.3) + .8) / 1.6);
    // From where the one shows its cover to where the other does.
    Offset coverOf(double x, {required bool phone}) => phone
        ? Offset(x, y - size * .3)
        : Offset(x - size * .5, y - size * .05);
    final from = coverOf(left, phone: leftPhone);
    final to = coverOf(right, phone: rightPhone);
    kit.cover(
      0,
      mix(from.dx, to.dx, along),
      mix(from.dy, to.dy, along) - math.sin(along * math.pi) * size * .7,
      size * .44 * connected,
      round: math.sin(along * math.pi),
      turn: kit.now,
    );
  }

  // ---- spoken

  /// The shows and books followed, with what waits to be heard.
  void spoken(Rect room, double open) {
    final scheme = kit.scheme;
    final size = math.min(
      math.min(room.height * mix(.37, .27, open), room.width * .17),
      88.0,
    );
    final x = room.center.dx;
    final y = room.top + room.height * mix(.52, .48, open);
    // The badge keeps its size until the covers are smaller than it.
    final badge = clamped(size / 50, .5, 1);
    final shown = kit.flag('episodes', _facts.looksForEpisodes);
    final looks = shown * badge;
    final badgeX = x + size * .8;
    final badgeY = y + size * .8;
    for (final (side, place) in const [(-1, 1), (1, 2), (0, 0)]) {
      kit.cover(
        place + 4,
        x + side * size * 1.42,
        y + side.abs() * size * .1,
        size * (side == 0 ? 1 : .8),
        corner: math.min(22, size * .36),
        bite: side == 0 ? (x: badgeX, y: badgeY, radius: 26 * looks) : null,
      );
    }
    kit
      ..shape(
        SoftShape.cookie9,
        badgeX,
        badgeY,
        21 * looks,
        scheme.primary,
        kit.now * .3,
      )
      ..faded(shown, () {
        final waiting = _facts.newEpisodes;
        if (waiting > 0 && !_facts.downloadsEpisodes) {
          kit.text(
            waiting > 9 ? '9+' : '$waiting',
            badgeX,
            badgeY + 6.5 * badge,
            (waiting > 9 ? 16 : 19) * badge,
            740,
            scheme.onPrimary,
            centered: true,
          );
        } else {
          kit.glyph(
            _facts.downloadsEpisodes ? Icons.download : Icons.podcasts,
            badgeX,
            badgeY,
            21 * badge,
            scheme.onPrimary,
          );
        }
      });
  }
}
