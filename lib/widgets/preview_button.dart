import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/preview_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';

/// How the preview of a song stands and what a press does. With [ofPlayer]
/// it is the song itself, which the player is on.
typedef SongPreview = ({
  PreviewStatus status,
  bool ofPlayer,
  VoidCallback press,
});

class PreviewButton extends ConsumerWidget {
  final Track track;
  final double size;

  /// A 32dp pointer target for desktop table rows.
  final bool dense;

  /// On a cover, where a bare outline gets lost in the artwork: Material
  /// shows its filled icon button, in every state.
  final bool overArtwork;

  /// Called when a press starts this song's preview, not when it stops it.
  final VoidCallback? onPreview;

  /// Draws the button in the caller's own shape, in place of the glyphs here.
  final Widget Function(
    BuildContext context,
    PreviewStatus status,
    VoidCallback onPressed,
  )?
  builder;

  const PreviewButton({
    super.key,
    required this.track,
    this.size = 24,
    this.dense = false,
    this.overArtwork = false,
    this.onPreview,
    this.builder,
  });

  BoxConstraints get _constraints => dense
      ? const BoxConstraints(minWidth: 32, minHeight: 32)
      : const BoxConstraints(minWidth: 48, minHeight: 48);

  ButtonStyle? get _style => dense
      ? IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap)
      : null;

  static Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    Track track,
    VoidCallback? onPreview,
  ) async {
    if (!ref.read(previewPlayerProvider).isActiveUrl(track.previewUrl)) {
      onPreview?.call();
    }
    try {
      await ref
          .read(previewPlayerProvider.notifier)
          .toggle(
            track.previewUrl,
            refresh: () => ref.read(previewLinkRefreshProvider)(track),
          );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.previewUnavailable)));
    }
  }

  /// Loosely matches the built-in player's current item to this track so the
  /// per-track button stays in sync with the mini player instead of showing a
  /// conflicting preview state.
  static bool plays(MediaItem? item, Track track) {
    if (item == null) return false;
    String norm(String? s) => (s ?? '').toLowerCase().trim();
    return norm(item.title) == norm(track.name) &&
        norm(item.artist) == norm(track.artistName);
  }

  /// Follows the preview of [track] for a widget that is its own button;
  /// null when there is nothing to hear.
  static SongPreview? follow(
    BuildContext context,
    WidgetRef ref,
    Track track, {
    VoidCallback? onPreview,
  }) {
    // When the built-in player is currently on this track, mirror and control
    // it (consistent with the mini player) rather than the preview snippet.
    final isCurrentMainTrack = ref.watch(
      currentMediaItemProvider.select((item) => plays(item.value, track)),
    );
    if (isCurrentMainTrack) {
      final isPlaying = ref.watch(playbackPlayingProvider);
      return (
        status: isPlaying ? PreviewStatus.playing : PreviewStatus.paused,
        ofPlayer: true,
        press: () =>
            ref.read(musicPlayerControllerProvider).togglePlayPause(isPlaying),
      );
    }

    // A preview would need the output that exclusive mode holds.
    final exclusive =
        isDesktopPlatform &&
        ref.watch(settingsProvider.select((s) => s.exclusiveOutput));
    if (!track.hasPreview || exclusive) return null;
    // A link that did not play is not offered a second time.
    final unavailable = ref.watch(
      previewUnavailableLinksProvider.select(
        (links) => links.contains(track.previewUrl?.trim()),
      ),
    );
    if (unavailable) return null;

    final status = ref.watch(
      previewPlayerProvider.select(
        (state) => state.isActiveUrl(track.previewUrl)
            ? state.status
            : PreviewStatus.idle,
      ),
    );
    return (
      status: status,
      ofPlayer: false,
      press: () => _toggle(context, ref, track, onPreview),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final filled = overArtwork && !context.isMornye;
    final preview = follow(context, ref, track, onPreview: onPreview);
    if (preview == null) return const SizedBox.shrink();
    final (:status, :ofPlayer, :press) = preview;

    if (builder case final builder?) return builder(context, status, press);

    if (ofPlayer) {
      final isPlaying = status == PreviewStatus.playing;
      if (filled) {
        return AppIconButton.filled(
          // Its own key: a song taking over from its preview is no swap.
          icon: GlyphSwap(
            key: const ValueKey('main-track'),
            value: isPlaying,
            child: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
          ),
          tooltip: isPlaying
              ? context.l10n.previewStop
              : context.l10n.previewPlay,
          onPressed: press,
        );
      }
      return AppIconButton(
        iconSize: size,
        padding: EdgeInsets.zero,
        constraints: _constraints,
        style: _style,
        icon: GlyphSwap(
          key: const ValueKey('main-track'),
          value: isPlaying,
          child: Icon(
            isPlaying
                ? Icons.pause_circle_filled_rounded
                : Icons.play_circle_fill_rounded,
            color: colorScheme.primary,
          ),
        ),
        tooltip: isPlaying
            ? context.l10n.previewStop
            : context.l10n.previewPlay,
        onPressed: press,
      );
    }

    if (filled) {
      return AppIconButton.filled(
        icon: GlyphSwap(
          value: status,
          child: switch (status) {
            PreviewStatus.loading => AppLoadingIndicator(
              size: 20,
              strokeWidth: 2,
              color: colorScheme.onPrimary,
            ),
            PreviewStatus.playing => Icon(context.adaptiveIcon(Icons.pause)),
            PreviewStatus.paused ||
            PreviewStatus.idle => Icon(context.adaptiveIcon(Icons.play_arrow)),
          },
        ),
        tooltip: switch (status) {
          PreviewStatus.loading ||
          PreviewStatus.playing => context.l10n.previewStop,
          PreviewStatus.paused ||
          PreviewStatus.idle => context.l10n.previewPlay,
        },
        onPressed: press,
      );
    }

    final Widget icon;
    final String tooltip;
    switch (status) {
      case PreviewStatus.loading:
        icon = AppLoadingIndicator(
          size: size * 0.7,
          strokeWidth: 2,
          color: colorScheme.primary,
        );
        tooltip = context.l10n.previewStop;
        break;
      case PreviewStatus.playing:
        icon = Icon(
          context.adaptiveIcon(Icons.pause_circle_filled_rounded),
          color: colorScheme.primary,
        );
        tooltip = context.l10n.previewStop;
        break;
      case PreviewStatus.paused:
        icon = Icon(
          context.adaptiveIcon(Icons.play_circle_fill_rounded),
          color: colorScheme.primary,
        );
        tooltip = context.l10n.previewPlay;
        break;
      case PreviewStatus.idle:
        icon = Icon(
          context.adaptiveIcon(Icons.play_circle_outline_rounded),
          color: colorScheme.onSurfaceVariant,
        );
        tooltip = context.l10n.previewPlay;
        break;
    }

    return AppIconButton(
      iconSize: size,
      padding: EdgeInsets.zero,
      constraints: _constraints,
      style: _style,
      // Play, the spinner and pause trade places on a spring.
      icon: GlyphSwap(value: status, child: icon),
      tooltip: tooltip,
      onPressed: press,
    );
  }
}
