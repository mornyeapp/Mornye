import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_look.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/steps/look_step.dart';
import 'package:mornye/screens/onboarding/steps/welcome_step.dart';

/// A colour floods the whole window from where it was chosen, and a small
/// window of the app takes it on. It is the real setting of the app.
class DeskLookStep extends LookStep with DeskStep {
  DeskLookStep(super.host);

  static const _window = Size(624, 430);

  OnboardingLook get _look => host.look;

  @override
  double get controlsHeight => 154;

  Offset _swatchAt(int i) => Offset(
    stage.wordsLeft +
        36 +
        i * (stage.columnWidth - 72) / (LookStep.shapes.length - 1),
    controlsTop + 35,
  );

  void _pickMode(int i) => choose(
    Offset(
      stage.wordsLeft + stage.columnWidth * (i + .5) / LookStep.modes.length,
      controlsTop + 121,
    ),
    mode: LookStep.modes[i],
  );

  @override
  bool move(int x, int y) {
    if (x != 0) {
      final next = (math.max(0, _look.index) + x) % _look.colors.length;
      choose(_swatchAt(next), color: next);
    } else {
      final now = LookStep.modes.indexOf(_look.mode);
      _pickMode((now + y).clamp(0, LookStep.modes.length - 1));
    }
    return true;
  }

  // ---- the ground

  @override
  void paintShapes(ShapeBrush brush) {
    final flooding = _look.isFlooding;
    _paintEdges(brush, flooding ? _look.former : _look.scheme);
    if (!flooding) return;
    brush.canvas
      ..save()
      ..clipPath(_flood())
      ..drawRect(
        Rect.fromLTWH(-90, 0, stage.width + 180, stage.height),
        Paint()..color = _look.scheme.page,
      );
    _paintEdges(brush, _look.scheme);
    brush.canvas.restore();
  }

  void _paintEdges(ShapeBrush brush, ColorScheme scheme) {
    final heart = shape.shape == SoftShape.heart;
    final drift = stage.still ? 0.0 : stage.now * .08;
    brush
      ..fill(
        scheme.quietShape,
        shape,
        stage.width - 40,
        50,
        150 * stage.rise(time, after: .04, stiffness: 130),
        heart ? -.25 : -drift,
      )
      ..fill(
        scheme.accentShape,
        shape,
        stage.width - 40,
        stage.height * .7,
        128 * stage.rise(time, after: .1, stiffness: 130),
        heart ? .25 : drift + 1,
      );
  }

  /// The new colour in the shape of its swatch, with five small ones around.
  Path _flood() {
    final u = _look.change;
    final along = math.pow(u, 1.25).toDouble();
    final Offset(dx: x, dy: y) = _look.from;
    final heart = shape.shape == SoftShape.heart;
    final path = Path();
    OnboardingStep.grow(
      path,
      shape,
      x,
      y,
      stage.diagonal * (heart ? 2.3 : 1.4) * along,
      u * 1.2,
    );
    for (var i = 0; i < 5; i++) {
      final angle = i / 5 * math.pi * 2 + u * 2;
      final distance = stage.diagonal * .78 * along;
      OnboardingStep.grow(
        path,
        shape,
        x + math.sin(angle) * distance,
        y - math.cos(angle) * distance,
        210 * math.sqrt(u) * (1 - u * .3),
        heart ? angle : u * 5,
      );
    }
    return path;
  }

  // ---- the small window

  /// How far the window has come up, its size and how it is turned.
  (double, double, double) get _stand {
    final come = stage.rise(time, after: .02, stiffness: 130, damping: .6);
    return (
      come,
      mix(.86, 1, come) * (1 + jolt * .01),
      (jolt * .35 + (1 - come) * 6) * math.pi / 180,
    );
  }

  /// The cover of the song rides on the window.
  @override
  HeroPose get hero {
    final (come, size, turn) = _stand;
    final x = (166 + 56 - _window.width / 2) * size;
    final y = (80 + 56 - _window.height / 2) * size;
    final cos = math.cos(turn);
    final sin = math.sin(turn);
    return HeroPose(
      320 + x * cos - y * sin,
      300 + (1 - come) * 330 + x * sin + y * cos,
      112 * size,
      20 * size,
      turn: turn,
    );
  }

  @override
  void paintScene(ShapeBrush brush) {
    final (come, size, turn) = _stand;
    final opacity = (come * 3).clamp(0.0, 1.0);
    if (opacity <= .01) return;
    final scheme = _look.mixed;
    final canvas = brush.canvas
      ..save()
      ..translate(320, 300 + (1 - come) * 330)
      ..rotate(turn)
      ..scale(size)
      ..translate(-_window.width / 2, -_window.height / 2)
      ..drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & _window).translate(0, 24),
          const Radius.circular(24),
        ),
        Paint()
          ..color = Colors.black.withValues(alpha: .18 * opacity)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
      );
    brush.box(
      Offset.zero & _window,
      24,
      scheme.surface.withValues(alpha: opacity),
    );
    _paintSidebar(brush, scheme);
    _paintHome(brush, scheme);
    _paintPlayer(brush, scheme);
    canvas.restore();
  }

  void _paintSidebar(ShapeBrush brush, ColorScheme scheme) {
    brush
      ..box(
        const Rect.fromLTWH(10, 34, 128, 386),
        22,
        scheme.surfaceContainerLow,
      )
      ..box(const Rect.fromLTWH(23, 46, 26, 26), 9, scheme.primary)
      ..text(
        'Mornye',
        const Offset(58, 59),
        size: 15,
        color: scheme.onSurface,
        weight: FontWeight.w700,
        anchorY: .5,
      );
    brush.canvas
      ..save()
      ..translate(36, 59)
      ..scale(.34)
      ..translate(-50, -48)
      ..drawPath(
        WelcomeStep.mark,
        Paint()
          ..color = scheme.onPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
    final places = [
      (Icons.home, l10n.navHome),
      (Icons.library_music, l10n.navLibrary),
      (Icons.sensors, l10n.navRadio),
      (Icons.search, l10n.mornyeSearch),
    ];
    for (final (i, (icon, name)) in places.indexed) {
      final top = 82.0 + i * 32;
      final color = i == 0
          ? scheme.onPrimaryContainer
          : scheme.onSurfaceVariant;
      if (i == 0) {
        brush.box(
          Rect.fromLTWH(19, top, 110, 29),
          14.5,
          scheme.primaryContainer,
        );
      }
      brush
        ..icon(icon, Offset(38, top + 14.5), 17, color)
        ..text(
          name,
          Offset(55, top + 14.5),
          size: 12.5,
          color: color,
          maxWidth: 70,
          anchorY: .5,
        );
    }
  }

  void _paintHome(ShapeBrush brush, ColorScheme scheme) {
    const left = 154.0;
    brush
      ..text(
        l10n.homeGreetingEvening1,
        const Offset(left, 43),
        size: 21,
        color: scheme.onSurface,
        weight: FontWeight.w700,
        tracking: -.025,
        maxWidth: 440,
        anchorY: .5,
      )
      ..box(
        const Rect.fromLTWH(left, 68, 256, 136),
        26,
        scheme.primaryContainer,
      )
      ..text(
        SampleMusic.title(0),
        const Offset(left + 140, 87),
        size: 16.5,
        color: scheme.onPrimaryContainer,
        weight: FontWeight.w700,
        height: 1.15,
        maxWidth: 78,
        maxLines: 2,
      )
      ..text(
        SampleMusic.artist(0),
        const Offset(left + 140, 130),
        size: 13,
        color: scheme.onPrimaryContainer.withValues(alpha: .75),
        weight: FontWeight.w500,
      );
    for (final (cover, x, width) in const [
      (3, 268.0, 74.0),
      (6, 350.0, 56.0),
      (9, 414.0, 40.0),
    ]) {
      final rect = Rect.fromLTWH(left + x, 68, width, 136);
      brush.canvas
        ..save()
        ..clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(20)));
      stage.paintCover(
        brush.canvas,
        cover,
        Rect.fromCenter(center: rect.center, width: 136, height: 136),
      );
      brush.canvas.restore();
    }
    const play = Offset(left + 239, 183);
    // It keeps its place on the window, so it does not give way.
    brush.canvas.drawPath(
      placePath(
        shape.path,
        play.dx,
        play.dy,
        30,
        shape.shape == SoftShape.heart || stage.still ? 0 : stage.now * .3,
      ),
      Paint()..color = scheme.primary,
    );
    brush
      ..icon(Icons.play_arrow, play, 27, scheme.onPrimary)
      ..text(
        l10n.homeRecentlyAdded,
        const Offset(left, 235),
        size: 15,
        color: scheme.onSurface,
        weight: FontWeight.w700,
        maxWidth: 440,
        anchorY: .5,
      );
    for (final (k, cover) in const [1, 4, 7, 10, 13].indexed) {
      final x = left + k * 92.4;
      brush
        ..tile(cover, Offset(x + 42, 296), 84, 15)
        ..text(
          SampleMusic.title(cover),
          Offset(x, 351),
          size: 12,
          color: scheme.onSurface,
          maxWidth: 86,
          anchorY: .5,
        );
    }
  }

  void _paintPlayer(ShapeBrush brush, ColorScheme scheme) {
    const pill = Rect.fromLTWH(242, 362, 280, 54);
    final canvas = brush.canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(pill, const Radius.circular(19)));
    brush
      ..box(pill, 0, scheme.surfaceContainerHigh)
      ..tile(0, const Offset(269, 389), 38, 11)
      ..text(
        SampleMusic.title(0),
        const Offset(298, 380),
        size: 13,
        color: scheme.onSurface,
        weight: FontWeight.w700,
        anchorY: .5,
      )
      ..text(
        SampleMusic.artist(0),
        const Offset(298, 397),
        size: 11.5,
        color: scheme.onSurfaceVariant,
        weight: FontWeight.w500,
        anchorY: .5,
      )
      ..box(const Rect.fromLTWH(432, 370, 44, 38), 12, scheme.primary)
      ..icon(Icons.pause, const Offset(454, 389), 22, scheme.onPrimary)
      ..box(const Rect.fromLTWH(480, 370, 34, 38), 12, scheme.primaryContainer)
      ..icon(
        Icons.skip_next,
        const Offset(497, 389),
        20,
        scheme.onPrimaryContainer,
      )
      ..box(const Rect.fromLTWH(242, 413, 123, 3), 0, scheme.primary);
    canvas.restore();
  }

  // ---- the controls

  @override
  Widget build(BuildContext context) {
    final scheme = _look.mixed;
    return DeskControls(
      step: this,
      places: [
        for (var i = 0; i < _look.colors.length; i++)
          Rect.fromCenter(
            center: _swatchAt(i) - Offset(stage.wordsLeft, controlsTop),
            width: 68,
            height: 68,
          ),
        Rect.fromLTWH(0, 88, stage.columnWidth, 66),
      ],
      children: [
        for (final (i, color) in _look.colors.indexed)
          _Swatch(
            label: swatchLabel(color),
            selected: i == _look.index,
            ink: scheme.onPage,
            onPressed: () => choose(_swatchAt(i), color: i),
            child: buildSwatch(i),
          ),
        DeskGroup(
          labels: [
            l10n.appearanceThemeSystem,
            l10n.appearanceThemeLight,
            l10n.appearanceThemeDark,
          ],
          icons: const [
            Icons.brightness_auto,
            Icons.light_mode,
            Icons.dark_mode,
          ],
          selected: LookStep.modes.indexOf(_look.mode),
          onPicked: _pickMode,
          color: scheme.onPage,
          ink: scheme.page,
          restColor: scheme.pageShape,
          restInk: scheme.onPage,
        ),
      ],
    );
  }

  @override
  Path entrance(double f) {
    final path = Path();
    for (final (i, shape) in LookStep.shapes.indexed) {
      final delay = 5 - i;
      final Offset(dx: x, dy: y) = _swatchAt(i);
      final full = const [.95, 1.05, 1.35, 1.1, 1.05, 1.2][i] * stage.diagonal;
      OnboardingStep.grow(
        path,
        shape,
        x,
        y,
        (delay == 0 ? covering(shape, x, y, full) : full) *
            OnboardingStep.rush(segment(f, delay * .055, .76 + delay * .045)),
        shape == SoftShape.heart ? f * .5 : f * (i.isOdd ? 1.5 : -1.5),
      );
    }
    return path;
  }
}

/// A colour to pick. It grows a little under the mouse, and shows a ring
/// once the Tab key has come to it.
class _Swatch extends StatefulWidget {
  const _Swatch({
    required this.label,
    required this.selected,
    required this.ink,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final bool selected;
  final Color ink;
  final VoidCallback onPressed;
  final Widget child;

  @override
  State<_Swatch> createState() => _SwatchState();
}

class _SwatchState extends State<_Swatch> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    mouseCursor: SystemMouseCursors.click,
    onShowHoverHighlight: (value) => setState(() => _hovered = value),
    onShowFocusHighlight: (value) => setState(() => _focused = value),
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) => widget.onPressed(),
      ),
    },
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: _focused ? Border.all(color: widget.ink, width: 3) : null,
      ),
      child: AnimatedScale(
        scale: _hovered && !widget.selected ? 1.12 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: Curves.easeOutBack,
        child: StagePress(
          label: widget.label,
          selected: widget.selected,
          onPressed: widget.onPressed,
          child: widget.child,
        ),
      ),
    ),
  );
}
