import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/playback_automation.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/audio_output_button.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// The Bluetooth or AirPlay device music plays on, null on this phone's own
/// speaker, on a wire and where the platform lists no devices.
final wirelessOutputNameProvider = StreamProvider.autoDispose<String?>((ref) {
  final mobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  return mobile ? wirelessOutputNames() : const Stream.empty();
});

/// "Playing on (device)" for a Cast receiver or a wireless speaker, in the
/// row under the player's actions that names the playback route. [idle]
/// shows while this phone's own output plays.
class PlaybackRouteLabel extends ConsumerWidget {
  const PlaybackRouteLabel({
    super.key,
    required this.color,
    this.style,
    this.glyphSize = 16,
    this.idle,
    this.output,
    this.height,
  });

  final Color color;

  /// The text style, drawn in [color].
  final TextStyle? style;
  final double glyphSize;
  final Widget? idle;

  /// The row's height while it names a device, for a row that takes no
  /// room otherwise.
  final double? height;

  /// The Cast session; [CastOutput.instance] when null.
  final CastOutput? output;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wireless = ref.watch(wirelessOutputNameProvider).value;
    final output = this.output ?? CastOutput.instance;
    return ListenableBuilder(
      listenable: output,
      builder: (context, _) {
        // A receiver plays in this phone's place, whatever is paired.
        final receiver = output.connected ? output.deviceName?.trim() : null;
        final casting = receiver != null && receiver.isNotEmpty;
        final name = casting ? receiver : wireless;
        final label = _label(context, name, casting);
        // Material fades a device in and out in place; elsewhere it swaps.
        if (!materialRefreshedLayout(context)) return label;
        return StepSwap(
          value: name,
          step: 0,
          alignment: Alignment.center,
          child: label,
        );
      },
    );
  }

  Widget _label(BuildContext context, String? name, bool casting) {
    if (name == null) return idle ?? const SizedBox.shrink();
    final row = Row(
      key: const ValueKey('playback-route'),
      mainAxisSize: MainAxisSize.min,
      children: [
        // The audio output button's own glyphs, which sits above.
        if (casting)
          AppIcon(Icons.cast_connected, size: glyphSize, color: color)
        else
          systemOutputGlyph(context, size: glyphSize, color: color),
        SizedBox(width: glyphSize * 0.375),
        Flexible(
          child: Text(
            context.l10n.linkPlayingOn(name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style?.copyWith(color: color) ?? TextStyle(color: color),
          ),
        ),
      ],
    );
    return switch (height) {
      final height? => SizedBox(
        height: height,
        child: Center(widthFactor: 1, child: row),
      ),
      null => row,
    };
  }
}
