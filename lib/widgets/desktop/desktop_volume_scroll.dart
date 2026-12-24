import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/desktop/desktop_wheel_smoother.dart';

/// Scrolls the volume over a speaker or volume slider.
class DesktopVolumeScroll extends ConsumerWidget {
  const DesktopVolumeScroll({super.key, required this.child});

  final Widget child;

  Future<void> _changeVolume(DesktopVolume volume, double delta) async {
    // Read the live level on every event so rapid wheel ticks accumulate even
    // before the volume stream has rebuilt the controls.
    final current = volume.level;
    if (current == null) return;
    final next = (current + (delta < 0 ? 0.05 : -0.05)).clamp(0.0, 1.0);
    if (next == current) return;
    try {
      await volume.set(next);
    } catch (error) {
      AppLogger('PlayerVolume').w('Could not set desktop volume: $error');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isDesktopPlatform) return child;
    final volume = ref.watch(desktopVolumeProvider);
    // Volume steps once per notch, so the wheel smoother leaves it alone.
    return DesktopWheelPassThrough(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: (event) {
          if (event is! PointerScrollEvent ||
              !event.scrollDelta.dy.isFinite ||
              event.scrollDelta.dy == 0) {
            return;
          }
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {
            unawaited(_changeVolume(volume, event.scrollDelta.dy));
          });
        },
        child: child,
      ),
    );
  }
}
