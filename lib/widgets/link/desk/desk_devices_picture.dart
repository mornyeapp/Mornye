import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart' show segment;
import 'package:mornye/screens/onboarding/stage_clock.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/link/desk/desk_devices.dart';
import 'package:mornye/widgets/link/desk/desk_devices_room.dart';
import 'package:mornye/widgets/link/desk/desk_devices_scene.dart';
import 'package:mornye/widgets/link/link_device_picture.dart';
import 'package:mornye/widgets/settings_group.dart';

part 'desk_devices_labels.dart';

/// This computer beside its phones, as they are right now. The cover of the
/// song sits in the device that plays, and a click on another one moves the
/// music there. The free place, or its row, pairs the first phone.
class DeskDevicesPicture extends ConsumerStatefulWidget {
  const DeskDevicesPicture({
    super.key,
    required this.onPair,
    required this.onPermissions,
    this.upright = false,
    this.onFocused,
  });

  /// Brings the picture into view for the keyboard.
  final VoidCallback? onFocused;

  /// Opens the page with the code.
  final VoidCallback onPair;

  /// Opens what a phone may do, where that is why it cannot play.
  final ValueChanged<DeskPhone> onPermissions;

  /// Whether the picture stands over the options instead of beside them.
  final bool upright;

  static const double corner = 30;

  @override
  ConsumerState<DeskDevicesPicture> createState() => _DeskDevicesPictureState();
}

class _DeskDevicesPictureState extends ConsumerState<DeskDevicesPicture>
    with SingleTickerProviderStateMixin {
  late final _motion = StageClock(this, _tick, settleSeconds: 0);
  final _scene = DeskDevicesScene();
  late final _art = LinkCoverArt(keepsLast: true);
  late final DeskDevices _shared = ref.read(deskDevicesProvider);
  final _computerFocus = FocusNode(debugLabel: 'this computer');
  final _phoneFocus = FocusNode(debugLabel: 'phone in front');
  bool _still = false;
  bool _covered = false;
  bool _allowTurn = false;
  String? _artwork;

  /// Where a click is moving the music, shown before the devices agree.
  ({DeskPlace place, String? phone})? _going;

  /// How long the free place moves by itself after it was last looked at.
  static const double _driftSeconds = 10;

  @override
  void initState() {
    super.initState();
    _shared
      ..placeOf = _placeOf
      ..freePlace = _freePlace
      ..inSight = _inSight
      ..isListed = _scene.phones.containsKey
      ..addListener(_changed);
    _scene.drift = _driftSeconds;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _covered =
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false;
    _allowTurn = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
  }

  @override
  void dispose() {
    _shared
      ..placeOf = null
      ..freePlace = null
      ..inSight = null
      ..isListed = null
      ..removeListener(_changed);
    _motion.dispose();
    _scene.dispose();
    _art.dispose();
    _computerFocus.dispose();
    _phoneFocus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  DeskPhonePlace? _onScreen(Offset center, double radius) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return (center: box.localToGlobal(center), radius: radius);
  }

  DeskPhonePlace? _freePlace() => _onScreen(
    Offset(_scene.freeX, _scene.targetLine),
    70 * _scene.targetScale,
  );

  DeskPhonePlace? _placeOf(String deviceId) {
    if (_scene.room == null) return null;
    final (center, radius) = _scene.placeOf(deviceId);
    return _onScreen(center, radius);
  }

  /// Another tab, a page over this one or a long list can hide the picture.
  bool _inSight() {
    if (!mounted || _scene.room == null || _covered) return false;
    final middle = _onScreen(Offset(0, _scene.targetLine), 0);
    return middle != null && middle.center.dy > 0;
  }

  StagePace _tick(double seconds) {
    if (_scene.step(seconds)) return StagePace.moving;
    if (_scene.artIn.isResting) _art.dropLast();
    final view = _scene.view;
    if (view != null && view.playing) return StagePace.idle;
    return view != null && view.empty && view.awake && _scene.drift > 0
        ? StagePace.idle
        : StagePace.still;
  }

  void _wake() {
    if (!mounted) return;
    if (_still) {
      _scene.settle();
    } else {
      _motion.wake();
    }
  }

  void _loadArt(String? artwork) {
    if (artwork == _artwork) return;
    _artwork = artwork;
    _art.load(context, artwork, () {
      _scene.artIn
        ..value = _art.lastPicture == null ? 1 : 0
        ..target = 1;
      // A cached cover answers at once, while the page builds.
      scheduleMicrotask(_wake);
    });
  }

  void _hover(DeskBody? body, bool on) {
    (body?.hover ?? _scene.freeHover).target = on ? 1 : 0;
    _scene.drift = _driftSeconds;
    _wake();
  }

  void _focus(DeskBody? body, bool on) {
    _hover(body, on);
    if (on &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional) {
      widget.onFocused?.call();
    }
  }

  Future<void> _go(
    DeskPlace place,
    Future<void> Function() move, {
    String? phone,
  }) async {
    if (_going != null) return;
    HapticFeedback.selectionClick();
    setState(() => _going = (place: place, phone: phone));
    try {
      await move();
    } finally {
      if (mounted) setState(() => _going = null);
    }
  }

  void _toggle() => unawaited(
    ref
        .read(musicPlayerControllerProvider)
        .togglePlayPause(ref.read(playbackPlayingProvider)),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    // Keeps it for the page around the picture.
    ref.watch(deskDevicesProvider);
    final state = ref.watch(linkDesktopHostProvider);
    final host = ref.read(linkDesktopHostProvider.notifier);
    final item = ref.watch(currentMediaItemProvider).value;
    final playing = ref.watch(playbackPlayingProvider) && item != null;
    final music = DeskMusic(context, ref);
    final going = _going;
    final phones = deskPhones(state, l10n);
    final front = deskFrontPhone(state, phones, going?.phone ?? _shared.picked);
    final awake = switch (state.phase) {
      LinkHostPhase.running || LinkHostPhase.starting => true,
      LinkHostPhase.stopped || LinkHostPhase.failed => false,
    };
    final together = state.togetherPhone != null;
    final place =
        going?.place ??
        (front == null || !awake
            ? DeskPlace.computer
            : together
            ? DeskPlace.both
            : front.id == (state.chosenPhone ?? state.followedPhone)
            ? DeskPlace.phone
            : DeskPlace.computer);
    final free = going == null && state.movingTo == null;
    final hasSong = item != null;
    final plays = playing ? l10n.linkDevicePlaying : l10n.linkDevicePaused;
    _loadArt(item?.artUri?.toString());

    // The computer: a click brings the music here, or stops and starts it.
    final movesHere = free && awake && place != DeskPlace.computer;
    final computer = _Device(
      name: l10n.linkDesktopSectionComputer,
      state: movesHere && place == DeskPlace.phone
          ? l10n.linkDesktopClickToPlay
          : hasSong
          ? plays
          : l10n.linkDesktopPhoneNothingPlaying,
      selected: place != DeskPlace.phone,
      moves: movesHere,
      onTap: movesHere
          ? () => unawaited(_go(DeskPlace.computer, music.toComputer))
          : hasSong && free && place == DeskPlace.computer
          ? _toggle
          : null,
    );
    final phone = front == null
        ? _Device(
            name: l10n.linkDesktopPairPhone,
            state: '',
            onTap: state.running ? widget.onPair : null,
          )
        : _phone(l10n, state, host, music, front, place, plays, free, hasSong);

    final hint =
        awake &&
        front != null &&
        front.connected &&
        hasSong &&
        !together &&
        state.running;
    final under = state.phase == LinkHostPhase.stopped
        ? _Foot.share
        : together
        ? _Foot.together
        : hint
        ? _Foot.hint
        : null;
    _motion.sync(context, enabled: !_still);
    final ground = settingsGroupColor(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(DeskDevicesPicture.corner),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final room = DeskDevicesRoom(
              constraints.biggest,
              upright: widget.upright,
              textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
            );
            final foot = room.bare ? null : under;
            final view = DeskDevicesView(
              place: place,
              awake: awake,
              hasSong: hasSong,
              playing: playing && _allowTurn,
              phones: phones,
              front: front,
              arriving: _shared.arriving,
              button: foot != null,
            );
            // Nothing moves where nobody sees it.
            _scene.show(view, room, jump: _still || _covered);
            // The springs that just got a new target start with this frame.
            _motion.sync(context, enabled: !_still);
            _motion.wake();
            return Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _scene,
                      builder: (context, child) => ColoredBox(
                        // Asleep, the picture is a card like the rows.
                        color: ground.withValues(
                          alpha:
                              ground.a *
                              (1 - _scene.awake.value.clamp(0.0, 1.0)),
                        ),
                        child: child,
                      ),
                      child: ColoredBox(
                        color: Colors.transparent,
                        child: CustomPaint(
                          painter: DeskDevicesPainter(
                            scene: _scene,
                            art: _art,
                            colors: DeskDevicesColors(scheme),
                            movesHere: computer.moves,
                            movesThere: phone.moves,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ..._controls(room, computer, phone),
                for (final (i, waiting)
                    in phones.where((p) => p.id != front?.id).indexed)
                  _waiting(room, i, waiting, state, host, music, place, free),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: room.buttonBottom,
                  height: 44,
                  child: _FootSwap(
                    child: foot == null
                        ? null
                        : _footOf(foot, l10n, scheme, free, music),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  _Device _phone(
    AppLocalizations l10n,
    LinkDesktopHostState state,
    LinkDesktopHost host,
    DeskMusic music,
    DeskPhone front,
    DeskPlace place,
    String plays,
    bool free,
    bool hasSong,
  ) {
    final there = place != DeskPlace.computer;
    if (!front.connected) {
      return _Device(
        name: front.name,
        state: l10n.linkStateDisconnected,
        selected: there,
      );
    }
    if (state.movingTo == front.id) {
      return _Device(
        name: front.name,
        state: l10n.linkDeviceMoveWaiting,
        selected: there,
      );
    }
    if (!there && !state.mayPlayOn(front.id)) {
      return _Device(
        name: front.name,
        state: l10n.linkDesktopPhoneMayNotPlay,
        onTap: () => widget.onPermissions(front),
      );
    }
    final moves =
        free &&
        (place == DeskPlace.computer || state.togetherPhone == front.id);
    return _Device(
      name: front.name,
      state: there
          ? (hasSong ? plays : l10n.linkDesktopPhoneNothingPlaying)
          : hasSong
          ? l10n.linkDesktopClickToPlay
          : l10n.linkStateConnected,
      selected: there,
      moves: moves,
      onTap: moves
          ? () => unawaited(
              _go(DeskPlace.phone, () => music.toPhone(front), phone: front.id),
            )
          : there && hasSong && free
          ? _toggle
          : null,
    );
  }

  /// The two in the middle. They take the pointer where the shapes will
  /// stand, and their names go with the shapes.
  List<Widget> _controls(
    DeskDevicesRoom room,
    _Device computer,
    _Device phone,
  ) {
    final k = _scene.targetScale;
    final width = math.min(
      room.size.width / 2 - 8,
      math.max(132.0, 156 * k) * room.textScale,
    );
    final top = _scene.targetLine - 100 * k;
    final labels = DeskDevicesRoom.names * room.textScale;
    final height = math.min(200 * k + labels, room.size.height - top);
    double within(double x) => x.clamp(
      width / 2 + 6,
      math.max(width / 2 + 6, room.size.width - width / 2 - 6),
    );
    final front = _scene.front;
    final here = _scene.target(_scene.computer).dx;
    final there = front == null ? _scene.freeX : _scene.target(front).dx;
    final apart = math.max(0.0, width * .94 - (there - here)) / 2;
    final hereAt = within(here - apart);
    final thereAt = within(there + apart);

    KeyEventResult arrows(KeyEvent event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      final to = switch (event.logicalKey) {
        LogicalKeyboardKey.arrowLeft => _computerFocus,
        LogicalKeyboardKey.arrowRight => _phoneFocus,
        _ => null,
      };
      if (to == null) return KeyEventResult.ignored;
      to.requestFocus();
      return KeyEventResult.handled;
    }

    Widget control(
      _Device device, {
      required String key,
      required double at,
      required FocusNode focus,
      required DeskBody? body,
      required double Function() now,
    }) => Positioned(
      key: ValueKey(key),
      left: at - width / 2,
      top: top,
      width: width,
      height: height,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) => arrows(event),
        child: MergeSemantics(
          child: Semantics(
            button: device.onTap != null,
            selected: device.selected,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                focusNode: focus,
                canRequestFocus: true,
                onTap: device.onTap,
                onHover: (on) => _hover(body, on),
                onFocusChange: (on) => _focus(body, on),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                splashColor: Colors.transparent,
                highlightColor: Colors.transparent,
                borderRadius: BorderRadius.circular(28),
                child: AnimatedBuilder(
                  animation: _scene,
                  builder: (context, child) => Transform.translate(
                    offset: Offset(now() - at, 0),
                    child: child,
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      height: labels,
                      child: _Label(device: device),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Names keep their distance while the shapes come together.
    (double, double) spread() {
      final left = _scene.at(_scene.computer).dx;
      final right = _scene.front == null
          ? _scene.middle + 88 * _scene.scale
          : _scene.at(_scene.front!).dx;
      final gap = math.max(0.0, width * .94 - (right - left)) / 2;
      return (within(left - gap), within(right + gap));
    }

    return [
      control(
        computer,
        key: 'desk-computer',
        at: hereAt,
        focus: _computerFocus,
        body: _scene.computer,
        now: () => spread().$1,
      ),
      control(
        phone,
        key: 'desk-phone',
        at: thereAt,
        focus: _phoneFocus,
        body: front,
        now: () => spread().$2,
      ),
    ];
  }

  /// One of the other phones: a click brings it beside the computer, or
  /// moves the music to it while a phone plays.
  Widget _waiting(
    DeskDevicesRoom room,
    int index,
    DeskPhone phone,
    LinkDesktopHostState state,
    LinkDesktopHost host,
    DeskMusic music,
    DeskPlace place,
    bool free,
  ) {
    final l10n = context.l10n;
    final (at, _) = room.waiting(index);
    final body = _scene.phones[phone.id];
    final plays = place != DeskPlace.computer;
    final why = !plays
        ? null
        : !phone.connected
        ? l10n.linkStateDisconnected
        : !state.mayPlayOn(phone.id)
        ? l10n.linkDesktopPhoneMayNotPlay
        : !DeskMusic.takesOver(host, state, phone)
        ? null
        : switch (host.whyNotHere(phone.id)) {
            LinkDeviceWhy.update => l10n.linkDeviceWhyUpdate,
            LinkDeviceWhy.notAllowed => l10n.linkDeviceWhyNotAllowed,
            _ => null,
          };
    final VoidCallback? onTap = !free || place == DeskPlace.both || why != null
        ? null
        : plays
        ? () => unawaited(
            _go(DeskPlace.phone, () => music.toPhone(phone), phone: phone.id),
          )
        : () => _shared.pick(phone.id);
    return Positioned(
      key: ValueKey('desk-waiting-${phone.id}'),
      left: at.dx - 22,
      top: at.dy - 22,
      width: 44,
      height: 44,
      child: Tooltip(
        message: why == null ? phone.name : '${phone.name}\n$why',
        child: Semantics(
          button: true,
          label: phone.name,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              onHover: (on) => _hover(body, on),
              onFocusChange: (on) => _focus(body, on),
              customBorder: const CircleBorder(),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
            ),
          ),
        ),
      ),
    );
  }

  Widget _footOf(
    _Foot foot,
    AppLocalizations l10n,
    ColorScheme scheme,
    bool free,
    DeskMusic music,
  ) => switch (foot) {
    _Foot.share => ExpressiveButton(
      key: const ValueKey('desk-turn-on'),
      onPressed: () => unawaited(
        ref.read(linkDesktopHostProvider.notifier).setEnabled(true),
      ),
      icon: const Icon(Icons.phone_android),
      child: Text(l10n.linkDesktopTurnOnSharing),
    ),
    // Only the phone can start playing together; both can end it.
    _Foot.together => MergeSemantics(
      child: Semantics(
        toggled: true,
        child: ExpressiveButton(
          key: const ValueKey('desk-together'),
          onPressed: free
              ? () => unawaited(_go(DeskPlace.computer, music.toComputer))
              : null,
          icon: const Icon(Icons.check),
          child: Text(l10n.linkPlayTogether),
        ),
      ),
    ),
    _Foot.hint => Text(
      l10n.linkDesktopTogetherHint,
      key: const ValueKey('desk-together-hint'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        fontSize: 13,
        color: scheme.onPrimaryContainer.withValues(alpha: .78),
      ),
    ),
  };
}
