import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_page.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart'
    show desktopNarrowBreakpoint;
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopOwnTitleBarFor;
import 'package:mornye/widgets/link/desk/desk_devices.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';

/// Pairs a phone on a page over the pane. It grows out of [from], or out of
/// the free place in the picture, and goes back there.
Future<void> openDeskPairing(
  BuildContext context,
  WidgetRef ref, {
  DeskPhonePlace? from,
}) {
  final devices = ref.read(deskDevicesProvider);
  return Navigator.of(context).push(
    DeskPairingRoute(
      devices: devices,
      from: from ?? devices.freePlace?.call(),
      label: context.l10n.linkDesktopPairPhone,
    ),
  );
}

class DeskPairingRoute extends MaterialMotionRoute<void> {
  DeskPairingRoute({required this.devices, required this.label, this.from});

  /// What the picture below hears about the phone that comes.
  final DeskDevices devices;
  final String label;

  /// Where the page grows from and closes to, on the screen.
  DeskPhonePlace? from;

  /// The shape the page has on its way.
  SoftShape shape = SoftShape.cookie9;

  /// Where the phone is on the page and how far it has turned, once one is
  /// connected: the page then closes around it.
  ({Offset center, double turn})? phone;

  /// How much of the way back to the picture is left. The phone there takes
  /// over before the last of the spring, so the two never show at once.
  double get left => segment(entrance.value, .02, 1);

  // The options stay until the page covers them.
  @override
  bool get opaque => false;

  @override
  Duration get openingTime => const Duration(milliseconds: 700);

  @override
  Animation<double> get entranceClock => controller!.view;

  static final _open = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 46,
    ratio: 1,
  );
  static final _close = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 62,
    ratio: 1,
  );

  @override
  Simulation simulation({required bool forward}) => SpringSimulation(
    MotionPace.spring(forward ? _open : _close),
    controller!.value,
    forward ? 1 : 0,
    0,
    tolerance: const Tolerance(distance: .003, velocity: .02),
    snapToEnd: true,
  );

  @override
  Widget buildContent(BuildContext context) => DeskPairingPage(route: this);

  @override
  Widget buildMotion(
    BuildContext context,
    Animation<double> animation,
    Widget child,
  ) => _Grown(route: this, animation: animation, child: child);
}

/// The room of the page in its pane: the player floats over it, and a small
/// window keeps its bar free.
EdgeInsets deskPairingMargin(BuildContext context) {
  // The pane of a small window starts under the title bar already.
  if (_overBar(context)) return const EdgeInsets.fromLTRB(8, 0, 8, 84);
  final top = desktopOwnTitleBarFor(context) ? 36.0 : 12.0;
  return Directionality.of(context) == TextDirection.rtl
      ? EdgeInsets.fromLTRB(12, top, 0, 12)
      : EdgeInsets.fromLTRB(0, top, 12, 12);
}

/// Whether the window, not just this pane, is so narrow that the navigation
/// floats at its bottom.
bool _overBar(BuildContext context) {
  final view = View.of(context);
  return view.physicalSize.width /
          view.devicePixelRatio /
          AdaptiveUiScale.of(context) <
      desktopNarrowBreakpoint;
}

class _Grown extends StatelessWidget {
  const _Grown({
    required this.route,
    required this.animation,
    required this.child,
  });

  final DeskPairingRoute route;
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final margin = deskPairingMargin(context);
      final ground = Theme.of(context).scaffoldBackgroundColor;
      return Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _GroundPainter(animation, ground)),
          ),
          Positioned.fill(
            child: Padding(
              padding: margin,
              child: ClipPath(
                clipper: _GrownClipper(route, animation, context, margin),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    _overBar(context) ? 28 : 36,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Covers what is around the page as it opens.
class _GroundPainter extends CustomPainter {
  _GroundPainter(this.animation, this.color) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = segment(animation.value, .55, .92);
    if (shown <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = color.withValues(alpha: color.a * shown),
    );
  }

  @override
  bool shouldRepaint(_GroundPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.animation != animation;
}

class _GrownClipper extends CustomClipper<Path> {
  _GrownClipper(this.route, this.animation, this.context, this.margin)
    : super(reclip: animation);

  final DeskPairingRoute route;
  final Animation<double> animation;
  final BuildContext context;
  final EdgeInsets margin;

  @override
  Path getClip(Size size) {
    final open = route.phone == null
        ? animation.value.clamp(0.0, 1.0)
        : route.left;
    if (open >= .999) return Path()..addRect(Offset.zero & size);
    if (route.phone != null && open <= 0) return Path();
    final middle = size.center(Offset.zero);
    final from =
        route.startIn(context, margin) ?? (center: middle, radius: 10.0);
    final grown = open * open * (1.7 - .7 * open);
    final phone = route.phone;
    final center = phone == null
        ? Offset.lerp(from.center, middle, open)!
        : Offset.lerp(
            Offset.lerp(from.center, phone.center, open),
            middle,
            open * open,
          )!;
    return placePath(
      route.shape.path,
      center.dx,
      center.dy,
      mix(from.radius, size.longestSide * .5 + size.shortestSide * .5, grown),
      phone == null ? open * .9 : phone.turn * open,
    );
  }

  @override
  bool shouldReclip(_GrownClipper oldClipper) =>
      oldClipper.route != route ||
      oldClipper.animation != animation ||
      oldClipper.margin != margin;
}

extension DeskPairingStart on DeskPairingRoute {
  /// [from] on the page, which leaves [margin] free in the [pane].
  DeskPhonePlace? startIn(BuildContext pane, EdgeInsets margin) {
    final from = this.from;
    final box = pane.findRenderObject();
    if (from == null || box is! RenderBox || !box.attached || !box.hasSize) {
      return null;
    }
    return (
      center: box.globalToLocal(from.center) - margin.topLeft,
      radius: math.max(1, from.radius),
    );
  }
}
