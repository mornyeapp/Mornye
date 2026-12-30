import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_plan.dart';
import 'package:mornye/screens/settings/profile/profile_ring.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

/// The ring, the photo in it and the name, over the page. They leave more
/// slowly than the page scrolls, and the photo and the name end in the bar.
class ProfileHead extends StatefulWidget {
  const ProfileHead({
    super.key,
    required this.plan,
    required this.motion,
    required this.scrolled,
    required this.opening,
    required this.source,
    this.sourceOpacity,
    this.sourceFillsCircle = false,
    required this.name,
    required this.asks,
    required this.ringName,
    required this.nameEnd,
    required this.photo,
  });

  /// How the bar and its frost come and go while the page covers Settings.
  static const barFade = OpeningRamp(.5, .9);

  final ProfilePlan plan;
  final ProfileMotion motion;

  /// How far the page under it is scrolled.
  final ValueNotifier<double> scrolled;
  final Animation<double> opening;

  /// Where the photo comes from, while there is such a place.
  final Rect? Function() source;
  final Animation<double>? sourceOpacity;
  final bool sourceFillsCircle;
  final String name;

  /// Whether [name] only asks for one.
  final bool asks;

  /// The name of a slice around the ring.
  final String Function(ProfileFace face, int slice) ringName;

  /// The room the buttons at the end of the bar take.
  final double nameEnd;

  /// The photo, as large as [ProfilePlan.photo] says.
  final Widget photo;

  @override
  State<ProfileHead> createState() => _ProfileHeadState();
}

class _ProfileHeadState extends State<ProfileHead> {
  final _labels = <(ProfileFace, int, bool), TextPainter>{};
  TextPainter? _name;
  RingInk? _ink;
  final _travel = ValueNotifier(0.0);

  @override
  void initState() {
    super.initState();
    widget.scrolled.addListener(_follow);
    _follow();
  }

  // Past the dock the photo and title stay in the bar. On a wide page
  // only the column beside them scrolls.
  void _follow() {
    final plan = widget.plan;
    final offset = widget.scrolled.value;
    final dock = plan.docked(offset);
    if (plan.beside || dock == 1 && plan.docked(_travel.value) == 1) return;
    _travel.value = offset;
  }

  void _forget() {
    for (final label in _labels.values) {
      label.dispose();
    }
    _labels.clear();
    _name?.dispose();
    _name = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _forget();
    _ink = RingInk(Theme.of(context).colorScheme);
  }

  @override
  void didUpdateWidget(ProfileHead oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrolled != oldWidget.scrolled) {
      oldWidget.scrolled.removeListener(_follow);
      widget.scrolled.addListener(_follow);
    }
    _follow();
    // The words come from the page, which builds when any of them changes.
    _forget();
  }

  @override
  void dispose() {
    widget.scrolled.removeListener(_follow);
    _travel.dispose();
    _forget();
    super.dispose();
  }

  TextPainter _line(String text, TextStyle style, {double scale = 1}) =>
      TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: TextScaler.linear(scale),
        maxLines: 1,
        ellipsis: '\u2026',
      );

  /// The name of a slice; [bold] on a ball or while it is pointed at.
  TextPainter _label(ProfileFace face, int slice, {required bool bold}) {
    final scheme = _ink!.scheme;
    final leads =
        widget.motion.ring.figures.slices[face]?[slice].leads ?? false;
    return _labels[(face, slice, bold)] ??= _line(
      widget.ringName(face, slice),
      Theme.of(context).textTheme.labelMedium!.copyWith(
        fontSize: 12.5,
        height: 1.1,
        letterSpacing: 0,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
        color: face == ProfileFace.week
            ? leads
                  ? scheme.onPrimary
                  : scheme.onSurface
            : scheme.onSurfaceVariant,
      ),
      scale: math.min(widget.plan.textScale, 1.15),
    )..layout();
  }

  TextPainter _nameLine(double width) {
    final scheme = _ink!.scheme;
    final line = _name ??= _line(
      widget.name,
      Theme.of(context).textTheme.headlineLarge!.copyWith(
        fontSize: widget.plan.nameSize,
        height: 1.2,
        letterSpacing: -.022 * widget.plan.nameSize,
        fontWeight: FontWeight.w700,
        color: widget.asks ? scheme.primary : scheme.onSurface,
      ),
      scale: widget.plan.textScale,
    );
    return line..layout(maxWidth: math.max(0, width));
  }

  @override
  Widget build(BuildContext context) {
    final moves = [widget.motion.edited, _travel, widget.opening];
    final photo = widget.plan.photo;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              // The page passes under the bar, with the ring and the name.
              if (!widget.plan.beside)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: widget.plan.bar + 28,
                  child: TopBarFrost(
                    presence: widget.opening.drive(ProfileHead.barFade),
                    follow: (
                      changes: _travel,
                      read: () =>
                          ((widget.scrolled.value -
                                      widget.plan.middle.dy +
                                      150) /
                                  60)
                              .clamp(0.0, 1.0),
                    ),
                  ),
                ),
              CustomPaint(
                painter: _HeadPainter(
                  this,
                  repaint: Listenable.merge([widget.motion.ring, ...moves]),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                width: photo * 2,
                height: photo * 2,
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    widget.motion.outline,
                    ?widget.sourceOpacity,
                    ...moves,
                  ]),
                  builder: (context, child) {
                    final (:at, :radius, :clear) = place();
                    // An unshaped avatar fills the card's circle. The
                    // profile's circle leaves space between it and the ring.
                    final crop = widget.sourceFillsCircle
                        ? mix(
                            1 / SoftShape.circle.radii.first,
                            1,
                            widget.opening.value.clamp(0.0, 1.0),
                          )
                        : 1.0;
                    return Transform(
                      transform: Matrix4.translationValues(
                        at.dx - radius,
                        at.dy - radius,
                        0,
                      )..scaleByDouble(radius / photo, radius / photo, 1, 1),
                      child: Opacity(
                        opacity: clear,
                        child: ClipPath(
                          clipper: _OutlineClipper(
                            widget.motion.outline.value,
                            crop,
                          ),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: RepaintBoundary(child: widget.photo),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Where the photo is right now.
  ({Offset at, double radius, double clear}) place() {
    final open = widget.opening.value;
    final (:at, :radius, dock: _) = widget.plan.portrait(
      widget.scrolled.value,
      widget.motion.edited.value,
    );
    if (open == 1) return (at: at, radius: radius, clear: 1);
    final from = widget.source();
    if (from == null) {
      return (
        at: at,
        radius: radius * mix(.8, 1, open),
        clear: open.clamp(0, 1),
      );
    }
    return (
      at: Offset.lerp(from.center, at, open)!,
      radius: math.max(1, mix(from.shortestSide / 2, radius, open)),
      clear: mix(widget.sourceOpacity?.value ?? 1, 1, open.clamp(0.0, 1.0)),
    );
  }
}

class _OutlineClipper extends CustomClipper<Path> {
  const _OutlineClipper(this.outline, this.crop);

  /// One the [ShapeMorph] keeps until it moves.
  final Path outline;
  final double crop;

  @override
  Path getClip(Size size) => placePath(
    outline,
    size.width / 2,
    size.height / 2,
    size.shortestSide / 2 * crop,
  );

  @override
  bool shouldReclip(_OutlineClipper oldClipper) =>
      oldClipper.crop != crop || !identical(oldClipper.outline, outline);
}

class _HeadPainter extends CustomPainter {
  _HeadPainter(this.head, {required super.repaint}) : plan = head.widget.plan;

  final _ProfileHeadState head;
  final ProfilePlan plan;

  static double _part(double value) => value.clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final ProfileHead(:motion, :opening) = head.widget;
    final open = opening.value;
    final scroll = head.widget.scrolled.value;
    final edited = motion.edited.value;
    final dock = plan.portrait(scroll, edited).dock;
    final place = head.place();
    _paintRing(canvas, place.at, place.radius, open, edited, dock);
    _paintName(canvas, size, scroll, open, edited, dock);
  }

  void _paintRing(
    Canvas canvas,
    Offset at,
    double radius,
    double open,
    double edited,
    double dock,
  ) {
    final motion = head.widget.motion;
    final ring = motion.ring;
    final ink = head._ink!;
    final grown = radius / plan.photo / (1 + .06 * edited);
    final size = (
      inner: plan.ring.inner * grown,
      reach: plan.ring.reach * grown * mix(1, .3, smooth(dock)),
    );
    final clarity = ProfileRing.clarityAt(dock) * _part(open * 3 - .6);
    if (clarity <= 0) return;
    ring.lay(size, ink, motion.time);
    final shown = _part(1 - dock * 1.5);
    ring.paint(canvas, at, size, ink, shown: shown, clarity: clarity);
    final named =
        clarity * _part(ring.open.value * 3 - 2) * _part(shown * 2 - 1);
    if (ring.leaving case final face?) {
      _paintLabels(canvas, face, at, size, named * ring.left);
    }
    if (ring.face case final face?) {
      _paintLabels(canvas, face, at, size, named * ring.settled);
    }
  }

  void _paintLabels(
    Canvas canvas,
    ProfileFace face,
    Offset middle,
    RingSize size,
    double shown,
  ) {
    if (shown <= .01) return;
    final ring = head.widget.motion.ring;
    final labels = ring.layout.labels(face);
    if (labels.isEmpty) return;
    if (shown < .99) {
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, shown));
    }
    for (final (:slice, :angle, :out, :past) in labels) {
      final line = head._label(
        face,
        slice,
        bold: face == ProfileFace.week || ring.selected == slice,
      );
      final turned = angle + ring.turn.value;
      // Beside the ring a wide name keeps clear of the beads.
      final aside = past == 0
          ? 0.0
          : math.sin(turned).abs() * math.max(0, line.width / 2 - 13);
      final away = size.inner + size.reach * out + past + aside;
      final at =
          middle + Offset(math.sin(turned) * away, -math.cos(turned) * away);
      line.paint(canvas, at - Offset(line.width / 2, line.height / 2));
    }
    if (shown < .99) canvas.restore();
  }

  /// The name under the ring, on its way beside the photo in the bar.
  void _paintName(
    Canvas canvas,
    Size size,
    double scroll,
    double open,
    double edited,
    double dock,
  ) {
    final shown = _part(open * 2.4 - 1.2) * _part(1 - edited * 1.6);
    if (shown <= .01) return;
    final along = smooth(dock);
    final scale = mix(1, 20 / plan.nameSize, along);
    final bar = size.width - ProfilePlan.smallName - head.widget.nameEnd;
    final line = head._nameLine(mix(plan.width, bar / scale, along));
    final pulled = plan.beside ? 0.0 : math.min(0.0, scroll) * -.35;
    final moved = plan.beside ? 0.0 : math.max(0.0, scroll);
    final rise = (1 - easeOut(open * 2 - 1)) * 24;
    final rest = Offset(
      plan.middle.dx - line.width / 2,
      plan.nameTop + (plan.nameHeight - line.height) / 2 + pulled - moved,
    );
    final docked = Offset(
      plan.rtl
          ? size.width - ProfilePlan.smallName - line.width * scale
          : ProfilePlan.smallName,
      plan.bar - line.height * scale / 2,
    );
    final at = Offset.lerp(rest, docked, along)!.translate(0, rise);
    canvas.save();
    if (shown < .99) {
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, shown));
    }
    canvas
      ..translate(at.dx, at.dy)
      ..scale(scale);
    line.paint(canvas, Offset.zero);
    if (shown < .99) canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HeadPainter oldDelegate) => true;
}
