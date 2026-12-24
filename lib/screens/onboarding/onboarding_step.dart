import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_look.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_words.dart';

/// The steps of the first run, in the order they come.
enum OnboardingPage {
  welcome,
  language,
  permissions,
  folder,
  extensions,
  find,
  save,
  library,
  look,
  ready;

  /// Whether the step only shows the app and asks for nothing.
  bool get isTour => index >= extensions.index;
}

/// A permission of the system, shown as a ticket.
enum SetupTicket { storage, notifications, nearby }

/// What the first run asks of setup.
abstract interface class OnboardingSetup {
  List<SetupTicket> get tickets;
  bool isAllowed(SetupTicket ticket);

  /// Asks the system. Completes once the person has answered.
  Future<void> allow(SetupTicket ticket);

  /// The folder songs are saved in, as it is named to people.
  String? get folder;
  bool get folderIsOwnChoice;
  Future<void> chooseFolder();
  Future<void> useDefaultFolder();

  /// The chosen language, or `system`.
  String get locale;
  void chooseLocale(String code);

  bool get backupRestored;
  bool get restoringBackup;
  Future<void> restoreBackup();

  Future<void> rememberPage(OnboardingPage page);

  /// Stores what setup asked for. False when that failed.
  Future<bool> save();
}

/// What a step may ask of the flow around it.
abstract interface class OnboardingHost {
  OnboardingStage get stage;

  /// Null on the tour alone.
  OnboardingSetup? get setup;
  AppLocalizations get l10n;

  /// The colours of the app as they are picked on the way.
  OnboardingLook get look;

  /// Builds the controls again.
  void refresh();
}

/// Where the cover of the sample song is on a step, in units of the scene.
/// The flow paints it, so it moves on from one step to the next.
@immutable
class HeroPose {
  const HeroPose(
    this.x,
    this.y,
    this.size,
    this.radius, {
    this.turn = 0,
    this.saved = 1,
  });

  final double x;
  final double y;
  final double size;
  final double radius;
  final double turn;

  /// How far it has filled with colour, 0 to 1.
  final double saved;
}

/// One step: its colours, its words, its picture and how it comes in.
abstract class OnboardingStep {
  OnboardingStep(this.host);

  final OnboardingHost host;
  OnboardingStage get stage => host.stage;
  AppLocalizations get l10n => host.l10n;

  OnboardingPage get page;
  Color get background;
  Color get ink;

  /// Two bands of colour that run ahead of the step as it comes in.
  (Color, Color) get echo;

  String get title;
  String get message;

  /// The label of the button at the foot.
  String get action => l10n.setupNext;

  /// Seconds since the words began to come in.
  double get wordsTime => time - .04;

  late final words = StageWords(stage);
  SceneFrame frame = const SceneFrame(206, 230, 1);

  /// Seconds since the step came on screen.
  double get time => _start < 0 ? 0 : stage.now - _start;
  double _start = -1;

  /// Sideways move of the picture while the next step comes in.
  double push = 0;

  bool get isOpen => _start >= 0;

  void open() {
    _start = stage.now;
    enter();
  }

  /// Lays the words out and gives the picture the room below them.
  void layOut() {
    words.set(title, message, ink, stage.wordsWidth);
    frame = stage.frameBelow(
      stage.wordsTop + math.max(_usualWords, wordsHeight),
    );
  }

  /// A headline of two lines and a message of one.
  static const _usualWords = 129.0;

  double get wordsHeight => words.height;

  /// The person goes on from here.
  void leave() {}

  void close() => _start = -1;

  /// Puts the clock of this step at [seconds].
  void rewind(double seconds) => _start = stage.now - seconds;

  /// Resets what the last visit left.
  void enter() {}

  /// Moves everything on by one frame.
  void update() {}

  void paintBackground(Canvas canvas) =>
      canvas.drawRect(Offset.zero & stage.size, Paint()..color = background);

  /// The shapes around the picture, in screen units.
  void paintShapes(ShapeBrush brush) {}

  /// The picture itself, in units of the scene.
  void paintScene(ShapeBrush brush) {}

  /// What lies above the cover of the song.
  void paintOver(ShapeBrush brush) {}

  /// The song on this step, or null while it is not there.
  HeroPose? get hero => null;

  /// The controls. They are placed on the picture with [StagePoses].
  Widget build(BuildContext context) => const SizedBox.shrink();

  /// The area this step covers when it has come in by [f].
  Path entrance(double f);

  /// How much larger than a phone the screen is, for entrances.
  double get reach =>
      math.sqrt(math.pow(stage.width, 2) + math.pow(stage.height, 2)) / 1003.5;

  static double rush(double f) => f * f * (1.6 - .6 * f);

  /// Adds a shape to an entrance.
  static void grow(
    Path path,
    SoftOutline shape,
    double x,
    double y,
    double radius, [
    double turn = 0,
  ]) {
    if (radius <= .3) return;
    path.addPath(placePath(shape.path, x, y, radius, turn), Offset.zero);
  }
}

typedef PutChild =
    void Function(
      int child,
      double x,
      double y, {
      double scale,
      double turn,
      double opacity,
    });

/// Places controls on a step's picture and moves them without a rebuild.
class StagePoses extends StatelessWidget {
  const StagePoses({
    super.key,
    required this.step,
    required this.sizes,
    required this.place,
    required this.children,
  });

  final OnboardingStep step;

  /// The size of each child in units of the scene.
  final List<Size> sizes;

  /// Called for every frame to put the children at their middles.
  final void Function(PutChild put) place;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Flow(delegate: _PoseDelegate(this), children: children);
}

class _PoseDelegate extends FlowDelegate {
  _PoseDelegate(this.poses) : super(repaint: poses.step.stage);

  final StagePoses poses;

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(poses.sizes[i]);

  @override
  void paintChildren(FlowPaintingContext context) {
    final step = poses.step;
    final frame = step.frame;
    poses.place((
      child,
      x,
      y, {
      double scale = 1,
      double turn = 0,
      double opacity = 1,
    }) {
      if (opacity <= .004 || scale <= .004) return;
      final size = poses.sizes[child];
      final zoom = frame.scale * scale;
      context.paintChild(
        child,
        transform:
            Matrix4.translationValues(frame.x(x) + step.push, frame.y(y), 0)
              ..rotateZ(turn)
              ..scaleByDouble(zoom, zoom, 1, 1)
              ..translateByDouble(-size.width / 2, -size.height / 2, 0, 1),
        opacity: math.min(1, opacity),
      );
    });
  }

  @override
  bool shouldRelayout(_PoseDelegate oldDelegate) => true;

  @override
  bool shouldRepaint(_PoseDelegate oldDelegate) => true;
}

/// Something to press that paints itself, and gives under the finger.
class StagePress extends StatefulWidget {
  const StagePress({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
    this.selected,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool? selected;
  final Widget child;

  @override
  State<StagePress> createState() => _StagePressState();
}

class _StagePressState extends State<StagePress> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    container: true,
    label: widget.label,
    selected: widget.selected,
    enabled: widget.onPressed != null,
    onTap: widget.onPressed,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapDown: widget.onPressed == null ? null : (_) => _press(true),
      onTapUp: (_) => _press(false),
      onTapCancel: () => _press(false),
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _down ? .95 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 130),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    ),
  );
}

/// A button of the first run: a plain filled shape that gives under a press.
class StageButton extends StatefulWidget {
  const StageButton({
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

  /// Read instead of the child when set.
  final String? label;
  final bool? selected;
  final bool? toggled;

  @override
  State<StageButton> createState() => _StageButtonState();
}

class _StageButtonState extends State<StageButton> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.label;
    return Semantics(
      button: true,
      container: true,
      selected: widget.selected,
      toggled: widget.toggled,
      label: label,
      child: AnimatedScale(
        scale: _down ? .95 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 130),
        curve: Curves.easeOut,
        child: Material(
          color: widget.color,
          borderRadius: widget.radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onPressed,
            onHighlightChanged: _press,
            splashColor: widget.ink.withValues(alpha: .1),
            highlightColor: widget.ink.withValues(alpha: .06),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: widget.ink),
              child: IconTheme.merge(
                data: IconThemeData(color: widget.ink),
                child: label == null
                    ? widget.child
                    : ExcludeSemantics(child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Connected buttons: round ends, small inner corners, and the picked one
/// turns into a pill and takes a little more room.
class StageGroup extends StatelessWidget {
  const StageGroup({
    super.key,
    required this.labels,
    required this.selected,
    required this.onPicked,
    required this.color,
    required this.ink,
    required this.restColor,
    required this.restInk,
    this.icons,
    this.fontSize = 16,
  });

  final List<String> labels;
  final List<IconData>? icons;

  /// None is picked below zero.
  final int selected;
  final ValueChanged<int> onPicked;
  final Color color;
  final Color ink;
  final Color restColor;
  final Color restInk;
  final double fontSize;

  static const _gap = 3.0;
  static const _inner = 9.0;

  TextStyle get _style =>
      TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600);
  TextStyle get _foldedStyle =>
      _style.copyWith(fontSize: fontSize * .88, height: 1.12);

  /// Equal widths while every label fits. A longer label takes room from the
  /// shorter ones, and breaks into two lines when that is not enough. Gives
  /// the width each label breaks at (null on one line) and the button widths.
  (List<double?>, List<double>) _fit(BuildContext context, double room) {
    final style = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text, TextStyle own) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style.merge(own)),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width;
    }

    // The picked one grows at the cost of the others.
    double need(double text) => (text + 16 + (icons == null ? 0 : 28)) * 1.06;

    final breaks = List<double?>.filled(labels.length, null);
    final needs = [for (final label in labels) need(measure(label, _style))];
    double sum() => needs.reduce((a, b) => a + b);
    while (sum() > room) {
      final foldable = [
        for (final (i, label) in labels.indexed)
          if (breaks[i] == null && label.contains(' ')) i,
      ];
      if (foldable.isEmpty) break;
      final i = foldable.reduce((a, b) => needs[a] >= needs[b] ? a : b);
      final folded = [
        for (final space in ' '.allMatches(labels[i]))
          measure(
            labels[i].replaceRange(space.start, space.end, '\n'),
            _foldedStyle,
          ),
      ].reduce(math.min);
      breaks[i] = folded;
      needs[i] = need(folded);
    }
    if (sum() >= room) return (breaks, needs);
    // Raises the narrow ones to one common width until the room is used.
    var level = room / needs.length;
    for (final _ in needs) {
      final wide = needs.where((need) => need > level);
      final narrow = needs.length - wide.length;
      if (narrow == 0) break;
      level = (room - wide.fold(0.0, (a, b) => a + b)) / narrow;
    }
    return (breaks, [for (final need in needs) math.max(need, level)]);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      final room = constraints.maxWidth - _gap * (labels.length - 1);
      final (breaks, widths) = _fit(context, room);
      return TweenAnimationBuilder<double>(
        // Runs on after every pick; each button reads its own share.
        key: ValueKey(labels.length),
        tween: Tween(begin: selected.toDouble(), end: selected.toDouble()),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        builder: (context, at, _) {
          double share(int i) => (1 - (at - i).abs()).clamp(0.0, 1.0);
          final weights = [
            for (final (i, width) in widths.indexed)
              width * (1 + share(i) * .16),
          ];
          final sum = weights.reduce((a, b) => a + b);
          return Row(
            children: [
              for (final (i, label) in labels.indexed) ...[
                if (i > 0) const SizedBox(width: _gap),
                SizedBox(
                  width: room * weights[i] / sum,
                  height: height,
                  child: StageButton(
                    color: i == selected ? color : restColor,
                    ink: i == selected ? ink : restInk,
                    selected: i == selected,
                    radius: BorderRadius.horizontal(
                      left: Radius.circular(
                        mix(i == 0 ? height / 2 : _inner, height / 2, share(i)),
                      ),
                      right: Radius.circular(
                        mix(
                          i == labels.length - 1 ? height / 2 : _inner,
                          height / 2,
                          share(i),
                        ),
                      ),
                    ),
                    onPressed: () => onPicked(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (icons case final icons?) ...[
                                Icon(icons[i], size: 21),
                                const SizedBox(width: 7),
                              ],
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: breaks[i] ?? double.infinity,
                                ),
                                child: Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  style: breaks[i] == null
                                      ? _style
                                      : _foldedStyle,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      );
    },
  );
}
