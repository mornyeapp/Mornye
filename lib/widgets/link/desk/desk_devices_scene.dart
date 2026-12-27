import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/widgets/link/desk/desk_devices.dart';
import 'package:mornye/widgets/link/desk/desk_devices_room.dart';
import 'package:mornye/widgets/link/link_device_picture.dart';

/// Where the music plays.
enum DeskPlace { computer, phone, both }

/// What the picture shows right now.
@immutable
class DeskDevicesView {
  const DeskDevicesView({
    required this.place,
    required this.awake,
    required this.hasSong,
    required this.playing,
    this.phones = const [],
    this.front,
    this.arriving,
    this.button = false,
  });

  final DeskPlace place;

  /// Whether this computer shares at all.
  final bool awake;
  final bool hasSong;
  final bool playing;
  final List<DeskPhone> phones;
  final DeskPhone? front;

  /// The phone that is still on its way into the picture.
  final String? arriving;

  /// Whether a button stands under the pair.
  final bool button;

  bool get empty => phones.isEmpty;
}

/// A device in the picture on its springs. Its place is measured from the
/// middle of the pair, in units of the pair's scale.
class DeskBody {
  DeskBody(this.look, {double x = 104, double y = 0, double radius = 62})
    : x = StageSpring(x, stiffness: 150, damping: .72),
      y = StageSpring(y, stiffness: 150, damping: .78),
      radius = StageSpring(radius, stiffness: 170, damping: .62);

  LinkDeviceLook look;
  final StageSpring x;
  final StageSpring y;
  final StageSpring radius;
  final lit = StageSpring(0, stiffness: 90, damping: 1);
  final reached = StageSpring(1, stiffness: 90, damping: 1);
  final hover = StageSpring(0, stiffness: 300, damping: .8);
  final glyph = LinkGlyph();
  final playGlyph = LinkGlyph();
  double turn = 0;
  bool hidden = false;

  late final springs = [x, y, radius, lit, reached, hover];

  /// Its radius while the pointer is on it.
  double get size => radius.value * (1 + hover.value * .05);

  void dispose() {
    glyph.dispose();
    playGlyph.dispose();
  }
}

/// Every spring of the picture and what they aim for.
class DeskDevicesScene extends ChangeNotifier {
  final computer = DeskBody(deskComputerLook, x: -84, radius: 78);
  final phones = <String, DeskBody>{};

  /// Phones that were removed and are still shrinking.
  final leaving = <DeskBody>[];

  final awake = StageSpring(1, stiffness: 60, damping: 1);
  final empty = StageSpring(1, stiffness: 120, damping: .9);
  final joined = StageSpring(0, stiffness: 130, damping: .72);
  final alone = StageSpring(0, stiffness: 120, damping: .9);
  final column = StageSpring(0, stiffness: 120, damping: .9);
  final hop = StageSpring(1, stiffness: 260, damping: .5);
  final freeHover = StageSpring(0, stiffness: 260, damping: .8);
  final artIn = StageSpring(1, stiffness: 130, damping: .85);

  /// The cover, twice: apart only on the way to both devices. 0 is this
  /// computer and 1 the phone.
  final covers = [
    StageSpring(0, stiffness: 62, damping: .8),
    StageSpring(0, stiffness: 62, damping: .8),
  ];

  /// From the phone that was in front to the one that is.
  final handed = StageSpring(1, stiffness: 62, damping: .8);
  final _plus = LinkGlyph();

  DeskDevicesView? view;
  DeskDevicesRoom? room;
  DeskBody? front;
  DeskBody? _before;
  double clock = 0;

  /// The seconds the free place still moves by itself.
  double drift = 0;

  Iterable<DeskBody> get _bodies => [computer, ...phones.values, ...leaving];
  List<StageSpring> get _own => [
    awake,
    empty,
    joined,
    alone,
    column,
    hop,
    freeHover,
    artIn,
    handed,
    ...covers,
  ];

  void show(DeskDevicesView next, DeskDevicesRoom room, {bool jump = false}) {
    final first = view == null;
    final scaled = this.room != room;
    view = next;
    this.room = room;
    final on = next.awake;
    final place = next.place;
    final ids = {for (final phone in next.phones) phone.id};
    for (final id in [...phones.keys]) {
      if (ids.contains(id)) continue;
      final body = phones.remove(id)!;
      if (body == front) front = null;
      if (body == _before) _before = null;
      body.radius.target = 0;
      leaving.add(body);
    }
    final playsHere = place != DeskPlace.phone;
    final playsThere = place != DeskPlace.computer;
    computer
      ..x.target = next.empty || !on
          ? -84
          : switch (place) {
              DeskPlace.computer => -76,
              DeskPlace.phone => -104,
              DeskPlace.both => -80,
            }
      ..radius.target = !on
          ? 64
          : next.empty
          ? 78
          : switch (place) {
              DeskPlace.computer => 94,
              DeskPlace.phone => 62,
              DeskPlace.both => 84,
            }
      ..y.target = on ? 0 : 6
      ..lit.target = next.hasSong && on && playsHere ? 1 : 0;
    empty.target = next.empty ? 1 : 0;
    awake.target = on ? 1 : 0;
    joined.target = place == DeskPlace.both && !next.empty ? 1 : 0;
    alone.target = next.button ? 0 : 1;
    covers[0].target = place == DeskPlace.phone ? 1 : 0;
    covers[1].target = place == DeskPlace.computer ? 0 : 1;
    final waits = next.phones.where((phone) => phone.id != next.front?.id);
    column.target = room.tight && waits.isNotEmpty ? 1 : 0;

    var slot = 0;
    for (final phone in next.phones) {
      final main = phone.id == next.front?.id;
      final known = phones[phone.id];
      final body = phones[phone.id] ??= DeskBody(phone.look);
      body
        ..look = phone.look
        ..lit.target = main && next.hasSong && playsThere ? 1 : 0
        ..reached.target = phone.connected || !on ? 1 : 0;
      if (main) {
        body
          ..x.target = !on
              ? 84
              : switch (place) {
                  DeskPlace.computer => 104,
                  DeskPlace.phone => 76,
                  DeskPlace.both => 80,
                }
          ..y.target = on ? 0 : 6
          ..radius.target = !on
              ? 50
              : switch (place) {
                  DeskPlace.computer => 62,
                  DeskPlace.phone => 94,
                  DeskPlace.both => 84,
                };
        if (front != body) {
          _before = front;
          handed
            ..value = _before == null ? 1 : 0
            ..target = 1
            ..velocity = 0;
          front = body;
        }
      } else {
        final (at, radius) = room.waiting(slot++);
        final scale = room.pairScale(column.target);
        body
          ..x.target = (at.dx - room.pairX(column.target)) / scale
          ..y.target = (at.dy - room.pairY(alone.target, scale)) / scale
          ..radius.target = radius / scale;
      }
      final hides = phone.id == next.arriving;
      if (known == null || (hides != body.hidden)) {
        for (final spring in [body.x, body.y, body.radius, body.lit]) {
          spring.jump(spring.target);
        }
        // One that joins without flying in grows where it stands.
        if (known == null && !hides && !first) body.radius.value = 0;
        if (known != null && !hides) body.radius.velocity = 60 / room.scale;
      }
      body.hidden = hides;
    }
    if (first || jump || scaled) _settle();
    revision++;
  }

  /// Counts what [show] was given: it is called while the picture builds and
  /// cannot tell anybody.
  int revision = 0;

  /// Everything where it is going, at once.
  void settle() {
    _settle();
    notifyListeners();
  }

  void _settle() {
    for (final body in _bodies) {
      for (final spring in body.springs) {
        spring.jump(spring.target);
      }
    }
    for (final spring in _own) {
      spring.jump(spring.target);
    }
    _dropLeft();
  }

  void _dropLeft() => leaving.removeWhere((body) {
    final gone = body.radius.value < 1;
    if (gone) body.dispose();
    return gone;
  });

  /// Moves on by [seconds]. True while something is on its way.
  bool step(double seconds) {
    var moving = false;
    clock += seconds;
    drift = math.max(0, drift - seconds);
    final view = this.view;
    for (final body in _bodies) {
      for (final spring in body.springs) {
        spring.step(seconds);
        moving |= !spring.isResting;
      }
      if (view != null && view.playing && body.lit.target > 0) {
        body.turn += seconds * .16;
      }
    }
    for (final spring in _own) {
      spring.step(seconds);
      moving |= !spring.isResting;
    }
    _dropLeft();
    notifyListeners();
    return moving;
  }

  // Measures on their way.
  double get scale => room!.pairScale(column.value);
  double get middle => room!.pairX(column.value);
  double get line => room!.pairY(alone.value, scale);
  Offset at(DeskBody body) =>
      Offset(middle + body.x.value * scale, line + body.y.value * scale);

  /// The phone's end of the cover's way, as one phone hands over to another.
  ({Offset at, double size, double turn, SoftOutline shape})? get _there {
    final front = this.front;
    if (front == null) return null;
    final before = _before;
    final along = handed.value;
    if (before == null || (along - 1).abs() < .002) {
      return (
        at: at(front),
        size: front.size,
        turn: front.turn,
        shape: front.look.shape,
      );
    }
    final part = along.clamp(0.0, 1.0);
    return (
      at:
          Offset.lerp(at(before), at(front), along)! -
          Offset(0, math.sin(part * math.pi) * 30 * scale),
      size: mix(before.size, front.size, along),
      turn: mix(before.turn, front.turn, part),
      shape: linkShapeBetween(before.look.shape, front.look.shape, part),
    );
  }

  // Where things will stand, for the controls over them and for a phone on
  // its way from elsewhere.
  double get _targetScale => room!.pairScale(column.target);
  Offset target(DeskBody body) {
    final scale = _targetScale;
    return Offset(
      room!.pairX(column.target) + body.x.target * scale,
      room!.pairY(alone.target, scale) + body.y.target * scale,
    );
  }

  double get targetScale => _targetScale;
  double get targetLine => room!.pairY(alone.target, _targetScale);
  double get freeX => room!.pairX(column.target) + 88 * _targetScale;

  (Offset, double) placeOf(String deviceId) {
    final body = phones[deviceId];
    if (body != null) return (target(body), body.radius.target * _targetScale);
    if (view!.empty) return (Offset(freeX, targetLine), 70 * _targetScale);
    return room!.waiting(phones.length - 1);
  }

  @override
  void dispose() {
    for (final body in _bodies) {
      body.dispose();
    }
    _plus.dispose();
    super.dispose();
  }
}

/// The colours the picture takes from the theme.
@immutable
class DeskDevicesColors {
  DeskDevicesColors(this.scheme)
    : light = scheme.brightness == Brightness.light;

  final ColorScheme scheme;
  final bool light;

  Color get away => light ? const Color(0xFFB9C5EC) : const Color(0xFF4B6096);
  Color get awayInk =>
      light ? const Color(0xFF7283BA) : const Color(0xFF93A7DC);
  Color get asleep => light ? const Color(0xFFCFCFD8) : const Color(0xFF3C3E45);
  Color get asleepInk =>
      light ? const Color(0xFF6D6E79) : const Color(0xFF8F919C);

  @override
  bool operator ==(Object other) =>
      other is DeskDevicesColors && other.scheme == scheme;
  @override
  int get hashCode => scheme.hashCode;
}

/// Draws the computer, its phones and the cover of the song.
class DeskDevicesPainter extends CustomPainter {
  DeskDevicesPainter({
    required this.scene,
    required this.art,
    required this.colors,
    required this.movesHere,
    required this.movesThere,
  }) : _revision = scene.revision,
       super(repaint: scene);

  final int _revision;
  final DeskDevicesScene scene;
  final LinkCoverArt art;
  final DeskDevicesColors colors;

  /// Whether a click brings the music to the computer or to the phone.
  final bool movesHere;
  final bool movesThere;

  /// The cover, once a song has one that can be drawn.
  ui.Image? get _picture => scene.view!.hasSong ? art.picture : null;

  @override
  void paint(Canvas canvas, Size size) {
    if (scene.room == null || scene.view == null) return;
    final awake = scene.awake.value.clamp(0.0, 1.0);
    final both = scene.joined.value.clamp(0.0, 1.15);
    _freePlace(canvas, awake);
    for (final body in scene.leaving) {
      _device(canvas, body, Icons.phone_android, awake, 0, false);
    }
    for (final body in scene.phones.values) {
      if (body != scene.front) {
        _device(canvas, body, Icons.phone_android, awake, 0, false);
      }
    }
    _device(canvas, scene.computer, Icons.computer, awake, both, movesHere);
    if (scene.front case final front?) {
      _device(canvas, front, Icons.phone_android, awake, both, movesThere);
    }
    if (scene.front != null && both > .02) {
      // Each end in the colour of its shape, so neither shows an edge.
      canvas.drawPath(
        _waist(0, both * awake),
        Paint()
          ..shader = ui.Gradient.linear(
            scene.at(scene.computer),
            scene.at(scene.front!),
            [
              _ground(scene.computer, awake, both),
              _ground(scene.front!, awake, both),
            ],
          ),
      );
    }
    _covers(canvas, awake, both);
  }

  /// The place the first phone will take.
  void _freePlace(Canvas canvas, double awake) {
    final shown = scene.empty.value.clamp(0.0, 1.0);
    if (shown < .01) return;
    final k = scene.scale;
    final hover = scene.freeHover.value;
    final center = Offset(scene.middle + 88 * k, scene.line);
    final radius = 70 * k * mix(.86, 1, scene.empty.value) * (1 + hover * .05);
    final ink = Color.lerp(
      colors.asleepInk,
      colors.scheme.onPrimaryContainer,
      awake,
    )!;
    final path = placePath(
      SoftShape.cookie9.path,
      center.dx,
      center.dy,
      radius,
      scene.clock * .07,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = ink.withValues(
          alpha: (shown * mix(.35, 1, awake) * (.07 + .1 * hover)).clamp(0, 1),
        ),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..color = ink.withValues(alpha: shown * mix(.3, .85, awake));
    // Whole dashes only, so none meets itself where the outline closes.
    for (final metric in path.computeMetrics()) {
      final dash = metric.length / math.max(1, (metric.length / 17).round());
      final from = -(scene.clock * 5) % dash;
      for (var at = from - dash; at < metric.length; at += dash) {
        final end = math.min(metric.length, at + dash * 8 / 17);
        if (end <= 0) continue;
        canvas.drawPath(metric.extractPath(math.max(0, at), end), line);
      }
    }
    scene._plus.paint(
      canvas,
      Icons.add,
      center,
      38 * k * (1 + hover * .12),
      ink.withValues(alpha: shown * mix(.4, 1, awake)),
    );
  }

  Color _ground(DeskBody body, double awake, double both) => Color.lerp(
    Color.lerp(
      Color.lerp(body.look.color, colors.scheme.primary, both.clamp(0.0, 1.0)),
      colors.away,
      1 - body.reached.value.clamp(0.0, 1.0),
    ),
    colors.asleep,
    1 - awake,
  )!;

  void _device(
    Canvas canvas,
    DeskBody body,
    IconData icon,
    double awake,
    double both,
    bool moves,
  ) {
    if (body.hidden) return;
    final at = scene.at(body);
    final radius = body.size * scene.scale;
    if (radius < .5) return;
    final away = 1 - body.reached.value.clamp(0.0, 1.0);
    final ground = _ground(body, awake, both);
    final ink = Color.lerp(
      Color.lerp(body.look.ink, colors.awayInk, away),
      colors.asleepInk,
      1 - awake,
    )!;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(body.turn)
      ..scale(radius)
      ..drawPath(body.look.shape.path, Paint()..color = ground)
      ..restore();
    final covered = _picture == null ? 0.0 : body.lit.value * awake;
    final alpha = (1 - covered).clamp(0.0, 1.0);
    if (alpha < .01) return;
    final size = radius * (body.radius.value < 30 ? .95 : .74);
    final hover = moves ? body.hover.value.clamp(0.0, 1.0) : 0.0;
    if (hover < .99) {
      body.glyph.paint(
        canvas,
        icon,
        at,
        size * (1 - hover * .3),
        ink.withValues(alpha: alpha * (1 - hover)),
      );
    }
    if (hover > .01) {
      body.playGlyph.paint(
        canvas,
        Icons.play_arrow_rounded,
        at,
        size * (.7 + hover * .4),
        ink.withValues(alpha: alpha * hover),
      );
    }
  }

  /// What joins the two shapes, [inset] smaller, while both play.
  Path _waist(double inset, double joined) {
    final from = scene.at(scene.computer);
    final to = scene.at(scene.front!);
    final reach = 52 * scene.scale * joined.clamp(0.0, 1.0);
    double y(double part) => reach * part - inset;
    final middle = (from.dx + to.dx) / 2;
    final line = scene.line;
    return Path()
      ..moveTo(from.dx, line - y(1.35))
      ..quadraticBezierTo(middle, line - y(.45), to.dx, line - y(1.35))
      ..lineTo(to.dx, line + y(1.35))
      ..quadraticBezierTo(middle, line + y(.45), from.dx, line + y(1.35))
      ..close();
  }

  void _covers(Canvas canvas, double awake, double both) {
    if (_picture == null || awake < .02) return;
    final [first, second] = scene.covers;
    _cover(canvas, first.value, awake, both);
    if ((first.value - second.value).abs() > .003) {
      _cover(canvas, second.value, awake, both);
    }
    final front = scene.front;
    // Not before the cover lies over both ends.
    final spread = (first.value - second.value).abs();
    final waist = front == null
        ? 0.0
        : segment(both, .55, .95) * segment(spread, .8, 1) * awake;
    if (waist <= .01) return;
    final k = scene.scale;
    final from = scene.at(scene.computer);
    final to = scene.at(front!);
    final reach =
        (to.dx - from.dx).abs() / 2 +
        (scene.computer.radius.value - 8) * 1.06 * k;
    final room = Rect.fromCircle(center: (from + to) / 2, radius: reach);
    canvas
      ..save()
      ..clipPath(_waist(8 * k, both * awake));
    _pictures(canvas, room, waist);
    canvas.restore();
  }

  /// The cover on its way from the computer (0) to the phone (1). It takes
  /// the shape of where it goes. Where both play it is one picture over
  /// both shapes.
  void _cover(Canvas canvas, double along, double awake, double both) {
    final computer = scene.computer;
    final from = scene.at(computer);
    final there = scene._there;
    final to = there?.at ?? from;
    final part = along.clamp(0.0, 1.0);
    final arc = math.sin(part * math.pi);
    final k = scene.scale;
    final center = Offset.lerp(from, to, along)! - Offset(0, arc * 62 * k);
    final radius =
        (mix(computer.size, there?.size ?? computer.size, part) - 8) *
        k *
        (1 - arc * .2) *
        scene.hop.value *
        awake;
    if (radius < 1) return;
    final shape = there == null || part <= 0
        ? computer.look.shape
        : part >= 1
        ? there.shape
        : SoftRadii([
            for (final (i, inner) in computer.look.shape.radii.indexed)
              mix(inner, there.shape.radii[i], smooth(part)),
          ]);
    final one = smooth(both.clamp(0.0, 1.0));
    final room = one <= 0
        ? Rect.fromCircle(center: center, radius: radius * 1.15)
        : Rect.fromCircle(
            center: Offset.lerp(center, (from + to) / 2, one)!,
            radius: mix(
              radius * 1.15,
              (to.dx - from.dx).abs() / 2 + radius * 1.06,
              one,
            ),
          );
    canvas
      ..save()
      ..clipPath(
        placePath(
          shape.path,
          center.dx,
          center.dy,
          radius,
          mix(computer.turn, there?.turn ?? computer.turn, part),
        ),
      );
    _pictures(canvas, room, 1);
    canvas.restore();
  }

  /// The cover over the one before it.
  void _pictures(Canvas canvas, Rect room, double alpha) {
    final shown = scene.artIn.value.clamp(0.0, 1.0);
    final last = art.lastPicture;
    if (last != null && shown < 1) {
      paintLinkCover(canvas, last, room, alpha: alpha);
    }
    paintLinkCover(
      canvas,
      art.picture!,
      room,
      alpha: alpha * (last == null ? 1 : shown),
    );
  }

  @override
  bool shouldRepaint(DeskDevicesPainter oldDelegate) =>
      oldDelegate.scene != scene ||
      oldDelegate._revision != _revision ||
      oldDelegate.colors != colors ||
      oldDelegate.movesHere != movesHere ||
      oldDelegate.movesThere != movesThere;
}
