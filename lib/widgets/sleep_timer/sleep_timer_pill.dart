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
import 'package:mornye/widgets/sleep_timer/sleep_timer_reading.dart';

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// The pill's measures and the way it comes in.
enum SleepPillLook {
  /// In the middle of a phone's bar, coming down from above it.
  inBar(
    height: 48,
    edge: 2,
    radius: 15,
    start: 7,
    gap: 8,
    end: 16,
    rise: -44,
    small: .7,
    floats: false,
  ),

  /// On its own over a computer's player, coming up out of it.
  overBar(
    height: 36,
    edge: 0,
    radius: 13,
    start: 9,
    gap: 7,
    end: 14,
    rise: 14,
    small: .9,
    floats: true,
  );

  const SleepPillLook({
    required this.height,
    required this.edge,
    required this.radius,
    required this.start,
    required this.gap,
    required this.end,
    required this.rise,
    required this.small,
    required this.floats,
  });

  /// The height that takes a press, and how much of it stays clear above and
  /// below the pill.
  final double height;
  final double edge;

  /// The flower's radius, the room around it and after the words.
  final double radius;
  final double start;
  final double gap;
  final double end;

  /// Where it comes from, down is more, and its size there.
  final double rise;
  final double small;

  /// Whether it casts a shadow on the page.
  final bool floats;
}

/// The running sleep timer in the middle of the Material player's bar, in
/// place of [title], or over a computer's: a small flower and what is left,
/// with ten more minutes in reach in the last one. The sheet's flower lands
/// in it.
class SleepTimerPill extends ConsumerStatefulWidget {
  const SleepTimerPill({
    super.key,
    required this.colorScheme,
    this.title,
    this.look = SleepPillLook.inBar,
    this.covered = false,
    this.onOpen,
    this.onRuns,
  });

  final ColorScheme colorScheme;

  /// The bar's title while no timer runs.
  final Widget? title;
  final SleepPillLook look;

  /// Whether the timer is open already as the pill is mounted.
  final bool covered;

  /// Opens the timer in place of the sheet.
  final VoidCallback? onOpen;

  /// Hears after the frame whether the pill has something to say, open
  /// sheet or not.
  final ValueChanged<bool>? onRuns;

  /// The time one tap adds.
  static const more = Duration(minutes: 10);

  /// The pills on screen: a computer's open player lies over its bar.
  static final _slots = <_SleepTimerPillState>[];

  static _SleepTimerPillState? get _slot => _slots.lastOrNull;

  /// Whether a player that shows the pill is on screen.
  static bool get hasSlot => _slots.isNotEmpty;

  /// Steps aside while the sheet is open, and comes back as it closes.
  static set sheetOpen(bool open) => _slot?._setSheetOpen(open);

  /// Lets the [flower] of a closing sheet fly here over [overlay]. False
  /// when it stays: no timer, no pill to land in, or less motion.
  static bool takeFlower(
    BuildContext context, {
    required OverlayState? overlay,
    required RenderObject? flower,
    required SleepTimerReading reading,
    required Color rim,
    SleepFlowerBud bud = SleepFlowerBud.small,
  }) {
    sheetOpen = false;
    final slot = _slot;
    final space = overlay?.context.findRenderObject();
    if (!reading.runs ||
        slot == null ||
        !MaterialMotionScope.allows(context, MaterialMotionTier.high) ||
        MediaQuery.accessibleNavigationOf(context) ||
        flower is! RenderBox ||
        !flower.hasSize ||
        space == null) {
      return false;
    }
    final words = reading.words(context.l10n);
    final colors = SleepFlowerColors(Theme.of(context).colorScheme, rim: rim);
    final label = SleepFlowerLabel.of(
      context,
      number: words.number,
      unit: words.unit,
    );
    final middle = flower.localToGlobal(
      flower.size.center(Offset.zero),
      ancestor: space,
    );
    final radius = SleepFlower.radiusFor(flower.size.width);
    final minutes = reading.petals;
    slot._setFlying(true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _SleepFlowerFlight(
        middle: middle,
        radius: radius,
        landingRadius: slot.widget.look.radius,
        minutes: minutes,
        colors: colors,
        bud: bud,
        label: label,
        target: () => slot._flowerMiddle(space),
        onLanded: () {
          entry
            ..remove()
            ..dispose();
          slot._setFlying(false);
        },
      ),
    );
    overlay!.insert(entry);
    return true;
  }

  @override
  ConsumerState<SleepTimerPill> createState() => _SleepTimerPillState();
}

class _SleepTimerPillState extends ConsumerState<SleepTimerPill> {
  static const _nightLasts = Duration(milliseconds: 2600);

  final _flower = GlobalKey();
  late bool _sheetOpen = widget.covered;
  bool _flying = false;
  Timer? _night;
  int _bumps = 0;

  // What the pill last showed, for its way out.
  String _text = '';
  double _minutes = 0;
  bool _soon = false;

  bool? _told;

  @override
  void initState() {
    super.initState();
    SleepTimerPill._slots.add(this);
  }

  @override
  void dispose() {
    SleepTimerPill._slots.remove(this);
    _night?.cancel();
    super.dispose();
  }

  void _tell(bool runs) {
    if (widget.onRuns == null || runs == _told) return;
    _told = runs;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onRuns?.call(runs);
    });
  }

  void _setSheetOpen(bool open) {
    if (_sheetOpen != open) setState(() => _sheetOpen = open);
  }

  void _setFlying(bool flying) {
    if (!mounted || _flying == flying) return;
    setState(() {
      _flying = flying;
      if (!flying) _bumps++;
    });
  }

  /// In the coordinates of [space], an overlay over the pill.
  Offset? _flowerMiddle(RenderObject space) {
    if (!mounted) return null;
    final box = _flower.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(box.size.center(Offset.zero), ancestor: space)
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

  void _open() {
    if (widget.onOpen case final open?) return open();
    unawaited(
      showPlayerSleepTimerSheet(
        context,
        ref.read(musicPlayerControllerProvider),
        widget.colorScheme,
        kind: ref.read(playerMediaKindProvider),
        chapters: ref.read(playerChaptersProvider).isNotEmpty,
      ),
    );
  }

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
    _tell(running || _night != null);
    final look = widget.look;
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
              offset: Offset(0, (1 - value) * look.rise),
              child: Transform.scale(
                scale: mix(look.small, 1, value),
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
    final look = widget.look;
    final style = theme.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final fill = scheme.surfaceContainerHigh;
    final addTime = Text(
      context.l10n.nowPlayingSleepTimerAddMinutes(
        SleepTimerPill.more.inMinutes,
      ),
      maxLines: 1,
      style: style?.copyWith(color: scheme.onPrimary),
    );
    Widget part({
      required Key key,
      required VoidCallback? onTap,
      Color? hover,
      String? tooltip,
      required Widget child,
    }) {
      final button = PhonePressable(
        builder: (context, onPress) => InkWell(
          key: key,
          onTap: onTap,
          onHighlightChanged: onPress,
          hoverColor: hover,
          customBorder: const StadiumBorder(),
          // The press itself answers: the pill is lower than the touch band.
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          child: child,
        ),
      );
      return tooltip == null
          ? button
          : Tooltip(
              message: tooltip,
              // The player lies under it.
              preferBelow: false,
              excludeFromSemantics: true,
              child: button,
            );
    }

    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        height: look.height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              top: look.edge,
              bottom: look.edge,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: fill,
                  shape: StadiumBorder(
                    side: look.floats
                        ? BorderSide(
                            color: scheme.onSurface.withValues(alpha: .08),
                          )
                        : BorderSide.none,
                  ),
                  shadows: look.floats
                      ? [
                          BoxShadow(
                            color: scheme.shadow.withValues(alpha: .24),
                            blurRadius: 16,
                            offset: const Offset(0, 5),
                          ),
                        ]
                      : null,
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
                  height: look.height,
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
                          tooltip: look.floats
                              ? context.l10n.nowPlayingSleepTimer
                              : null,
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(
                              start: flower ? look.start : look.end,
                              end: _soon ? 10 : look.end,
                            ),
                            child: Row(
                              children: [
                                if (flower) ...[
                                  SizedBox.square(
                                    key: _flower,
                                    dimension: look.radius * 2,
                                    child: OverflowBox(
                                      maxWidth: double.infinity,
                                      maxHeight: double.infinity,
                                      child: Opacity(
                                        opacity: _flying ? 0 : 1,
                                        child: SleepFlower(
                                          minutes: _minutes,
                                          radius: look.radius,
                                          rim: fill,
                                          bumps: _bumps,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: look.gap),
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
                            child: look.floats
                                // A pointer needs no band around it, and its
                                // hover shows on the button's own fill.
                                ? Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      end: 4,
                                    ),
                                    child: Material(
                                      color: scheme.primary,
                                      shape: const StadiumBorder(),
                                      child: part(
                                        key: const ValueKey('sleep-timer-more'),
                                        onTap: _addTime,
                                        hover: scheme.onPrimary.withValues(
                                          alpha: .12,
                                        ),
                                        child: Container(
                                          height: 28,
                                          alignment: Alignment.center,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                          ),
                                          child: addTime,
                                        ),
                                      ),
                                    ),
                                  )
                                : part(
                                    key: const ValueKey('sleep-timer-more'),
                                    onTap: _addTime,
                                    child: Padding(
                                      padding:
                                          const EdgeInsetsDirectional.fromSTEB(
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
                                            child: addTime,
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
    required this.landingRadius,
    required this.minutes,
    required this.colors,
    required this.bud,
    required this.label,
    required this.target,
    required this.onLanded,
  });

  final Offset middle;
  final double radius;
  final double landingRadius;
  final double minutes;
  final SleepFlowerColors colors;
  final SleepFlowerBud bud;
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
      mix(flight.widget.radius, flight.widget.landingRadius, along),
      flight._motion,
      flight.widget.colors,
      bud: flight.widget.bud,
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
