import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kPrimaryMouseButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/playback_deck.dart' show playbackOutputVolume;
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/lyrics_timeline.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/utils/text_direction.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/cast_device_picker.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_cast_button.dart';
import 'package:mornye/widgets/desktop/desktop_downloads_button.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart'
    show DesktopPlayerMenuExtra, showDesktopPlayerMoreMenu;
import 'package:mornye/widgets/desktop/desktop_link_devices_button.dart';
import 'package:mornye/widgets/desktop/desktop_link_devices_sheet.dart'
    show showDesktopLinkDevicesSheet;
import 'package:mornye/widgets/desktop/desktop_row_ink.dart';
import 'package:mornye/widgets/desktop/track_table.dart'
    show LibraryExplicitBadge;
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/desktop/desktop_volume_scroll.dart';
import 'package:mornye/widgets/connected_icon_buttons.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/link/link_devices_sheet.dart';
import 'package:mornye/widgets/lossless_mark.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart' show mornyeMenuAnchor;
import 'package:mornye/widgets/mornye_playback_button.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/mornye_player_favorite_button.dart'
    show togglePlayerItemLoved, watchPlayerItemLoved;
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';

part 'desktop_mini_player.dart';

/// An explicit dismiss hides the idle bar. Any active track shows it again.
final desktopPlayerDismissed = ValueNotifier<bool>(false);

/// The desktop player. It replaces the mobile mini player: no
/// swipe gestures, with transport, seek, volume, lyrics, Up Next and
/// downloads in reach. Paused local playback offers a dismiss button.
/// Clicking the artwork or title shows Now
/// Playing in the content pane; lyrics and Up Next toggle the trailing
/// inspector.
///
/// Material docks an 80dp bar along the bottom of the window, on the
/// `surfaceContainer` fill of the current artwork's scheme
/// ([PlayerArtworkTheme]). Mornye draws a glass capsule that the shell
/// floats over the bottom of the content pane: shuffle and transport, a
/// center display with the track and its progress, then lyrics, Up Next,
/// downloads and volume.
class DesktopPlayerBar extends ConsumerWidget {
  const DesktopPlayerBar({super.key});

  static const double materialHeight = 80;

  /// Height of the Mornye capsule.
  static const double mornyeHeight = 54;

  /// Space between the Mornye capsule and the bottom of the window.
  static const double floatingMargin = 19;

  /// Bottom padding the content pane gives its pages, so their last rows
  /// scroll clear of the floating capsule with a margin above it.
  static const double floatingInset = mornyeHeight + floatingMargin + 12;

  /// Width of the Mornye capsule in a content pane [paneWidth] wide: a fixed
  /// 700, as the reference app's edge to edge, never closer than 12 to the
  /// pane's sides.
  static double floatingWidth(double paneWidth) =>
      math.min(700.0, math.max(0.0, paneWidth - 24));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(playerUiEnabledProvider)) return const SizedBox.shrink();
    final mediaItem = ref.watch(currentMediaItemProvider).value;
    return context.isMornye
        ? _OpaqueLabels(child: _MornyePlayerBar(mediaItem: mediaItem))
        // The bar takes the track's artwork scheme; the downloads popover
        // it hosts keeps the app scheme. Only the fill fades: moving the
        // whole scheme rebuilt the bar on every frame of a song change.
        : PlayerArtworkTheme(
            artUri: mediaItem?.artUri?.toString(),
            fadesSurfaceOnly: true,
            background: _barFill,
            child: _MaterialPlayerBar(
              mediaItem: mediaItem,
              appTheme: Theme.of(context),
            ),
          );
  }
}

/// Fully white labels on the glass capsule, where the page's are 85%: the
/// reference app's capsule text and glyphs measure 255.
class _OpaqueLabels extends StatelessWidget {
  const _OpaqueLabels({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = theme.colorScheme.onSurface;
    if (label.a == 1) return child;
    final opaque = label.withValues(alpha: 1);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(onSurface: opaque),
        textTheme: theme.textTheme.apply(
          bodyColor: opaque,
          displayColor: opaque,
        ),
      ),
      child: child,
    );
  }
}

/// The fill of the bar and of the mini player, which fades on a song change
/// while the scheme swaps.
Color _barFill(ColorScheme scheme) => scheme.surfaceContainer;

/// Shows Now Playing in the content pane, or returns to the content when it
/// is already showing.
void _toggleNowPlaying() =>
    desktopNowPlayingOpen.value = !desktopNowPlayingOpen.value;

class _MaterialPlayerBar extends StatelessWidget {
  const _MaterialPlayerBar({required this.mediaItem, required this.appTheme});

  // Lyrics, queue, mini player, Link, downloads and dismiss each keep their
  // 48dp target. Reserve both sides equally so transport stays centered.
  static const double _sideControlsMinWidth = 6 * 48;

  /// The transport over a seek line that still reads between its times.
  static const double _centerMinWidth = 240;

  final MediaItem? mediaItem;

  /// The theme outside the bar's artwork scope.
  final ThemeData appTheme;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final loaded = mediaItem != null;
    // Made outside the LayoutBuilder, so a resize frame only lays them out.
    final summary = _TrackSummary(mediaItem: mediaItem);
    Widget center({required bool modes}) => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _MaterialTransportRow(enabled: loaded, modes: modes),
        SizedBox(height: 24, child: _SeekRow(mediaItem: mediaItem)),
      ],
    );
    final withModes = center(modes: true);
    final transportAlone = center(modes: false);
    final trailing = _TrailingControls(enabled: loaded, appTheme: appTheme);
    final trailingWithModes = _TrailingControls(
      enabled: loaded,
      appTheme: appTheme,
      foldModes: true,
    );
    return PlayerArtworkSurface(
      surface: colorScheme.surfaceContainer,
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: DesktopPlayerBar.materialHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // The centre keeps its minimum; the sides share the rest
                  // equally, so the transport stays centred.
                  final room = math.max(0.0, constraints.maxWidth - 32);
                  final sideWidth = math.max(
                    0.0,
                    math.min(
                      math.max(_sideControlsMinWidth, room * 0.3),
                      (room - _centerMinWidth) / 2,
                    ),
                  );
                  // Shuffle and repeat move to the trailing More menu when
                  // the centre has no room for them.
                  final modes =
                      room - 2 * sideWidth >= _MaterialTransportRow.fullWidth;
                  return Row(
                    children: [
                      SizedBox(
                        width: sideWidth,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: summary,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: modes ? withModes : transportAlone),
                      const SizedBox(width: 16),
                      SizedBox(
                        width: sideWidth,
                        child: modes ? trailing : trailingWithModes,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shuffle and repeat as M3E toggle buttons around the transport, which
/// fill and turn square while on. A narrow center keeps the transport alone.
class _MaterialTransportRow extends StatelessWidget {
  const _MaterialTransportRow({required this.enabled, required this.modes});

  static const double _transportWidth = 192;
  static const double _modeSize = 40;
  static const double _gap = 8;

  /// The row with shuffle and repeat beside the transport.
  static const double fullWidth = _transportWidth + 2 * (_modeSize + _gap);

  final bool enabled;

  /// Whether shuffle and repeat sit beside the transport; the bar's More
  /// menu holds them otherwise.
  final bool modes;

  @override
  Widget build(BuildContext context) {
    final transport = _Transport(enabled: enabled);
    if (!modes) return transport;
    final colorScheme = Theme.of(context).colorScheme;
    Widget mode(PlayerPlaybackMode mode) => PlayerPlaybackModeButton(
      key: ValueKey('desktop-player-${mode.name}'),
      mode: mode,
      colorScheme: colorScheme,
      secondary: true,
      size: _modeSize,
      iconSize: 20,
      enabled: enabled,
    );
    final shuffle = _KindStepButton(
      next: false,
      enabled: enabled,
      size: _modeSize,
      song: mode(PlayerPlaybackMode.shuffle),
    );
    final repeat = _KindStepButton(
      next: true,
      enabled: enabled,
      size: _modeSize,
      song: mode(PlayerPlaybackMode.repeat),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          shuffle,
          const SizedBox(width: _gap),
          transport,
          const SizedBox(width: _gap),
          repeat,
        ],
      ),
    );
  }
}

/// The Mornye capsule: shuffle, transport and repeat, the center display,
/// then downloads, lyrics, Up Next and a volume button whose slider opens in
/// a popover. Its buttons take macOS
/// toolbar sizes rather than touch sizes.
class _MornyePlayerBar extends StatelessWidget {
  const _MornyePlayerBar({required this.mediaItem});

  final MediaItem? mediaItem;

  @override
  Widget build(BuildContext context) {
    final loaded = mediaItem != null;
    return SizedBox(
      height: DesktopPlayerBar.mornyeHeight,
      child: MornyeGlassPanel(
        radius: DesktopPlayerBar.mornyeHeight / 2,
        highlightBorder: true,
        highlightIntensity: 0.5,
        child: IconButtonTheme(
          data: IconButtonThemeData(
            // Trailing buttons sit 37pt apart, as in the reference app.
            style: IconButton.styleFrom(
              minimumSize: const Size(37, 32),
              fixedSize: const Size(37, 32),
              padding: EdgeInsets.zero,
              iconSize: 19,
              visualDensity: VisualDensity.compact,
            ),
          ),
          child: Padding(
            // Shuffle starts 17 pt from the capsule's edge.
            padding: const EdgeInsetsDirectional.fromSTEB(11, 4, 8, 4),
            child: Row(
              children: [
                _KindStepButton(
                  next: false,
                  enabled: loaded,
                  song: _MornyeModeButton(
                    mode: _MornyeMode.shuffle,
                    enabled: loaded,
                  ),
                ),
                _Transport(enabled: loaded),
                _KindStepButton(
                  next: true,
                  enabled: loaded,
                  song: _MornyeModeButton(
                    mode: _MornyeMode.repeat,
                    enabled: loaded,
                  ),
                ),
                // The artwork starts 17.5 pt after repeat.
                const SizedBox(width: 11),
                Expanded(child: _MornyeLcd(mediaItem: mediaItem)),
                const SizedBox(width: 8),
                _TrailingControls(enabled: loaded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _MornyeMode { shuffle, repeat }

/// Shuffle or repeat in the capsule: small secondary glyphs, accent while
/// on, and dimmed while nothing is loaded.
class _MornyeModeButton extends ConsumerWidget {
  const _MornyeModeButton({required this.mode, required this.enabled});

  final _MornyeMode mode;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(musicPlayerControllerProvider);
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    late final bool selected;
    late final IconData icon;
    late final String tooltip;
    late final VoidCallback onPressed;
    switch (mode) {
      case _MornyeMode.shuffle:
        selected = ref.watch(
          playbackStateProvider.select(
            (state) => state.value?.shuffleMode == AudioServiceShuffleMode.all,
          ),
        );
        icon = CupertinoIcons.shuffle;
        tooltip = selected
            ? l10n.nowPlayingShuffleOn
            : l10n.nowPlayingPlayInOrder;
        onPressed = () => controller.setShuffle(!selected);
      case _MornyeMode.repeat:
        final repeatMode = ref.watch(
          playbackStateProvider.select(
            (state) => state.value?.repeatMode ?? AudioServiceRepeatMode.none,
          ),
        );
        selected = repeatMode != AudioServiceRepeatMode.none;
        icon = repeatMode == AudioServiceRepeatMode.one
            ? CupertinoIcons.repeat_1
            : CupertinoIcons.repeat;
        tooltip = switch (repeatMode) {
          AudioServiceRepeatMode.one => l10n.nowPlayingRepeatOne,
          AudioServiceRepeatMode.none => l10n.nowPlayingRepeatOff,
          _ => l10n.nowPlayingRepeatAll,
        };
        onPressed = () => controller.setRepeatMode(switch (repeatMode) {
          AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
          AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
          _ => AudioServiceRepeatMode.none,
        });
    }
    // Narrow 24pt targets, as the reference app's: an accent disc of 24pt
    // marks the active mode, and a press darkens a 30pt one.
    return MergeSemantics(
      child: Semantics(
        toggled: selected,
        child: IconButtonTheme(
          data: IconButtonThemeData(
            style: IconButton.styleFrom(
              fixedSize: const Size(24, 32),
              minimumSize: const Size(24, 32),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (selected)
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.primary.withValues(alpha: 0.1),
                  ),
                  child: const SizedBox.square(dimension: 24),
                ),
              MornyePlaybackButton(
                key: ValueKey('desktop-player-${mode.name}'),
                icon: icon,
                tooltip: tooltip,
                color: selected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
                iconSize: 12.5,
                padding: EdgeInsets.zero,
                pointerPress: true,
                pressDiameter: 30,
                onPressed: enabled ? onPressed : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Artwork, title and artist for the Material bar. The whole group opens
/// Now Playing, like tapping the mobile mini player.
class _TrackSummary extends StatelessWidget {
  const _TrackSummary({required this.mediaItem});

  final MediaItem? mediaItem;

  @override
  Widget build(BuildContext context) {
    final item = mediaItem;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Artwork(mediaItem: item, size: 56, radius: 12),
        const SizedBox(width: 12),
        Flexible(
          child: item == null
              ? Text(
                  context.l10n.desktopPlayerIdle,
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : _TitleAndArtist(mediaItem: item),
        ),
        const SizedBox(width: 8),
      ],
    );
    if (item == null) return content;
    final press = desktopRowInk(context);
    return PhonePressable(
      pressedGive: ExpressivePressable.defaultPressedGive,
      builder: (context, onPress) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _toggleNowPlaying,
        onHighlightChanged: onPress,
        splashFactory: press.splashFactory,
        highlightColor: press.highlightColor,
        child: Padding(padding: const EdgeInsets.all(4), child: content),
      ),
    );
  }
}

class _TitleAndArtist extends StatelessWidget {
  const _TitleAndArtist({required this.mediaItem});

  final MediaItem mediaItem;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    return PlayerTrackCrossfade(
      trackKey: mediaItem.id,
      alignment: AlignmentDirectional.topStart,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExplicitTrackTitle(
            title: mediaItem.title,
            explicit: parseExplicitFlag(mediaItem.extras?['explicit']) == true,
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Consumer(
            builder: (context, ref, _) => Text(
              playerSubtitle(context, ref, mediaItem),
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // While the desktop follows a phone, the bar shows and drives it.
          LinkPlayingOnText(
            color: colorScheme.primary,
            style: textTheme.labelSmall,
            glyphSize: 14,
          ),
        ],
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.mediaItem,
    required this.size,
    required this.radius,
  });

  final MediaItem? mediaItem;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    // Now Playing opens in the content pane rather than as a route, so the
    // artwork has no route transition to fly in.
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: PlayerArtwork(
          artUri: mediaItem?.artUri?.toString(),
          colorScheme: Theme.of(context).colorScheme,
          cacheWidth: (size * 2).round(),
          iconSize: size * 0.4,
          crossfade: playerTrackChangeMotion(context),
        ),
      ),
    );
  }
}

/// Previous, play/pause and next. Material keeps the mini player's filled
/// play button, round while paused and square while playing.
class _Transport extends ConsumerWidget {
  const _Transport({required this.enabled});

  final bool enabled;

  // Media controls keep their order in right-to-left layouts.
  @override
  Widget build(BuildContext context, WidgetRef ref) => Directionality(
    textDirection: TextDirection.ltr,
    child: _buildControls(context, ref),
  );

  Widget _buildControls(BuildContext context, WidgetRef ref) {
    final controller = ref.read(musicPlayerControllerProvider);
    final isPlaying = ref.watch(playbackPlayingProvider);
    final isLoading = ref.watch(playbackLoadingProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    // Talk skips by seconds on both sides of play; previous and next move
    // to the slots around the transport.
    final kind = ref.watch(playerMediaKindProvider);
    final skip = kind.isSpoken ? watchSkipSeconds(ref) : null;
    final playTooltip = desktopTooltip(
      context,
      isPlaying ? l10n.actionPause : l10n.tooltipPlay,
      DesktopCommand.playPause,
    );
    final previousTooltip = skip != null
        ? l10n.playerSkipBack(skip.back)
        : desktopTooltip(
            context,
            playerPreviousTooltip(l10n, kind),
            DesktopCommand.previous,
          );
    final nextTooltip = skip != null
        ? l10n.playerSkipForward(skip.forward)
        : desktopTooltip(
            context,
            playerNextTooltip(l10n, kind),
            DesktopCommand.next,
          );
    final onPlayPause = enabled && !isLoading
        ? () => controller.togglePlayPause(isPlaying)
        : null;
    final VoidCallback? onPrevious = !enabled
        ? null
        : skip != null
        ? controller.skipBack
        : controller.previous;
    final VoidCallback? onNext = !enabled
        ? null
        : skip != null
        ? controller.skipForward
        : controller.next;

    if (context.isMornye) {
      // The transport sizes its own buttons, not the capsule's 37pt ones.
      return IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MornyePlaybackButton(
              icon: skip != null
                  ? SkipSecondsIcon.cupertinoGlyph(skip.back, forward: false)
                  : CupertinoIcons.backward_fill,
              tooltip: previousTooltip,
              color: colorScheme.onSurface,
              // Glyphs and spacing of the reference app's capsule: 30pt skip
              // and 36pt play targets.
              iconSize: 20.5,
              padding: const EdgeInsets.symmetric(
                horizontal: 4.75,
                vertical: 5.75,
              ),
              pointerPress: true,
              pressDiameter: 31,
              onPressed: onPrevious,
            ),
            MornyePlaybackButton(
              icon: isPlaying
                  ? CupertinoIcons.pause_fill
                  : CupertinoIcons.play_fill,
              tooltip: playTooltip,
              color: colorScheme.onSurface,
              iconSize: 25.5,
              padding: const EdgeInsets.symmetric(
                horizontal: 5.25,
                vertical: 3.25,
              ),
              loading: isLoading,
              pointerPress: true,
              // Press discs: 40 pt behind play, 31 behind the skips.
              pressDiameter: 40,
              // The reference's play triangle sits 1.25pt right of the
              // button's center, its pause bars on it.
              offsetGlyph: CupertinoIcons.play_fill,
              glyphOffset: const Offset(1.25, 0),
              onPressed: onPlayPause,
            ),
            MornyePlaybackButton(
              icon: skip != null
                  ? SkipSecondsIcon.cupertinoGlyph(skip.forward, forward: true)
                  : CupertinoIcons.forward_fill,
              tooltip: nextTooltip,
              color: colorScheme.onSurface,
              iconSize: 20.5,
              padding: const EdgeInsets.symmetric(
                horizontal: 4.75,
                vertical: 5.75,
              ),
              pointerPress: true,
              pressDiameter: 31,
              // Measured: the reference's disc sits 0.75pt left of the
              // glyph's center.
              pressOffset: const Offset(-0.75, 0),
              onPressed: onNext,
            ),
          ],
        ),
      );
    }
    final previousIcon = skip == null
        ? null
        : SkipSecondsIcon(seconds: skip.back, forward: false);
    final nextIcon = skip == null
        ? null
        : SkipSecondsIcon(seconds: skip.forward, forward: true);
    if (materialExpressiveEnabled(context)) {
      return SizedBox(
        width: 192,
        child: ExpressivePlaybackTransport(
          colorScheme: colorScheme,
          playing: isPlaying,
          loading: isLoading,
          dense: true,
          playTooltip: playTooltip,
          previousTooltip: previousTooltip,
          nextTooltip: nextTooltip,
          onPlayPause: onPlayPause,
          onPrevious: onPrevious,
          onNext: onNext,
          previousIcon: previousIcon,
          nextIcon: nextIcon,
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIconButton(
          tooltip: previousTooltip,
          icon: previousIcon ?? const AppIcon(Icons.skip_previous),
          onPressed: onPrevious,
        ),
        const SizedBox(width: 8),
        AppIconButton.filled(
          tooltip: playTooltip,
          isSelected: isPlaying,
          style: IconButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
          ),
          icon: isLoading
              ? AppLoadingIndicator(size: 20, color: colorScheme.onPrimary)
              : const AppIcon(Icons.play_arrow),
          selectedIcon: isLoading
              ? AppLoadingIndicator(size: 20, color: colorScheme.onPrimary)
              : const AppIcon(Icons.pause),
          onPressed: onPlayPause,
        ),
        const SizedBox(width: 8),
        AppIconButton(
          tooltip: nextTooltip,
          icon: nextIcon ?? const AppIcon(Icons.skip_next),
          onPressed: onNext,
        ),
      ],
    );
  }
}

/// Where a song has shuffle or repeat beside the transport: previous or
/// next for an episode or book file, which move by chapter where it has
/// chapters, and nothing for a station.
class _KindStepButton extends ConsumerWidget {
  const _KindStepButton({
    required this.next,
    required this.enabled,
    required this.song,
    this.size,
  });

  final bool next;
  final bool enabled;

  /// What a song shows here.
  final Widget song;

  /// The Material slot's size.
  final double? size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(playerMediaKindProvider);
    if (kind.isSong) return song;
    if (kind.isLive) return const SizedBox.shrink();
    final controller = ref.read(musicPlayerControllerProvider);
    final l10n = context.l10n;
    final chapters = ref.watch(playerChaptersProvider).isNotEmpty;
    final mornye = context.isMornye;
    final tooltip = desktopTooltip(
      context,
      next
          ? playerNextTooltip(l10n, kind, chapters: chapters)
          : playerPreviousTooltip(l10n, kind, chapters: chapters),
      next ? DesktopCommand.next : DesktopCommand.previous,
    );
    final button = AppIconButton(
      key: ValueKey(
        next ? 'desktop-player-step-next' : 'desktop-player-step-previous',
      ),
      tooltip: tooltip,
      iconSize: mornye ? 15 : 20,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      icon: AppIcon(
        mornye
            ? (next
                  ? CupertinoIcons.forward_end_fill
                  : CupertinoIcons.backward_end_fill)
            : (next ? Icons.skip_next : Icons.skip_previous),
      ),
      onPressed: enabled
          ? (next ? controller.next : controller.previous)
          : null,
    );
    return size == null
        ? button
        : SizedBox.square(
            dimension: size,
            child: Center(child: button),
          );
  }
}

/// Elapsed time, seek track and duration. Watches the playback position on
/// its own so the rest of the bar does not rebuild every tick.
class _SeekRow extends ConsumerWidget {
  const _SeekRow({required this.mediaItem, this.dense = false});

  final MediaItem? mediaItem;

  /// The Mornye LCD's thin bar with a small thumb.
  final bool dense;

  // Time runs left to right in right-to-left layouts too.
  @override
  Widget build(BuildContext context, WidgetRef ref) => RepaintBoundary(
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: _buildRow(context, ref),
    ),
  );

  Widget _buildRow(BuildContext context, WidgetRef ref) {
    final item = mediaItem;
    final colorScheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final kind = mediaKindOf(item);
    // A station has no length to seek in.
    // The LCD keeps its on-air line alone.
    if (kind.isLive) {
      if (dense) return const SizedBox.shrink();
      return Center(child: PlayerLiveMark(color: colorScheme.onSurfaceVariant));
    }
    final clock = kind.isSpoken ? formatPlayerClock : formatClock;
    final duration = item?.duration ?? Duration.zero;
    final visible = TickerMode.valuesOf(context).enabled;
    final position = item == null
        ? Duration.zero
        : (visible
              ? ref.watch(playbackPositionProvider)
              : ref.read(playbackPositionProvider));
    final playing =
        (visible
            ? ref.watch(playbackPlayingProvider)
            : ref.read(playbackPlayingProvider)) &&
        !(visible
            ? ref.watch(playbackLoadingProvider)
            : ref.read(playbackLoadingProvider));
    final timeStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final elapsed = position.inSeconds.clamp(0, duration.inSeconds);
    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: dense ? 3 : 4,
        activeTrackColor: mornye
            ? colorScheme.onSurface.withValues(alpha: 0.85)
            : colorScheme.primary,
        inactiveTrackColor: mornye
            ? colorScheme.onSurface.withValues(alpha: 0.16)
            : colorScheme.secondaryContainer,
        thumbColor: dense ? colorScheme.onSurface : colorScheme.primary,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: dense ? 4 : 6),
        overlayShape: RoundSliderOverlayShape(overlayRadius: dense ? 8 : 12),
      ),
      child: PlaybackSeekSlider(
        key: ValueKey(item?.id),
        position: position,
        duration: duration,
        playing: playing,
        hairline: dense,
        onSeek: ref.read(musicPlayerControllerProvider).seek,
      ),
    );
    // The LCD has room for the bar alone; Now Playing shows the times.
    if (dense) return slider;
    return Row(
      children: [
        Text(clock(elapsed), style: timeStyle),
        const SizedBox(width: 8),
        Expanded(child: slider),
        const SizedBox(width: 8),
        Text(
          mornye
              ? '-${clock(duration.inSeconds - elapsed)}'
              : clock(duration.inSeconds),
          style: timeStyle,
        ),
      ],
    );
  }
}

/// The Mornye center display: artwork, then the title and artist aligned
/// over a thin progress bar. Clicking the artwork or text opens Now
/// Playing. With nothing loaded it shows a music glyph.
class _MornyeLcd extends StatefulWidget {
  const _MornyeLcd({required this.mediaItem});

  static const double _artworkSize = 34;

  final MediaItem? mediaItem;

  @override
  State<_MornyeLcd> createState() => _MornyeLcdState();
}

class _MornyeLcdState extends State<_MornyeLcd> {
  /// The pointer over the LCD shows the title's favorite star.
  final _hovered = ValueNotifier(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.mediaItem;
    final colorScheme = Theme.of(context).colorScheme;
    if (item == null) {
      return Semantics(
        label: context.l10n.desktopPlayerIdle,
        excludeSemantics: true,
        child: Center(
          child: AppIcon(
            CupertinoIcons.music_note,
            size: 22,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    // Made outside the LayoutBuilder, so a resize frame only lays them out.
    final lines = _MornyeLcdLines(mediaItem: item, hovered: _hovered);
    // Artwork and left-aligned lines centered on the capsule, as the
    // reference app's, with a hairline progress track under them from the
    // artwork's edge.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: MouseRegion(
            // The arrow, as over the reference's LCD and Mac buttons.
            cursor: SystemMouseCursors.basic,
            onEnter: (_) => _hovered.value = true,
            onExit: (_) => _hovered.value = false,
            // Only the cover opens Now Playing; a click on the lines does
            // nothing in the reference.
            child: Row(
              children: [
                _MornyeLcdArtwork(
                  child: _Artwork(
                    mediaItem: item,
                    size: _MornyeLcd._artworkSize,
                    radius: 5,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  // Larger text sizes shrink the lines to the capsule
                  // rather than clip them.
                  child: LayoutBuilder(
                    builder: (context, constraints) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: SizedBox(
                        width: constraints.maxWidth,
                        child: lines,
                      ),
                    ),
                  ),
                ),
                _MornyeLcdTrailing(mediaItem: item),
              ],
            ),
          ),
        ),
        // The hairline's center sits 21.5 pt under the capsule's.
        Positioned(
          left: 0,
          right: 0,
          bottom: -1.5,
          height: 6,
          child: OverflowBox(
            maxHeight: 10,
            child: _SeekRow(mediaItem: item, dense: true),
          ),
        ),
      ],
    );
  }
}

/// The LCD's end, as measured on the reference app: the lossless mark (ink
/// 21.5 by 11.5pt, white at 26%) while the song is lossless, then More,
/// whose dots end 10pt before the progress track. More holds the song's
/// actions and the bar's own: downloads, the mini player and, while paused,
/// dismiss.
class _MornyeLcdTrailing extends ConsumerStatefulWidget {
  const _MornyeLcdTrailing({required this.mediaItem});

  final MediaItem mediaItem;

  @override
  ConsumerState<_MornyeLcdTrailing> createState() => _MornyeLcdTrailingState();
}

class _MornyeLcdTrailingState extends ConsumerState<_MornyeLcdTrailing> {
  final _metadata = PlayerMetadataController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_MornyeLcdTrailing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaItem.id != widget.mediaItem.id) _load();
  }

  @override
  void dispose() {
    _metadata.dispose();
    super.dispose();
  }

  // A station or talk has no file quality to read.
  void _load() {
    final item = widget.mediaItem;
    unawaited(
      _metadata.load(
        mediaKindOf(item).isSong ? item : null,
        inspectUnresolvedContentUri: true,
      ),
    );
  }

  void _openMore(BuildContext button, {required bool canDismiss}) {
    final l10n = context.l10n;
    final box = mornyeMenuAnchor(button);
    final cast = CastOutput.instance;
    unawaited(
      showDesktopPlayerMoreMenu(
        button,
        ref,
        // Measured: the reference app's menu ends 40pt above the button's
        // center, 13pt clear of the capsule.
        anchor: box == null
            ? null
            : Rect.fromLTWH(box.left, box.center.dy - 40, box.width, 0),
        mediaItem: widget.mediaItem,
        metadata: _metadata,
        colorScheme: Theme.of(context).colorScheme,
        extras: [
          // The capsule has no Cast button; the bar's own actions hold it.
          DesktopPlayerMenuExtra(
            cast.connected
                ? cast.deviceName ?? l10n.audioOutputCast
                : l10n.audioOutputCast,
            () => showCastDevicePicker(context, output: cast),
          ),
          DesktopPlayerMenuExtra(l10n.libraryDownloads, showDesktopDownloads),
          if (desktopMiniPlayerSupported)
            DesktopPlayerMenuExtra(
              l10n.desktopMenuMiniPlayer,
              toggleDesktopMiniPlayer,
            ),
          if (canDismiss)
            DesktopPlayerMenuExtra(
              l10n.actionDismiss,
              () => unawaited(_dismissDesktopPlayer(ref)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canDismiss = _canDismissDesktopPlayer(ref);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListenableBuilder(
          listenable: _metadata,
          builder: (context, _) {
            final word = _metadata.simpleQualityLabel;
            if (word != simpleQualityLossless && word != simpleQualityHiRes) {
              return const SizedBox.shrink();
            }
            final label = playerQualityBadgeLabel(word)!;
            return Tooltip(
              message: label,
              excludeFromSemantics: true,
              child: Semantics(
                label: label,
                child: Padding(
                  // The top inset sets its ink 0.5pt lower, on the
                  // reference's rows.
                  padding: const EdgeInsetsDirectional.only(top: 1, end: 7.5),
                  child: LosslessMark(
                    key: const ValueKey('desktop-player-lossless'),
                    size: 13,
                    color: colorScheme.onSurface.withValues(alpha: 0.26),
                  ),
                ),
              ),
            );
          },
        ),
        // Unlike a toolbar's pull-down, the capsule's menu opens on release.
        Builder(
          builder: (button) => _CapsuleButton(
            key: const ValueKey('desktop-player-more'),
            icon: CupertinoIcons.ellipsis,
            label: MaterialLocalizations.of(context).moreButtonTooltip,
            color: colorScheme.onSurface,
            onPressed: () => _openMore(button, canDismiss: canDismiss),
          ),
        ),
      ],
    );
  }
}

/// The LCD's artwork, which grows by a tenth under the pointer and shows
/// that a click opens Now Playing.
class _MornyeLcdArtwork extends StatefulWidget {
  const _MornyeLcdArtwork({required this.child});

  final Widget child;

  @override
  State<_MornyeLcdArtwork> createState() => _MornyeLcdArtworkState();
}

class _MornyeLcdArtworkState extends State<_MornyeLcdArtwork> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // A hover: the fast spring for the lift. Measured on the reference, the
    // overlay comes in over 300ms and leaves over 250.
    final lift = MornyeMotion.fast;
    final fade = reduceMotion
        ? const AppMotionSpec(Duration.zero, Curves.linear)
        : _hovered
        ? AppMotionSpec(
            MotionPace.duration(const Duration(milliseconds: 300)),
            Curves.easeOutCubic,
          )
        : AppMotionSpec(
            MotionPace.duration(const Duration(milliseconds: 250)),
            Curves.easeOut,
          );
    final cover = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered && !reduceMotion ? 1.1 : 1,
        duration: reduceMotion ? Duration.zero : lift.duration,
        curve: lift.curve,
        child: Stack(
          alignment: Alignment.center,
          children: [
            widget.child,
            Positioned.fill(
              child: AnimatedOpacity(
                key: const ValueKey('desktop-player-artwork-overlay'),
                opacity: _hovered ? 1 : 0,
                duration: fade.duration,
                curve: fade.curve,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(
                      context.tokens.radiusThumb - 4,
                    ),
                  ),
                  // Measured: the reference's arrows point up right and down
                  // left over 17pt; mirrored, as the font has no such glyph.
                  child: Transform.translate(
                    offset: const Offset(0.25, 0.5),
                    child: Transform.flip(
                      flipX: true,
                      child: const Icon(
                        CupertinoIcons.arrow_up_left_arrow_down_right,
                        size: 18.5,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    // Held, the reference's cover does not change; the release opens.
    return Semantics(
      button: true,
      label: context.l10n.nowPlayingTitle,
      child: GestureDetector(
        key: const ValueKey('desktop-player-artwork'),
        behavior: HitTestBehavior.opaque,
        onTap: _toggleNowPlaying,
        child: cover,
      ),
    );
  }
}

/// The display's title and "artist · album" line, both left-aligned.
/// A line too long for the capsule scrolls twice, then rests at its start.
class _MornyeLcdLines extends ConsumerWidget {
  const _MornyeLcdLines({required this.mediaItem, required this.hovered});

  final MediaItem mediaItem;
  final ValueListenable<bool> hovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    // A station shows what is on air; a book or episode its author or show.
    final subtitle = mediaKindOf(mediaItem).isSong
        ? [
            mediaItem.artist,
            mediaItem.album,
          ].where((part) => part != null && part.trim().isNotEmpty).join(' · ')
        : playerSubtitle(context, ref, mediaItem);
    final playing = ref.watch(playbackPlayingProvider);
    final style = textTheme.bodyMedium?.copyWith(fontSize: 13, height: 1.25);
    return PlayerTrackCrossfade(
      trackKey: mediaItem.id,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: OverflowMarquee(
                  resetKey: (mediaItem.id, mediaItem.title),
                  playing: playing,
                  maxCycles: 2,
                  child: ExplicitTrackTitle(
                    title: mediaItem.title,
                    explicit:
                        parseExplicitFlag(mediaItem.extras?['explicit']) ==
                        true,
                    style: style?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    // The library's square; its look in the capsule is
                    // unmeasured.
                    badge: const LibraryExplicitBadge(
                      content: null,
                      album: true,
                    ),
                  ),
                ),
              ),
              if (mediaKindOf(mediaItem).isSong)
                _MornyeLcdFavorite(mediaItem: mediaItem, hovered: hovered),
            ],
          ),
          // The capsule has two lines: while the desktop follows a phone,
          // the second names it instead.
          if (ref.watch(
            activeRemotePlaybackProvider.select((remote) => remote != null),
          ))
            LinkPlayingOnText(
              color: colorScheme.primary,
              style: style?.copyWith(fontWeight: FontWeight.w600),
              glyphSize: 12,
            )
          else if (subtitle.isNotEmpty)
            OverflowMarquee(
              resetKey: (mediaItem.id, subtitle),
              playing: playing,
              maxCycles: 2,
              child: Text(
                subtitle,
                // As white as the title, as the reference app's measures.
                style: style?.copyWith(color: colorScheme.onSurface),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}

/// The title's favorite star, as the reference app's LCD: a dim outline
/// that shows at once while the pointer is over the LCD. A loved song keeps
/// a filled star.
class _MornyeLcdFavorite extends ConsumerWidget {
  const _MornyeLcdFavorite({required this.mediaItem, required this.hovered});

  final MediaItem mediaItem;
  final ValueListenable<bool> hovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loved = watchPlayerItemLoved(ref, mediaItem);
    final l10n = context.l10n;
    return ValueListenableBuilder<bool>(
      valueListenable: hovered,
      builder: (context, hovered, _) {
        if (!hovered && !loved) return const SizedBox.shrink();
        return Semantics(
          button: true,
          toggled: loved,
          label: loved
              ? l10n.trackOptionRemoveFromLoved
              : l10n.trackOptionAddToLoved,
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('desktop-player-favorite'),
            behavior: HitTestBehavior.opaque,
            onTap: () => togglePlayerItemLoved(context, ref, mediaItem),
            child: Padding(
              // Measured: 10pt of ink, 4pt after the title's, its foot on
              // the baseline.
              padding: const EdgeInsetsDirectional.only(start: 3.5),
              child: Icon(
                loved ? CupertinoIcons.star_fill : CupertinoIcons.star,
                size: 11,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.25),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Lyrics and Up Next, which toggle the trailing inspector, downloads, and
/// volume. Material fills its third of the bar, with phones and downloads
/// after Up Next and then the volume slider, and paused local playback adds
/// a dismiss button. The Mornye capsule, as the reference app's, has only
/// phones, lyrics, Up Next and a volume button whose slider grows in a pill
/// over lyrics and Up Next; downloads, the mini player, dismiss and Cast are
/// in the LCD's More.
/// The phones button shows only while a phone is connected over Mornye Link.
class _TrailingControls extends ConsumerWidget {
  const _TrailingControls({
    required this.enabled,
    this.appTheme,
    this.foldModes = false,
  });

  /// Narrowest room in which the Material bar keeps its volume slider.
  static const double _materialVolumeMinWidth = 140;

  /// Space between the Material bar's button groups.
  static const double _groupGap = 8;

  /// The order in which a narrowing Material bar moves its buttons into
  /// the More menu: the rarest first, the inspector toggles last.
  static const _overflowOrder = [
    _BarExtra.cast,
    _BarExtra.link,
    _BarExtra.miniPlayer,
    _BarExtra.downloads,
    _BarExtra.dismiss,
    _BarExtra.upNext,
    _BarExtra.lyrics,
  ];

  final bool enabled;

  /// The Material bar's app theme, for the downloads button and popover.
  final ThemeData? appTheme;

  /// Whether the Material bar's More menu holds shuffle and repeat, or a
  /// show's steps, which the centre has no room for.
  final bool foldModes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!context.isMornye) {
      return _buildMaterial(
        context,
        ref,
        enabled && _canDismissDesktopPlayer(ref),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const DesktopLinkDevicesButton(),
        _MornyeVolume(
          covered: ValueListenableBuilder<DesktopInspectorPanel?>(
            valueListenable: desktopInspectorPanel,
            builder: (context, panel, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: _inspectorToggles(
                context,
                panel,
                kind: ref.watch(playerMediaKindProvider),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Material joins the controls into one connected M3E button group, then
  /// the volume slider and dismiss on its own. A narrow window drops the
  /// slider first, then Cast; narrower still, a More button at the group's
  /// end takes the buttons that no longer fit, Cast again among them. The
  /// volume shortcuts still work.
  Widget _buildMaterial(BuildContext context, WidgetRef ref, bool canDismiss) {
    final colorScheme = Theme.of(context).colorScheme;
    final appTheme = this.appTheme ?? Theme.of(context);
    final link = ref.watch(linkDevicesAvailableProvider);
    final kind = ref.watch(playerMediaKindProvider);
    final buttons = [
      if (!kind.isLive) _BarExtra.lyrics,
      _BarExtra.upNext,
      if (desktopMiniPlayerSupported) _BarExtra.miniPlayer,
      if (link) _BarExtra.link,
      _BarExtra.downloads,
      _BarExtra.cast,
    ];
    final modes = !foldModes || kind.isLive
        ? const <_BarExtra>[]
        : kind.isSong
        ? const [_BarExtra.shuffle, _BarExtra.repeat]
        : const [_BarExtra.stepPrevious, _BarExtra.stepNext];
    Widget group(
      List<_BarExtra> shown,
      List<_BarExtra> more,
    ) => ValueListenableBuilder<DesktopInspectorPanel?>(
      valueListenable: desktopInspectorPanel,
      builder: (context, panel, _) => ConnectedIconButtons(
        colorScheme: colorScheme,
        children: [
          ..._inspectorToggles(
            context,
            panel,
            kind: kind,
            lyrics: shown.contains(_BarExtra.lyrics),
            upNext: shown.contains(_BarExtra.upNext),
          ),
          if (shown.contains(_BarExtra.miniPlayer)) _miniPlayerButton(context),
          // The menus and sheets these open keep the app scheme.
          if (shown.contains(_BarExtra.link))
            Theme(data: appTheme, child: const DesktopLinkDevicesButton()),
          if (shown.contains(_BarExtra.downloads))
            Theme(data: appTheme, child: const DesktopDownloadsButton()),
          if (shown.contains(_BarExtra.cast))
            Theme(data: appTheme, child: const DesktopCastButton()),
          if (more.isNotEmpty)
            Theme(
              data: appTheme,
              child: _BarMoreButton(extras: more, enabled: enabled),
            ),
        ],
      ),
    );
    // Kept across resize frames, which only build the row around them again.
    final groups = <String, Widget>{};
    Widget? volume;
    final dismiss = canDismiss
        ? ConnectedIconButtons(
            colorScheme: colorScheme,
            children: [_dismissButton(context, ref)],
          )
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        double width(int count) => ConnectedIconButtons.widthOf(context, count);
        final shown = List.of(buttons);
        final more = List.of(modes);
        var dismissApart = canDismiss;
        double taken() =>
            width(shown.length + (more.isEmpty ? 0 : 1)) +
            (dismissApart ? _groupGap + width(1) : 0);
        bool fits() => taken() <= constraints.maxWidth;
        // Cast goes first, alone, while nothing else needs the menu.
        if (more.isEmpty && !fits()) {
          shown.remove(_BarExtra.cast);
          if (!fits()) shown.add(_BarExtra.cast);
        }
        for (final extra in _overflowOrder) {
          if (fits()) break;
          if (extra == _BarExtra.dismiss) {
            if (dismissApart) more.add(extra);
            dismissApart = false;
          } else if (shown.remove(extra)) {
            more.add(extra);
          }
        }
        more.sort((a, b) => a.index.compareTo(b.index));
        final slider =
            constraints.maxWidth - taken() >=
            _groupGap + _materialVolumeMinWidth;
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            groups['$shown$more'] ??= group(shown, more),
            if (slider) ...[
              const SizedBox(width: _groupGap),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: volume ??= PlayerVolumeControl(
                    foreground: colorScheme.onSurface,
                  ),
                ),
              ),
            ],
            if (dismissApart) ...[const SizedBox(width: _groupGap), dismiss!],
          ],
        );
      },
    );
  }

  List<Widget> _inspectorToggles(
    BuildContext context,
    DesktopInspectorPanel? panel, {
    required MediaKind kind,
    bool lyrics = true,
    bool upNext = true,
  }) {
    final mornye = context.isMornye;
    final l10n = context.l10n;
    return [
      if (!kind.isLive && lyrics)
        _InspectorToggle(
          key: const ValueKey('desktop-player-lyrics'),
          panel: DesktopInspectorPanel.lyrics,
          selected: panel == DesktopInspectorPanel.lyrics,
          enabled: enabled,
          tooltip: desktopTooltip(
            context,
            kind.isSpoken
                ? l10n.nowPlayingTranscript
                : l10n.nowPlayingTabLyrics,
            DesktopCommand.lyrics,
          ),
          icon: mornye ? CupertinoIcons.quote_bubble : Icons.lyrics_outlined,
        ),
      if (upNext)
        _InspectorToggle(
          key: const ValueKey('desktop-player-up-next'),
          panel: DesktopInspectorPanel.upNext,
          selected: panel == DesktopInspectorPanel.upNext,
          enabled: enabled,
          tooltip: desktopTooltip(
            context,
            l10n.nowPlayingUpNext,
            DesktopCommand.upNext,
          ),
          icon: mornye ? CupertinoIcons.list_bullet : Icons.queue_music,
        ),
    ];
  }

  Widget _miniPlayerButton(BuildContext context) => AppIconButton(
    key: const ValueKey('desktop-player-mini'),
    tooltip: desktopTooltip(
      context,
      context.l10n.desktopMenuMiniPlayer,
      DesktopCommand.miniPlayer,
    ),
    icon: const AppIcon(Icons.picture_in_picture_alt_outlined),
    onPressed: toggleDesktopMiniPlayer,
  );

  Widget _dismissButton(BuildContext context, WidgetRef ref) => AppIconButton(
    key: const ValueKey('desktop-player-dismiss'),
    tooltip: context.l10n.actionDismiss,
    icon: const AppIcon.adaptive(Icons.close),
    onPressed: () => _dismissDesktopPlayer(ref),
  );
}

/// What the Material bar's More menu can hold, in the menu's order.
enum _BarExtra {
  shuffle,
  repeat,
  stepPrevious,
  stepNext,
  lyrics,
  upNext,
  miniPlayer,
  link,
  downloads,
  cast,
  dismiss,
}

/// The Material bar's More button, for the controls a narrow window has no
/// room for. Each opens what its own button does; the menu reads their
/// state as it opens.
class _BarMoreButton extends ConsumerWidget {
  const _BarMoreButton({required this.extras, required this.enabled});

  final List<_BarExtra> extras;

  /// Whether a song is loaded, which the playback controls need.
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppIconButton(
    key: const ValueKey('desktop-player-more'),
    tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
    icon: const AppIcon(Icons.more_vert),
    onPressed: () => _open(context, ref),
  );

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final kind = ref.read(playerMediaKindProvider);
    final state = ref.read(playbackStateProvider).value;
    final shuffle = state?.shuffleMode == AudioServiceShuffleMode.all;
    final repeat = state?.repeatMode ?? AudioServiceRepeatMode.none;
    final chapters = ref.read(playerChaptersProvider).isNotEmpty;
    final panel = desktopInspectorPanel.value;
    final cast = CastOutput.instance;
    // Toggles show a check while on.
    AppMenuItem<_BarExtra> item(
      _BarExtra extra,
      String label,
      IconData icon, {
      bool on = false,
    }) => AppMenuItem(
      value: extra,
      label: label,
      leading: AppIcon(icon),
      selected: on ? true : null,
    );
    final items = [
      for (final extra in extras)
        ?switch (extra) {
          _BarExtra.shuffle when enabled => item(
            extra,
            l10n.actionShuffle,
            Icons.shuffle,
            on: shuffle,
          ),
          _BarExtra.repeat when enabled => item(
            extra,
            switch (repeat) {
              AudioServiceRepeatMode.one => l10n.nowPlayingRepeatOne,
              AudioServiceRepeatMode.none => l10n.nowPlayingRepeatOff,
              _ => l10n.nowPlayingRepeatAll,
            },
            repeat == AudioServiceRepeatMode.one
                ? Icons.repeat_one
                : Icons.repeat,
            on: repeat != AudioServiceRepeatMode.none,
          ),
          _BarExtra.stepPrevious when enabled => item(
            extra,
            playerPreviousTooltip(l10n, kind, chapters: chapters),
            Icons.skip_previous,
          ),
          _BarExtra.stepNext when enabled => item(
            extra,
            playerNextTooltip(l10n, kind, chapters: chapters),
            Icons.skip_next,
          ),
          _BarExtra.lyrics
              when enabled || panel == DesktopInspectorPanel.lyrics =>
            item(
              extra,
              kind.isSpoken
                  ? l10n.nowPlayingTranscript
                  : l10n.nowPlayingTabLyrics,
              Icons.lyrics_outlined,
              on: panel == DesktopInspectorPanel.lyrics,
            ),
          _BarExtra.upNext
              when enabled || panel == DesktopInspectorPanel.upNext =>
            item(
              extra,
              l10n.nowPlayingUpNext,
              Icons.queue_music,
              on: panel == DesktopInspectorPanel.upNext,
            ),
          _BarExtra.miniPlayer => item(
            extra,
            l10n.desktopMenuMiniPlayer,
            Icons.picture_in_picture_alt_outlined,
          ),
          _BarExtra.link => item(extra, l10n.linkDevicesTitle, Icons.phonelink),
          _BarExtra.downloads => item(
            extra,
            l10n.libraryDownloads,
            Icons.download_rounded,
          ),
          _BarExtra.cast => item(
            extra,
            cast.connected
                ? cast.deviceName ?? l10n.audioOutputCast
                : l10n.audioOutputCast,
            cast.connected ? Icons.cast_connected : Icons.cast,
          ),
          _BarExtra.dismiss => item(extra, l10n.actionDismiss, Icons.close),
          _ => null,
        },
    ];
    final picked = await showAppMenuPopup<_BarExtra>(
      context: context,
      items: items,
      preferAbove: true,
    );
    if (picked == null || !context.mounted) return;
    final controller = ref.read(musicPlayerControllerProvider);
    switch (picked) {
      case _BarExtra.shuffle:
        controller.setShuffle(!shuffle);
      case _BarExtra.repeat:
        controller.setRepeatMode(switch (repeat) {
          AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
          AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
          _ => AudioServiceRepeatMode.none,
        });
      case _BarExtra.stepPrevious:
        controller.previous();
      case _BarExtra.stepNext:
        controller.next();
      case _BarExtra.lyrics:
        toggleDesktopInspector(DesktopInspectorPanel.lyrics);
      case _BarExtra.upNext:
        toggleDesktopInspector(DesktopInspectorPanel.upNext);
      case _BarExtra.miniPlayer:
        toggleDesktopMiniPlayer();
      case _BarExtra.link:
        showDesktopLinkDevicesSheet(context);
      case _BarExtra.downloads:
        showDesktopDownloads();
      case _BarExtra.cast:
        showCastDevicePicker(context, output: cast);
      case _BarExtra.dismiss:
        _dismissDesktopPlayer(ref);
    }
  }
}

/// Whether the bar offers to dismiss: local playback that is paused.
bool _canDismissDesktopPlayer(WidgetRef ref) =>
    !ref.watch(playbackPlayingProvider) &&
    !ref.watch(playbackLoadingProvider) &&
    ref.watch(activeRemotePlaybackProvider) == null;

/// Ends paused playback and hides the bar with its panels.
Future<void> _dismissDesktopPlayer(WidgetRef ref) async {
  await ref.read(musicPlayerControllerProvider).dismiss();
  desktopPlayerDismissed.value = true;
  desktopInspectorPanel.value = null;
  closeDesktopNowPlaying();
}

/// The level the capsule's speaker muted; unmuting restores it.
double? _volumeBeforeMute;

/// An exponential ease-out with a 67 ms time constant over 400 ms, fitted
/// to the reference app's volume pill at 60 fps.
class _ExpoOut extends Curve {
  const _ExpoOut();

  @override
  double transformInternal(double t) =>
      (1 - math.exp(-6 * t)) / (1 - math.exp(-6));
}

/// The Mornye capsule's volume, as the reference app's: pressing the
/// speaker grows a glass pill with the slider leftward over [covered],
/// which fades out under it, and the pill folds once the pointer leaves.
/// A click on the speaker while the pill is open mutes or unmutes.
class _MornyeVolume extends ConsumerStatefulWidget {
  const _MornyeVolume({required this.covered});

  /// The buttons the open pill covers.
  final Widget covered;

  @override
  ConsumerState<_MornyeVolume> createState() => _MornyeVolumeState();
}

class _MornyeVolumeState extends ConsumerState<_MornyeVolume>
    with TickerProviderStateMixin {
  // Measured on the reference app: a 40pt pill, 113pt wide when open, grows
  // from a disc around the speaker, 1pt past the row's end. Its 54pt track
  // ends 22.5pt and starts 76.5pt before the button's center.
  static const _pillHeight = 40.0;
  static const _openWidth = 113.0;
  static const _speakerCenter = 18.5;
  static const _trackEnd = 22.5;
  static const _trackStart = 76.5;
  static const _buttonSize = Size(37, 32);

  final _cast = CastOutput.instance;
  late final _pill = AnimationController(vsync: this);
  late final _covers = AnimationController(vsync: this, value: 1);
  bool _open = false;
  bool _openedOnPress = false;
  bool _hovered = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _cast.addListener(_castChanged);
  }

  @override
  void dispose() {
    _cast.removeListener(_castChanged);
    _pill.dispose();
    _covers.dispose();
    super.dispose();
  }

  void _castChanged() {
    if (mounted) setState(() {});
  }

  Duration _paced(int milliseconds) => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : MotionPace.duration(Duration(milliseconds: milliseconds));

  // Measured: the pill opens in about 400ms as the buttons under it fade
  // in 120; it folds in 100 and they come back over 300 after 50.
  void _show() {
    if (_open) return;
    setState(() => _open = true);
    _pill.animateTo(1, duration: _paced(400), curve: const _ExpoOut());
    _covers.animateTo(0, duration: _paced(120));
  }

  void _hide() {
    if (!_open) return;
    setState(() => _open = false);
    _pill.animateTo(0, duration: _paced(100));
    _covers.animateTo(
      1,
      duration: _paced(350),
      curve: const Interval(1 / 7, 1, curve: Curves.easeOutCubic),
    );
  }

  void _endDrag() {
    _dragging = false;
    if (!_hovered) _hide();
  }

  /// A level raised since the mute counts as unmuted.
  void _toggleMute() {
    final write = ref.read(systemVolumeWriterProvider);
    final muted = _volumeBeforeMute;
    if (muted != null && playbackOutputVolume.value <= 0) {
      _volumeBeforeMute = null;
      unawaited(write(muted));
      return;
    }
    final level = playbackOutputVolume.value;
    if (level <= 0) return;
    _volumeBeforeMute = level;
    unawaited(write(0));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => _hovered = true,
      onExit: (_) {
        _hovered = false;
        if (!_dragging) _hide();
      },
      child: Padding(
        // The pill's full height counts as over it.
        padding: EdgeInsets.symmetric(
          vertical: (_pillHeight - _buttonSize.height) / 2,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // A station or a book has one toggle; two buttons' room
                // stays so the open pill never reaches the song's More.
                ConstrainedBox(
                  constraints: BoxConstraints(minWidth: _buttonSize.width * 2),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    heightFactor: 1,
                    child: FadeTransition(
                      opacity: _covers,
                      child: IgnorePointer(
                        ignoring: _open,
                        child: widget.covered,
                      ),
                    ),
                  ),
                ),
                SizedBox.fromSize(size: _buttonSize),
              ],
            ),
            _pillLayer(),
            _trackLayer(colorScheme),
            PositionedDirectional(
              end: 0,
              top: 0,
              width: _buttonSize.width,
              height: _buttonSize.height,
              child: _speaker(colorScheme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pillLayer() => AnimatedBuilder(
    animation: _pill,
    builder: (context, _) {
      final t = _pill.value;
      return PositionedDirectional(
        end: -1,
        top: (_buttonSize.height - _pillHeight) / 2,
        width: _pillHeight + (_openWidth - _pillHeight) * t,
        height: _pillHeight,
        child: t == 0
            ? const SizedBox.shrink()
            : IgnorePointer(
                child: MornyeGlassPanel(
                  radius: _pillHeight / 2,
                  highlightBorder: true,
                  // About 40 levels lighter than the capsule, as measured,
                  // and lighter at the top.
                  tintColor: Colors.white,
                  tintOpacity: 0.39,
                  // It shows at once and fades as it folds.
                  glassProgress: _open ? (t * 4).clamp(0.0, 1.0) : t,
                  child: Opacity(
                    opacity: _open ? 1 : t,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.all(
                          Radius.circular(_pillHeight / 2),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, 0.5, 0.5, 1],
                          colors: [
                            Color(0x1BFFFFFF),
                            Color(0x00FFFFFF),
                            Color(0x00000000),
                            Color(0x30000000),
                          ],
                        ),
                      ),
                      child: SizedBox.expand(),
                    ),
                  ),
                ),
              ),
      );
    },
  );

  Widget _trackLayer(ColorScheme colorScheme) => AnimatedBuilder(
    animation: _pill,
    child: Listener(
      onPointerDown: (_) => _dragging = true,
      onPointerUp: (_) => _endDrag(),
      onPointerCancel: (_) => _endDrag(),
      child: PlayerVolumeControl(
        key: const ValueKey('desktop-player-volume-track'),
        foreground: colorScheme.onSurface,
        trackOnly: true,
      ),
    ),
    builder: (context, track) {
      final t = _pill.value;
      // Both ends travel out from the speaker's center.
      final end = _speakerCenter + _trackEnd * t;
      final start = _speakerCenter + _trackStart * t;
      return PositionedDirectional(
        end: end,
        top: (_buttonSize.height - 24) / 2,
        width: start - end,
        height: 24,
        // The track leaves at once as the pill folds.
        child: Visibility(
          visible: _open && start - end >= 8,
          maintainState: true,
          child: track!,
        ),
      );
    },
  );

  Widget _speaker(ColorScheme colorScheme) {
    final icon = ref.watch(
      systemVolumeProvider.select(
        (state) => switch (state.value) {
          null => CupertinoIcons.speaker_2_fill,
          <= 0 => CupertinoIcons.speaker_slash_fill,
          < 0.34 => CupertinoIcons.speaker_1_fill,
          < 0.67 => CupertinoIcons.speaker_2_fill,
          _ => CupertinoIcons.speaker_3_fill,
        },
      ),
    );
    final cast = _cast;
    return Listener(
      // The pill opens as the speaker is pressed, as the reference's.
      onPointerDown: (event) {
        if (_open ||
            event.kind != PointerDeviceKind.mouse ||
            event.buttons != kPrimaryMouseButton) {
          return;
        }
        _openedOnPress = true;
        _show();
      },
      // The button's click lands after this callback.
      onPointerUp: (_) => scheduleMicrotask(() => _openedOnPress = false),
      onPointerCancel: (_) => _openedOnPress = false,
      child: DesktopVolumeScroll(
        child: _CapsuleButton(
          key: const ValueKey('desktop-player-volume'),
          label: context.l10n.nowPlayingVolume,
          color: cast.connected ? colorScheme.primary : colorScheme.onSurface,
          icon: cast.connected ? mornyeIconFor(Icons.cast_connected) : icon,
          // The level's glyph changes as the volume moves, with no bounce.
          animateSwap: false,
          // Unlike the other buttons, the speaker greys while held, and a
          // quick click still darkens its disc fully before it leaves fast.
          pressDim: 0.22,
          pressCompletes: true,
          pressRelease: const Duration(milliseconds: 120),
          // Measured: the reference's speaker is 23pt wide and 15.5 tall,
          // its ink a little left of and above the button's center.
          iconSize: 23,
          glyphOffset: const Offset(-0.5, -0.5),
          onPressed: () {
            if (_openedOnPress) return;
            // A key or screen reader, with no pointer to leave, closes it.
            if (!_open) {
              _show();
            } else if (_hovered) {
              _toggleMute();
            } else {
              _hide();
            }
          },
        ),
      ),
    );
  }
}

/// A trailing button of the Mornye capsule, as the reference app's: nothing
/// under the pointer, no tooltip, and a 40pt dark disc while pressed.
class _CapsuleButton extends StatelessWidget {
  const _CapsuleButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
    this.animateSwap = true,
    this.pressDim = 0,
    this.iconSize = 19,
    this.glyphOffset = Offset.zero,
    this.pressCompletes = false,
    this.pressRelease,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onPressed;
  final bool animateSwap;
  final double pressDim;
  final double iconSize;
  final Offset glyphOffset;
  final bool pressCompletes;
  final Duration? pressRelease;

  @override
  Widget build(BuildContext context) => MornyePlaybackButton(
    icon: icon,
    tooltip: label,
    color: color,
    iconSize: iconSize,
    padding: EdgeInsets.zero,
    pointerPress: true,
    pressDiameter: 40,
    animateSwap: animateSwap,
    pressDim: pressDim,
    glyphOffset: glyphOffset,
    pressCompletes: pressCompletes,
    pressRelease: pressRelease,
    onPressed: onPressed,
  );
}

/// A toggle for one inspector panel. Mornye marks the open panel with the
/// accent alone, as the reference app's capsule; Material uses the selected
/// standard icon button.
class _InspectorToggle extends StatelessWidget {
  const _InspectorToggle({
    super.key,
    required this.panel,
    required this.selected,
    required this.enabled,
    required this.tooltip,
    required this.icon,
  });

  final DesktopInspectorPanel panel;
  final bool selected;
  final bool enabled;
  final String tooltip;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final colorScheme = Theme.of(context).colorScheme;
    // An open panel can always close, even after playback stops.
    final onPressed = enabled || selected
        ? () => toggleDesktopInspector(panel)
        : null;
    if (mornye) {
      return MergeSemantics(
        child: Semantics(
          selected: selected,
          child: _CapsuleButton(
            icon: icon,
            label: tooltip,
            color: selected ? colorScheme.primary : colorScheme.onSurface,
            onPressed: onPressed,
          ),
        ),
      );
    }
    // In Material the button is a group segment that fills and rounds
    // fully while its panel is open.
    return AppIconButton(
      tooltip: tooltip,
      isSelected: selected,
      icon: AppIcon(icon),
      onPressed: onPressed,
    );
  }
}
