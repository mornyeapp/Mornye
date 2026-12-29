import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/link_pairing/link_pairing_session.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/stage_step.dart';
import 'package:mornye/screens/settings/link_pairing_dialogs.dart'
    show linkPairingErrorMessage;
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/widgets/link/link_digit_shapes.dart';

/// The six shapes of a code: compared with the other screen, typed as a PIN,
/// or left in a heap when nothing came of it.
class LinkCodeStep extends LinkPairingStep {
  LinkCodeStep(super.host, {required this.device});

  /// Where the chosen device was on the page before, and its look.
  final ({Offset at, double radius, LinkDeviceLook look}) Function() device;

  static const _middle = Offset(206, 252);
  static const _radius = 54.0;
  static const _keyRadius = 43.0;
  static const _keySize = Size(114, 106);
  static const _heap = [
    (84.0, 510.0, -.5),
    (162.0, 514.0, .35),
    (244.0, 508.0, -.22),
    (330.0, 513.0, .6),
    (124.0, 432.0, .9),
    (280.0, 430.0, -.8),
  ];

  final _digits = List.generate(6, (_) => _Digit());
  final _pad = StageSpring(0, stiffness: 190, damping: .8);

  /// How far the keys are dimmed while the PIN is checked.
  final _busy = StageSpring(0, stiffness: 190, damping: 1);

  /// The keys are built until they have shrunk away.
  bool _padStays = false;
  final _asked = StageSpring(0, stiffness: 150, damping: .6);
  final _keys = [
    for (var i = 0; i < 11; i++) StageSpring(0, stiffness: 420, damping: .5),
  ];
  LinkDigitPainter? _painter;

  LinkPairingPhase _phase = LinkPairingPhase.look;
  LinkPairingPhase _spoken = LinkPairingPhase.reach;
  double _phaseAt = 0;
  String? _code;
  double _codeAt = 0;
  String _pin = '';
  double _wrongAt = -9;

  @override
  Color get background => linkCodePaper;
  @override
  Color get ink => const Color(0xFF33240A);
  @override
  (Color, Color) get echo => (device().look.color, const Color(0xFFFFB3CF));

  bool get _typing =>
      session.phase == LinkPairingPhase.pin ||
      session.phase == LinkPairingPhase.check;
  bool get _over =>
      session.phase == LinkPairingPhase.failed ||
      session.phase == LinkPairingPhase.differs;

  /// What the page talks about. It keeps its words while it leaves.
  LinkPairingPhase get _topic => switch (session.phase) {
    LinkPairingPhase.look || LinkPairingPhase.connected => _spoken,
    final phase => phase,
  };

  @override
  String get title => switch (_topic) {
    LinkPairingPhase.ask => l10n.linkPairAskingTitle,
    LinkPairingPhase.uncompared => l10n.linkPinTitle(session.name),
    LinkPairingPhase.wait => l10n.linkPairWaitingTitle,
    LinkPairingPhase.pin || LinkPairingPhase.check =>
      session.wrongPin ? l10n.linkPairPinWrongTitle : l10n.linkPairPinTitle,
    LinkPairingPhase.differs => l10n.linkPairDiffersTitle,
    LinkPairingPhase.failed => switch (session.error) {
      LinkPairingError.requestDenied => l10n.linkPairDeniedTitle,
      LinkPairingError.certificateMismatch => l10n.linkErrorCertificateTitle,
      _ => l10n.linkPairFailedTitle,
    },
    _ => l10n.linkPairCompareTitle,
  };

  @override
  String get message => switch (_topic) {
    LinkPairingPhase.ask => l10n.linkPairCompareAsking(session.name),
    LinkPairingPhase.uncompared => l10n.linkPairUncompared(session.name),
    LinkPairingPhase.wait =>
      session.approved
          ? l10n.linkStateConnecting
          : l10n.linkPairCompareWaiting(session.name),
    LinkPairingPhase.pin || LinkPairingPhase.check =>
      session.wrongPin
          ? l10n.linkErrorBadPin
          : [
              session.pinOpen ? l10n.linkPinMessage : l10n.linkPinNotOpen,
              l10n.linkPinCode(session.shortFingerprint),
            ].join(' '),
    LinkPairingPhase.differs => l10n.linkPairDiffersMessage,
    LinkPairingPhase.failed => linkPairingErrorMessage(
      l10n,
      session.error ?? LinkPairingError.failed,
    ),
    _ => l10n.linkPairCompareMessage(session.name),
  };

  /// Typing needs no buttons, so the keys may use their room.
  @override
  SceneFrame placeScene(SceneFrame usual) {
    if (!_typing || stage.sideBySide) return usual;
    final room = stage.barTop + 64 - usual.top;
    return SceneFrame(
      usual.centerX,
      usual.top,
      (room / SceneFrame.height).clamp(.56, 1.06),
    );
  }

  // ---- places

  static (double, double, double) gridPlace(int i) => (
    _middle.dx + (i % 3 - 1) * _radius * 2.3,
    _middle.dy + (i < 3 ? -.5 : .5) * _radius * 2.55,
    _radius,
  );

  static (double, double, double) _slot(int i) =>
      (206 + (i - 2.5) * 58, 26, 25);

  static Offset _key(int key) {
    final place = key == 0 ? 10 : key - 1;
    return Offset(206 + (place % 3 - 1) * 118, 132 + (place ~/ 3) * 122);
  }

  /// The key that takes the last digit back.
  static const _erase = 10;
  static const _eraseAt = Offset(324, 498);

  (double, double, double) _placeOf(int i) => _typing
      ? _slot(i)
      : _over
      ? (_heap[i].$1, _heap[i].$2, _radius * .84)
      : gridPlace(i);

  @override
  void enter() {
    super.enter();
    _phase = LinkPairingPhase.look;
    _phaseAt = 0;
    _code = null;
    _pin = '';
    _wrongAt = -9;
    _pad.jump(0);
    _busy.jump(0);
    _padStays = false;
    _asked.jump(0);
    for (final (i, digit) in _digits.indexed) {
      digit.reset(gridPlace(i));
    }
  }

  @override
  void update() {
    super.update();
    final t = time;
    final phase = session.phase;
    if (phase != _phase) _enterPhase(phase, t);
    if (session.code != _code) {
      _code = session.code;
      _codeAt = math.max(t, .3);
      for (final (i, digit) in _digits.indexed) {
        digit
          ..reset(gridPlace(i))
          ..value = _code == null ? null : int.parse(_code![i]);
      }
    }
    if (_typing) _updatePin(t);
    final asks =
        phase == LinkPairingPhase.uncompared ||
        phase == LinkPairingPhase.ask && t - _phaseAt > .6 ||
        phase == LinkPairingPhase.wait && _code == null;
    _asked
      ..target = asks ? 1 : 0
      ..step(stage.frame);
    _pad
      ..target = _typing ? 1 : 0
      ..step(stage.frame);
    if (_typing) _busy.target = phase == LinkPairingPhase.check ? 1 : 0;
    _busy.step(stage.frame);
    final stays = _typing || _pad.value > .02;
    if (stays != _padStays) {
      _padStays = stays;
      host.refresh();
    }
    for (final key in _keys) {
      key.step(stage.frame);
    }
    for (final (i, digit) in _digits.indexed) {
      final (x, y, radius) = _placeOf(i);
      final shown = _typing
          ? i < _pin.length
          : digit.value != null &&
                phase != LinkPairingPhase.uncompared &&
                (_over || t > _codeAt + i * .07);
      digit
        ..x.target = x
        ..y.target = y
        ..radius.target = radius
        ..tilt.target = _over ? _heap[i].$3 : 0
        ..fade.target = _over ? .5 : 0
        ..shown.target = shown ? 1 : 0
        ..step(stage.frame);
    }
  }

  void _enterPhase(LinkPairingPhase phase, double t) {
    final typed = _typing && _phase != LinkPairingPhase.check;
    _spoken = _topic;
    _phase = phase;
    _phaseAt = t;
    if (phase == LinkPairingPhase.pin && !session.wrongPin && typed) {
      // The code goes before the PIN is typed over it.
      for (final digit in _digits) {
        digit.shown.jump(0);
      }
      _pin = '';
    }
    if (_over) HapticFeedback.mediumImpact();
  }

  void _updatePin(double t) {
    if (session.wrongPin && session.pin.length == 6 && _wrongAt < _phaseAt) {
      _wrongAt = t;
      HapticFeedback.mediumImpact();
    }
    final pin = session.pin;
    if (pin == _pin) return;
    for (var i = _pin.length; i < pin.length; i++) {
      final value = int.parse(pin[i]);
      final at = _key(value);
      _digits[i]
        ..reset((at.dx, at.dy, _keyRadius))
        ..value = value
        ..shown.jump(1);
    }
    _pin = pin;
  }

  // ---- the picture

  LinkDigitPainter get _shapes =>
      _painter ??= LinkDigitPainter(stage.buttonFont(20));

  /// The shapes step forward one after another while they are compared.
  double _beat(int i, double t) {
    if (stage.still || session.phase != LinkPairingPhase.compare) return 0;
    final at = (t - _codeAt) % 3.4;
    return math.max(
      0,
      math.sin(segment(at, 1.35 + i * .2, 1.85 + i * .2) * math.pi),
    );
  }

  /// And turn one after another while something is waited for.
  double _turn(int i, double t) {
    if (stage.still) return 0;
    if (session.phase != LinkPairingPhase.wait &&
        session.phase != LinkPairingPhase.check) {
      return 0;
    }
    final at = (t - _phaseAt) % 2.6;
    return math.pi * 2 * smooth(segment(at, .15 + i * .3, .95 + i * .3));
  }

  @override
  void paintScene(ShapeBrush brush) {
    final t = time;
    final canvas = brush.canvas;
    _paintAsked(brush, t);
    final since = t - _wrongAt;
    final shake = stage.still || since > .5
        ? 0.0
        : math.sin(since * 46) * 9 * (1 - since * 2);
    final pad = _pad.value.clamp(0.0, 1.0);
    if (pad > .01) {
      for (var i = 0; i < 6; i++) {
        final (x, y, _) = _slot(i);
        final next = i == _pin.length;
        canvas.drawCircle(
          Offset(x + shake, y),
          (next ? 8 : 6) * pad,
          Paint()..color = next ? ink : ink.withValues(alpha: .24),
        );
      }
    }
    for (final (i, digit) in _digits.indexed) {
      final value = digit.value;
      if (value == null) continue;
      final shown = math.max(0.0, digit.shown.value);
      _shapes.paint(
        canvas,
        value,
        digit.x.value + shake,
        digit.y.value,
        digit.radius.value * shown * (1 + _beat(i, t) * .13),
        turn: _turn(i, t) + (1 - math.min(1, shown)) * -1.4,
        tilt: digit.tilt.value,
        fade: digit.fade.value.clamp(0.0, 1.0),
      );
    }
  }

  /// The other device, while it has not answered or showed no code.
  void _paintAsked(ShapeBrush brush, double t) {
    final shown = _asked.value;
    if (shown <= .01) return;
    final look = device().look;
    final rings = stage.still ? .4 : (t * .55) % 1;
    brush.canvas.drawPath(
      placePath(
        look.shape.path,
        _middle.dx,
        _middle.dy,
        (92 + rings * 90) * shown,
        stage.still ? 0 : t * .2,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = mix(5, 1, rings)
        ..color = ink.withValues(alpha: .3 * (1 - rings) * math.min(1, shown)),
    );
    brush
      ..fill(
        look.color,
        look.shape,
        _middle.dx,
        _middle.dy,
        92 * shown * (1 + pulse(3) * .025),
        stage.still ? 0 : t * .2,
      )
      ..icon(
        linkDeviceIcon(isPhone: session.isPhone),
        _middle,
        70 * math.max(.01, shown),
        look.ink,
      );
  }

  // ---- the controls

  void _press(int key) {
    _keys[key]
      ..value = 1
      ..velocity = 0;
    HapticFeedback.selectionClick();
    key == _erase ? session.erase() : session.type(key);
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      if (_code case final code? when !_typing && !_over)
        // The shapes themselves are painted, so they are named here.
        Positioned.fromRect(
          rect: Rect.fromPoints(
            onStage(_middle.dx - 190, _middle.dy - 130),
            onStage(_middle.dx + 190, _middle.dy + 130),
          ),
          child: Semantics(container: true, label: code.split('').join(' ')),
        ),
      if (_typing || _padStays)
        IgnorePointer(
          ignoring: !_typing,
          child: ExcludeSemantics(
            excluding: !_typing,
            child: _buildPad(context),
          ),
        ),
      turningFoot(switch (session.phase) {
        LinkPairingPhase.differs => LinkPairingPhase.failed,
        LinkPairingPhase.compare ||
        LinkPairingPhase.uncompared ||
        LinkPairingPhase.failed => session.phase,
        _ => LinkPairingPhase.look,
      }, _buildFoot()),
    ],
  );

  Widget _buildPad(BuildContext context) {
    final free = session.phase == LinkPairingPhase.pin;
    return StagePoses(
      step: this,
      sizes: List.filled(_keys.length + 1, _keySize),
      place: (put) {
        for (var key = 0; key < _keys.length; key++) {
          final at = key == _erase ? _eraseAt : _key(key);
          final come = (_pad.value * 1.7 - key * .05).clamp(0.0, 1.1);
          final free = 1 - _busy.value.clamp(0.0, 1.0) * .65;
          put(key, at.dx, at.dy, scale: come, opacity: free);
        }
        put(_keys.length, 206, 26);
      },
      children: [
        for (var key = 0; key < _keys.length; key++)
          StagePress(
            key: ValueKey('link-pin-key-${key == _erase ? 'erase' : key}'),
            label: key == _erase
                ? MaterialLocalizations.of(context).deleteButtonTooltip
                : '$key',
            onPressed: free ? () => _press(key) : null,
            child: CustomPaint(painter: _KeyPainter(this, key)),
          ),
        Semantics(
          container: true,
          label: l10n.linkPinField,
          value: session.pin.split('').join(' '),
          child: const SizedBox.expand(),
        ),
      ],
    );
  }

  List<Widget> _buildFoot() => switch (session.phase) {
    LinkPairingPhase.compare => buildFoot(
      action: bigButton(
        l10n.linkPairCompareMatch,
        key: const ValueKey('link-pair-agree'),
        onPressed: session.agree,
      ),
      other: quietButton(
        l10n.linkPairCompareDiffers,
        session.refuse,
        key: const ValueKey('link-pair-differs'),
      ),
    ),
    LinkPairingPhase.uncompared => buildFoot(
      action: bigButton(
        l10n.linkPair,
        key: const ValueKey('link-pair-agree'),
        onPressed: session.agree,
      ),
      other: quietButton(l10n.dialogCancel, session.leave),
    ),
    LinkPairingPhase.failed || LinkPairingPhase.differs => buildFoot(
      action: bigButton(
        l10n.dialogRetry,
        key: const ValueKey('link-pair-retry'),
        onPressed: session.retry,
      ),
    ),
    _ => const [],
  };

  /// The page grows out of the device that was chosen.
  @override
  Path entrance(double f) {
    final from = device();
    final along = StageStep.rush(f);
    final path = Path();
    StageStep.grow(
      path,
      from.look.shape,
      mix(from.at.dx, stage.width / 2, f),
      mix(from.at.dy, stage.height * .55, f),
      mix(from.radius * .2, 830 * reach, along),
      f * 1.5,
    );
    StageStep.grow(
      path,
      SoftShape.cookie7,
      stage.width * .07,
      stage.height * .98,
      430 * reach * StageStep.rush(segment(f, .2, 1)),
      -f * 2,
    );
    StageStep.grow(
      path,
      SoftShape.cookie6,
      stage.width * 1.07,
      -10,
      400 * reach * StageStep.rush(segment(f, .14, 1)),
      f * 2,
    );
    return path;
  }

  @override
  void dispose() {
    _painter?.dispose();
    super.dispose();
  }
}

/// One shape of the code on its way between the grid, the line of the PIN
/// and the heap.
class _Digit {
  int? value;
  final x = StageSpring(0, stiffness: 170, damping: .74);
  final y = StageSpring(0, stiffness: 170, damping: .74);
  final radius = StageSpring(0, stiffness: 170, damping: .74);
  final tilt = StageSpring(0, stiffness: 120, damping: .7);
  final fade = StageSpring(0, stiffness: 60, damping: 1);
  final shown = StageSpring(0, stiffness: 230, damping: .55);

  void reset((double, double, double) place) {
    x.jump(place.$1);
    y.jump(place.$2);
    radius.jump(place.$3);
    tilt.jump(0);
    fade.jump(0);
    shown.jump(0);
  }

  void step(double seconds) {
    for (final spring in [x, y, radius, tilt, fade, shown]) {
      spring.step(seconds);
    }
  }
}

class _KeyPainter extends CustomPainter {
  _KeyPainter(this.step, this.digit) : super(repaint: step.stage);

  final LinkCodeStep step;
  final int digit;

  @override
  void paint(Canvas canvas, Size size) {
    final grown = 1 + step._keys[digit].value * .2;
    final middle = size.center(Offset.zero);
    if (digit == LinkCodeStep._erase) {
      ShapeBrush(
        canvas,
        step.stage,
        loose: false,
      ).icon(Icons.backspace_outlined, middle, 34 * grown, step.ink);
      return;
    }
    step._shapes.paint(
      canvas,
      digit,
      middle.dx,
      middle.dy,
      LinkCodeStep._keyRadius * grown,
    );
  }

  @override
  bool shouldRepaint(_KeyPainter oldDelegate) => true;
}
