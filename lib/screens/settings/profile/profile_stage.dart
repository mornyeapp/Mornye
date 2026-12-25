import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_plan.dart';
import 'package:mornye/screens/settings/profile/profile_words.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/motion/rolling_line.dart';

/// What a finger finds under the ring and the photo, which are drawn over
/// the page: the touches of the ring, the words under it and its faces.
class ProfileStage extends StatelessWidget {
  const ProfileStage({
    super.key,
    required this.plan,
    required this.motion,
    required this.scrolled,
    required this.opening,
    required this.figures,
    required this.lineOf,
    required this.name,
    required this.onAddName,
    this.action,
  });

  final ProfilePlan plan;
  final ProfileMotion motion;
  final ValueNotifier<double> scrolled;
  final Animation<double> opening;
  final ProfileFigures figures;

  /// The words for what the ring shows, or null while they are read.
  final ProfileLine? Function(RingSight sight) lineOf;
  final String name;

  /// Asks for the name where there is none.
  final VoidCallback? onAddName;

  /// Takes the place of the faces while there are none.
  final Widget? action;

  /// The ring may still show the numbers from before this build.
  RingSight _sightOf(RingSight sight) {
    final slices = figures.slices[sight.face];
    return slices == null
        ? (face: figures.faces.firstOrNull, slice: -1)
        : (
            face: sight.face,
            slice: sight.slice < slices.length ? sight.slice : -1,
          );
  }

  @override
  Widget build(BuildContext context) {
    final left = plan.middle.dx - plan.width / 2;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: plan.beside ? left : 0,
          width: plan.beside ? plan.width : plan.size.width,
          top: plan.bar + 28,
          height: plan.nameTop - plan.bar - 28,
          child: _RingTouch(stage: this),
        ),
        Positioned(
          left: left,
          width: plan.width,
          top: plan.nameTop,
          height: plan.nameHeight,
          child: Semantics(
            header: onAddName == null,
            button: onAddName != null,
            label: name,
            onTap: onAddName,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAddName,
            ),
          ),
        ),
        Positioned(
          left: left,
          width: plan.width,
          top: plan.titleTop,
          child: ProfileRise(
            opening: opening,
            edited: motion.edited,
            order: 1,
            child: ValueListenableBuilder(
              valueListenable: motion.sight,
              builder: (context, sight, _) =>
                  _Headline(plan: plan, line: lineOf(_sightOf(sight))),
            ),
          ),
        ),
        if (action case final action?)
          Positioned(
            left: left,
            width: plan.width,
            top: plan.facesTop,
            child: ProfileRise(
              opening: opening,
              edited: motion.edited,
              order: 2,
              child: Center(child: action),
            ),
          )
        else if (!figures.isEmpty)
          Positioned(
            left: left,
            width: plan.width,
            top: plan.facesTop,
            height: plan.facesHeight,
            child: ProfileRise(
              opening: opening,
              edited: motion.edited,
              order: 2,
              child: ValueListenableBuilder(
                valueListenable: motion.sight,
                builder: (context, sight, _) => _Faces(
                  plan: plan,
                  faces: figures.faces,
                  shown: _sightOf(sight).face,
                  onShow: (face) {
                    HapticFeedback.selectionClick();
                    motion.look((ring) => ring.show(face));
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Rises into its place with the opening, one after the [order] before it,
/// and gives way while the page is edited.
class ProfileRise extends StatelessWidget {
  const ProfileRise({
    super.key,
    required this.opening,
    required this.edited,
    this.order = 0,
    this.dimmed = 0,
    required this.child,
  });

  final Animation<double> opening;
  final ValueNotifier<double> edited;
  final int order;

  /// How clear it stays while the page is edited.
  final double dimmed;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([opening, edited]),
    builder: (context, child) {
      final open = opening.value;
      final away = segment(edited.value, 0, .55);
      return IgnorePointer(
        ignoring: edited.value > .1,
        child: ExcludeSemantics(
          excluding: edited.value > .1,
          child: Opacity(
            opacity:
                segment(open, .5 + order * .04, .92) * mix(1, dimmed, away),
            child: Transform.translate(
              offset: Offset(0, (1 - easeOut(open * 2 - 1)) * (24 + order * 5)),
              child: child,
            ),
          ),
        ),
      );
    },
    child: child,
  );
}

/// The touches of the ring: a tap or a long press on a slice asks what it
/// is, a swipe turns to the next face, and a pointer only has to come near.
class _RingTouch extends StatefulWidget {
  const _RingTouch({required this.stage});

  final ProfileStage stage;

  @override
  State<_RingTouch> createState() => _RingTouchState();
}

class _RingTouchState extends State<_RingTouch> {
  double _drawn = 0;

  ProfilePlan get _plan => widget.stage.plan;
  ProfileMotion get _motion => widget.stage.motion;

  int _sliceAt(Offset at) {
    // The ring moves more slowly than the page this lies on.
    final scroll = widget.stage.scrolled.value;
    final portrait = _plan.portrait(scroll, 0);
    final middle = portrait.at.translate(
      _plan.beside ? _plan.width / 2 - _plan.middle.dx : 0,
      math.max(0, _plan.beside ? 0 : scroll) - _plan.bar - 28,
    );
    final grown = portrait.radius / _plan.photo;
    return _motion.ring.sliceAt(at - middle, (
      inner: _plan.ring.inner * grown,
      reach: _plan.ring.reach * grown,
    ));
  }

  void _point(int slice, {bool toggles = false}) {
    final ring = _motion.ring;
    final next = toggles && slice == ring.selected ? -1 : slice;
    if (next == ring.selected) return;
    if (next >= 0 && toggles) HapticFeedback.selectionClick();
    _motion.look((ring) => ring.select(next));
  }

  void _scrub(Offset at) {
    final slice = _sliceAt(at);
    if (slice < 0 || slice == _motion.ring.selected) return;
    HapticFeedback.selectionClick();
    _motion.look((ring) => ring.select(slice));
  }

  void _swiped(double velocity) {
    // A tap cancels a drag that never began.
    if (!_motion.held) return;
    _motion.held = false;
    final far = _drawn.abs() > 46;
    if (far || velocity.abs() > 420) {
      final way = far ? _drawn : velocity;
      final by = (way < 0) != _plan.rtl ? 1 : -1;
      HapticFeedback.selectionClick();
      _motion.look((ring) => ring.showNext(by));
    } else {
      _motion.wake();
    }
  }

  @override
  Widget build(BuildContext context) => _RingSemantics(
    stage: widget.stage,
    child: MouseRegion(
      onHover: (event) => _point(_sliceAt(event.localPosition)),
      onExit: (_) => _point(-1),
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (tap) => tap.onTapUp = (details) {
                  if (details.kind == PointerDeviceKind.mouse) return;
                  _point(_sliceAt(details.localPosition), toggles: true);
                },
              ),
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  duration: const Duration(milliseconds: 220),
                ),
                (press) => press
                  ..onLongPressStart = ((details) =>
                      _scrub(details.localPosition))
                  ..onLongPressMoveUpdate = ((details) =>
                      _scrub(details.localPosition)),
              ),
          HorizontalDragGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                HorizontalDragGestureRecognizer
              >(
                HorizontalDragGestureRecognizer.new,
                (drag) => drag
                  ..onStart = ((_) {
                    _drawn = 0;
                    _motion
                      ..held = true
                      ..wake();
                  })
                  ..onUpdate = ((details) {
                    _drawn += details.delta.dx;
                    _motion.ring.turn.value += details.delta.dx * .0052;
                    _motion.wake();
                  })
                  ..onEnd = ((details) =>
                      _swiped(details.velocity.pixelsPerSecond.dx))
                  ..onCancel = (() => _swiped(0)),
              ),
        },
      ),
    ),
  );
}

/// Reads the ring out slice by slice, as a slider would its steps.
class _RingSemantics extends StatelessWidget {
  const _RingSemantics({required this.stage, required this.child});

  final ProfileStage stage;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: stage.motion.sight,
    builder: (context, seen, child) {
      final sight = stage._sightOf(seen);
      final face = sight.face;
      if (face == null) return child!;
      final count = stage.figures.slices[face]!.length;
      String? read(int slice) {
        final line = stage.lineOf((face: face, slice: slice));
        return line == null ? null : '${line.title}, ${line.note}';
      }

      final next = math.min(count - 1, sight.slice + 1);
      final before = math.max(-1, sight.slice - 1);
      return Semantics(
        slider: true,
        label: ProfileWords.faceName(context.l10n, face),
        value: read(sight.slice),
        increasedValue: read(next),
        decreasedValue: read(before),
        onIncrease: () => stage.motion.look((ring) => ring.select(next)),
        onDecrease: () => stage.motion.look((ring) => ring.select(before)),
        child: child,
      );
    },
    child: child,
  );
}

/// What the ring says, in a line and a note under it.
class _Headline extends StatelessWidget {
  const _Headline({required this.plan, required this.line});

  final ProfilePlan plan;
  final ProfileLine? line;

  @override
  Widget build(BuildContext context) {
    final line = this.line;
    if (line == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return MergeSemantics(
      child: Column(
        children: [
          SizedBox(
            height: plan.titleHeight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: motion.duration,
                    child: AppIcon(
                      line.icon,
                      key: ValueKey(line.icon),
                      fill: 1,
                      size: 21,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 7),
                  AnimatedSize(
                    duration: motion.duration,
                    curve: motion.curve,
                    clipBehavior: Clip.none,
                    child: RollingLine(
                      line.title,
                      alignment: AlignmentDirectional.center,
                      style: ProfileWords.titleStyle(theme),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 1),
          SizedBox(
            height: plan.noteHeight,
            child: AnimatedSwitcher(
              duration: motion.duration,
              switchInCurve: motion.curve,
              switchOutCurve: motion.leaving,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?current],
              ),
              child: Text(
                line.note,
                key: ValueKey(line.note),
                maxLines: plan.noteLines,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: ProfileWords.noteStyle(theme),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The faces of the ring, side by side. The one that shows has its name.
class _Faces extends StatelessWidget {
  const _Faces({
    required this.plan,
    required this.faces,
    required this.shown,
    required this.onShow,
  });

  final ProfilePlan plan;
  final List<ProfileFace> faces;
  final ProfileFace? shown;
  final ValueChanged<ProfileFace> onShow;

  static const double _gap = 4;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge!.copyWith(
      fontSize: 14.5,
      height: 1.2,
      fontWeight: FontWeight.w600,
    );
    var widest = 0.0;
    for (final face in faces) {
      final line = TextPainter(
        text: TextSpan(
          text: ProfileWords.faceName(context.l10n, face),
          style: style,
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      widest = math.max(widest, line.width);
      line.dispose();
    }
    final count = faces.length;
    // Beside the widest name the others still have to fit.
    final room = (plan.width - _gap * (count - 1) - widest - 12) / count;
    final width = room.clamp(36.0, plan.dense ? 44.0 : 48.0);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, face) in faces.indexed) ...[
            if (i > 0) const SizedBox(width: _gap),
            _FaceButton(
              face: face,
              shown: face == shown,
              first: i == 0,
              last: i == count - 1,
              width: width,
              height: plan.facesHeight,
              style: style,
              onTap: () => onShow(face),
            ),
          ],
        ],
      ),
    );
  }
}

class _FaceButton extends StatelessWidget {
  const _FaceButton({
    required this.face,
    required this.shown,
    required this.first,
    required this.last,
    required this.width,
    required this.height,
    required this.style,
    required this.onTap,
  });

  final ProfileFace face;
  final bool shown;
  final bool first;
  final bool last;
  final double width;
  final double height;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = ProfileWords.faceName(context.l10n, face);
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final rest = Color.alphaBlend(
      scheme.onSurface.withValues(alpha: .1),
      scheme.surface,
    );
    return Semantics(
      button: true,
      selected: shown,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: shown ? '' : name,
        excludeFromSemantics: true,
        child: TweenAnimationBuilder(
          tween: Tween(end: shown ? 1.0 : 0.0),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, open, text) {
            final along = open.clamp(0.0, 1.0);
            final start = Radius.circular(mix(first ? 23 : 9, 23, along));
            final end = Radius.circular(mix(last ? 23 : 9, 23, along));
            final shape = RoundedRectangleBorder(
              borderRadius: BorderRadiusDirectional.horizontal(
                start: start,
                end: end,
              ),
            );
            final ink = Color.lerp(scheme.onSurface, scheme.onPrimary, along)!;
            return Material(
              color: Color.lerp(rest, scheme.primary, along),
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: SizedBox(
                  height: height,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(width: mix((width - 21) / 2, 13.5, along)),
                      AppIcon(
                        ProfileWords.faceIcon(face),
                        size: 21,
                        color: ink,
                      ),
                      ClipRect(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: math.max(0, open),
                          child: Opacity(
                            opacity: segment(along, .35, .9),
                            child: DefaultTextStyle.merge(
                              style: style.copyWith(color: ink),
                              child: text!,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: math.max(0, mix((width - 21) / 2, 16, along)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 5),
            child: Text(name, maxLines: 1, softWrap: false),
          ),
        ),
      ),
    );
  }
}
