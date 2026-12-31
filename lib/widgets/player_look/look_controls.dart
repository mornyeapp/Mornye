import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/look_text.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/audio_output_button.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_playback_controls.dart';

/// What the small buttons of a player open on the page that shows it. A
/// player that is only a picture of itself has none.
class LookHost extends InheritedWidget {
  const LookHost({
    super.key,
    this.onLyrics,
    this.lyricsOpen = false,
    this.onQueue,
    this.queueOpen = false,
    this.onSleepTimer,
    this.onSpeed,
    this.onGain,
    this.onArtist,
    this.onQuality,
    this.onCustomize,
    this.onUnlock,
    required super.child,
  });

  final VoidCallback? onLyrics;
  final bool lyricsOpen;
  final VoidCallback? onQueue;
  final bool queueOpen;
  final VoidCallback? onSleepTimer;
  final VoidCallback? onSpeed;
  final VoidCallback? onGain;
  final VoidCallback? onArtist;
  final VoidCallback? onQuality;

  /// A long press on the cover.
  final VoidCallback? onCustomize;

  /// The lock of a lock screen.
  final VoidCallback? onUnlock;

  static LookHost? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LookHost>();

  @override
  bool updateShouldNotify(LookHost old) =>
      old.lyricsOpen != lyricsOpen || old.queueOpen != queueOpen;
}

/// One button of a player: its corners tighten under a finger, as Material's
/// buttons do, and glide when the player takes another style.
class LookKey extends StatefulWidget {
  const LookKey({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.corners,
    required this.color,
    required this.foreground,
    this.iconSize = 24,
    this.selected,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// From the top left, clockwise.
  final List<double> corners;

  /// Transparent for a button without a ground.
  final Color color;
  final Color foreground;
  final double iconSize;
  final bool? selected;

  @override
  State<LookKey> createState() => _LookKeyState();
}

class _LookKeyState extends State<LookKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    final [topLeft, topRight, bottomRight, bottomLeft] = [
      for (final corner in widget.corners)
        Radius.circular(_down ? math.min(corner, 12) : corner),
    ];
    return Semantics(
      button: true,
      toggled: widget.selected,
      label: widget.tooltip,
      child: Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: TweenAnimationBuilder<BorderRadius?>(
          tween: BorderRadiusTween(
            end: BorderRadius.only(
              topLeft: topLeft,
              topRight: topRight,
              bottomRight: bottomRight,
              bottomLeft: bottomLeft,
            ),
          ),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, radius, child) => Material(
            // The press spring above already supplies each frame's shape.
            animationDuration: Duration.zero,
            color: widget.color,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
          child: InkWell(
            onTap: widget.onPressed,
            onHighlightChanged: (down) => setState(() => _down = down),
            hoverColor: widget.foreground.withValues(alpha: .08),
            splashColor: widget.foreground.withValues(alpha: .1),
            highlightColor: widget.foreground.withValues(alpha: .06),
            child: Center(
              child: IconTheme.merge(
                data: IconThemeData(
                  color: widget.foreground,
                  size: widget.iconSize,
                ),
                child: widget.icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum LookKeysShape { row, field, up }

/// How previous, play and next stand in a box of [size], and their corners.
class LookKeys {
  const LookKeys(this.style, this.size);

  final LookButtons style;
  final Size size;

  LookKeysShape get shape {
    final Size(:width, :height) = size;
    if (height > width * 1.25) return LookKeysShape.up;
    return height >= 140 && width / height < 2.7
        ? LookKeysShape.field
        : LookKeysShape.row;
  }

  bool get _joined => style == LookButtons.joined;

  /// Where they stand. The [pressed] one takes room from the others.
  List<Rect> rects([int? pressed]) {
    final Size(width: w, height: h) = size;
    final a = pressed == 0 ? 1 : 0;
    final b = pressed == 1 ? 1 : 0;
    final c = pressed == 2 ? 1 : 0;
    switch (shape) {
      case LookKeysShape.row:
        final gap = _joined ? 3.0 : 8.0;
        final free = w - gap * 2;
        final share = _joined
            ? .31
            : style == LookButtons.round
            ? math.min(.28, h / free)
            : .28;
        final side = free * share;
        final grow = side * .15;
        final first = side + (a - b * .5) * grow;
        final last = side + (c - b * .5) * grow;
        return [
          Rect.fromLTWH(0, 0, first, h),
          Rect.fromLTWH(first + gap, 0, free - first - last, h),
          Rect.fromLTWH(w - last, 0, last, h),
        ];
      case LookKeysShape.field:
        final gap = _joined ? 3.0 : 8.0;
        final grow = (w * .045).clamp(10.0, 30.0);
        final play = h * .54 + (b - math.max(a, c) * .7) * grow * .6;
        final half = (w - gap) / 2;
        final shift = (a - c) * grow;
        final top = play + gap;
        return [
          Rect.fromLTWH(0, top, half + shift, h - top),
          Rect.fromLTWH(0, 0, w, play),
          Rect.fromLTWH(half + gap + shift, top, half - shift, h - top),
        ];
      case LookKeysShape.up:
        final gap = _joined ? 3.0 : 6.0;
        final side = style == LookButtons.round ? math.min(w, h * .3) : h * .27;
        final first = side + (a - b * .5) * 12;
        final last = side + (c - b * .5) * 12;
        return [
          Rect.fromLTWH(0, 0, w, first),
          Rect.fromLTWH(0, first + gap, w, h - first - last - gap * 2),
          Rect.fromLTWH(0, h - last, w, last),
        ];
    }
  }

  /// The corners of the one at [slot], from the top left, clockwise.
  List<double> corners(int slot, Size key, {required bool playing}) {
    final round = key.shortestSide / 2;
    switch (style) {
      case LookButtons.round || LookButtons.plain:
        return List.filled(4, round);
      case LookButtons.joined:
        final e = shape == LookKeysShape.field
            ? math.min(64.0, size.height * .15)
            : round;
        return switch ((shape, slot)) {
          (LookKeysShape.row, 0) => [e, 9, 9, e],
          (LookKeysShape.row, 2) => [9, e, e, 9],
          (LookKeysShape.field, 0) => [9, 9, 9, e],
          (LookKeysShape.field, 1) => [e, e, 9, 9],
          (LookKeysShape.field, _) => [9, 9, e, 9],
          (LookKeysShape.up, 0) => [e, e, 9, 9],
          (LookKeysShape.up, 2) => [9, 9, e, e],
          _ => const [9, 9, 9, 9],
        };
      case LookButtons.soft:
        // Play is round while the song waits.
        if (slot == 1 && !playing) return List.filled(4, round);
        final soft = math.max(
          20,
          key.height * (shape == LookKeysShape.up ? .2 : .3),
        );
        return List.filled(4, math.min(round, soft.toDouble()));
    }
  }

  /// The size of the glyph at [slot].
  double icon(int slot) {
    final Size(width: w, height: h) = this.size;
    final (play, side) = switch (shape) {
      LookKeysShape.row => ((h * .43).clamp(24, 60), (h * .34).clamp(20, 46)),
      LookKeysShape.field => (
        (h * .24).clamp(34, 130),
        (h * .17).clamp(26, 84),
      ),
      LookKeysShape.up => ((w * .5).clamp(26, 60), (w * .34).clamp(22, 40)),
    };
    final main = slot == 1;
    final size = (main ? play : side).toDouble();
    return style == LookButtons.plain ? size * (main ? 1.5 : 1.25) : size;
  }
}

/// Previous, play and next in the shape of their box: side by side, as three
/// fields, or one under the other.
class LookTransport extends ConsumerStatefulWidget {
  const LookTransport({super.key, required this.style, required this.size});

  final LookButtons style;
  final Size size;

  @override
  ConsumerState<LookTransport> createState() => _LookTransportState();
}

class _LookTransportState extends ConsumerState<LookTransport>
    with ExpressivePressSquish {
  Timer? _waiting;
  bool _slow = false;

  /// A song that is there at once shows no sign of loading.
  void _loads(bool loading) {
    if (loading) {
      _waiting ??= Timer(const Duration(milliseconds: 350), () {
        if (mounted) setState(() => _slow = true);
      });
      return;
    }
    _waiting?.cancel();
    _waiting = null;
    if (_slow) setState(() => _slow = false);
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      playbackLoadingProvider,
      (_, loading) => _loads(loading),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _waiting?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final playback = LookPlayback.of(context);
    final playing = ref.watch(playbackPlayingProvider);
    final loading = playback.item != null && _slow;
    final keys = LookKeys(widget.style, widget.size);
    final rects = keys.rects(pressedIndex);
    final plain = widget.style == LookButtons.plain;
    final motion = pressMotion;
    Widget key(int slot) {
      final main = slot == 1;
      return LookKey(
        tooltip: switch (slot) {
          0 => l10n.nowPlayingPreviousTrack,
          1 => playing ? l10n.actionPause : l10n.tooltipPlay,
          _ => l10n.nowPlayingNextTrack,
        },
        icon: switch (slot) {
          0 => const AppIcon(Icons.skip_previous, fill: 1),
          1 when loading => AppLoadingIndicator(
            size: keys.icon(slot) / (plain ? 1.5 : 1),
            color: plain ? scheme.onSurface : scheme.onPrimary,
          ),
          1 => GlyphSwap(
            value: playing,
            child: AppIcon(playing ? Icons.pause : Icons.play_arrow, fill: 1),
          ),
          _ => const AppIcon(Icons.skip_next, fill: 1),
        },
        iconSize: keys.icon(slot),
        corners: keys.corners(slot, rects[slot].size, playing: playing),
        color: plain
            ? scheme.surface.withValues(alpha: 0)
            : main
            ? scheme.primary
            : scheme.secondaryContainer,
        foreground: plain
            ? scheme.onSurface
            : main
            ? scheme.onPrimary
            : scheme.onSecondaryContainer,
        onPressed: switch (slot) {
          0 => playback.skipPrevious,
          1 => playback.toggle,
          _ => playback.skipNext,
        },
      );
    }

    return SizedBox.fromSize(
      size: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var slot = 0; slot < 3; slot++)
            AnimatedPositioned.fromRect(
              key: ValueKey(slot),
              rect: rects[slot],
              duration: motion.duration,
              curve: motion.curve,
              child: pressSlot(slot, key(slot)),
            ),
        ],
      ),
    );
  }
}

/// The small buttons that were chosen, sharing their box side by side or one
/// under the other.
class LookTools extends ConsumerWidget {
  const LookTools({
    super.key,
    required this.parts,
    required this.style,
    required this.size,
    this.bare = false,
  });

  final Set<LookPart> parts;
  final LookButtons style;
  final Size size;

  /// Without a ground, on a strip that has its own.
  final bool bare;

  static IconData iconOf(LookPart part) => switch (part) {
    LookPart.lyrics => Icons.lyrics_outlined,
    LookPart.upNext => Icons.queue_music,
    LookPart.shuffle => Icons.shuffle,
    LookPart.repeat => Icons.repeat,
    LookPart.devices => Icons.speaker_group_outlined,
    LookPart.sleepTimer => Icons.bedtime_outlined,
    LookPart.speed => Icons.speed,
    LookPart.gain => Icons.trending_up,
    LookPart.volume => Icons.volume_up_outlined,
    LookPart.lyricLine => Icons.format_quote_outlined,
    LookPart.nextSong => Icons.skip_next,
    LookPart.quality => Icons.graphic_eq,
    LookPart.cover => Icons.image_outlined,
    LookPart.title => Icons.title,
    LookPart.timeline => Icons.linear_scale,
    LookPart.clock => Icons.schedule,
    LookPart.date => Icons.calendar_today_outlined,
    LookPart.controls => Icons.play_circle_outline,
    LookPart.lock => Icons.lock_outline,
    LookPart.favorite => Icons.favorite_border,
  };

  static String labelOf(BuildContext context, LookPart part) {
    final l10n = context.l10n;
    return switch (part) {
      LookPart.lyrics => l10n.nowPlayingTabLyrics,
      LookPart.upNext => l10n.nowPlayingUpNext,
      LookPart.shuffle => l10n.playerLookPartShuffle,
      LookPart.repeat => l10n.playerLookPartRepeat,
      LookPart.devices => l10n.linkDevicesTitle,
      LookPart.sleepTimer => l10n.nowPlayingSleepTimer,
      LookPart.speed => l10n.playbackTempoSpeed,
      LookPart.gain => l10n.playbackGainTitle,
      LookPart.volume => l10n.playerLookPartVolume,
      LookPart.lyricLine => l10n.playerLookPartLyricLine,
      LookPart.nextSong => l10n.playerLookPartNextSong,
      LookPart.quality => l10n.playerLookPartQuality,
      LookPart.cover => l10n.playerLookTabCover,
      LookPart.title => l10n.playerLookTabTitle,
      LookPart.timeline => l10n.playerLookTabTimeline,
      LookPart.clock => l10n.lockPlayerLookClock,
      LookPart.date => l10n.editMetadataFieldDate,
      LookPart.controls => l10n.playerLookTabButtons,
      LookPart.lock => l10n.lockPlayerUnlock,
      LookPart.favorite => l10n.collectionLoved,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final host = LookHost.of(context);
    final playback = LookPlayback.of(context);
    final shown = [
      for (final part in LookPart.buttons)
        if (parts.contains(part)) part,
    ];
    if (shown.isEmpty) return const SizedBox();
    final up = size.height > size.width;
    final gap = bare
        ? 2.0
        : style == LookButtons.round
        ? 8.0
        : 3.0;
    final along = up ? size.height : size.width;
    final across = up ? size.width : size.height;
    final most = up ? across * 1.05 : 96.0;
    final cell = math.min(
      most,
      (along - gap * (shown.length - 1)) / shown.length,
    );
    final round = math.min(across, cell) / 2;
    final inner = style == LookButtons.round || bare ? round : 8.0;
    final ground = !bare && style != LookButtons.plain;

    Widget button(int i, LookPart part) {
      final before = i == 0 ? round : inner;
      final after = i == shown.length - 1 ? round : inner;
      Widget key({
        required Widget icon,
        required String tooltip,
        required VoidCallback? onPressed,
        bool? on,
      }) => LookKey(
        icon: icon,
        tooltip: tooltip,
        selected: on,
        onPressed: onPressed,
        iconSize: math.min(24, cell * .5 + 4),
        corners: on == true
            ? List.filled(4, round)
            : up
            ? [before, before, after, after]
            : [before, after, after, before],
        // As on the classic player: only Play has the strong color.
        color: on == true
            ? scheme.primaryContainer
            : scheme.surfaceContainer.withValues(alpha: ground ? 1 : 0),
        foreground: on == true ? scheme.onPrimaryContainer : scheme.onSurface,
      );

      final icon = iconOf(part);
      final name = labelOf(context, part);
      switch (part) {
        case LookPart.shuffle || LookPart.repeat:
          final shuffles = part == LookPart.shuffle;
          final (:selected, :icon, :tooltip, onPressed: _) = watchPlaybackMode(
            context,
            ref,
            shuffles ? PlayerPlaybackMode.shuffle : PlayerPlaybackMode.repeat,
          );
          return key(
            icon: AppIcon(icon),
            tooltip: tooltip,
            onPressed: shuffles
                ? () => playback.shuffle(!selected)
                : playback.repeat,
            on: selected,
          );
        case LookPart.favorite:
          final loved = playback.loved;
          return key(
            icon: AppIcon(loved ? Icons.favorite : icon, fill: loved ? 1 : 0),
            tooltip: loved
                ? context.l10n.trackOptionRemoveFromLoved
                : context.l10n.trackOptionAddToLoved,
            onPressed: playback.remote?.love,
            on: loved,
          );
        case LookPart.devices when host != null:
          return AudioOutputButton(
            linkDevices: true,
            builder: (icon, tooltip, open) =>
                key(icon: icon, tooltip: tooltip, onPressed: open),
          );
        case LookPart.lyrics:
          final open = host?.lyricsOpen ?? false;
          return key(
            icon: AppIcon(open ? Icons.lyrics : icon, fill: open ? 1 : 0),
            tooltip: name,
            onPressed: host?.onLyrics,
            on: open,
          );
        case LookPart.upNext:
          return key(
            icon: AppIcon(icon),
            tooltip: name,
            onPressed: host?.onQueue,
            on: host?.queueOpen ?? false,
          );
        default:
          return key(
            icon: AppIcon(icon),
            tooltip: name,
            onPressed: switch (part) {
              LookPart.sleepTimer => host?.onSleepTimer,
              LookPart.speed => host?.onSpeed,
              LookPart.gain => host?.onGain,
              _ => null,
            },
          );
      }
    }

    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 320), Curves.easeOutCubic),
    );
    final length = cell * shown.length + gap * (shown.length - 1);
    final start = (along - length) / 2;
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (i, part) in shown.indexed)
            AnimatedPositioned.fromRect(
              key: ValueKey(part),
              duration: motion.duration,
              curve: motion.curve,
              rect: up
                  ? Rect.fromLTWH(0, start + i * (cell + gap), across, cell)
                  : Rect.fromLTWH(start + i * (cell + gap), 0, cell, across),
              child: button(i, part),
            ),
        ],
      ),
    );
  }
}

/// The songs that come next, as many as the box has room for.
class LookNextSongs extends StatelessWidget {
  const LookNextSongs({super.key, required this.size, this.color});

  final Size size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final playback = LookPlayback.of(context);
    final letters = LookTextScaler.of(context).letters;
    final height = lookRowHeight(letters);
    final rows = math.min(
      lookRowsIn(size.height, letters),
      playback.next.length,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 3),
            child: LookSongRow(
              item: playback.next[i],
              width: size.width,
              height: height,
              color: color ?? Theme.of(context).colorScheme.surfaceContainerLow,
              radius: BorderRadius.vertical(
                top: Radius.circular(i == 0 ? 20 : 4),
                bottom: Radius.circular(i == rows - 1 ? 20 : 4),
              ),
              onTap: () => playback.jump(i + 1),
            ),
          ),
      ],
    );
  }
}

class LookSongRow extends StatelessWidget {
  const LookSongRow({
    super.key,
    required this.item,
    required this.width,
    required this.color,
    required this.radius,
    required this.onTap,
    required this.height,
  });

  final MediaItem item;
  final double width;
  final double height;
  final Color color;
  final BorderRadius radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cover = height - 16;
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: color,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(
                    dimension: cover,
                    child: PlayerArtwork(
                      artUri: item.artUri?.toString(),
                      colorScheme: scheme,
                      cacheWidth: PlayerArtwork.miniCacheWidth,
                      iconSize: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall!.copyWith(
                          fontSize: 15.5,
                          color: scheme.onSurface,
                        ),
                      ),
                      Text(
                        item.artist ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall!.copyWith(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (item.duration case final duration?)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8, end: 8),
                    child: Text(
                      formatClock(duration.inSeconds),
                      style: theme.textTheme.labelMedium!.copyWith(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
