import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// A folder on a small town of blocks. It opens once a place is chosen, and
/// the town moves with every choice.
class FolderStep extends OnboardingStep {
  FolderStep(super.host, this._setup);

  static const _ink = Color(0xFF38130A);
  static const _flap = Rect.fromLTWH(50, 226, 312, 176);
  static const _towns = [
    [292.0, 384.0, 330.0, 330.0, 366.0, 306.0],
    [330.0, 340.0, 360.0, 300.0, 396.0, 280.0],
    [276.0, 366.0, 310.0, 350.0, 346.0, 330.0],
  ];
  static const _roofs = ['tent', 'dome', '', '', 'ball', 'tent'];
  static const _covers = [
    [1, 4, 9, 6, 2],
    [3, 8, 10, 5, 7],
  ];

  final OnboardingSetup _setup;
  final _open = StageSpring(0, stiffness: 130, damping: .55);
  final _jolt = StageSpring(0, stiffness: 300, damping: .3);
  late final _town = [
    for (var i = 0; i < 6; i++)
      StageSpring(0, stiffness: 80 + i * 8, damping: .62),
  ];

  String? _shown;
  String? _former;
  double _changedAt = 0;
  bool _swapped = false;
  bool _busy = false;

  @override
  OnboardingPage get page => OnboardingPage.folder;
  @override
  Color get background => const Color(0xFFFF7A42);
  @override
  Color get ink => _ink;
  @override
  (Color, Color) get echo => (const Color(0xFFA83A12), const Color(0xFFFFCB2F));
  @override
  String get title => l10n.onboardingFolderTitle;
  @override
  String get message => l10n.onboardingFolderMessage;

  int get _choice => _shown == null ? -1 : (_setup.folderIsOwnChoice ? 1 : 0);

  @override
  void enter() {
    _open.jump(0);
    _shown = _setup.folder;
    _former = null;
    _changedAt = stage.now + .1;
    _swapped = false;
  }

  @override
  void update() {
    final folder = _setup.folder;
    if (folder != _shown) {
      _former = _shown;
      _shown = folder;
      _changedAt = stage.now;
      _swapped = false;
      host.refresh();
    }
    final since = stage.now - _changedAt;
    final settled = since > _half || stage.still;
    _open.target = _shown != null && settled ? 1 : 0;
    if (_shown != null && settled && !_swapped) {
      _swapped = true;
      _jolt.velocity = 5;
      if (_former != null || time > 1) HapticFeedback.mediumImpact();
    }
    _open.step(stage.frame);
    _jolt.step(stage.frame);
    final heights = _towns[_choice + 1];
    for (final (i, spring) in _town.indexed) {
      spring
        ..target = time > .06 + i * .05 ? heights[i] : 0
        ..step(stage.frame);
    }
  }

  double get _half => _former == null ? .35 : .24;

  Future<void> _choose(Future<void> Function() choose) async {
    if (_busy) return;
    _busy = true;
    HapticFeedback.selectionClick();
    try {
      await choose();
    } finally {
      _busy = false;
    }
  }

  @override
  bool get isDone => _setup.folder != null;
  @override
  void complete() => pick();

  /// Opens the system's picker.
  void pick() => _choose(_setup.chooseFolder);

  @override
  void paintShapes(ShapeBrush brush) {
    final canvas = brush.canvas;
    final scale = frame.scale;
    final base = frame.y(446);
    brush.fill(
      const Color(0xFFFFCB2F),
      SoftShape.burst,
      frame.x(206),
      frame.y(64),
      60 * scale * stage.rise(time, after: .12, stiffness: 120, damping: .6),
      stage.still ? 0 : stage.now * .1,
    );
    // The town runs on to both sides of a wide screen.
    final width = 412 / 6 * (stage.sideBySide ? scale : 1);
    final left = stage.sideBySide ? frame.x(0) : frame.centerX - 206;
    final first = -(left / width).ceil();
    final last = ((stage.width - left) / width).ceil();
    for (var i = first; i < last; i++) {
      final at = i % 6;
      final height = _town[at].value * scale;
      if (height < 1) continue;
      final x = left + i * width;
      final y = base - height;
      final paint = Paint()
        ..color = i.isEven ? const Color(0xFFFF9566) : const Color(0xFFFF8A56);
      canvas.drawRect(Rect.fromLTWH(x, y, width + .6, height + 4), paint);
      final middle = x + width / 2;
      switch (_roofs[at]) {
        case 'dome':
          canvas.drawCircle(Offset(middle, y + 1), width / 2, paint);
        case 'ball':
          canvas.drawCircle(Offset(middle, y - 22 * scale), 22 * scale, paint);
        case 'tent':
          canvas.drawPath(
            Path()
              ..moveTo(x, y + 1)
              ..lineTo(middle, y - 38 * scale)
              ..lineTo(x + width, y + 1)
              ..close(),
            paint,
          );
      }
    }
    canvas.drawRect(
      Rect.fromLTRB(-90, base, stage.width + 90, stage.height),
      Paint()..color = const Color(0xFFE65F26),
    );
  }

  @override
  void paintScene(ShapeBrush brush) {
    final canvas = brush.canvas;
    final come = stage.rise(time, after: .02, stiffness: 120, damping: .6);
    final y = 262 + (1 - come) * 420 + _jolt.value * 4;
    canvas.drawPath(
      Path()
        ..moveTo(50, y - 78)
        ..relativeQuadraticBezierTo(0, -30, 30, -30)
        ..relativeLineTo(78, 0)
        ..relativeQuadraticBezierTo(14, 0, 23, 11)
        ..relativeLineTo(10, 13)
        ..relativeQuadraticBezierTo(7, 8, 18, 8)
        ..relativeLineTo(123, 0)
        ..relativeQuadraticBezierTo(30, 0, 30, 30)
        ..relativeLineTo(0, 150)
        ..relativeLineTo(-312, 0)
        ..close(),
      Paint()..color = const Color(0xFFA83A12),
    );
    _paintCovers(brush, y, come);
    _paintFlap(brush, y);
  }

  void _paintCovers(ShapeBrush brush, double y, double come) {
    if (come < .5) return;
    final since = stage.now - _changedAt;
    final settled = since > _half || stage.still;
    if (_shown == null && _former == null) return;
    final covers = _covers[(settled ? _choice : 1 - _choice).clamp(0, 1)];
    for (final i in const [0, 4, 1, 3, 2]) {
      final out = settled
          ? (_shown == null
                ? 0.0
                : stage.rise(
                    since - _half,
                    after: .05 + i * .055,
                    stiffness: 170,
                    damping: .55,
                  ))
          : _former == null
          ? 0.0
          : 1 - easeOut(since / _half);
      if (out <= .02) continue;
      final sway = stage.still ? 0.0 : math.sin(stage.now * 1.1 + i) * 2.5;
      brush.canvas
        ..save()
        ..translate(
          206 + const [0, -78, 2, 80, 0][i] * out.clamp(0.0, 1.4),
          y + 30 - (const [0, 74, 112, 72, 0][i] + 40) * out + sway * out,
        )
        ..rotate(const [0, -12, 1, 13, 0][i] * out * math.pi / 180)
        ..scale(mix(.7, 1, out.clamp(0.0, 1.0)));
      brush.tile(covers[i], Offset.zero, 112, 22);
      brush.canvas.restore();
    }
  }

  /// The front leans toward the person as the folder opens.
  void _paintFlap(ShapeBrush brush, double y) {
    final canvas = brush.canvas;
    final foot = y + 52 + _flap.height / 2;
    canvas
      ..save()
      ..translate(206, foot)
      ..transform(
        (Matrix4.identity()
              ..setEntry(3, 2, 1 / 900)
              ..rotateX(26 * _open.value * math.pi / 180))
            .storage,
      )
      ..translate(-_flap.width / 2, -_flap.height);
    brush
      ..box(Offset.zero & _flap.size, 30, const Color(0xFFFFD3BD))
      ..icon(
        Icons.folder,
        Offset(_flap.width - 42, 42),
        30,
        _ink.withValues(alpha: .85),
      );
    final since = stage.now - _changedAt;
    final roll = _former == null && _shown != null && time < 1
        ? 1.0
        : stage.rise(since, after: .12, stiffness: 260, damping: .75);
    canvas
      ..save()
      ..clipRect(const Rect.fromLTWH(28, 20, 214, 50));
    if (roll < .98 && (_former != null || _shown != null)) {
      _paintName(brush, nameOf(_former), 24 - roll * 48);
    }
    _paintName(brush, nameOf(_shown), 24 + (1 - roll) * 48);
    canvas.restore();
    brush.text(
      _shown == null ? l10n.setupNoFolderPicked : l10n.onboardingFolderChosen,
      const Offset(28, 76),
      size: 16.5,
      color: _ink,
      weight: FontWeight.w500,
      height: 1.3,
      maxWidth: 256,
      maxLines: 3,
    );
    canvas.restore();
  }

  /// The last part of a path, which is how people know a folder.
  @protected
  String nameOf(String? folder) {
    if (folder == null) return l10n.setupDownloadLocationTitle;
    final path = folder.startsWith('content:')
        ? Uri.decodeComponent(folder)
        : folder;
    return path
            .split(RegExp(isDesktopPlatform ? r'[/:\\]' : '[/:]'))
            .where((part) => part.isNotEmpty)
            .lastOrNull ??
        folder;
  }

  /// On two lines when it is too long for one.
  void _paintName(ShapeBrush brush, String name, double y) {
    final size = stage.fitted(
      name,
      size: 36,
      least: 20,
      width: 208,
      color: _ink,
      tracking: -.03,
    );
    brush.text(
      name,
      Offset(28, y + 21),
      size: size ?? 19,
      color: _ink,
      weight: FontWeight.w700,
      tracking: size == null ? -.015 : -.03,
      height: size == null ? 1.15 : null,
      maxLines: size == null ? 2 : 1,
      maxWidth: 212,
      anchorY: .5,
    );
  }

  @override
  Widget build(BuildContext context) => StagePoses(
    step: this,
    sizes: const [Size(312, 176), Size(356, 58)],
    place: (put) {
      put(0, 206, 314);
      final come = stage.rise(time, after: .4, stiffness: 170, damping: .65);
      put(1, 206, 496 + (1 - come) * 120, opacity: (come * 2).clamp(0.0, 1.0));
    },
    children: [
      Semantics(
        container: true,
        label: _shown == null
            ? l10n.setupNoFolderPicked
            : '${nameOf(_shown)}. ${l10n.onboardingFolderChosen}',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: pick,
        ),
      ),
      StageGroup(
        labels: [l10n.setupUseDefault, l10n.setupSelectFolder],
        selected: _choice,
        onPicked: (i) => i == 0 ? _choose(_setup.useDefaultFolder) : pick(),
        color: _ink,
        ink: const Color(0xFFFFD3BD),
        restColor: const Color(0xFFFFA57C),
        restInk: _ink,
      ),
    ],
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final count = math.max(6, (stage.width / 69).round());
    final width = stage.width / count;
    for (var i = 0; i < count; i++) {
      final delay =
          (count - 1 - i) * .3 / (count - 1) +
          const [0, .03, 0, .04, .01, 0][i % 6];
      final height =
          (stage.height + 60) * smooth(segment(f, delay, .6 + delay));
      if (height <= 0) continue;
      path.addRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(
            i * width - .6,
            stage.height - height,
            width + 1.2,
            height + 40,
          ),
          topLeft: Radius.circular(width * .46),
          topRight: Radius.circular(width * .46),
        ),
      );
    }
    return path;
  }
}
