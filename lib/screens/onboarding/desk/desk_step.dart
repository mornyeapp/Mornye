import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/onboarding_words.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';

/// A step in a computer's window. The words and the controls stand at the
/// left, always in the same place, and the picture at the right answers to
/// them. The picture is drawn 640 wide and 600 high.
mixin DeskStep on OnboardingStep {
  static const _words = WordSizes(
    [66, 60, 54, 48, 42, 36],
    19,
    16,
    balanced: true,
  );
  static const _bigWords = WordSizes(
    [98, 88, 78, 68, 58, 48],
    23,
    20,
    balanced: true,
  );

  /// The first and the last page: large words with the button under them.
  bool get isBig => false;

  /// Where the picture of a big page begins. Its words end before it.
  double get pictureLeft => 34;

  /// The room the controls take under the words.
  double get controlsHeight => 0;

  double _wordsWidth = 0;
  double _top = 0;
  double controlsTop = 0;

  /// Where the button stands on a big page.
  double buttonTop = 0;

  DeskFrame get desk => frame as DeskFrame;
  bool get wide => stage.sideBySide;

  @override
  int get messageLines => 3;
  @override
  WordSizes get wordSizes => isBig ? _bigWords : _words;
  @override
  double get wordsTop => _top;
  @override
  double get wordsWidth => _wordsWidth;

  @override
  void layOut() {
    _wordsWidth = stage.wordsWidth;
    if (isBig && wide) {
      _placePicture();
      _wordsWidth = frame.x(pictureLeft) - 20 - stage.wordsLeft;
    }
    words.set(title, message, ink, wordsWidth);
    final height = wordsHeight;
    if (isBig && wide) {
      _top = stage.height / 2 - (height + 112) / 2 - 6;
      buttonTop = _top + height + 42;
    } else {
      // Long words in a low window move up instead of pushing the controls
      // into the foot.
      final lowest = stage.barTop - 20 - controlsHeight - 34 - height;
      _top = math.max(
        stage.safeTop + 12,
        math.min(stage.wordsTop, isBig ? stage.wordsTop : lowest),
      );
      buttonTop = stage.height - 150;
    }
    controlsTop = _top + height + 34;
    if (!isBig || !wide) _placePicture();
  }

  void _placePicture() {
    final double left, right, top, bottom;
    if (wide) {
      left = stage.wordsLeft + stage.columnWidth + (isBig ? 40 : 56);
      right = stage.width - 40;
      top = math.max(46, stage.safeTop + 10);
      bottom = isBig ? stage.height - 40 : stage.barTop - 18;
    } else {
      left = 24;
      right = stage.width - 24;
      top = isBig ? controlsTop - 14 : controlsTop + controlsHeight + 18;
      bottom = isBig ? stage.height - 170 : stage.barTop - 12;
    }
    frame = DeskFrame(
      (left + right) / 2,
      (top + bottom) / 2,
      math.min((right - left) / 648, (bottom - top) / 606).clamp(.2, 1.4),
    );
  }

  /// Moves through what the step offers with an arrow key: [x] sideways or
  /// [y] up and down. False when it offers nothing.
  bool move(int x, int y) => false;

  /// Looks at a key before the flow does. True once it is used.
  bool press(KeyEvent event) => false;

  /// A command of the app, from its shortcut or the menu of a Mac.
  void command(DesktopCommand command) {}

  /// Whether a word is still being put together in a text field.
  bool get isComposing => false;

  /// Whether the arrows and letters belong to a text field.
  bool get isEditing => false;

  /// A folder over the window, or null once it is gone again.
  void hold(Offset? at) {}
  void drop(List<String> paths, Offset at) {}
  bool get takesFolders => false;
}

/// The controls of a [DeskStep] under its words. They come up one after
/// another and leave with the page, without a rebuild.
class DeskControls extends StatelessWidget {
  const DeskControls({
    super.key,
    required this.step,
    required this.places,
    this.scaleOf,
    required this.children,
  });

  final DeskStep step;

  /// Where each child is, from the top left corner of the controls.
  final List<Rect> places;
  final double Function(int child)? scaleOf;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Flow(delegate: _ControlsDelegate(this), children: children);
}

class _ControlsDelegate extends FlowDelegate {
  _ControlsDelegate(this.controls) : super(repaint: controls.step.stage);

  final DeskControls controls;

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(controls.places[i].size);

  @override
  void paintChildren(FlowPaintingContext context) {
    final step = controls.step;
    final stage = step.stage;
    final gap = context.childCount > 8 ? .016 : .06;
    final left = (1 - step.leaving * 1.3).clamp(0.0, 1.0);
    for (var i = 0; i < context.childCount; i++) {
      final come = stage.rise(
        step.time,
        after: .24 + i * gap,
        stiffness: 170,
        damping: .66,
      );
      final opacity = (come * 1.8).clamp(0.0, 1.0) * left;
      if (opacity <= .004) continue;
      final place = controls.places[i];
      final scale = controls.scaleOf?.call(i) ?? 1;
      context.paintChild(
        i,
        transform:
            Matrix4.translationValues(
                stage.wordsLeft + place.center.dx + step.push * .7,
                step.controlsTop + place.center.dy + (1 - come) * 70,
                0,
              )
              ..scaleByDouble(scale, scale, 1, 1)
              ..translateByDouble(-place.width / 2, -place.height / 2, 0, 1),
        opacity: opacity,
      );
    }
  }

  @override
  bool shouldRelayout(_ControlsDelegate oldDelegate) => true;

  @override
  bool shouldRepaint(_ControlsDelegate oldDelegate) => true;
}

/// The corners of one of [count] rows in a connected list.
BorderRadius deskRowRadius(int i, int count, {double outer = 26}) =>
    BorderRadius.vertical(
      top: Radius.circular(i == 0 ? outer : 9),
      bottom: Radius.circular(i == count - 1 ? outer : 9),
    );

/// A button whose colours and corners change smoothly.
class DeskButton extends StatelessWidget {
  const DeskButton({
    super.key,
    required this.color,
    required this.ink,
    required this.radius,
    required this.onPressed,
    required this.child,
    this.label,
    this.selected,
    this.toggled,
  });

  final Color color;
  final Color ink;
  final BorderRadius radius;
  final VoidCallback? onPressed;
  final Widget child;
  final String? label;
  final bool? selected;
  final bool? toggled;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<_Paint>(
    tween: _PaintTween(end: _Paint(color, ink, radius)),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240),
    curve: Curves.easeOutCubic,
    builder: (context, paint, child) => StageButton(
      color: paint.color,
      ink: paint.ink,
      radius: paint.radius,
      onPressed: onPressed,
      label: label,
      selected: selected,
      toggled: toggled,
      child: child!,
    ),
    child: child,
  );
}

@immutable
class _Paint {
  const _Paint(this.color, this.ink, this.radius);

  final Color color;
  final Color ink;
  final BorderRadius radius;

  @override
  bool operator ==(Object other) =>
      other is _Paint &&
      other.color == color &&
      other.ink == ink &&
      other.radius == radius;

  @override
  int get hashCode => Object.hash(color, ink, radius);
}

class _PaintTween extends Tween<_Paint> {
  _PaintTween({super.end});

  @override
  _Paint lerp(double t) => _Paint(
    Color.lerp(begin!.color, end!.color, t)!,
    Color.lerp(begin!.ink, end!.ink, t)!,
    BorderRadius.lerp(begin!.radius, end!.radius, t)!,
  );
}

/// Two or three connected buttons with a line under each name.
class DeskGroup extends StatelessWidget {
  const DeskGroup({
    super.key,
    required this.labels,
    this.notes,
    this.icons,
    required this.selected,
    required this.onPicked,
    required this.color,
    required this.ink,
    required this.restColor,
    required this.restInk,
  });

  final List<String> labels;
  final List<String>? notes;
  final List<IconData>? icons;
  final int selected;
  final ValueChanged<int> onPicked;
  final Color color;
  final Color ink;
  final Color restColor;
  final Color restInk;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => TweenAnimationBuilder<double>(
      tween: Tween(end: selected.toDouble()),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (context, at, _) {
        final round = constraints.maxHeight / 2;
        double share(int i) => (1 - (at - i).abs()).clamp(0.0, 1.0);
        final weights = [
          for (var i = 0; i < labels.length; i++) 1 + share(i) * .14,
        ];
        final room = constraints.maxWidth - 3 * (labels.length - 1);
        final sum = weights.reduce((a, b) => a + b);
        return Row(
          children: [
            for (final (i, label) in labels.indexed) ...[
              if (i > 0) const SizedBox(width: 3),
              SizedBox(
                width: room * weights[i] / sum,
                height: constraints.maxHeight,
                child: StageButton(
                  color: Color.lerp(restColor, color, share(i))!,
                  ink: Color.lerp(restInk, ink, share(i))!,
                  selected: i == selected,
                  radius: BorderRadius.horizontal(
                    left: Radius.circular(
                      i == 0 ? round : mix(9, round, share(i)),
                    ),
                    right: Radius.circular(
                      i == labels.length - 1 ? round : mix(9, round, share(i)),
                    ),
                  ),
                  onPressed: () => onPicked(i),
                  child: Center(child: _face(i, label)),
                ),
              ),
            ],
          ],
        );
      },
    ),
  );

  Widget _face(int i, String label) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icons case final icons?) ...[
            Icon(icons[i], size: 24),
            const SizedBox(width: 9),
          ],
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 17,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (notes case final notes?)
                Opacity(
                  opacity: .8,
                  child: Text(
                    notes[i],
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.25,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
