import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/link_pairing/link_pairing_session.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/stage_step.dart';

/// What a step may ask of the pairing flow around it.
abstract interface class LinkPairingHost {
  OnboardingStage get stage;
  LinkPairingSession get session;
  AppLocalizations get l10n;

  /// Builds the controls again.
  void refresh();
}

/// How a device is drawn while it is being connected.
@immutable
class LinkDeviceLook {
  const LinkDeviceLook(this.shape, this.color, this.ink);

  static const phone = LinkDeviceLook(
    SoftShape.cookie9,
    Color(0xFFCFE1FF),
    Color(0xFF10243F),
  );
  static const _computers = [
    LinkDeviceLook(SoftShape.clover, Color(0xFFFF7F57), Color(0xFF431404)),
    LinkDeviceLook(SoftShape.flower, Color(0xFFFFB3CF), Color(0xFF4A0D28)),
    LinkDeviceLook(SoftShape.cookie6, Color(0xFF7FDCB5), Color(0xFF06331F)),
  ];
  static const _phones = [
    LinkDeviceLook(SoftShape.cookie4, Color(0xFFFFD158), Color(0xFF3D2B00)),
    LinkDeviceLook(SoftShape.puff, Color(0xFFC9B6FF), Color(0xFF2A1560)),
    LinkDeviceLook(SoftShape.cookie7, Color(0xFF86CDFB), Color(0xFF0D3350)),
  ];

  /// The look of the [index]th device of its kind.
  static LinkDeviceLook of({required bool isPhone, int index = 0}) {
    final looks = isPhone ? _phones : _computers;
    return looks[index % looks.length];
  }

  final SoftShape shape;
  final Color color;
  final Color ink;
}

IconData linkDeviceIcon({required bool isPhone}) =>
    isPhone ? Icons.phone_android : Icons.computer;

/// One page of the pairing flow. Its words change while it stays, and the
/// picture moves gently to the room they leave.
abstract class LinkPairingStep extends StageStep {
  LinkPairingStep(this.host) : super(host.stage);

  final LinkPairingHost host;
  LinkPairingSession get session => host.session;
  AppLocalizations get l10n => host.l10n;

  String? _said;
  double _saidAt = 0;
  final _top = StageSpring(0, stiffness: 160, damping: 1);
  final _scale = StageSpring(0, stiffness: 160, damping: 1);

  /// Errors and safety notes are read in full.
  @override
  int get messageLines => 9;

  @override
  double get wordsTime => time - _saidAt - .04;

  @override
  void enter() => _saidAt = 0;

  @override
  void layOut() {
    super.layOut();
    frame = placeScene(frame);
    if (_said != title) {
      if (_said != null && isOpen) _saidAt = time;
      _said = title;
    }
    _top.target = frame.top;
    _scale.target = frame.scale;
    if (!isOpen || _scale.value == 0) {
      _top.jump(frame.top);
      _scale.jump(frame.scale);
    }
    frame = SceneFrame(frame.centerX, _top.value, _scale.value);
  }

  /// The room of the picture, where it differs from the [usual] one.
  SceneFrame placeScene(SceneFrame usual) => usual;

  @override
  void update() {
    if (_top.isResting && _scale.isResting) return;
    frame = SceneFrame(
      frame.centerX,
      _top.step(stage.frame),
      _scale.step(stage.frame),
    );
  }

  /// A wide button in the bar, with a quiet one above it, or beside it where
  /// the words leave no room above.
  List<Widget> buildFoot({
    required Widget action,
    Widget? other,
    double otherWidth = .42,
  }) {
    final left = stage.barLeft;
    final width = stage.barWidth;
    if (other == null) {
      return [
        Positioned(
          left: left,
          top: stage.barTop,
          width: width,
          height: 64,
          child: action,
        ),
      ];
    }
    if (stage.sideBySide) {
      return [
        Positioned(
          left: left,
          top: stage.barTop,
          width: width * otherWidth - 8,
          height: 64,
          child: other,
        ),
        Positioned(
          left: left + width * otherWidth,
          top: stage.barTop,
          width: width * (1 - otherWidth),
          height: 64,
          child: action,
        ),
      ];
    }
    return [
      Positioned(
        left: left,
        top: stage.barTop - 60,
        width: width,
        height: 52,
        child: other,
      ),
      Positioned(
        left: left,
        top: stage.barTop,
        width: width,
        height: 64,
        child: action,
      ),
    ];
  }

  /// The [foot] of what is asked now. Another [about] fades over the last.
  Widget turningFoot(Object about, List<Widget> foot) => Positioned.fill(
    child: AnimatedSwitcher(
      duration: Duration(milliseconds: stage.still ? 0 : 220),
      layoutBuilder: (current, leaving) => Stack(
        fit: StackFit.expand,
        children: [
          for (final foot in leaving)
            IgnorePointer(
              key: foot.key,
              child: ExcludeSemantics(child: foot),
            ),
          ?current,
        ],
      ),
      child: Stack(key: ValueKey(about), children: foot),
    ),
  );

  Widget bigButton(
    String label, {
    required VoidCallback? onPressed,
    Color? color,
    Color? labelColor,
    IconData? icon,
    BorderRadius radius = const BorderRadius.all(Radius.circular(32)),
    double size = 18,
    Key? key,
  }) => StageButton(
    key: key,
    color: color ?? ink,
    ink: labelColor ?? background,
    radius: radius,
    onPressed: onPressed,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 21), const SizedBox(width: 9)],
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: size,
                height: 1.15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget quietButton(String label, VoidCallback onPressed, {Key? key}) =>
      TextButton(
        key: key,
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: ink,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          textStyle: stage.buttonFont(16),
        ),
        child: Text(
          label,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
        ),
      );

  /// A place of the picture on the stage.
  Offset onStage(double x, double y) => Offset(frame.x(x), frame.y(y));

  /// Around 0, as long as something waits for an answer.
  double pulse([double speed = 5]) =>
      stage.still ? 0 : math.sin(stage.now * speed);
}
