import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_layout.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/widgets/link/desk/desk_pairing_qr.dart';
import 'package:mornye/widgets/link/link_device_picture.dart';
import 'package:mornye/widgets/link/link_digit_shapes.dart';

const deskPairedGround = Color(0xFF0C4A3B);
const deskPairedInk = Color(0xFFD9F7E6);
const _place = Color(0xFF17604E);

/// A cover on its way to its place on the connected page.
class DeskPairingCover {
  final art = LinkCoverArt();

  /// When it left the phone, or null while there is nothing to show.
  double? leftAt;
}

/// What moves on the pairing page: the shapes of the code and the code to
/// scan, and later the phone with its covers.
class DeskPairingScene extends ChangeNotifier {
  DeskPairingLayout? layout;
  LinkDigitPainter? digitPainter;
  final glyph = LinkGlyph();

  /// The numbers of the code, or none while there is no code yet.
  List<int> digits = const [];
  DeskPairingQr? _qr;
  DeskPairingQr? get qr => _qr;
  bool _noQr = false;

  /// The phone that is connected.
  LinkDeviceLook? phone;
  final covers = List.generate(6, (_) => DeskPairingCover());

  /// Whether every place has got all it will get.
  bool coversKnown = false;

  bool _still = false;
  double _opened = 0;
  double _shown = 0;
  double _joined = -1;
  double _closing = -1;
  final _faded = StageSpring(0, stiffness: 60, damping: 1);

  /// How much of the page's own way is left, and where it goes to.
  double Function() open = () => 1;
  ({Offset center, double radius})? Function() goesTo = () => null;

  /// The part of the picture that rests while the shapes move.
  final codeChanged = ChangeNotifierSignal();

  /// Whether the green of the connected page has reached the corners, and
  /// whether nothing of the paper is left.
  final ValueNotifier<bool> green = ValueNotifier(false);
  final ValueNotifier<bool> covered = ValueNotifier(false);

  /// Seconds since the connected page began to close.
  double get closing => _closing;

  bool get still => _still;
  set still(bool value) {
    if (_still == value) return;
    _still = value;
    _apply();
  }

  double _time(double seconds) => _still && seconds >= 0 ? 99 : seconds;

  /// Seconds since the page opened, since the code came and since a phone
  /// connected.
  double get opened => _time(_opened);
  double get _code => digits.isEmpty ? -1 : _time(_shown);
  double get joined => _time(_joined);
  bool get isJoined => _joined >= 0;

  double get turn => _still ? 0 : math.min(_joined, 12) * .16;

  /// Puts a new code on the page.
  void show(List<int> digits, DeskPairingQr? qr) {
    this.digits = digits;
    _qr = qr;
    _noQr = qr == null;
    _shown = 0;
    _faded.target = 0;
    _apply();
  }

  /// Another address of this computer: the same code to type, another to
  /// scan.
  void scan(DeskPairingQr? qr) {
    _qr = qr;
    _noQr = qr == null;
    _apply();
  }

  /// The code is of no use any more.
  void fade() {
    _faded.target = 1;
    _apply();
  }

  void join(LinkDeviceLook look) {
    phone = look;
    _joined = 0;
    _faded.target = 0;
    _apply();
  }

  void close() => _closing = 0;

  void _apply() {
    if (_still) _faded.jump(_faded.target);
    _letGo();
    codeChanged.signal();
    notifyListeners();
  }

  void _letGo() {
    for (final (i, cover) in covers.indexed) {
      if (cover.leftAt == null &&
          isJoined &&
          joined >= 1.05 + i * .13 &&
          (cover.art.picture != null || coversKnown || joined > 4)) {
        cover.leftAt = _still ? 0 : _joined;
      }
    }
    green.value = isJoined && segment(joined, .62, 1.3) > .8;
    covered.value = isJoined && joined >= 1.3;
  }

  /// Moves everything by [seconds]; false once it rests.
  bool step(double seconds) {
    final wasFaded = _faded.value;
    final grew = _grown;
    _opened += seconds;
    if (digits.isNotEmpty) _shown += seconds;
    if (isJoined) _joined += seconds;
    if (_closing >= 0) _closing += seconds;
    _faded.step(_still ? double.infinity : seconds);
    _letGo();
    if (wasFaded != _faded.value || grew != _grown) codeChanged.signal();
    notifyListeners();
    if (_still) return false;
    return _closing >= 0 ||
        _opened < 1.2 ||
        digits.isNotEmpty && _shown < 3.5 && !isJoined ||
        !_faded.isResting ||
        isJoined && _joined < 12;
  }

  /// A cover or the size of the page changed.
  void changed() => _apply();

  double get _grown => math.min(
    segment(_code, .22, .95),
    isJoined ? 1 - segment(joined, 0, .36) : 1,
  );

  void paintCode(Canvas canvas) {
    final layout = this.layout;
    if (layout == null || _grown <= 0) return;
    canvas
      ..save()
      ..scale(layout.scale)
      ..translate(layout.code.left, layout.code.top);
    final faded = _faded.value.clamp(0.0, 1.0) * .86;
    if (_qr case final qr?) {
      qr.paint(canvas, layout.code.width, grown: _grown, faded: faded);
    } else if (_noQr) {
      final middle = layout.code.width / 2;
      final radius = layout.phone * 1.2 * smooth(_grown);
      canvas.drawPath(
        placePath(SoftShape.cookie9.path, middle, middle, radius),
        Paint()..color = deskPairingInk.withValues(alpha: .1),
      );
      glyph.paint(
        canvas,
        Icons.phone_android,
        Offset(middle, middle),
        radius * .74,
        Color.lerp(deskPairingInk, linkCodePaper, faded)!,
      );
    }
    canvas.restore();
  }

  void paintFront(Canvas canvas) {
    final layout = this.layout;
    if (layout == null) return;
    canvas
      ..save()
      ..scale(layout.scale);
    final home = layout.code.center;
    if (isJoined) _paintGreen(canvas, layout, home);
    _paintDigits(canvas, layout, home);
    if (phone case final phone? when isJoined) {
      _paintPhone(canvas, layout, home, phone);
    }
    canvas.restore();
  }

  void _paintGreen(Canvas canvas, DeskPairingLayout layout, Offset home) {
    final along = smooth(segment(joined, .62, 1.3));
    if (along <= 0) return;
    final paint = Paint()..color = deskPairedGround;
    if (along >= 1) {
      canvas.drawRect(Offset.zero & layout.size, paint);
      return;
    }
    final Size(:width, :height) = layout.size;
    final reach = math.sqrt(width * width + height * height) * 1.15;
    canvas.drawPath(
      placePath(
        phone!.shape.path,
        home.dx,
        home.dy,
        reach * along * along,
        joined * .5,
      ),
      paint,
    );
  }

  void _paintDigits(Canvas canvas, DeskPairingLayout layout, Offset home) {
    final painter = digitPainter;
    if (painter == null || isJoined && joined >= .75) return;
    final faded = _faded.value.clamp(0.0, 1.0) * .62;
    for (final (i, digit) in digits.indexed) {
      final at = layout.digit(i);
      if (isJoined) {
        final along = springAt(
          joined - i * .035,
          stiffness: 95,
          damping: .95,
        ).clamp(0.0, 1.0);
        final now = Offset.lerp(at, home, along)!;
        painter.paint(
          canvas,
          digit,
          now.dx,
          now.dy - math.sin(along * math.pi) * 14,
          layout.radius * (1 - along * .3),
          tilt: along * (i.isOdd ? .8 : -.8),
        );
        continue;
      }
      final come = math.max(
        0.0,
        springAt(_code - (.42 + i * .06), stiffness: 190, damping: .6),
      );
      final beat = _still
          ? 0.0
          : math.sin(segment(_code, 1.7 + i * .2, 2.2 + i * .2) * math.pi);
      painter.paint(
        canvas,
        digit,
        at.dx,
        at.dy,
        layout.radius * come * (1 + beat * .1),
        tilt: (1 - math.min(1, come)) * -1.4,
        fade: faded,
      );
    }
  }

  void _paintPhone(
    Canvas canvas,
    DeskPairingLayout layout,
    Offset home,
    LinkDeviceLook phone,
  ) {
    final away = 1 - segment(_closing, 0, .26);
    for (final (i, cover) in covers.indexed) {
      final look = linkDigitLooks[digits.length > i ? digits[i] : i];
      final at = layout.digit(i);
      final radius = layout.radius * 1.04 * away;
      final room = smooth(segment(joined, .95 + i * .05, 1.4 + i * .05));
      final left = cover.leftAt;
      final along = left == null
          ? 0.0
          : _still
          ? 1.0
          : springAt(_joined - left, stiffness: 62, damping: .82);
      if (along < 1 && room > 0 && radius > 0) {
        canvas.drawPath(
          placePath(look.shape.path, at.dx, at.dy, radius * room),
          Paint()..color = _place,
        );
      }
      if (along <= .002 || radius <= 0) continue;
      final held = along.clamp(0.0, 1.0);
      final now = Offset(
        mix(home.dx, at.dx, along),
        mix(home.dy, at.dy, along) - math.sin(held * math.pi) * 26,
      );
      final size = radius * mix(.55, 1, held);
      final path = placePath(
        linkShapeBetween(phone.shape, look.shape, held).path,
        now.dx,
        now.dy,
        size,
      );
      if (cover.art.picture case final picture?) {
        canvas
          ..save()
          ..clipPath(path);
        paintLinkCover(
          canvas,
          picture,
          Rect.fromCircle(center: now, radius: size * 1.15),
        );
        canvas.restore();
      } else {
        canvas.drawPath(path, Paint()..color = look.color);
      }
    }
    final come = _still
        ? 1.0
        : math.max(0.0, springAt(joined - .36, stiffness: 170, damping: .62));
    if (come <= 0) return;
    final to = _closing >= 0 ? goesTo() : null;
    final along = to == null ? 1.0 : open().clamp(0.0, 1.0);
    final center = to == null
        ? home
        : Offset.lerp(to.center / layout.scale, home, along)!;
    final radius =
        come *
        (to == null
            ? layout.phone
            : mix(to.radius / layout.scale, layout.phone, along));
    canvas.drawPath(
      placePath(phone.shape.path, center.dx, center.dy, radius, turn * along),
      Paint()..color = phone.color,
    );
    glyph.paint(
      canvas,
      Icons.phone_android,
      center,
      math.max(1, radius * .74),
      phone.ink,
    );
  }

  @override
  void dispose() {
    for (final cover in covers) {
      cover.art.dispose();
    }
    digitPainter?.dispose();
    glyph.dispose();
    codeChanged.dispose();
    green.dispose();
    covered.dispose();
    super.dispose();
  }
}

/// Tells its listeners that something is to be drawn again.
class ChangeNotifierSignal extends ChangeNotifier {
  void signal() => notifyListeners();
}

class DeskPairingCodePainter extends CustomPainter {
  DeskPairingCodePainter(this.scene) : super(repaint: scene.codeChanged);

  final DeskPairingScene scene;

  @override
  void paint(Canvas canvas, Size size) => scene.paintCode(canvas);

  @override
  bool shouldRepaint(DeskPairingCodePainter oldDelegate) => true;
}

class DeskPairingFrontPainter extends CustomPainter {
  DeskPairingFrontPainter(this.scene) : super(repaint: scene);

  final DeskPairingScene scene;

  @override
  void paint(Canvas canvas, Size size) => scene.paintFront(canvas);

  @override
  bool shouldRepaint(DeskPairingFrontPainter oldDelegate) => true;
}
