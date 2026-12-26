import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/stage_clock.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/together/link_together_controller.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/link_play_together.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

/// Where the music plays.
enum LinkHeroPlace { phone, other, both }

/// This phone and the active device as two shapes. The cover of the song
/// sits in the one that plays, and a tap on the other one moves it there.
class LinkDevicesHero extends ConsumerStatefulWidget {
  const LinkDevicesHero({
    super.key,
    required this.onConnect,
    this.inView = true,
  });

  /// The sliver stays mounted down the page. Rebuild only at the boundary
  /// of the illustration, keeping the buttons below it fully interactive.
  static Widget sliver({required VoidCallback onConnect}) =>
      SliverLayoutInfoBuilder<bool>(
        select: (constraints) =>
            constraints.remainingPaintExtent > 0 &&
            constraints.scrollOffset <
                _LinkHeroFrame.top +
                    _LinkDevicesStageState._height *
                        _LinkDevicesStageState._maxScale,
        builder: (_, inView) => SliverToBoxAdapter(
          child: LinkDevicesHero(onConnect: onConnect, inView: inView),
        ),
      );

  final bool inView;

  /// Opens the pages for pairing a device.
  final VoidCallback onConnect;

  @override
  ConsumerState<LinkDevicesHero> createState() => _LinkDevicesHeroState();
}

class _LinkDevicesHeroState extends ConsumerState<LinkDevicesHero> {
  /// Where a tap is moving the music, shown before the devices agree.
  LinkHeroPlace? _going;

  Future<void> _move(LinkHeroPlace place, Future<void> Function() move) async {
    if (_going != null) return;
    HapticFeedback.selectionClick();
    setState(() => _going = place);
    try {
      await move();
    } finally {
      if (mounted) setState(() => _going = null);
    }
  }

  void _play(LinkHeroPlace place, LinkServerRecord server) {
    final container = ProviderScope.containerOf(context, listen: false);
    final together = ref.read(linkPlayTogetherProvider);
    final onPhone = place == LinkHeroPlace.phone;
    unawaited(
      _move(place, () {
        // Both hold the queue already: the other device just stops.
        if (together.active) {
          return ref
              .read(linkPlayTogetherProvider.notifier)
              .stop(onPhone: onPhone);
        }
        return onPhone
            ? linkPlayOnPhone(context, container)
            : linkSelectDesktop(
                context,
                container,
                server.serverId,
                handoff: container.read(playbackPlayingProvider),
              );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final link = ref.watch(linkClientControllerProvider);
    final server = link.activeServer ?? link.servers.firstOrNull;
    if (server == null) {
      // In Settings the picture over the part shows the two devices already.
      return _LinkHeroFrame(
        stage: SettingsPartScope.maybeOf(context) != null
            ? null
            : LinkDevicesStage.unpaired(onConnect: widget.onConnect),
        children: [
          Text(
            l10n.linkPageDescription,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          AppActionButton(
            key: const ValueKey('link-connect-device'),
            onPressed: widget.onConnect,
            icon: const Icon(Icons.add_link),
            label: Text(l10n.linkConnectDevice),
          ),
        ],
      );
    }
    final connection = link.connectionFor(server.serverId);
    final connected = connection == LinkConnectionState.connected;
    final together = ref.watch(linkPlayTogetherProvider);
    final item = ref.watch(currentMediaItemProvider).value;
    final playing = ref.watch(playbackPlayingProvider);
    final moving = ref.watch(
      linkConnectDevicesProvider(
        server.serverId,
      ).select((devices) => devices.transferring),
    );
    final place =
        _going ??
        (together.active
            ? LinkHeroPlace.both
            : ref.watch(linkPlaysOnDesktopProvider)
            ? LinkHeroPlace.other
            : LinkHeroPlace.phone);
    final free = _going == null && !moving;
    final state = item == null
        ? null
        : playing
        ? l10n.linkDevicePlaying
        : l10n.linkDevicePaused;
    final phoneHas = place != LinkHeroPlace.other;
    final otherHas = place != LinkHeroPlace.phone;
    return _LinkHeroFrame(
      stage: LinkDevicesStage(
        inView: widget.inView,
        place: place,
        playing: playing && item != null,
        artwork: item?.artUri?.toString(),
        connection: connection,
        otherIsPhone: server.isPhone,
        phone: (
          name: l10n.linkThisPhone,
          state: phoneHas
              ? state ?? ''
              : connected
              ? l10n.linkDeviceTapToPlay
              : '',
          onTap:
              free &&
                  (place == LinkHeroPlace.other ||
                      place == LinkHeroPlace.both && together.active)
              ? () => _play(LinkHeroPlace.phone, server)
              : null,
        ),
        other: (
          name: server.name,
          state: switch (connection) {
            LinkConnectionState.connecting => l10n.linkStateConnecting,
            LinkConnectionState.disconnected => l10n.linkStateDisconnected,
            _ when otherHas => state ?? l10n.linkStateConnected,
            _ => l10n.linkDeviceTapToPlay,
          },
          onTap: switch (connection) {
            LinkConnectionState.disconnected =>
              () => ref
                  .read(linkClientControllerProvider.notifier)
                  .retryServer(server.serverId),
            LinkConnectionState.connected
                when free &&
                    (place == LinkHeroPlace.phone ||
                        place == LinkHeroPlace.both && together.active) =>
              () => _play(LinkHeroPlace.other, server),
            _ => null,
          },
        ),
      ),
      children: [
        if (connected && item != null)
          AppActionButton(
            key: const ValueKey('link-hero-together'),
            tonal: !together.active,
            onPressed: !free
                ? null
                : together.active
                ? () => _play(
                    together.phoneLeads
                        ? LinkHeroPlace.phone
                        : LinkHeroPlace.other,
                    server,
                  )
                : () => _move(
                    LinkHeroPlace.both,
                    () => linkStartPlayTogether(context, ref, inSheet: false),
                  ),
            icon: Icon(together.active ? Icons.check : Icons.devices),
            label: Text(l10n.linkPlayTogether),
          ),
      ],
    );
  }
}

/// The two shapes with what belongs under them, as wide as they need.
class _LinkHeroFrame extends StatelessWidget {
  const _LinkHeroFrame({required this.stage, required this.children});

  final Widget? stage;
  final List<Widget> children;
  static const top = 8.0;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, top, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?stage,
            if (stage != null && children.isNotEmpty)
              const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// A device under its shape: its name, what it does, and what a tap does.
typedef LinkHeroDevice = ({String name, String state, VoidCallback? onTap});

/// Draws the two devices and moves the cover between them.
class LinkDevicesStage extends StatefulWidget {
  const LinkDevicesStage({
    super.key,
    this.inView = true,
    required this.place,
    required this.playing,
    required this.artwork,
    required this.connection,
    required this.otherIsPhone,
    required this.phone,
    required this.other,
  });

  /// This phone beside a free place for the first device.
  const LinkDevicesStage.unpaired({super.key, required VoidCallback onConnect})
    : inView = true,
      place = LinkHeroPlace.phone,
      playing = false,
      artwork = null,
      connection = LinkConnectionState.connected,
      otherIsPhone = false,
      phone = (name: '', state: '', onTap: null),
      other = (name: '', state: '', onTap: onConnect);

  final LinkHeroPlace place;
  final bool inView;
  final bool playing;

  /// The cover of the current song.
  final String? artwork;
  final LinkConnectionState connection;
  final bool otherIsPhone;
  final LinkHeroDevice phone;
  final LinkHeroDevice other;

  bool get isPaired => phone.name.isNotEmpty;

  @override
  State<LinkDevicesStage> createState() => _LinkDevicesStageState();
}

class _LinkDevicesStageState extends State<LinkDevicesStage>
    with SingleTickerProviderStateMixin {
  /// The width the sizes below are made for, and the height of the shapes.
  static const _width = 364.0;
  static const _height = 206.0;
  static const _maxScale = 1.1;

  late final _motion = StageClock(this, _tick, settleSeconds: 0);
  final _moved = _Moved();
  final _labels = _Moved();
  final _phoneIcon = _DeviceIcon();
  final _otherIcon = _DeviceIcon();
  bool _still = false;
  bool _allowTurn = false;

  final _phoneX = StageSpring(0, stiffness: 150, damping: .72);
  final _otherX = StageSpring(0, stiffness: 150, damping: .72);
  final _phoneRadius = StageSpring(0, stiffness: 170, damping: .6);
  final _otherRadius = StageSpring(0, stiffness: 170, damping: .6);
  final _phoneLit = StageSpring(0, stiffness: 90, damping: 1);
  final _otherLit = StageSpring(0, stiffness: 90, damping: 1);
  final _reached = StageSpring(1, stiffness: 90, damping: 1);

  /// The cover, twice: apart only while both devices play. 0 is this phone
  /// and 1 the other device.
  final _covers = [
    StageSpring(0, stiffness: 62, damping: .8),
    StageSpring(0, stiffness: 62, damping: .8),
  ];
  final _hop = StageSpring(0, stiffness: 260, damping: .5);
  double _turn = 0;
  double _clock = 0;

  HomePlaceArt? _art;
  HomePlaceArt? _nextArt;

  late final _springs = [
    _phoneX,
    _otherX,
    _phoneRadius,
    _otherRadius,
    _phoneLit,
    _otherLit,
    _reached,
    ..._covers,
    _hop,
  ];

  bool get _turns => widget.playing && _allowTurn;
  bool get _waits =>
      widget.connection == LinkConnectionState.connecting && !_still;

  @override
  void initState() {
    super.initState();
    _aim();
    for (final spring in _springs) {
      spring.jump(spring.target);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _allowTurn = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    if (_art == null && _nextArt == null) _loadArt();
    _wake();
  }

  @override
  void didUpdateWidget(LinkDevicesStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artwork != widget.artwork) _loadArt();
    _aim();
    _wake();
  }

  @override
  void dispose() {
    _motion.dispose();
    _labels.dispose();
    _moved.dispose();
    _phoneIcon.dispose();
    _otherIcon.dispose();
    _art?.dispose();
    _nextArt?.dispose();
    super.dispose();
  }

  void _aim() {
    final (phoneX, otherX, phoneRadius, otherRadius) = !widget.isPaired
        ? (-88.0, 88.0, 76.0, 76.0)
        : switch (widget.place) {
            LinkHeroPlace.phone => (-76.0, 104.0, 94.0, 62.0),
            LinkHeroPlace.other => (-104.0, 76.0, 62.0, 94.0),
            LinkHeroPlace.both => (-90.0, 90.0, 80.0, 80.0),
          };
    _phoneX.target = phoneX;
    _otherX.target = otherX;
    _phoneRadius.target = phoneRadius;
    _otherRadius.target = otherRadius;
    _phoneLit.target = widget.place == LinkHeroPlace.other ? 0 : 1;
    _otherLit.target = widget.place == LinkHeroPlace.phone ? 0 : 1;
    _reached.target = widget.connection == LinkConnectionState.connected
        ? 1
        : 0;
    _covers[0].target = widget.place == LinkHeroPlace.other ? 1 : 0;
    _covers[1].target = widget.place == LinkHeroPlace.phone ? 0 : 1;
  }

  void _loadArt() {
    _nextArt?.dispose();
    _nextArt = null;
    final source = widget.artwork;
    if (source == null) {
      _art?.dispose();
      _art = null;
      return;
    }
    final next = _nextArt = HomePlaceArt(
      id: source,
      label: '',
      image: coverImageProvider(source, cacheWidth: 420),
      icon: Icons.music_note,
    );
    // The old cover stays until the new one can be drawn.
    void take() {
      if (_nextArt != next) return;
      _art?.dispose();
      _art = next;
      _nextArt = null;
      _hop.velocity += 3;
      scheduleMicrotask(_wake);
    }

    if (next.ready) return take();
    next.load(createLocalImageConfiguration(context), take);
  }

  void _wake() {
    if (!mounted) return;
    if (_still || !widget.inView) {
      for (final spring in _springs) {
        spring.jump(spring.target);
      }
      _labels.tell();
      _moved.tell();
      return;
    }
    _motion.wake();
  }

  StagePace _tick(double seconds) {
    final labelsMoving = !_phoneX.isResting || !_otherX.isResting;
    var moving = false;
    for (final spring in _springs) {
      spring.step(seconds);
      if (!spring.isResting) moving = true;
    }
    _clock += seconds;
    if (_turns) _turn += seconds * .16;
    if (labelsMoving) _labels.tell();
    _moved.tell();
    if (moving) return StagePace.moving;
    if (_turns) return StagePace.idle;
    return _waits ? StagePace.waiting : StagePace.still;
  }

  @override
  Widget build(BuildContext context) {
    _motion.sync(context, enabled: !_still && widget.inView);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final other = widget.other;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = (constraints.maxWidth / _width).clamp(.7, _maxScale);
        final half = constraints.maxWidth / 2;
        Widget device(
          LinkHeroDevice device,
          StageSpring x, {
          required bool lit,
          required double middle,
          required String key,
        }) => Expanded(
          child: MergeSemantics(
            child: Semantics(
              button: device.onTap != null,
              selected: widget.isPaired && lit,
              child: InkWell(
                key: ValueKey(key),
                onTap: device.onTap,
                borderRadius: BorderRadius.circular(40),
                splashColor: Colors.transparent,
                highlightColor: Colors.transparent,
                child: Padding(
                  // The sides keep a long name on the screen as it moves.
                  padding: EdgeInsets.fromLTRB(10, _height * scale + 6, 10, 8),
                  child: AnimatedBuilder(
                    animation: _labels,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(x.value * scale - middle, 0),
                      child: child,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          device.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (device.state.isNotEmpty)
                          Text(
                            device.state,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        // This phone stays on the left in every language, as its cover's
        // way is a drawing.
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: _height * scale,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _HeroPainter(
                    this,
                    scale: scale,
                    lit: scheme.primaryContainer,
                    onLit: scheme.onPrimaryContainer,
                    rest: scheme.surfaceContainerHighest,
                    onRest: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            Row(
              textDirection: TextDirection.ltr,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.isPaired)
                  device(
                    widget.phone,
                    _phoneX,
                    lit: widget.place != LinkHeroPlace.other,
                    middle: -half / 2,
                    key: 'link-hero-phone',
                  )
                else
                  const Spacer(),
                if (widget.isPaired)
                  device(
                    other,
                    _otherX,
                    lit: widget.place != LinkHeroPlace.phone,
                    middle: half / 2,
                    key: 'link-hero-other',
                  )
                else
                  // The button under it says the same.
                  Expanded(
                    child: GestureDetector(
                      key: const ValueKey('link-hero-other'),
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: other.onTap,
                      child: SizedBox(height: _height * scale),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Moved extends ChangeNotifier {
  void tell() => notifyListeners();
}

/// While a device turns the icon stays upright at the same size and colour.
/// Keep one laid-out glyph per device, including through a long playback.
class _DeviceIcon {
  final _painter = TextPainter(textDirection: TextDirection.ltr);
  (IconData, double, Color)? _last;

  void paint(Canvas canvas, IconData icon, Offset at, double size, Color ink) {
    final next = (icon, size, ink);
    if (_last != next) {
      _last = next;
      _painter
        ..text = TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: size,
            height: 1,
            color: ink,
          ),
        )
        ..layout();
    }
    _painter.paint(canvas, at - _painter.size.center(Offset.zero));
  }

  void dispose() => _painter.dispose();
}

class _HeroPainter extends CustomPainter {
  _HeroPainter(
    this.state, {
    required this.scale,
    required this.lit,
    required this.onLit,
    required this.rest,
    required this.onRest,
  }) : super(repaint: state._moved);

  final _LinkDevicesStageState state;
  final double scale;

  /// The shape that has the music, and the one that has not.
  final Color lit;
  final Color onLit;
  final Color rest;
  final Color onRest;

  static const _phoneShape = SoftShape.cookie9;

  SoftShape get _otherShape =>
      state.widget.otherIsPhone ? SoftShape.cookie4 : SoftShape.clover;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale);
    final art = state._art?.picture;
    final phoneAt = Offset(state._phoneX.value, 0);
    final otherAt = Offset(state._otherX.value, 0);
    final reached = state._reached.value.clamp(0.0, 1.0);
    final beat = state._waits ? math.sin(state._clock * 5) * .03 : 0.0;
    final radii = (state._phoneRadius.value, state._otherRadius.value);
    void shape(
      SoftOutline outline,
      Offset at,
      double radius,
      double turn,
      double litness,
      IconData icon, {
      double strength = 1,
      required double covered,
    }) {
      final along = litness.clamp(0.0, 1.0);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(turn)
        ..scale(radius)
        ..drawPath(outline.path, Paint()..color = Color.lerp(rest, lit, along)!)
        ..restore();
      final ink = Color.lerp(onRest, onLit, along)!;
      final alpha = strength * (1 - covered);
      if (alpha <= .01) return;
      final glyph = at.dx < 0 ? state._phoneIcon : state._otherIcon;
      glyph.paint(canvas, icon, at, radius * .62, ink.withValues(alpha: alpha));
    }

    double covered(double end) {
      if (art == null) return 0;
      final distance = math.min(
        (state._covers.first.value - end).abs(),
        (state._covers.last.value - end).abs(),
      );
      return (1 - distance * 3).clamp(0.0, 1.0);
    }

    shape(
      _phoneShape,
      phoneAt,
      radii.$1,
      state._turn,
      state._phoneLit.value,
      Icons.phone_android,
      covered: covered(0),
    );
    shape(
      _otherShape,
      otherAt,
      radii.$2 * (1 + beat),
      -state._turn,
      state._otherLit.value * reached,
      !state.widget.isPaired
          ? Icons.add
          : state.widget.otherIsPhone
          ? Icons.phone_android
          : Icons.computer,
      strength: mix(.5, 1, reached),
      covered: covered(1),
    );
    if (art != null) {
      final [first, second] = state._covers;
      _cover(canvas, first.value);
      if ((first.value - second.value).abs() > .002) {
        _cover(canvas, second.value);
      }
    }
    canvas.restore();
  }

  /// The cover on its way from this phone (0) to the other device (1).
  void _cover(Canvas canvas, double at) {
    final picture = state._art!.picture!;
    final along = at.clamp(0.0, 1.0);
    final lift = math.sin(along * math.pi);
    final outline = along == 0
        ? _phoneShape
        : along == 1
        ? _otherShape
        : SoftRadii([
            for (final (i, radius) in _phoneShape.radii.indexed)
              mix(radius, _otherShape.radii[i], smooth(along)),
          ]);
    final radius =
        mix(state._phoneRadius.value, state._otherRadius.value, at) *
        .87 *
        (1 - lift * .3 + state._hop.value * .1);
    final x = mix(state._phoneX.value, state._otherX.value, at);
    final y = -lift * 34;
    final crop = math.min(picture.width, picture.height).toDouble();
    canvas
      ..save()
      ..clipPath(
        placePath(
          outline.path,
          x,
          y,
          math.max(0, radius),
          mix(state._turn, -state._turn, along),
        ),
      )
      ..drawImageRect(
        picture,
        Rect.fromCenter(
          center: Offset(picture.width / 2, picture.height / 2),
          width: crop,
          height: crop,
        ),
        Rect.fromCenter(
          center: Offset(x, y),
          width: radius * 2.24,
          height: radius * 2.24,
        ),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_HeroPainter oldDelegate) =>
      oldDelegate.scale != scale ||
      oldDelegate.lit != lit ||
      oldDelegate.rest != rest ||
      oldDelegate.state != state ||
      oldDelegate.onLit != onLit ||
      oldDelegate.onRest != onRest;
}
