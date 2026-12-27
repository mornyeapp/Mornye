import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// The minutes the flower shows for an item that ends the timer: its whole
/// length opens every petal, and they fold at most once a minute.
double sleepFlowerMinutesOf(({Duration left, Duration total})? rest) {
  if (rest == null) return 60;
  final steps = (rest.total.inSeconds / 60).ceil().clamp(1, 12);
  final share = rest.left.inMicroseconds / rest.total.inMicroseconds;
  return 60 * (share * steps).ceil() / steps;
}

/// The running sleep timer in the middle of the Material player's bar, in
/// place of [title]: a small flower and what is left, with ten more minutes
/// in reach in the last one. The sheet's flower lands in it.
class SleepTimerPill extends ConsumerStatefulWidget {
  const SleepTimerPill({super.key, required this.colorScheme, this.title});

  final ColorScheme colorScheme;

  /// The bar's title while no timer runs.
  final Widget? title;

  /// The time one tap adds.
  static const more = Duration(minutes: 10);

  static _SleepTimerPillState? _slot;

  /// Whether a player that shows the pill is on screen.
  static bool get hasSlot => _slot != null;

  /// Steps aside while the sheet is open, and comes back as it closes.
  static set sheetOpen(bool open) => _slot?._setSheetOpen(open);

  /// Lets the sheet's flower fly here from [middle], in global coordinates.
  /// The flight takes [label] over and disposes it.
  static void receive(
    OverlayState overlay, {
    required Offset middle,
    required double radius,
    required double minutes,
    required SleepFlowerColors colors,
    required SleepFlowerLabel label,
  }) {
    final slot = _slot;
    if (slot == null) {
      label.dispose();
      return;
    }
    slot._setFlying(true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _SleepFlowerFlight(
        middle: middle,
        radius: radius,
        minutes: minutes,
        colors: colors,
        label: label,
        target: () => _slot?._flowerMiddle,
        onLanded: () {
          entry
            ..remove()
            ..dispose();
          _slot?._setFlying(false);
        },
      ),
    );
    overlay.insert(entry);
  }

  @override
  ConsumerState<SleepTimerPill> createState() => _SleepTimerPillState();
}

class _SleepTimerPillState extends ConsumerState<SleepTimerPill> {
  static const _radius = 15.0;
  static const _nightLasts = Duration(milliseconds: 2600);

  final _flower = GlobalKey();
  bool _sheetOpen = false;
  bool _flying = false;
  Timer? _night;
  int _bumps = 0;

  // What the pill last showed, for its way out.
  String _text = '';
  double _minutes = 0;
  bool _soon = false;

  @override
  void initState() {
    super.initState();
    SleepTimerPill._slot = this;
  }

  @override
  void dispose() {
    if (SleepTimerPill._slot == this) SleepTimerPill._slot = null;
    _night?.cancel();
    super.dispose();
  }

  void _setSheetOpen(bool open) {
    if (_sheetOpen != open) setState(() => _sheetOpen = open);
  }

  void _setFlying(bool flying) {
    if (_flying == flying) return;
    setState(() {
      _flying = flying;
      if (!flying) _bumps++;
    });
  }

  Offset? get _flowerMiddle {
    final box = _flower.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(box.size.center(Offset.zero))
        : null;
  }

  /// Wishes a good night for a moment, only to who sees the music stop.
  void _sayGoodNight() {
    _night?.cancel();
    setState(() {
      _night = Timer(
        MotionPace.duration(_nightLasts),
        () => setState(() => _night = null),
      );
    });
  }

  void _addTime() {
    HapticFeedback.lightImpact();
    ref
        .read(musicPlayerControllerProvider)
        .extendSleepTimer(SleepTimerPill.more);
    setState(() => _bumps++);
  }

  Future<void> _open() => showPlayerSleepTimerSheet(
    context,
    ref.read(musicPlayerControllerProvider),
    widget.colorScheme,
    kind: ref.read(playerMediaKindProvider),
    chapters: ref.read(playerChaptersProvider).isNotEmpty,
  );

  @override
  Widget build(BuildContext context) {
    final title = widget.title ?? const SizedBox.shrink();
    if (!sleepFlowerLayout(context)) return title;
    ref.listen(playerPausedBySleepProvider, (before, paused) {
      if (paused && before == false) _sayGoodNight();
    });
    final l10n = context.l10n;
    final mode = ref.watch(playerSleepModeProvider);
    final running = mode != SleepTimerMode.off;
    if (running) {
      final left = ref.watch(playerSleepLeftProvider);
      _soon = left != null && left <= const Duration(minutes: 1);
      if (left != null) {
        _minutes = left.inSeconds / 60;
        _text = _soon
            ? formatPlayerClock(left.inSeconds)
            : l10n.nowPlayingSleepTimerShortMinutes(left.inMinutes);
      } else if (mode != SleepTimerMode.timed) {
        _minutes = ref.watch(
          playerSleepRestProvider.select(sleepFlowerMinutesOf),
        );
        _text = mode == SleepTimerMode.endOfChapter
            ? l10n.playerSleepEndOfChapter
            : playerSleepEndOfItem(l10n, ref.watch(playerMediaKindProvider));
      }
    } else if (_night != null) {
      _minutes = 0;
      _soon = false;
      _text = l10n.nowPlayingSleepTimerGoodNight;
    }
    final shown = (running || _night != null) && !_sheetOpen;
    final motion = AppMotion.spatial(context, _still);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shown ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      child: LayoutBuilder(
        // On the narrowest phones more time goes before the flower,
        // which has folded by then.
        builder: (context, box) =>
            _pill(context, flower: !_soon || box.maxWidth > 168),
      ),
      builder: (context, value, pill) {
        if (!shown && value < .001) return title;
        final seen = value.clamp(0.0, 1.0);
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (widget.title != null)
              ExcludeSemantics(
                child: Opacity(opacity: 1 - seen, child: title),
              ),
            Transform.translate(
              offset: Offset(0, (value - 1) * 44),
              child: Transform.scale(
                scale: mix(.7, 1, value),
                child: Opacity(
                  opacity: (seen * 1.5).clamp(0.0, 1.0),
                  child: IgnorePointer(ignoring: !shown, child: pill),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _pill(BuildContext context, {required bool flower}) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context).textTheme;
    final motion = AppMotion.surface(context);
    final style = theme.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final fill = scheme.surfaceContainerHigh;
    Widget part({
      required Key key,
      required VoidCallback? onTap,
      required Widget child,
    }) => PhonePressable(
      builder: (context, onPress) => InkWell(
        key: key,
        onTap: onTap,
        onHighlightChanged: onPress,
        customBorder: const StadiumBorder(),
        // The press itself answers: the pill is lower than the touch band.
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        child: child,
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        height: 48,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              top: 2,
              bottom: 2,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: fill,
                  shape: const StadiumBorder(),
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              // The last minute's button takes its room bit by bit.
              child: AnimatedSize(
                duration: motion.duration,
                curve: motion.curve,
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        button: true,
                        label: context.l10n.nowPlayingSleepTimer,
                        // The time it ends, not a countdown read out each
                        // second.
                        value:
                            playerSleepTimerSubtitle(
                              context,
                              ref.read(musicPlayerControllerProvider),
                              kind: ref.read(playerMediaKindProvider),
                            ) ??
                            _text,
                        excludeSemantics: true,
                        onTap: _open,
                        child: part(
                          key: const ValueKey('sleep-timer-pill'),
                          onTap: _open,
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(
                              start: flower ? 7 : 16,
                              end: _soon ? 10 : 16,
                            ),
                            child: Row(
                              children: [
                                if (flower) ...[
                                  SizedBox.square(
                                    key: _flower,
                                    dimension: _radius * 2,
                                    child: OverflowBox(
                                      maxWidth: double.infinity,
                                      maxHeight: double.infinity,
                                      child: Opacity(
                                        opacity: _flying ? 0 : 1,
                                        child: SleepFlower(
                                          minutes: _minutes,
                                          radius: _radius,
                                          rim: fill,
                                          bumps: _bumps,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Text(
                                  _text,
                                  maxLines: 1,
                                  style: style?.copyWith(
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_soon)
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: motion.duration,
                          curve: motion.curve,
                          builder: (_, seen, more) =>
                              Opacity(opacity: seen.clamp(0, 1), child: more),
                          child: Semantics(
                            button: true,
                            child: part(
                              key: const ValueKey('sleep-timer-more'),
                              onTap: _addTime,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  0,
                                  6,
                                  4,
                                  6,
                                ),
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: scheme.primary,
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    child: Center(
                                      widthFactor: 1,
                                      child: Text(
                                        context.l10n
                                            .nowPlayingSleepTimerAddMinutes(
                                              SleepTimerPill.more.inMinutes,
                                            ),
                                        maxLines: 1,
                                        style: style?.copyWith(
                                          color: scheme.onPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The flower on its way from the sheet to the pill, over everything.
class _SleepFlowerFlight extends StatefulWidget {
  const _SleepFlowerFlight({
    required this.middle,
    required this.radius,
    required this.minutes,
    required this.colors,
    required this.label,
    required this.target,
    required this.onLanded,
  });

  final Offset middle;
  final double radius;
  final double minutes;
  final SleepFlowerColors colors;
  final SleepFlowerLabel label;

  /// Where it lands now; null once the player is gone.
  final Offset? Function() target;
  final VoidCallback onLanded;

  @override
  State<_SleepFlowerFlight> createState() => _SleepFlowerFlightState();
}

class _SleepFlowerFlightState extends State<_SleepFlowerFlight>
    with SingleTickerProviderStateMixin {
  final _motion = SleepFlowerMotion();
  final _way = StageSpring(0, stiffness: 82)..target = 1;
  final _frame = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  late Offset _target = widget.target() ?? widget.middle;
  bool _landed = false;

  @override
  void initState() {
    super.initState();
    _motion
      ..aim(widget.minutes)
      ..settle();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_landed) return;
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.high) ||
        MediaQuery.accessibleNavigationOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _landed = true;
      _ticker.stop();
      // The overlay and the pill may both be building.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onLanded();
      });
    } else if (!_ticker.isActive) {
      unawaited(_ticker.start().orCancel.catchError((_) {}));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    widget.label.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final passed = (now - _last).inMicroseconds / 1e6;
    _last = now;
    _way.step(math.min(passed, .05) / MotionPace.timeScale);
    final target = widget.target();
    if (target == null || _way.value > .985) {
      _landed = true;
      _ticker.stop();
      widget.onLanded();
      return;
    }
    _target = target;
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) {
    if (_landed) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _FlightPainter(this, repaint: _frame),
          ),
        ),
      ),
    );
  }
}

class _FlightPainter extends CustomPainter {
  _FlightPainter(this.flight, {required super.repaint});

  final _SleepFlowerFlightState flight;

  @override
  void paint(Canvas canvas, Size size) {
    final way = flight._way.value.clamp(0.0, 1.0);
    final from = flight.widget.middle;
    final to = flight._target;
    final along = smooth(way);
    paintSleepFlower(
      canvas,
      Offset(
        mix(from.dx, to.dx, way) + math.sin(way * math.pi) * 26,
        mix(from.dy, to.dy, easeOut(way) * .3 + along * .7),
      ),
      mix(flight.widget.radius, _SleepTimerPillState._radius, along),
      flight._motion,
      flight.widget.colors,
      label: flight.widget.label,
      words: 1 - way * 3,
    );
  }

  @override
  bool shouldRepaint(_FlightPainter oldDelegate) => true;
}

/// "Paused by the sleep timer", where the player shows the audio format.
class SleepPausedBadge extends StatelessWidget {
  const SleepPausedBadge({
    super.key,
    required this.colorScheme,
    this.fill,
    this.height = 48,
  });

  final ColorScheme colorScheme;

  /// As high as the format's touch target, so nothing moves.
  final double height;

  /// The pill's fill in place of `surfaceContainerHigh`.
  final Color? fill;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('sleep-timer-paused'),
    height: height,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: ShapeDecoration(
          color: fill ?? colorScheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(
                Icons.bedtime_outlined,
                size: 14,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                context.l10n.nowPlayingSleepTimerPaused,
                maxLines: 1,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 12,
                  letterSpacing: .2,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
