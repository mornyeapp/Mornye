import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';

/// Where the song is, between its two times, in a sheet that listens along:
/// the lyrics editor and the check of found lyrics.
class SheetPlaybackTime extends ConsumerWidget {
  const SheetPlaybackTime({
    super.key,
    required this.songId,
    required this.duration,
    required this.active,
    required this.playing,
    required this.onSeek,
  });

  final String songId;
  final Duration duration;

  /// Whether the sheet's song is the one in the player.
  final bool active;
  final bool playing;
  final Future<void> Function(Duration position) onSeek;

  /// The small gray figures beside the slider.
  static TextStyle? timeStyle(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = context.isMornye && isDesktopPlatform;
    return (desktop ? theme.textTheme.bodyMedium : theme.textTheme.labelMedium)
        ?.copyWith(
          fontSize: desktop ? 11 : null,
          color: theme.colorScheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = active
        ? ref.watch(playbackPositionProvider)
        : Duration.zero;
    final style = timeStyle(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        children: [
          Text(formatClock(position.inSeconds), style: style),
          Expanded(
            child: _seekInk(
              context,
              PlaybackSeekSlider(
                key: ValueKey(songId),
                position: position,
                duration: active ? duration : Duration.zero,
                onSeek: onSeek,
                playing: playing,
              ),
            ),
          ),
          Text(formatClock(duration.inSeconds), style: style),
        ],
      ),
    );
  }

  /// Mornye's seek bar is white for the player: here it takes the sheet's ink.
  Widget _seekInk(BuildContext context, Widget slider) {
    if (!context.isMornye) return slider;
    final ink = Theme.of(context).colorScheme.onSurface;
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: ink,
        inactiveTrackColor: ink.withValues(alpha: 0.12),
      ),
      child: slider,
    );
  }
}
