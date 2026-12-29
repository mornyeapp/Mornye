import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart' show M3ETheme;
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/link_source_names.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/audio_info_sheet.dart';
import 'package:mornye/widgets/automix_status_badge.dart';
import 'package:mornye/widgets/centered_between.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressable;
import 'package:mornye/widgets/lossless_mark.dart';
import 'package:mornye/widgets/mornye_playback_button.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/turn_on_change.dart';
import 'package:mornye/widgets/mornye_playback_time.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/playback_time_builder.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_length_clock.dart';
import 'package:mornye/widgets/player_timeline_pill.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart'
    show sleepFlowerLayout;
import 'package:mornye/widgets/sleep_timer/sleep_timer_pill.dart'
    show SleepPausedBadge;
import 'package:mornye/widgets/slider_hold.dart' show ScrubTime;
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

const _mornyeTimelinePadding = 28.0;

/// Shuffle and repeat in the desktop player, drawn as large as the
/// reference app's.
const _desktopModeIconSize = 24.0;

/// Mornye's times drop to the plate's text line, except beside the
/// desktop's plain label.
Widget _mornyeClock(Widget time, {required bool plain}) =>
    plain ? time : MornyeTimelineText(child: time);

/// The full player and the immersive cover share a pair of clocks. Keep
/// their current row until the second or the scrub state changes.
Widget playerTimelineClocks({
  required String mediaId,
  required Duration duration,
  required PlaybackSeekPreview seekPreview,
  required TextStyle? style,
  required bool mornye,
  bool plain = false,
  Color? heldColor,
  bool spoken = false,
  Widget? center,
}) {
  final format = spoken ? formatPlayerClock : formatClock;
  int? shownSecond;
  bool? held;
  Widget? labels;
  Widget times(int seconds, bool scrubbing) {
    if (shownSecond == seconds && held == scrubbing) return labels!;
    held = scrubbing;
    shownSecond = seconds;
    Widget clock(bool remaining) => _mornyeClock(
      plain: plain,
      _HeldTint(
        color: scrubbing ? heldColor ?? style?.color : style?.color,
        builder: (color) => MornyePlaybackTime(
          key: ValueKey('${remaining ? 'remaining' : 'elapsed'}:$mediaId'),
          // Subtract whole seconds so both labels roll together.
          seconds: remaining
              ? (duration.inSeconds - seconds).clamp(0, duration.inSeconds)
              : seconds,
          remaining: remaining,
          style: style?.copyWith(color: color),
          hours: spoken,
        ),
      ),
    );
    final elapsed = mornye
        ? clock(false)
        : ScrubTime(
            format(seconds),
            style: style,
            scrubbing: scrubbing,
            alignment: Alignment.centerLeft,
          );
    final end = mornye
        ? clock(true)
        : PlayerLengthClock(
            seconds: seconds,
            length: duration.inSeconds,
            format: format,
            style: style,
            scrubbing: scrubbing,
          );
    // The end clock is wider than the elapsed one, for a finger or by its
    // minus, and must not push the pill off the middle.
    return labels = center == null
        ? Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [elapsed, end],
          )
        : CenteredBetween(
            left: elapsed,
            center: center,
            right: end,
            alignTop: mornye,
          );
  }

  Widget clocks(Duration? preview) => Consumer(
    builder: (context, ref, _) {
      final visible = preview == null && TickerMode.valuesOf(context).enabled;
      final follow = visible ? ref.watch : ref.read;
      // No key for the song: [center] stays, and the pill of the song
      // before fades out of it.
      return PlaybackTimeBuilder(
        position: follow(playbackPositionProvider),
        duration: duration,
        playback: follow(playbackStateProvider).value,
        preview: preview,
        builder: (context, seconds) => times(seconds, preview != null),
      );
    },
  );

  // The track and lyrics follow every drag sample. Only the clocks can
  // reuse their inputs until the finger crosses a second or lets go.
  Widget? inputs;
  int? heldSecond;
  return ValueListenableBuilder<Duration?>(
    valueListenable: seekPreview,
    builder: (context, preview, _) {
      if (inputs != null && heldSecond == preview?.inSeconds) return inputs!;
      heldSecond = preview?.inSeconds;
      return inputs = clocks(preview);
    },
  );
}

/// Fades the colour [builder] draws with to a new [color].
class _HeldTint extends StatelessWidget {
  const _HeldTint({required this.color, required this.builder});

  final Color? color;
  final Widget Function(Color? color) builder;

  @override
  Widget build(BuildContext context) {
    final motion = MornyeMotion.effects;
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, color, _) => builder(color),
    );
  }
}

/// The Material phone player's control shapes: a veil of the text colour
/// keeps the same step from whatever backdrop the cover gives.
Color playerControlFill(ColorScheme scheme) =>
    scheme.onSurface.withValues(alpha: 0.16);

/// [scheme] with the phone footer's pill colours: [playerControlFill] at
/// rest, and a deeper veil of the accent when selected, short of the play
/// button's solid fill.
ColorScheme playerControlScheme(ColorScheme scheme) {
  final selected = scheme.primary.withValues(alpha: 0.4);
  // A gray cover's white accent turns the veil pale in dark mode; the icon
  // that reads best on it there is the accent's dark one.
  final plain = Color.alphaBlend(selected, scheme.surface);
  return scheme.copyWith(
    surfaceContainerHigh: playerControlFill(scheme),
    primaryContainer: selected,
    onPrimaryContainer:
        _contrast(scheme.onSurface, plain) >=
            _contrast(scheme.onPrimaryContainer, plain)
        ? scheme.onSurface
        : scheme.onPrimaryContainer,
  );
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

class PlayerPlaybackControls extends ConsumerWidget {
  final String mediaId;
  final Duration duration;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;
  final PlayerMetadataController metadata;
  final bool compact;
  final double transportTopPadding;

  /// The timeline, its times and the transport span the full width with no
  /// side insets, lining up with the artwork above.
  final bool edgeAligned;

  /// Material puts shuffle and repeat beside the transport unless the layout
  /// shows them elsewhere, as the phone player's [PlayerPlaybackModeToolbar].
  final bool showPlaybackModes;

  const PlayerPlaybackControls({
    super.key,
    required this.mediaId,
    required this.duration,
    required this.seekPreview,
    required this.colorScheme,
    required this.metadata,
    this.compact = false,
    this.transportTopPadding = 16,
    this.edgeAligned = false,
    this.showPlaybackModes = true,
    this.phoneLayout = false,
    this.mornyeModes = false,
    this.kind = MediaKind.song,
  });

  /// A Mornye tablet on its side has shuffle and repeat at the transport's
  /// ends, which a phone has in the queue.
  final bool mornyeModes;

  /// The Material phone player: the transport across the content column and
  /// pills under the timeline without a solid fill.
  final bool phoneLayout;

  /// What plays. A station shows a Live mark in place of the timeline and
  /// changes station with previous and next; an episode or audiobook file
  /// skips by seconds beside play, with previous and next at the ends.
  final MediaKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(musicPlayerControllerProvider);
    final mornye = context.isMornye;
    final isPlaying = ref.watch(playbackPlayingProvider);
    final isLoading = ref.watch(
      isDesktopPlatform
          ? playbackControlsLoadingProvider
          : playbackLoadingProvider,
    );
    final l10n = context.l10n;
    final live = kind.isLive;
    final spoken = kind.isSpoken;
    final chapters = spoken && ref.watch(playerChaptersProvider).isNotEmpty;
    final skip = spoken ? watchSkipSeconds(ref) : null;
    final previousTooltip = playerPreviousTooltip(
      l10n,
      kind,
      chapters: chapters,
    );
    final nextTooltip = playerNextTooltip(l10n, kind, chapters: chapters);
    // Mornye's desktop player keeps a compact transport, with shuffle
    // and repeat at the timeline's ends; its phone player has them in the queue.
    final desktopMornye = mornye && edgeAligned;
    final phone = phoneLayout && !mornye;
    // Over the artwork the pills take a veil of the text colour, not a
    // solid fill; the tempo pill reads its fill from the scheme it is given.
    final quietPill = colorScheme.onSurface.withValues(alpha: 0.08);
    final controlFill = phone ? playerControlFill(colorScheme) : null;
    final pausedBySleep =
        sleepFlowerLayout(context) && ref.watch(playerPausedBySleepProvider)
        ? SleepPausedBadge(
            colorScheme: colorScheme,
            fill: phone ? quietPill : null,
            // It joins the speed of talk, and replaces a song's format.
            height: spoken ? 32 : 48,
          )
        : null;
    final formatBadges = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: _QualityBadge(
            metadata: metadata,
            colorScheme: colorScheme,
            plain: desktopMornye,
            fill: phone ? quietPill : null,
            showsSource: phone,
          ),
        ),
        PlaybackTempoBadge(
          colorScheme: phone
              ? colorScheme.copyWith(surfaceContainerHigh: quietPill)
              : colorScheme,
        ),
      ],
    );
    final qualityBadges = pausedBySleep ?? formatBadges;
    final showModes =
        kind.isSong &&
        showPlaybackModes &&
        (!mornye || edgeAligned || mornyeModes);
    final tabletSong = showModes && mornyeModes;
    final skipSize = desktopMornye ? 30.0 : 40.0;
    final playPauseSize = desktopMornye
        ? (isPlaying ? 34.0 : 32.0)
        : compact
        ? (isPlaying ? 44.0 : 40.0)
        : (isPlaying ? 60.0 : 54.0);
    // The desktop times are faint, white at 31% in the reference app.
    final timeStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontSize: desktopMornye ? 10 : null,
      color: desktopMornye
          ? colorScheme.onSurface.withValues(alpha: 0.31)
          : colorScheme.onSurfaceVariant,
    );
    // Time runs left to right in every language: the timeline and the
    // transport keep their order in right-to-left layouts, as Material and
    // Apple's guidelines ask for media controls.
    final controls = Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          // A station has no length to seek in or count down.
          if (live)
            SizedBox(
              key: const ValueKey('player-live-row'),
              height: mornye ? 44 : 56,
              child: Center(
                child:
                    pausedBySleep ??
                    PlayerLiveMark(color: colorScheme.onSurfaceVariant),
              ),
            )
          else
            // Position ticks repaint only the timeline.
            RepaintBoundary(
              // The clocks' touch band reaches under a tablet's transport,
              // which stands closer to them.
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: tabletSong ? 0.54 : 1,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: edgeAligned
                        ? 0
                        : mornye
                        ? _mornyeTimelinePadding
                        : 16,
                  ),
                  child: Column(
                    children: [
                      SliderTheme(
                        data: SliderThemeData(
                          trackHeight: 4,
                          // At rest it is as soft as the volume track; a held
                          // one brightens. A pointer's stays full.
                          activeTrackColor: mornye
                              ? colorScheme.onSurface.withValues(
                                  alpha: isDesktopPlatform ? 1 : 0.7,
                                )
                              : colorScheme.primary,
                          // Material matches the volume slider's M3 inactive
                          // track below it.
                          inactiveTrackColor: mornye
                              ? colorScheme.onSurface.withValues(alpha: 0.18)
                              : colorScheme.secondaryContainer,
                          thumbColor: mornye
                              ? colorScheme.onSurface
                              : colorScheme.primary,
                          // A 7dp thumb was hard to grab; 10dp with a 24dp overlay
                          // gives the drag gesture a full-size target.
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 10,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 24,
                          ),
                        ),
                        child: UpNextPart(
                          role: UpNextPartRole.seek,
                          child: SongMixerPart(
                            role: SongMixerPartRole.seek,
                            child: playerSeekSlider(
                              mediaId: mediaId,
                              duration: duration,
                              preview: seekPreview,
                              edgeAligned: edgeAligned,
                            ),
                          ),
                        ),
                      ),
                      if (!mornye) const SizedBox(height: 8),
                      // Mornye sets the times and the pill between them
                      // close under the track, inside its touch band.
                      Transform.translate(
                        offset: Offset(0, mornye ? -mornyeTimelineLineLift : 0),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: edgeAligned
                                ? 0
                                : mornye
                                ? MornyePlayerSlider.horizontalInset
                                : 12,
                          ),
                          child: playerTimelineClocks(
                            mediaId: mediaId,
                            duration: duration,
                            seekPreview: seekPreview,
                            style: timeStyle,
                            mornye: mornye,
                            plain: desktopMornye,
                            heldColor: isDesktopPlatform
                                ? null
                                : colorScheme.onSurface,
                            spoken: spoken,
                            // Talk has no audio format to show here and no AutoMix; its
                            // speed takes the place, always in reach.
                            center: spoken
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      PlayerSpeedChip(colorScheme: colorScheme),
                                      ?pausedBySleep,
                                    ],
                                  )
                                : isDesktopPlatform || tabletSong
                                ? AutoMixStatusBadge(idle: qualityBadges)
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      qualityBadges,
                                      Transform.translate(
                                        offset: Offset(
                                          0,
                                          mornye
                                              ? mornyeTimelineLineHeight - 44
                                              : 0,
                                        ),
                                        child: const AutoMixStatusBadge(),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          SizedBox(
            height: desktopMornye
                ? 0
                : compact
                ? 8
                : transportTopPadding + (mornye ? 0 : 8),
          ),
          // The reference app sets previous and next 87 pt either side of
          // play, whatever the timeline's width, with the modes' glyphs
          // 5 pt inside its ends.
          if (desktopMornye && showModes && !spoken)
            // The buttons' glyphs hang from their top padding, so the row
            // moves up rather than shrinking.
            Transform.translate(
              offset: const Offset(0, -3.5),
              child: SizedBox(
                height: 37,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Transform.translate(
                        offset: const Offset(-7, 0),
                        child: PlayerPlaybackModeButton(
                          mode: PlayerPlaybackMode.shuffle,
                          colorScheme: colorScheme,
                          mornyeIconSize: _desktopModeIconSize,
                          dimWhenOff: true,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Transform.translate(
                        offset: const Offset(6.5, 0),
                        child: PlayerPlaybackModeButton(
                          mode: PlayerPlaybackMode.repeat,
                          colorScheme: colorScheme,
                          mornyeIconSize: _desktopModeIconSize,
                          dimWhenOff: true,
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(-87, 0),
                      child: MornyePlaybackButton(
                        icon: CupertinoIcons.backward_fill,
                        color: colorScheme.onSurface,
                        iconSize: skipSize,
                        tooltip: previousTooltip,
                        onPressed: controller.previous,
                      ),
                    ),
                    MornyePlaybackButton(
                      icon: isPlaying
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      tooltip: isPlaying
                          ? context.l10n.actionPause
                          : context.l10n.tooltipPlay,
                      color: colorScheme.onSurface,
                      iconSize: playPauseSize,
                      padding: EdgeInsets.all((44 - playPauseSize) / 2),
                      loading: isLoading,
                      onPressed: () => controller.togglePlayPause(isPlaying),
                    ),
                    Transform.translate(
                      offset: const Offset(87, 0),
                      child: MornyePlaybackButton(
                        icon: CupertinoIcons.forward_fill,
                        color: colorScheme.onSurface,
                        iconSize: skipSize,
                        tooltip: nextTooltip,
                        onPressed: controller.next,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (!mornye && materialExpressiveEnabled(context))
            Padding(
              // The group spans the column of the title, the times and the
              // volume, held either way.
              padding: EdgeInsets.symmetric(horizontal: edgeAligned ? 0 : 28),
              child: ExpressivePlaybackTransport(
                colorScheme: colorScheme,
                playing: isPlaying,
                loading: isLoading,
                compact: compact,
                sideFill: controlFill,
                // Shuffle and repeat line up with the timeline's ends. Without
                // them, the transport spans the column alone.
                fill: edgeAligned || !showModes,
                playTooltip: isPlaying
                    ? context.l10n.actionPause
                    : context.l10n.tooltipPlay,
                previousTooltip: skip == null
                    ? previousTooltip
                    : l10n.playerSkipBack(skip.back),
                nextTooltip: skip == null
                    ? nextTooltip
                    : l10n.playerSkipForward(skip.forward),
                onPlayPause: () => controller.togglePlayPause(isPlaying),
                onPrevious: spoken ? controller.skipBack : controller.previous,
                onNext: spoken ? controller.skipForward : controller.next,
                wrapButton: (slot, button) => slot != 1
                    ? button
                    : UpNextPart(
                        role: UpNextPartRole.play,
                        // The large icon button's square shape.
                        corner: 28,
                        child: SongMixerPart(
                          role: SongMixerPartRole.play,
                          child: button,
                        ),
                      ),
                previousIcon: skip == null
                    ? null
                    : SkipSecondsIcon(seconds: skip.back, forward: false),
                nextIcon: skip == null
                    ? null
                    : SkipSecondsIcon(seconds: skip.forward, forward: true),
                leading: showModes
                    ? PlayerPlaybackModeButton(
                        mode: PlayerPlaybackMode.shuffle,
                        colorScheme: colorScheme,
                      )
                    : spoken
                    // Quieter fills than the seconds skips, like the footer's;
                    // a phone gives all of them its one veil.
                    ? ExpressiveIconButton(
                        key: const ValueKey('spoken-previous'),
                        foregroundColor: colorScheme.onSurfaceVariant,
                        backgroundColor:
                            controlFill ?? colorScheme.surfaceContainerHigh,
                        tooltip: previousTooltip,
                        icon: const Icon(Icons.skip_previous),
                        onPressed: controller.previous,
                      )
                    : null,
                trailing: showModes
                    ? PlayerPlaybackModeButton(
                        mode: PlayerPlaybackMode.repeat,
                        colorScheme: colorScheme,
                      )
                    : spoken
                    ? ExpressiveIconButton(
                        key: const ValueKey('spoken-next'),
                        foregroundColor: colorScheme.onSurfaceVariant,
                        backgroundColor:
                            controlFill ?? colorScheme.surfaceContainerHigh,
                        tooltip: nextTooltip,
                        icon: const Icon(Icons.skip_next),
                        onPressed: controller.next,
                      )
                    : null,
              ),
            )
          else
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: mornye && !edgeAligned
                    ? (compact || mornyeModes ? 16 : 32)
                    : 0,
              ),
              child: Row(
                // Edge to edge, the shuffle and repeat buttons line up with
                // the timeline's ends.
                mainAxisAlignment: edgeAligned
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.spaceEvenly,
                children: [
                  if (showModes)
                    PlayerPlaybackModeButton(
                      mode: PlayerPlaybackMode.shuffle,
                      colorScheme: colorScheme,
                      mornyeIconSize: 19,
                      dimWhenOff: mornyeModes,
                    ),
                  // Previous and next stay at the row's ends, smaller, and
                  // move by chapter when the item has chapters. The keys keep
                  // a button's size and glyph its own as the row changes.
                  if (spoken && mornye)
                    MornyePlaybackButton(
                      key: const ValueKey('transport-previous'),
                      icon: CupertinoIcons.backward_fill,
                      color: colorScheme.onSurfaceVariant,
                      iconSize: skipSize * 0.6,
                      tooltip: previousTooltip,
                      onPressed: controller.previous,
                    )
                  else if (spoken)
                    ExpressiveIconButton(
                      foregroundColor: colorScheme.onSurfaceVariant,
                      tooltip: previousTooltip,
                      icon: const Icon(Icons.skip_previous),
                      onPressed: controller.previous,
                    ),
                  if (skip != null && mornye)
                    MornyePlaybackButton(
                      key: const ValueKey('transport-back'),
                      icon: SkipSecondsIcon.cupertinoGlyph(
                        skip.back,
                        forward: false,
                      ),
                      color: colorScheme.onSurface,
                      iconSize: skipSize * 0.85,
                      tooltip: l10n.playerSkipBack(skip.back),
                      onPressed: controller.skipBack,
                    )
                  else if (skip != null)
                    ExpressiveIconButton(
                      iconSize: 40,
                      foregroundColor: colorScheme.onSurface,
                      tooltip: l10n.playerSkipBack(skip.back),
                      icon: SkipSecondsIcon(seconds: skip.back, forward: false),
                      onPressed: controller.skipBack,
                    )
                  else if (mornye)
                    MornyePlaybackButton(
                      key: const ValueKey('transport-previous'),
                      icon: CupertinoIcons.backward_fill,
                      color: colorScheme.onSurface,
                      iconSize: skipSize,
                      tooltip: previousTooltip,
                      onPressed: controller.previous,
                    )
                  else
                    ExpressiveIconButton(
                      iconSize: 44,
                      foregroundColor: colorScheme.onSurface,
                      tooltip: previousTooltip,
                      icon: const Icon(Icons.skip_previous),
                      onPressed: controller.previous,
                    ),
                  if (mornye)
                    SongMixerPart(
                      key: const ValueKey('transport-play-part'),
                      role: SongMixerPartRole.play,
                      child: MornyePlaybackButton(
                        key: const ValueKey('transport-play'),
                        icon: isPlaying
                            ? CupertinoIcons.pause_fill
                            : CupertinoIcons.play_fill,
                        tooltip: isPlaying
                            ? context.l10n.actionPause
                            : context.l10n.tooltipPlay,
                        color: colorScheme.onSurface,
                        iconSize: playPauseSize,
                        // A smaller play glyph keeps the same 68dp touch target and
                        // does not move the timeline, artwork or adjacent buttons.
                        padding: EdgeInsets.all((68 - playPauseSize) / 2),
                        loading: isLoading,
                        onPressed: () => controller.togglePlayPause(isPlaying),
                      ),
                    )
                  else
                    SongMixerPart(
                      role: SongMixerPartRole.play,
                      child: ExpressiveIconButton(
                        size: 68,
                        iconSize: 44,
                        selected: isPlaying,
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                        tooltip: isPlaying
                            ? context.l10n.actionPause
                            : context.l10n.tooltipPlay,
                        icon: isLoading
                            ? AppLoadingIndicator(
                                color: colorScheme.onSurfaceVariant,
                              )
                            : Icon(isPlaying ? Icons.pause : Icons.play_arrow),
                        onPressed: isLoading
                            ? null
                            : () => controller.togglePlayPause(isPlaying),
                      ),
                    ),
                  if (skip != null && mornye)
                    MornyePlaybackButton(
                      key: const ValueKey('transport-forward'),
                      icon: SkipSecondsIcon.cupertinoGlyph(
                        skip.forward,
                        forward: true,
                      ),
                      color: colorScheme.onSurface,
                      iconSize: skipSize * 0.85,
                      tooltip: l10n.playerSkipForward(skip.forward),
                      onPressed: controller.skipForward,
                    )
                  else if (skip != null)
                    ExpressiveIconButton(
                      iconSize: 40,
                      foregroundColor: colorScheme.onSurface,
                      tooltip: l10n.playerSkipForward(skip.forward),
                      icon: SkipSecondsIcon(
                        seconds: skip.forward,
                        forward: true,
                      ),
                      onPressed: controller.skipForward,
                    )
                  else if (mornye)
                    MornyePlaybackButton(
                      key: const ValueKey('transport-next'),
                      icon: CupertinoIcons.forward_fill,
                      color: colorScheme.onSurface,
                      iconSize: skipSize,
                      tooltip: nextTooltip,
                      onPressed: controller.next,
                    )
                  else
                    ExpressiveIconButton(
                      iconSize: 44,
                      foregroundColor: colorScheme.onSurface,
                      tooltip: nextTooltip,
                      icon: const Icon(Icons.skip_next),
                      onPressed: controller.next,
                    ),
                  if (spoken && mornye)
                    MornyePlaybackButton(
                      key: const ValueKey('transport-next'),
                      icon: CupertinoIcons.forward_fill,
                      color: colorScheme.onSurfaceVariant,
                      iconSize: skipSize * 0.6,
                      tooltip: nextTooltip,
                      onPressed: controller.next,
                    )
                  else if (spoken)
                    ExpressiveIconButton(
                      foregroundColor: colorScheme.onSurfaceVariant,
                      tooltip: nextTooltip,
                      icon: const Icon(Icons.skip_next),
                      onPressed: controller.next,
                    ),
                  if (showModes)
                    PlayerPlaybackModeButton(
                      mode: PlayerPlaybackMode.repeat,
                      colorScheme: colorScheme,
                      mornyeIconSize: 19,
                      dimWhenOff: mornyeModes,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    // A phone slides and fades the whole row during a player drag. Keep its
    // buttons painted while the timeline still updates independently.
    return phone ? RepaintBoundary(child: controls) : controls;
  }
}

enum PlayerPlaybackMode { autoplay, repeat, shuffle }

/// What a tap on the repeat button sets after [mode].
AudioServiceRepeatMode nextRepeatMode(AudioServiceRepeatMode? mode) =>
    switch (mode) {
      null || AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
      AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
      _ => AudioServiceRepeatMode.none,
    };

/// The state and action of [mode], watched by the button that shows it.
({bool selected, IconData icon, String tooltip, VoidCallback onPressed})
watchPlaybackMode(
  BuildContext context,
  WidgetRef ref,
  PlayerPlaybackMode mode,
) {
  // Only a tap needs the player: the page over the lock screen has none.
  MusicPlayerController controller() => ref.read(musicPlayerControllerProvider);
  late final bool selected;
  late final IconData icon;
  late final String tooltip;
  late final VoidCallback onPressed;
  switch (mode) {
    case PlayerPlaybackMode.autoplay:
      selected = ref.watch(
        settingsProvider.select((settings) => settings.autoplay),
      );
      icon = Icons.all_inclusive;
      tooltip = selected ? context.l10n.autoplayOn : context.l10n.autoplayOff;
      onPressed = () =>
          ref.read(settingsProvider.notifier).setAutoplay(!selected);
    case PlayerPlaybackMode.shuffle:
      selected = ref.watch(
        playbackStateProvider.select(
          (state) => state.value?.shuffleMode == AudioServiceShuffleMode.all,
        ),
      );
      icon = Icons.shuffle;
      tooltip = selected
          ? context.l10n.nowPlayingShuffleOn
          : context.l10n.nowPlayingPlayInOrder;
      onPressed = () => controller().setShuffle(!selected);
    case PlayerPlaybackMode.repeat:
      final repeatMode = ref.watch(
        playbackStateProvider.select(
          (state) => state.value?.repeatMode ?? AudioServiceRepeatMode.none,
        ),
      );
      selected = repeatMode != AudioServiceRepeatMode.none;
      icon = repeatMode == AudioServiceRepeatMode.one
          ? Icons.repeat_one
          : Icons.repeat;
      tooltip = switch (repeatMode) {
        AudioServiceRepeatMode.one => context.l10n.nowPlayingRepeatOne,
        AudioServiceRepeatMode.none => context.l10n.nowPlayingRepeatOff,
        _ => context.l10n.nowPlayingRepeatAll,
      };
      onPressed = () => controller().setRepeatMode(nextRepeatMode(repeatMode));
  }
  return (
    selected: selected,
    icon: icon,
    tooltip: tooltip,
    onPressed: onPressed,
  );
}

/// Shuffle and repeat turn once when switched on; repeat's glyph pops when
/// it changes between all and one. Autoplay keeps its glyph still.
Widget _modeGlyph(
  PlayerPlaybackMode mode,
  bool selected,
  IconData icon,
  Widget glyph,
) {
  if (mode == PlayerPlaybackMode.autoplay) return glyph;
  return TurnOnChange(
    value: selected,
    when: (_, on) => on == true,
    child: GlyphSwap(value: icon, child: glyph),
  );
}

/// Queue and transport buttons share behavior while keeping independent watches.
class PlayerPlaybackModeButton extends ConsumerWidget {
  const PlayerPlaybackModeButton({
    super.key,
    required this.mode,
    required this.colorScheme,
    this.secondary = false,
    this.size = 48,
    this.iconSize = 24,
    this.mornyeIconSize = 20,
    this.dimWhenOff = false,
    this.enabled = true,
  });

  final PlayerPlaybackMode mode;
  final ColorScheme colorScheme;
  final bool secondary;

  /// Material only: the button's height and width.
  final double size;
  final double iconSize;

  /// The glyph's size in Mornye, which keeps the plain icon button.
  final double mornyeIconSize;

  /// Mornye only: an off mode draws at 55%, as the reference app's desktop
  /// player draws it.
  final bool dimWhenOff;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:selected, :icon, :tooltip, onPressed: toggle) = watchPlaybackMode(
      context,
      ref,
      mode,
    );
    final onPressed = enabled ? toggle : null;
    if (context.isMornye) {
      // Plain over the player's backdrop; a fill marks the active mode, as
      // on the capsule.
      return Semantics(
        toggled: selected,
        child: AppIconButton(
          tooltip: tooltip,
          iconSize: mornyeIconSize,
          isSelected: selected,
          color: dimWhenOff && !selected
              ? colorScheme.onSurface.withValues(alpha: 0.55)
              : colorScheme.onSurface,
          style: selected
              ? IconButton.styleFrom(
                  backgroundColor: colorScheme.onSurface.withValues(
                    alpha: 0.18,
                  ),
                )
              : null,
          icon: AppIcon(icon),
          onPressed: onPressed,
        ),
      );
    }
    return ExpressiveIconButton(
      size: size,
      iconSize: iconSize,
      selected: selected,
      tooltip: tooltip,
      // Converted here: the button converts only a bare Icon.
      icon: _modeGlyph(mode, selected, icon, symbolIconWidget(Icon(icon))),
      // Each fill takes its own content role: primary on primaryContainer
      // turns white on light gray with a neutral cover scheme.
      foregroundColor: selected
          ? (secondary
                ? colorScheme.onSecondaryContainer
                : colorScheme.onPrimaryContainer)
          : colorScheme.onSurfaceVariant,
      backgroundColor: selected
          ? (secondary
                ? colorScheme.secondaryContainer
                : colorScheme.primaryContainer)
          : null,
      onPressed: onPressed,
    );
  }
}

/// Shuffle and repeat as one connected button group in the Material
/// player's footer: round outer ends, small inner corners and a hairline
/// gap, like the Library toolbar. A selected segment fills its own shape
/// instead of morphing, and a pressed one widens while the other yields.
class PlayerPlaybackModeToolbar extends StatefulWidget {
  const PlayerPlaybackModeToolbar({
    super.key,
    required this.colorScheme,
    this.width = segmentWidth,
  });

  /// Width of each segment at rest; the footer's lone buttons match it.
  static const segmentWidth = 56.0;

  final ColorScheme colorScheme;

  /// Width of each segment, narrower than [segmentWidth] on a narrow footer.
  final double width;

  @override
  State<PlayerPlaybackModeToolbar> createState() =>
      _PlayerPlaybackModeToolbarState();
}

class _PlayerPlaybackModeToolbarState extends State<PlayerPlaybackModeToolbar>
    with ExpressivePressSquish {
  @override
  Widget build(BuildContext context) {
    final segmentWidth = widget.width;
    final tokens = context.tokens;
    final height = tokens.minTouchTarget;
    final outer = Radius.circular(height / 2);
    final inner = Radius.circular(tokens.radiusThumb);
    final expressive = materialExpressiveEnabled(context);
    Widget slot(int index, PlayerPlaybackMode mode, BorderRadiusGeometry ends) {
      final pressed = pressedIndex;
      final width = !expressive || pressed == null
          ? segmentWidth
          : segmentWidth *
                (pressed == index ? 1 + squishRatio : 1 - squishRatio);
      final motion = pressMotion;
      return pressSlot(
        index,
        TweenAnimationBuilder<double>(
          tween: Tween(end: width),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, width, segment) =>
              SizedBox(width: width, height: height, child: segment),
          child: _PlaybackModeSegment(
            mode: mode,
            colorScheme: widget.colorScheme,
            borderRadius: ends,
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        slot(
          0,
          PlayerPlaybackMode.shuffle,
          BorderRadiusDirectional.horizontal(start: outer, end: inner),
        ),
        SizedBox(width: M3ETheme.of(context).buttonGroupTheme.connectedGap),
        slot(
          1,
          PlayerPlaybackMode.repeat,
          BorderRadiusDirectional.horizontal(start: inner, end: outer),
        ),
      ],
    );
  }
}

class _PlaybackModeSegment extends ConsumerWidget {
  const _PlaybackModeSegment({
    required this.mode,
    required this.colorScheme,
    required this.borderRadius,
  });

  final PlayerPlaybackMode mode;
  final ColorScheme colorScheme;
  final BorderRadiusGeometry borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:selected, :icon, :tooltip, :onPressed) = watchPlaybackMode(
      context,
      ref,
      mode,
    );
    final shape = RoundedRectangleBorder(borderRadius: borderRadius);
    final motion = AppMotion.effectsFast(
      context,
      AppMotionSpec(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        Curves.easeOut,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: selected ? 1 : 0),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, fill, _) => Material(
            color: Color.lerp(
              colorScheme.surfaceContainerHigh,
              colorScheme.primaryContainer,
              fill,
            ),
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: shape,
              onTap: onPressed,
              child: Center(
                child: _modeGlyph(
                  mode,
                  selected,
                  icon,
                  AppIcon(
                    icon,
                    size: 24,
                    color: Color.lerp(
                      colorScheme.onSurfaceVariant,
                      colorScheme.onPrimaryContainer,
                      fill,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QualityBadge extends ConsumerWidget {
  final PlayerMetadataController metadata;
  final ColorScheme colorScheme;

  /// The desktop player's plain 10 pt label, with no plate behind it.
  final bool plain;

  /// Material's pill fill in place of `surfaceContainerHigh`.
  final Color? fill;

  /// The sheet names where a network song comes from, as the phone player
  /// leaves that line off its face.
  final bool showsSource;

  const _QualityBadge({
    required this.metadata,
    required this.colorScheme,
    this.plain = false,
    this.fill,
    this.showsSource = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The Library's Simple label mode shortens this line as well.
    final simple = ref.watch(
      settingsProvider.select(
        (s) =>
            s.libraryQualityLabelMode == AppSettings.libraryQualityLabelSimple,
      ),
    );
    return ListenableBuilder(
      listenable: metadata,
      builder: (context, _) {
        final fade = AppMotion.effects(
          context,
          AppMotionSpec(
            MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            Curves.easeOut,
          ),
        );
        // The file can name its format after the song shows, or not at all:
        // the pill fades in its own room, and nothing around it moves.
        return ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: plain ? 0 : PlayerTimelinePillBox.heightOf(context),
          ),
          child: AnimatedSwitcher(
            duration: fade.duration,
            switchInCurve: fade.curve,
            switchOutCurve: fade.leaving,
            // A leaving label still names the last song. Its tap would
            // already open the next song's info.
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.center,
              children: [
                for (final child in [...previous, ?current])
                  IgnorePointer(
                    key: child.key,
                    ignoring: child != current,
                    child: ExcludeFocus(
                      excluding: child != current,
                      child: ExcludeSemantics(
                        excluding: child != current,
                        child: child,
                      ),
                    ),
                  ),
              ],
            ),
            child: _buildBadge(context, simple: simple),
          ),
        );
      },
    );
  }

  Widget _buildBadge(BuildContext context, {required bool simple}) {
    final mornye = context.isMornye;
    // Mornye names a lossless tier in a small plate (Lossless, Hi-Res
    // Lossless); its bit depth and sample rate are one tap away in the Audio
    // info sheet. Any other format keeps its figures.
    final word = metadata.simpleQualityLabel;
    final tier = word == simpleQualityLossless || word == simpleQualityHiRes;
    final text = mornye && tier
        ? playerQualityBadgeLabel(word)
        : simple
        ? word
        : metadata.qualityLabel;
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    final radius = BorderRadius.circular(mornye ? 6 : 20);
    final badge = Container(
      padding: EdgeInsets.symmetric(
        horizontal: plain
            ? 4
            : mornye
            ? 8
            : 10,
        vertical: plain
            ? 0
            : mornye
            ? 3
            : 5,
      ),
      decoration: BoxDecoration(
        color: plain
            ? null
            : mornye
            ? colorScheme.onSurface.withValues(alpha: 0.10)
            : fill ?? colorScheme.surfaceContainerHigh,
        borderRadius: radius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (mornye && tier)
            LosslessMark(
              size: plain ? 10 : 11,
              color: colorScheme.onSurfaceVariant,
            )
          else
            AppIcon.adaptive(
              Icons.graphic_eq,
              size: mornye ? 13 : 14,
              color: colorScheme.onSurfaceVariant,
            ),
          SizedBox(width: mornye ? 5 : 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: plain ? 10 : 12,
                fontWeight: mornye ? FontWeight.w500 : null,
                color: colorScheme.onSurfaceVariant,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
    final label = context.l10n.audioInfoTitle;
    final song = metadata.item?.id;
    void open() {
      // A press that started before the label began to fade can still end.
      if (metadata.item?.id != song) return;
      showAudioInfoSheet(
        context,
        metadata: metadata,
        linkSources: ProviderScope.containerOf(
          context,
          listen: false,
        ).read(linkSourceNamesProvider),
        showsSource: showsSource,
      );
    }

    return Semantics(
      key: ValueKey(text),
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        // It gives under a press, as the speed pill beside it.
        child: PhonePressable(
          builder: (context, onPress) => Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: open,
              onHighlightChanged: onPress,
              // A pointer needs no 44 pt band; the plain label stays on its
              // line.
              child: plain ? badge : PlayerTimelinePillBox(child: badge),
            ),
          ),
        ),
      ),
    );
  }
}
