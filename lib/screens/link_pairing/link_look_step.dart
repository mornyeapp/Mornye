import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/link_pairing/link_pairing_session.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';

/// Waves go out from this phone, and a device shows up where one meets it.
class LinkLookStep extends LinkPairingStep {
  LinkLookStep(
    super.host, {
    required this.onScan,
    required this.onAddress,
    required this.onAllow,
  });

  final VoidCallback onScan;
  final VoidCallback onAddress;

  /// Asks the system for access to the local network.
  final VoidCallback onAllow;

  static const _middle = Offset(206, 286);
  static const _phoneRadius = 62.0;
  static const _waveReach = 232.0;
  static const _wavePeriod = 3.0;
  static const _button = Color(0xFF24446E);

  /// How long nothing may turn up before the page says what to check.
  static const _patience = 8.0;

  /// Where devices show up, from the middle, with their radius.
  static const _spots = [
    (at: Offset(118, -134), radius: 50.0),
    (at: Offset(-116, 114), radius: 47.0),
    (at: Offset(-116, -130), radius: 44.0),
    (at: Offset(118, 118), radius: 44.0),
    (at: Offset(0, -196), radius: 38.0),
    (at: Offset(0, 168), radius: 38.0),
  ];

  final _guests = <_Guest>[];
  final _waves = StageSpring(1, stiffness: 60, damping: 1);

  LinkClientState _state = const LinkClientState();
  bool _canScan = false;
  bool _none = false;

  bool get _denied => _state.discovery == LinkDiscoveryStatus.permissionDenied;
  bool get _offWifi => !_state.localNetworkAvailable;
  bool get _hasGuests => _guests.any((guest) => guest.isShown);

  @override
  bool get waitingWhileStill =>
      super.waitingWhileStill || !_hasGuests && !_none;

  @override
  Color get background => const Color(0xFF10243F);
  @override
  Color get ink => const Color(0xFFDCEBFF);
  @override
  (Color, Color) get echo => (background, background);

  @override
  String get title {
    if (session.problem case final problem?) {
      return problem.title?.call(l10n) ?? l10n.linkPairFailedTitle;
    }
    if (session.phase == LinkPairingPhase.look) {
      if (_denied) return l10n.linkLocalNetworkTitle;
      if (_offWifi && !_hasGuests) return l10n.linkWifiOffTitle;
      if (_none) return l10n.linkNoneFoundTitle;
    }
    return l10n.linkPairFindTitle;
  }

  @override
  String get message {
    if (session.problem case final problem?) return problem.message(l10n);
    if (session.phase == LinkPairingPhase.reach) {
      return l10n.linkStateConnecting;
    }
    if (session.phase == LinkPairingPhase.look) {
      if (_denied) return l10n.linkLocalNetworkMessage;
      if (_offWifi && !_hasGuests) return l10n.linkWifiOffMessage;
      if (_none) return l10n.linkNoneFound;
    }
    return _hasGuests ? l10n.linkPairTapDevice : l10n.linkPairFindMessage;
  }

  bool _isChosen(_Guest guest) =>
      session.phase != LinkPairingPhase.look &&
      session.place != null &&
      (guest.place.id == session.place!.id ||
          guest.place.host == session.place!.host);

  /// Takes what the network shows: [found] are the devices to offer.
  void show(
    LinkClientState state,
    List<LinkDiscoveredServer> found, {
    required bool canScan,
  }) {
    _state = state;
    _canScan = canScan;
    final places = [for (final server in found) LinkPairingPlace.found(server)];
    final chosen = session.phase == LinkPairingPhase.look
        ? null
        : session.place;
    if (chosen != null &&
        !places.any((p) => p.id == chosen.id || p.host == chosen.host)) {
      places.add(chosen);
    }
    for (final guest in _guests) {
      final place = places
          .where((place) => place.id == guest.place.id)
          .firstOrNull;
      guest.leaves = place == null;
      if (place != null) guest.place = place;
    }
    for (final place in places) {
      if (_guests.any((guest) => guest.place.id == place.id)) continue;
      _welcome(place, at: place == chosen);
    }
  }

  void _welcome(LinkPairingPlace place, {required bool at}) {
    final spot = [
      for (var i = 0; i < _spots.length; i++) i,
    ].where((i) => !_guests.any((guest) => guest.spot == i)).firstOrNull;
    if (spot == null) return;
    var index = 0;
    LinkDeviceLook look() =>
        LinkDeviceLook.of(isPhone: place.isPhone, index: index);
    while (index < 2 && _guests.any((guest) => guest.look == look())) {
      index++;
    }
    final guest = _Guest(place, look(), spot);
    _guests.add(guest);
    // A device that was chosen elsewhere is there from the start.
    if (at) guest.pop.target = 1;
  }

  @override
  void enter() {
    super.enter();
    _none = false;
  }

  double _waveAt(int wave, double t) =>
      stage.still ? (wave + 1) / 4 : (t - .5) / _wavePeriod + wave / 3;

  @override
  void update() {
    super.update();
    final searching = !_denied && !_offWifi;
    _waves
      ..target = searching ? 1 : 0
      ..step(stage.frame);
    final t = time;
    var changed = false;
    for (final guest in _guests) {
      if (_updateGuest(guest, t)) changed = true;
    }
    _guests.removeWhere((guest) => guest.leaves && guest.pop.value < .01);
    final none =
        !_hasGuests &&
        t >
            (_state.discovery == LinkDiscoveryStatus.searching
                ? _patience
                : 1.5);
    if (changed || none != _none) {
      _none = none;
      host.refresh();
    }
  }

  /// Moves [guest] on. True when it has just shown up or left.
  bool _updateGuest(_Guest guest, double t) {
    final was = guest.isShown;
    if (guest.leaves) {
      guest.pop.target = 0;
    } else if (stage.still || _waves.value < .3) {
      guest.pop.target = 1;
    } else {
      final away = _spots[guest.spot].at.distance;
      for (var wave = 0; wave < 3; wave++) {
        final now = _waveAt(wave, t);
        if (now < 0) continue;
        final radius = _phoneRadius + now % 1 * _waveReach;
        final before = radius - stage.frame / _wavePeriod * _waveReach;
        if (radius < away || before >= away) continue;
        if (guest.pop.target == 0) {
          guest.pop.target = 1;
          HapticFeedback.selectionClick();
        } else {
          guest.hit.velocity += 3.2;
        }
      }
    }
    guest.pop.step(stage.frame);
    guest.hit.step(stage.frame);
    return was != guest.isShown;
  }

  Offset _placeOf(_Guest guest) => _middle + _spots[guest.spot].at;

  /// Where the chosen device is on the stage, its radius and its look.
  ({Offset at, double radius, LinkDeviceLook look}) get chosen {
    final guest = _guests.where(_isChosen).firstOrNull;
    if (guest == null) {
      return (
        at: onStage(_middle.dx, _middle.dy),
        radius: _phoneRadius * frame.scale,
        look: LinkDeviceLook.of(isPhone: session.isPhone),
      );
    }
    final at = _placeOf(guest);
    return (
      at: onStage(at.dx, at.dy),
      radius: _spots[guest.spot].radius * frame.scale,
      look: guest.look,
    );
  }

  @override
  void paintScene(ShapeBrush brush) {
    final t = time;
    final canvas = brush.canvas;
    final turn = stage.still ? 0.0 : stage.now * .16;
    final (x, y) = (_middle.dx, _middle.dy);
    if (_waves.value > .01) {
      for (var wave = 0; wave < 3; wave++) {
        final at = _waveAt(wave, t);
        if (at < 0) continue;
        final u = at % 1;
        final strength =
            .62 *
            math.pow(1 - u, 1.35) *
            math.min(1, u * 9) *
            _waves.value.clamp(0.0, 1.0);
        canvas.drawPath(
          placePath(
            SoftShape.cookie9.path,
            x,
            y,
            _phoneRadius + u * _waveReach,
            turn,
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = mix(4.5, 1.5, u)
            ..color = const Color(0xFF8FBAFF).withValues(alpha: strength),
        );
      }
    }
    final come = stage.rise(t, after: .05, stiffness: 150, damping: .55);
    const look = LinkDeviceLook.phone;
    brush
      ..fill(look.color, look.shape, x, y, _phoneRadius * come, turn)
      ..icon(
        linkDeviceIcon(isPhone: true),
        _middle,
        46 * math.max(.01, come),
        look.ink,
      );
  }

  @override
  Widget build(BuildContext context) {
    final free = session.phase == LinkPairingPhase.look;
    final shown = [
      for (final guest in _guests)
        if (guest.isShown || guest.pop.target > 0) guest,
    ];
    return Stack(
      children: [
        StagePoses(
          step: this,
          sizes: [for (final guest in shown) guest.sizeAt(_spots)],
          place: (put) {
            for (final (i, guest) in shown.indexed) {
              final at = _placeOf(guest);
              final size = guest.sizeAt(_spots);
              final radius = _spots[guest.spot].radius;
              final chosen = _isChosen(guest);
              put(
                i,
                at.dx,
                at.dy - radius - _Guest.edge + size.height / 2,
                scale: math.max(0, guest.pop.value),
                opacity: free || chosen ? 1 : .4,
              );
            }
          },
          children: [
            for (final guest in shown)
              StagePress(
                key: ValueKey('link-pair-device-${guest.place.id}'),
                label:
                    '${guest.place.name}, '
                    '${guest.place.isPhone ? l10n.linkDeviceKindPhone : l10n.linkDeviceKindComputer}',
                onPressed: free ? () => session.reach(guest.place) : null,
                child: CustomPaint(painter: _GuestPainter(this, guest)),
              ),
          ],
        ),
        // Whether a camera can scan is known a moment after the page.
        turningFoot((_denied, _canScan), _buildFoot()),
      ],
    );
  }

  List<Widget> _buildFoot() {
    final free = session.phase == LinkPairingPhase.look;
    if (_denied) {
      return buildFoot(
        action: bigButton(
          l10n.linkLocalNetworkAllow,
          key: const ValueKey('link-pair-allow-network'),
          onPressed: free ? onAllow : null,
        ),
      );
    }
    const outer = Radius.circular(32);
    const inner = Radius.circular(10);
    Widget button(
      String key,
      String label,
      IconData icon,
      VoidCallback onPressed, {
      required bool starts,
      required bool ends,
    }) => bigButton(
      label,
      key: ValueKey(key),
      icon: icon,
      size: 16,
      color: _button,
      labelColor: ink,
      onPressed: free ? onPressed : null,
      radius: BorderRadius.horizontal(
        left: starts ? outer : inner,
        right: ends ? outer : inner,
      ),
    );
    return buildFoot(
      action: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_canScan) ...[
            Expanded(
              flex: 9,
              child: button(
                'link-scan-code',
                l10n.linkScanCode,
                Icons.qr_code_scanner,
                onScan,
                starts: true,
                ends: false,
              ),
            ),
            const SizedBox(width: 3),
          ],
          Expanded(
            flex: 11,
            child: button(
              'link-add-manually',
              l10n.linkAddManually,
              Icons.keyboard_outlined,
              onAddress,
              starts: !_canScan,
              ends: true,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Path entrance(double f) => Path()..addRect(Offset.zero & stage.size);
}

/// A device around this phone.
class _Guest {
  _Guest(this.place, this.look, this.spot);

  /// The room around the shape for its move.
  static const edge = 10.0;
  static const width = 148.0;

  LinkPairingPlace place;
  final LinkDeviceLook look;
  final int spot;
  bool leaves = false;

  final pop = StageSpring(0, stiffness: 190, damping: .55);
  final hit = StageSpring(0, stiffness: 260, damping: .45);

  bool get isShown => pop.value > .3 && !leaves;

  Size sizeAt(List<({Offset at, double radius})> spots) =>
      Size(width, spots[spot].radius * 2 + edge + 38);
}

class _GuestPainter extends CustomPainter {
  _GuestPainter(this.step, this.guest) : super(repaint: step.stage);

  final LinkLookStep step;
  final _Guest guest;

  @override
  void paint(Canvas canvas, Size size) {
    final stage = step.stage;
    final radius = LinkLookStep._spots[guest.spot].radius;
    final middle = Offset(size.width / 2, _Guest.edge + radius);
    final busy =
        step._isChosen(guest) && step.session.phase == LinkPairingPhase.reach;
    final beat = guest.hit.value * .1 + (busy ? .07 * step.pulse(7) : 0);
    final turn = stage.still ? 0.0 : stage.now * (guest.spot.isOdd ? -.1 : .1);
    ShapeBrush(canvas, stage, loose: false)
      ..fill(
        guest.look.color,
        guest.look.shape,
        middle.dx,
        middle.dy,
        radius * (1 + beat),
        turn,
      )
      ..icon(
        linkDeviceIcon(isPhone: guest.place.isPhone),
        middle,
        radius * .74,
        guest.look.ink,
      )
      ..text(
        guest.place.name,
        Offset(middle.dx, middle.dy + radius + 9),
        size: 16.5,
        color: step.ink,
        maxWidth: size.width,
        anchor: .5,
      );
  }

  @override
  bool shouldRepaint(_GuestPainter oldDelegate) => true;
}
