import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/sleep_timer/desk/sleep_timer_host.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_pill.dart';

/// The sleep timer at the open player's [controls]: the running timer's pill
/// beside them, and its card over them.
class PageSleepTimer extends StatelessWidget {
  const PageSleepTimer({
    super.key,
    required this.pillUp,
    required this.above,
    required this.artUri,
    required this.controls,
  });

  /// Whether the pill stands there, for the [PageSleepTimerButton] whose
  /// place it takes.
  final ValueNotifier<bool> pillUp;

  /// Whether the pill stands over the controls, for want of room beside
  /// them.
  final bool above;
  final String? artUri;
  final Widget controls;

  static const double _gap = 8;
  static const double _pill = 36;

  SleepCardPlace _place(Size host, SleepCardOrigin origin) => (
    // The pill's middle, or the button's at the start of the controls.
    from: above && pillUp.value
        ? Offset(host.width - 50, _pill / 2)
        : Offset(pillUp.value ? 50 : 24, host.height - 24),
    middle: host.width,
    end: host.width,
    top: above ? _pill + _gap : 0,
  );

  @override
  Widget build(BuildContext context) {
    final pill = SizedBox(
      height: _pill,
      child: SleepTimerPill(
        colorScheme: Theme.of(context).colorScheme,
        look: SleepPillLook.overBar,
        onOpen: () => desktopSleepCard.value = SleepCardOrigin.page,
        onRuns: (runs) => pillUp.value = runs,
      ),
    );
    return SleepTimerHost(
      origins: const {SleepCardOrigin.page},
      place: _place,
      artUri: artUri,
      // One shape for both, so a resize keeps the pill.
      child: Flex(
        direction: above ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: above
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.center,
        children: [
          Flexible(flex: above ? 0 : 1, child: pill),
          SizedBox.square(dimension: _gap),
          controls,
        ],
      ),
    );
  }
}

/// [button] while no timer runs. The pill takes its place, and the controls
/// close up.
class PageSleepTimerButton extends ConsumerWidget {
  const PageSleepTimerButton({
    super.key,
    required this.pillUp,
    required this.button,
  });

  final ValueNotifier<bool> pillUp;
  final Widget button;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(sleepTimerAvailableProvider)) return const SizedBox.shrink();
    final motion = AppMotion.surface(context);
    return ValueListenableBuilder<bool>(
      valueListenable: pillUp,
      builder: (context, up, _) => AnimatedSwitcher(
        duration: motion.duration,
        switchInCurve: motion.curve,
        switchOutCurve: motion.leaving,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SizeTransition(
            axis: Axis.horizontal,
            alignment: AlignmentDirectional.centerEnd,
            sizeFactor: animation,
            child: child,
          ),
        ),
        child: up
            ? const SizedBox.shrink(key: ValueKey('gone'))
            : Padding(
                padding: const EdgeInsetsDirectional.only(end: 4),
                child: button,
              ),
      ),
    );
  }
}
