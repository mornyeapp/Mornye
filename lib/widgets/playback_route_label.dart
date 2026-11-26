import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/playback_automation.dart';
import 'package:mornye/widgets/app_icon.dart';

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
  });

  final Color color;

  /// The text style, drawn in [color].
  final TextStyle? style;
  final double glyphSize;
  final Widget? idle;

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
        if (name == null) return idle ?? const SizedBox.shrink();
        return Row(
          key: const ValueKey('playback-route'),
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              // The audio output button's own glyphs, which sits above.
              casting
                  ? Icons.cast_connected
                  : defaultTargetPlatform == TargetPlatform.iOS
                  ? Icons.airplay
                  : Icons.speaker_group_outlined,
              size: glyphSize,
              color: color,
            ),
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
      },
    );
  }
}
