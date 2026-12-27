import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// One ticket for each permission. A tap asks the system; an allowed ticket
/// is punched, and the punched piece drops into its place below.
class PermissionsStep extends OnboardingStep {
  PermissionsStep(super.host, this._setup);

  static const _ink = Color(0xFF2C2000);
  static const _paper = Color(0xFFFFF8E2);
  static const _gold = Color(0xFFFFCB2F);
  static const _bright = Color(0xFFFFD75E);
  static const _size = Size(348, 104);
  static const _stub = 92.0;
  static const _hole = Offset(318, 30);
  static const _row = 134.0;

  final OnboardingSetup _setup;
  late final _tickets = [
    for (final (i, kind) in _setup.tickets.indexed) _Ticket(kind, i),
  ];
  bool _touched = false;

  @override
  OnboardingPage get page => OnboardingPage.permissions;
  @override
  Color get background => _gold;
  @override
  Color get ink => _ink;
  @override
  (Color, Color) get echo => (const Color(0xFFFF7A42), const Color(0xFFFFF3CC));
  @override
  String get title => l10n.onboardingPermissionsTitle(_tickets.length);
  @override
  String get message => l10n.onboardingPermissionsMessage;

  double _top(int index) =>
      104 + (3 - _tickets.length) * _row / 2 + index * _row;

  /// Whether the step may be left: songs cannot be kept without storage.
  bool get isDone => _tickets.every(
    (ticket) =>
        ticket.kind != SetupTicket.storage || _setup.isAllowed(ticket.kind),
  );

  /// Asks for storage when someone moves on without it.
  void askForStorage() =>
      _ask(_tickets.firstWhere((ticket) => ticket.kind == SetupTicket.storage));

  @override
  void enter() {
    for (final ticket in _tickets) {
      ticket
        ..punchedAt = null
        ..punch.jump(0)
        ..hop.jump(0)
        ..landed = false
        ..tilt.jump(const [-3.2, 2.4, -1.8][ticket.index]);
    }
  }

  @override
  void update() {
    final t = time;
    for (final ticket in _tickets) {
      // One that was allowed before is punched once the tickets are in.
      if (ticket.punchedAt == null &&
          _setup.isAllowed(ticket.kind) &&
          t > .9 + ticket.index * .22) {
        ticket
          ..punchedAt = stage.now
          ..punch.target = 1
          ..tilt.target = 0
          ..hop.velocity = -7;
        HapticFeedback.mediumImpact();
      }
      final at = ticket.punchedAt;
      if (at != null && !ticket.landed && stage.now - at > .62) {
        ticket
          ..landed = true
          ..drop.velocity = 7;
        HapticFeedback.selectionClick();
        if (_tickets.every((ticket) => ticket.landed)) {
          for (final other in _tickets) {
            other.cheerAt = stage.now + .1 + other.index * .09;
          }
        }
      }
      if (ticket.cheerAt case final cheer? when stage.now > cheer) {
        ticket
          ..cheerAt = null
          ..hop.velocity = -9
          ..drop.velocity = -9;
      }
      ticket
        ..tilt.step(stage.frame)
        ..hop.step(stage.frame)
        ..punch.step(stage.frame)
        ..drop.step(stage.frame);
    }
  }

  Future<void> _ask(_Ticket ticket) async {
    _touched = true;
    if (_setup.isAllowed(ticket.kind) || ticket.asking) return;
    HapticFeedback.selectionClick();
    ticket
      ..asking = true
      ..hop.velocity = -4;
    await _setup.allow(ticket.kind);
    ticket.asking = false;
    // Refused: the ticket shakes its head and waits.
    if (!_setup.isAllowed(ticket.kind)) ticket.tilt.velocity = 60;
    host.refresh();
  }

  String _name(SetupTicket kind) => switch (kind) {
    SetupTicket.storage => l10n.permissionStorage,
    SetupTicket.notifications => l10n.onboardingTicketNotifications,
    SetupTicket.nearby => l10n.permissionNearbyDevices,
  };

  String _note(SetupTicket kind) => switch (kind) {
    SetupTicket.storage => l10n.onboardingTicketStorageNote,
    SetupTicket.notifications => l10n.onboardingTicketNotificationsNote,
    SetupTicket.nearby => l10n.onboardingTicketNearbyNote,
  };

  @override
  void paintShapes(ShapeBrush brush) {
    final y = frame.y(_top(_tickets.length - 1) + 120);
    for (final ticket in _tickets) {
      final x = frame.x(206 + (ticket.index - (_tickets.length - 1) / 2) * 88);
      final radius = 30 * frame.scale;
      final come = stage.rise(
        time,
        after: .5 + ticket.index * .07,
        stiffness: 170,
        damping: .6,
      );
      brush.fill(const Color(0xFFFFBA08), ticket.piece, x, y, radius * come);
      final at = ticket.punchedAt;
      if (at == null) continue;
      final along = stage.still ? 1.0 : segment(stage.now, at, at + .62);
      final fall = along * along * (1.3 - .3 * along);
      final from = Offset(
        frame.x(206 - _size.width / 2 + _hole.dx),
        frame.y(_top(ticket.index) - _size.height / 2 + _hole.dy),
      );
      brush.fill(
        _ink,
        ticket.piece,
        mix(from.dx, x, smooth(along)),
        mix(from.dy, y, fall) -
            math.sin(along * math.pi) * 26 +
            ticket.drop.value * 10,
        mix(15, radius, smooth(along)) * (1 + ticket.drop.value * .04),
        (1 - smooth(along)) * -5,
      );
    }
  }

  @override
  Widget build(BuildContext context) => StagePoses(
    step: this,
    sizes: [for (final _ in _tickets) _size],
    place: (put) {
      final t = time;
      for (final ticket in _tickets) {
        final side = ticket.index.isOdd ? -1 : 1;
        final come = stage.rise(
          t,
          after: .15 + ticket.index * .1,
          stiffness: 130,
          damping: .6,
        );
        final hint = _touched || stage.still || ticket.index > 0 || t < 2.2
            ? 0.0
            : math.sin(((t - 2.2) % 3).clamp(0.0, .5) / .5 * math.pi * 4) * 2;
        final float = ticket.punchedAt != null || stage.still
            ? 0.0
            : math.sin(stage.now * .9 + ticket.index * 1.7) * 2;
        put(
          ticket.index,
          206 + (1 - come) * 430 * side,
          _top(ticket.index) + ticket.hop.value * 14 + float,
          scale: 1 + ticket.hop.value * .02,
          turn:
              (ticket.tilt.value + hint + (1 - come) * 26 * side) *
              math.pi /
              180,
        );
      }
    },
    children: [
      for (final ticket in _tickets)
        Semantics(
          button: true,
          container: true,
          label: _name(ticket.kind),
          value: _setup.isAllowed(ticket.kind)
              ? l10n.onboardingTicketAllowed
              : _note(ticket.kind),
          onTap: () => _ask(ticket),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () => _ask(ticket),
            child: CustomPaint(painter: _TicketPainter(this, ticket)),
          ),
        ),
    ],
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final width = stage.width;
    for (final (i, (shape, x, y, radius, delay)) in const [
      (SoftShape.burst, 58.0, .34, 1080.0, 0.0),
      (SoftShape.star, 28.0, .84, 860.0, .12),
      (SoftShape.sun, -62.0, 1.05, 640.0, .24),
      (SoftShape.burst, -72.0, -.05, 560.0, .16),
    ].indexed) {
      final (left, top) = (width + x, stage.height * y);
      final full = radius * reach;
      OnboardingStep.grow(
        path,
        shape,
        left,
        top,
        (i == 0 ? covering(shape, left, top, full) : full) *
            OnboardingStep.rush(segment(f, delay * .6, .85 + delay * .6)),
        f * (i.isOdd ? 2 : -2),
      );
    }
    return path;
  }
}

class _Ticket {
  _Ticket(this.kind, this.index);

  final SetupTicket kind;
  final int index;
  final tilt = StageSpring(0, stiffness: 200, damping: .5);
  final hop = StageSpring(0, stiffness: 320, damping: .35);
  final punch = StageSpring(0, stiffness: 900, damping: .5);
  final drop = StageSpring(0, stiffness: 300, damping: .35);
  double? punchedAt;
  double? cheerAt;
  bool landed = false;
  bool asking = false;

  SoftShape get piece =>
      const [SoftShape.heart, SoftShape.star, SoftShape.clover][index];

  SoftShape get badge =>
      const [SoftShape.cookie6, SoftShape.flower, SoftShape.clover][index];

  IconData get icon => switch (kind) {
    SetupTicket.storage => Icons.folder,
    SetupTicket.notifications => Icons.notifications,
    SetupTicket.nearby => Icons.devices,
  };
}

class _TicketPainter extends CustomPainter {
  _TicketPainter(this.step, this.ticket) : super(repaint: step.stage);

  final PermissionsStep step;
  final _Ticket ticket;

  static final Path _outline = () {
    final paper = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & PermissionsStep._size,
          const Radius.circular(14),
        ),
      );
    final notches = Path()
      ..addOval(
        Rect.fromCircle(
          center: const Offset(PermissionsStep._stub, 0),
          radius: 10,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: Offset(PermissionsStep._stub, PermissionsStep._size.height),
          radius: 10,
        ),
      );
    return Path.combine(PathOperation.difference, paper, notches);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final brush = ShapeBrush(canvas, step.stage, loose: false);
    canvas
      ..save()
      ..clipPath(_outline);
    final at = ticket.punchedAt;
    final since = at == null ? 0.0 : step.stage.now - at;
    final turned = at == null
        ? 0.0
        : step.stage.still
        ? 1.0
        : easeOut(segment(since, .08, .55));
    if (turned < 1) _paintFace(brush, false);
    if (turned > 0) {
      canvas
        ..save()
        ..clipPath(
          Path()..addOval(
            Rect.fromCircle(
              center: PermissionsStep._hole,
              radius: turned * 380,
            ),
          ),
        );
      _paintFace(brush, true);
      canvas.restore();
    }
    canvas.restore();
    brush.fill(
      PermissionsStep._gold,
      ticket.piece,
      PermissionsStep._hole.dx,
      PermissionsStep._hole.dy,
      15 * math.max(0, ticket.punch.value),
    );
  }

  void _paintFace(ShapeBrush brush, bool allowed) {
    const area = PermissionsStep._size;
    final paper = allowed ? PermissionsStep._ink : PermissionsStep._paper;
    final ink = allowed ? PermissionsStep._bright : PermissionsStep._ink;
    brush.canvas.drawRect(Offset.zero & area, Paint()..color = paper);
    final dots = Paint()
      ..color = ink.withValues(alpha: .35)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var y = 16.0; y <= area.height - 14; y += 6) {
      brush.canvas.drawCircle(Offset(PermissionsStep._stub, y), 1.5, dots);
    }
    brush
      ..fill(
        allowed ? PermissionsStep._bright : PermissionsStep._gold,
        ticket.badge,
        46,
        52,
        31,
      )
      ..icon(
        allowed ? Icons.check : ticket.icon,
        const Offset(46, 52),
        29,
        PermissionsStep._ink,
      );
    final note = allowed
        ? step.l10n.onboardingTicketAllowed
        : step._note(ticket.kind);
    final noteText = step.stage.text(
      note,
      size: 14.5,
      color: ink.withValues(alpha: .8),
      weight: FontWeight.w500,
      height: 1.25,
      maxWidth: 196,
      maxLines: 2,
    );
    final top = 52 - (26 + 4 + noteText.height) / 2;
    // The system's own names for these can be long.
    final name = step._name(ticket.kind);
    final size =
        step.stage.fitted(
          name,
          size: 21,
          least: 15,
          width: 188,
          color: ink,
          tracking: -.015,
        ) ??
        15;
    brush.text(
      name,
      Offset(112, top + 13),
      size: size,
      color: ink,
      weight: FontWeight.w700,
      tracking: -.015,
      height: 1.24,
      maxWidth: 190,
      anchorY: .5,
    );
    noteText.paint(brush.canvas, Offset(112, top + 30));
  }

  @override
  bool shouldRepaint(_TicketPainter oldDelegate) => true;
}
