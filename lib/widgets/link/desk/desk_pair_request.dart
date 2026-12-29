import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/stage_clock.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/link/desk/desk_devices.dart';
import 'package:mornye/widgets/link/desk/desk_pairing_qr.dart';
import 'package:mornye/widgets/link/link_device_picture.dart';
import 'package:mornye/widgets/link/link_digit_shapes.dart';
import 'package:mornye/widgets/link/link_pair_request_answer.dart';

/// "Allow `phone`?" on a computer, with the six shapes the phone shows too.
/// Allowing takes a click, or Tab and then Enter: the focus starts on Deny,
/// Escape denies, and a click outside answers nothing.
class DeskPairRequest extends StatefulWidget {
  const DeskPairRequest({
    super.key,
    required this.request,
    required this.events,
    required this.look,
    this.pairedAs,
    this.flight,
  });

  final LinkPairRequestAsked request;
  final Stream<LinkPairRequestEvent> events;

  /// The shape and colour the phone has once it is allowed.
  final LinkDeviceLook look;

  /// The paired device that allowing replaces, or null for a new one.
  final String? pairedAs;

  /// Takes the phone on to the picture of the devices.
  final DeskPhoneFlight? flight;

  @override
  State<DeskPairRequest> createState() => _DeskPairRequestState();
}

class _DeskPairRequestState extends State<DeskPairRequest>
    with SingleTickerProviderStateMixin, LinkPairRequestAnswer {
  /// A key that was already on its way when the question came allows nothing.
  static const _settles = Duration(milliseconds: 600);
  static const _gathers = Duration(milliseconds: 620);

  late final _clock = StageClock(this, _tick, settleSeconds: 0);
  late final _shapes = _RequestShapes(
    digits: [
      for (final digit in widget.request.code.split('')) ?int.tryParse(digit),
    ],
    look: widget.look,
  );
  final _picture = GlobalKey();
  final _denyFocus = FocusNode(debugLabel: 'deny');
  late final Timer _settling;
  Timer? _gathering;
  bool _byPointer = false;
  String? _family;

  @override
  void initState() {
    super.initState();
    awaitAnswer(widget.request, widget.events);
    _settling = Timer(_settles, () {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _denyFocus.requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shapes.still = MediaQuery.disableAnimationsOf(context);
    final font = Theme.of(context).textTheme.titleLarge ?? const TextStyle();
    if (_shapes.painter == null || font.fontFamily != _family) {
      _shapes.painter?.dispose();
      _shapes.painter = LinkDigitPainter(font);
      _family = font.fontFamily;
    }
  }

  @override
  void dispose() {
    _settling.cancel();
    _gathering?.cancel();
    _denyFocus.dispose();
    _clock.dispose();
    _shapes.dispose();
    super.dispose();
  }

  StagePace _tick(double seconds) =>
      _shapes.step(seconds) ? StagePace.moving : StagePace.still;

  void _deny() {
    if (!decided) answer(false);
  }

  void _allow() {
    final byPointer = _byPointer;
    _byPointer = false;
    if (decided || !byPointer && _settling.isActive) return;
    setState(() => decided = true);
    if (_shapes.still) return answer(true);
    _shapes.gather();
    _clock.wake();
    _gathering = Timer(MotionPace.duration(_gathers), _go);
  }

  /// The question closes, and the phone goes on alone.
  void _go() {
    if (!mounted) return;
    final box = _picture.currentContext?.findRenderObject();
    final overlay = Navigator.of(context).overlay;
    if (box is RenderBox && box.hasSize && overlay != null) {
      final away = widget.flight?.start(overlay, (
        center: box.localToGlobal(box.size.center(Offset.zero)),
        radius: _shapes.phoneRadius(box.size),
      ), widget.look);
      if (away ?? false) _shapes.leave();
    }
    answer(true);
  }

  void _outside() {
    if (_shapes.still || decided) return;
    _shapes.nudge();
    _clock.wake();
  }

  @override
  Widget build(BuildContext context) {
    _clock.sync(context, enabled: !_shapes.still, leaving: decided);
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          secondary: const Color(0xFF7B4B2C),
        ),
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _deny();
        },
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _deny},
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                key: const ValueKey('link-pair-request-outside'),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: _outside,
              ),
              AppDialogSurface(
                maxWidth: 440,
                backgroundColor: linkCodePaper,
                child: SizedBox(
                  width: 440,
                  child: LayoutBuilder(builder: _content),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, BoxConstraints constraints) {
    final l10n = context.l10n;
    final base = (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
        .copyWith(color: deskPairingInk, letterSpacing: 0);
    final headline = base.copyWith(
      fontSize: 26,
      height: 32 / 26,
      fontWeight: FontWeight.w700,
      letterSpacing: -.65,
    );
    final width = constraints.maxWidth - 56;
    final scaler = MediaQuery.textScalerOf(context);
    final low =
        MediaQuery.sizeOf(context).height < 460 + 80 * scaler.scale(16) / 16;
    final pairedAs = widget.pairedAs;
    final title = _title(context, headline, width);
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 28, 28, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: headline,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.linkDesktopPairCompareShapes(widget.request.address),
                    style: base.copyWith(fontSize: 15, height: 22 / 15),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Semantics(
                      label: widget.request.code.split('').join(' '),
                      child: RepaintBoundary(
                        child: CustomPaint(
                          key: _picture,
                          size: low
                              ? Size(width, width / 6)
                              : Size(
                                  math.min(330, width),
                                  math.min(330, width) * 2 / 3,
                                ),
                          painter: _RequestPainter(_shapes),
                        ),
                      ),
                    ),
                  ),
                  if (pairedAs != null) ...[
                    const SizedBox(height: 20),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: deskPairingInk.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Text(
                          l10n.linkDesktopPairRequestReplaces(
                            deskDeviceName(pairedAs, l10n),
                          ),
                          style: base.copyWith(fontSize: 14, height: 20 / 14),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 24),
            child: IgnorePointer(
              ignoring: decided,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  _button(
                    key: const ValueKey('link-pair-request-deny'),
                    label: l10n.linkDesktopPairRequestDeny,
                    color: Color.alphaBlend(
                      deskPairingInk.withValues(alpha: .08),
                      linkCodePaper,
                    ),
                    ink: deskPairingInk,
                    style: base,
                    first: true,
                    onPressed: _deny,
                  ),
                  Listener(
                    onPointerDown: (_) => _byPointer = true,
                    child: _button(
                      key: const ValueKey('link-pair-request-allow'),
                      label: l10n.linkDesktopPairRequestAllow,
                      color: deskPairingInk,
                      ink: linkCodePaper,
                      style: base,
                      onPressed: _allow,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The question with as much of the phone's name as two lines hold: a name
  /// is what somebody typed, and never pushes the question away.
  String _title(BuildContext context, TextStyle style, double width) {
    final l10n = context.l10n;
    final name = linkPairRequestName(widget.request);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 2,
    );
    var title = '';
    for (var most = 32; most >= 6; most -= 2) {
      title = l10n.linkDesktopPairRequestTitle(
        deskDeviceName(name, l10n, most: most),
      );
      painter
        ..text = TextSpan(text: title, style: style)
        ..layout(maxWidth: math.max(1, width));
      if (!painter.didExceedMaxLines) break;
    }
    painter.dispose();
    return title;
  }

  Widget _button({
    required Key key,
    required String label,
    required Color color,
    required Color ink,
    required TextStyle style,
    required VoidCallback onPressed,
    bool first = false,
  }) {
    final text = Text(
      label,
      style: style.copyWith(
        color: ink,
        fontSize: 15,
        height: 1.35,
        fontWeight: FontWeight.w600,
      ),
    );
    return StageButton(
      key: key,
      color: color,
      ink: ink,
      radius: BorderRadius.circular(22),
      label: label,
      focusNode: first ? _denyFocus : null,
      onPressed: onPressed,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: first
              ? const EdgeInsetsDirectional.fromSTEB(20, 8, 14, 8)
              : const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: text),
              if (first) ...[const SizedBox(width: 12), _KeyCap(style, ink)],
            ],
          ),
        ),
      ),
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap(this.style, this.ink);

  final TextStyle style;
  final Color ink;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: ink.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        'Esc',
        style: style.copyWith(
          color: ink.withValues(alpha: .8),
          fontSize: 12,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// The six shapes of the request, and the phone they become.
class _RequestShapes extends ChangeNotifier {
  _RequestShapes({required this.digits, required this.look});

  final List<int> digits;
  final LinkDeviceLook look;
  LinkDigitPainter? painter;
  final _glyph = LinkGlyph();
  final _nudged = StageSpring(0, stiffness: 420, damping: .35);
  bool still = false;
  double _opened = 0;
  double _allowed = -1;
  bool _left = false;

  void nudge() => _nudged.velocity = 26 * math.sqrt(_nudged.stiffness) / 2;
  void gather() => _allowed = 0;
  void leave() {
    _left = true;
    notifyListeners();
  }

  bool step(double seconds) {
    _opened += seconds;
    if (_allowed >= 0) _allowed += seconds;
    _nudged.step(seconds);
    notifyListeners();
    return _opened < 1.6 ||
        _allowed >= 0 && _allowed < 1.6 ||
        !_nudged.isResting;
  }

  static double _pitch(Size size) => math.min(size.width / 3, size.height);

  double phoneRadius(Size size) => _pitch(size) * .62 * (_low(size) ? .8 : 1);
  static bool _low(Size size) => size.width > size.height * 3;

  void paint(Canvas canvas, Size size) {
    final columns = _low(size) ? 6 : 3;
    final pitch = size.width / columns;
    final middle = size.center(Offset.zero);
    if (_allowed <= .56) {
      for (final (i, digit) in digits.indexed) {
        final at = Offset(
          (i % columns + .5) * pitch + _nudged.value,
          (i ~/ columns + .5) * pitch,
        );
        final come = still
            ? 1.0
            : math.max(
                0.0,
                springAt(
                  _opened - (.12 + i * .06),
                  stiffness: 190,
                  damping: .6,
                ),
              );
        final along = _allowed < 0
            ? 0.0
            : springAt(
                _allowed - i * .025,
                stiffness: 110,
                damping: .95,
              ).clamp(0.0, 1.0);
        final now = Offset.lerp(at, middle, along)!;
        painter!.paint(
          canvas,
          digit,
          now.dx,
          now.dy,
          pitch * .43 * come * (1 - along * .3),
          tilt: (1 - math.min(1, come)) * -1.4 + along * (i.isOdd ? .8 : -.8),
        );
      }
    }
    if (_allowed < 0 || _left) return;
    final come = math.max(
      0.0,
      springAt(_allowed - .24, stiffness: 190, damping: .66),
    );
    if (come <= 0) return;
    _paintPhone(canvas, look, _glyph, middle, phoneRadius(size) * come);
  }

  @override
  void dispose() {
    painter?.dispose();
    _glyph.dispose();
    super.dispose();
  }
}

void _paintPhone(
  Canvas canvas,
  LinkDeviceLook look,
  LinkGlyph glyph,
  Offset at,
  double radius,
) {
  canvas.drawPath(
    placePath(look.shape.path, at.dx, at.dy, radius),
    Paint()..color = look.color,
  );
  glyph.paint(
    canvas,
    Icons.phone_android,
    at,
    math.max(1, radius * .74),
    look.ink,
  );
}

class _RequestPainter extends CustomPainter {
  _RequestPainter(this.shapes) : super(repaint: shapes);

  final _RequestShapes shapes;

  @override
  void paint(Canvas canvas, Size size) => shapes.paint(canvas, size);

  @override
  bool shouldRepaint(_RequestPainter oldDelegate) =>
      oldDelegate.shapes != shapes;
}

/// Takes the phone from the question to its place in the picture of the
/// devices. It waits where the question was until the server has agreed.
class DeskPhoneFlight {
  DeskPhoneFlight(this._devicesNow, this._deviceId);

  /// The devices in the picture when the question closes: it may have been
  /// opened after the question came.
  final DeskDevices Function() _devicesNow;
  final String _deviceId;
  late final DeskDevices _devices = _devicesNow();
  final _agreed = ValueNotifier<bool?>(null);
  OverlayEntry? _entry;

  /// False when there is no picture to go to.
  bool start(OverlayState overlay, DeskPhonePlace from, LinkDeviceLook look) {
    if (!(_devices.inSight?.call() ?? false)) return false;
    _devices.expect(_deviceId);
    final entry = _entry = OverlayEntry(
      builder: (_) => _FlyingPhone(
        from: from,
        look: look,
        agreed: _agreed,
        to: () => _devices.placeOf?.call(_deviceId),
        isListed: () => _devices.isListed?.call(_deviceId) ?? true,
        onEnd: _end,
      ),
    );
    overlay.insert(entry);
    return true;
  }

  void finish({required bool arrives}) => _agreed.value = arrives;

  void _end() {
    _devices.arrive();
    _entry
      ?..remove()
      ..dispose();
    _entry = null;
  }
}

class _FlyingPhone extends StatefulWidget {
  const _FlyingPhone({
    required this.from,
    required this.look,
    required this.agreed,
    required this.to,
    required this.isListed,
    required this.onEnd,
  });

  final DeskPhonePlace from;
  final LinkDeviceLook look;
  final ValueNotifier<bool?> agreed;
  final DeskPhonePlace? Function() to;
  final bool Function() isListed;
  final VoidCallback onEnd;

  @override
  State<_FlyingPhone> createState() => _FlyingPhoneState();
}

class _FlyingPhoneState extends State<_FlyingPhone>
    with SingleTickerProviderStateMixin {
  late final _clock = StageClock(this, _tick, settleSeconds: 0);
  final _moved = ValueNotifier<double>(0);
  final _glyph = LinkGlyph();
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    widget.agreed.addListener(_wake);
  }

  @override
  void dispose() {
    widget.agreed.removeListener(_wake);
    _clock.dispose();
    _moved.dispose();
    _glyph.dispose();
    super.dispose();
  }

  void _wake() {
    if (mounted) _clock.wake();
  }

  StagePace _tick(double seconds) {
    final agreed = widget.agreed.value;
    if (agreed == null || _ended) return StagePace.still;
    _moved.value += seconds;
    // The list of paired phones can be a moment behind the answer.
    final lands = agreed
        ? _along >= .985 && (widget.isListed() || _moved.value > 3)
        : _moved.value > .2;
    // The picture went away under it.
    if (lands || agreed && widget.to() == null) {
      _ended = true;
      scheduleMicrotask(widget.onEnd);
      return StagePace.still;
    }
    return StagePace.moving;
  }

  double get _along => springAt(_moved.value, stiffness: 58, damping: .9);

  void _paint(Canvas canvas, Size size) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final from = box.globalToLocal(widget.from.center);
    if (widget.agreed.value ?? false) {
      final to = widget.to();
      if (to == null) return;
      final along = _along;
      final at = Offset.lerp(from, box.globalToLocal(to.center), along)!;
      _paintPhone(
        canvas,
        widget.look,
        _glyph,
        at - Offset(0, math.sin(along.clamp(0.0, 1.0) * math.pi) * 60),
        mix(widget.from.radius, to.radius, along),
      );
      return;
    }
    final left = widget.agreed.value == null
        ? 1.0
        : 1 - segment(_moved.value, 0, .2);
    _paintPhone(
      canvas,
      widget.look,
      _glyph,
      from,
      widget.from.radius * smooth(left),
    );
  }

  @override
  Widget build(BuildContext context) {
    _clock.sync(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _FlightPainter(this)),
      ),
    );
  }
}

class _FlightPainter extends CustomPainter {
  _FlightPainter(this.flight) : super(repaint: flight._moved);

  final _FlyingPhoneState flight;

  @override
  void paint(Canvas canvas, Size size) => flight._paint(canvas, size);

  @override
  bool shouldRepaint(_FlightPainter oldDelegate) => true;
}
