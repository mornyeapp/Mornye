import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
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

enum _Shape { row, field, up }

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
  _Shape get _shape {
    final Size(:width, :height) = widget.size;
    if (height > width * 1.25) return _Shape.up;
    return height >= 140 && width / height < 2.7 ? _Shape.field : _Shape.row;
  }

  bool get _joined => widget.style == LookButtons.joined;

  double _held(int slot) => pressedIndex == slot ? 1 : 0;

  /// Where previous, play and next stand. The pressed one takes room from
  /// the others.
  List<Rect> _rects(_Shape shape) {
    final Size(width: w, height: h) = widget.size;
    final a = _held(0);
    final b = _held(1);
    final c = _held(2);
    switch (shape) {
      case _Shape.row:
        final gap = _joined ? 3.0 : 8.0;
        final free = w - gap * 2;
        final share = _joined
            ? .31
            : widget.style == LookButtons.round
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
      case _Shape.field:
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
      case _Shape.up:
        final gap = _joined ? 3.0 : 6.0;
        final side = widget.style == LookButtons.round
            ? math.min(w, h * .3)
            : h * .27;
        final first = side + (a - b * .5) * 12;
        final last = side + (c - b * .5) * 12;
        return [
          Rect.fromLTWH(0, 0, w, first),
          Rect.fromLTWH(0, first + gap, w, h - first - last - gap * 2),
          Rect.fromLTWH(0, h - last, w, last),
        ];
    }
  }

  List<double> _corners(_Shape shape, int slot, Size size, bool playing) {
    final round = size.shortestSide / 2;
    switch (widget.style) {
      case LookButtons.round || LookButtons.plain:
        return List.filled(4, round);
      case LookButtons.joined:
        final e = shape == _Shape.field
            ? math.min(64.0, widget.size.height * .15)
            : round;
        return switch ((shape, slot)) {
          (_Shape.row, 0) => [e, 9, 9, e],
          (_Shape.row, 2) => [9, e, e, 9],
          (_Shape.field, 0) => [9, 9, 9, e],
          (_Shape.field, 1) => [e, e, 9, 9],
          (_Shape.field, _) => [9, 9, e, 9],
          (_Shape.up, 0) => [e, e, 9, 9],
          (_Shape.up, 2) => [9, 9, e, e],
          _ => const [9, 9, 9, 9],
        };
      case LookButtons.soft:
        // Play is round while the song waits.
        if (slot == 1 && !playing) return List.filled(4, round);
        final soft = math.max(20, size.height * (shape == _Shape.up ? .2 : .3));
        return List.filled(4, math.min(round, soft.toDouble()));
    }
  }

  (double play, double side) _icons(_Shape shape) {
    final Size(width: w, height: h) = widget.size;
    return switch (shape) {
      _Shape.row => ((h * .43).clamp(24, 60), (h * .34).clamp(20, 46)),
      _Shape.field => ((h * .24).clamp(34, 130), (h * .17).clamp(26, 84)),
      _Shape.up => ((w * .5).clamp(26, 60), (w * .34).clamp(22, 40)),
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final playback = LookPlayback.of(context);
    final playing = ref.watch(playbackPlayingProvider);
    final loading = playback.item != null && ref.watch(playbackLoadingProvider);
    final shape = _shape;
    final rects = _rects(shape);
    final (playSize, sideSize) = _icons(shape);
    final plain = widget.style == LookButtons.plain;
    final motion = pressMotion;
    Widget key(int slot) {
      final main = slot == 1;
      final size = main ? playSize : sideSize;
      return LookKey(
        tooltip: switch (slot) {
          0 => l10n.nowPlayingPreviousTrack,
          1 => playing ? l10n.actionPause : l10n.tooltipPlay,
          _ => l10n.nowPlayingNextTrack,
        },
        icon: switch (slot) {
          0 => const AppIcon(Icons.skip_previous, fill: 1),
          1 when loading => AppLoadingIndicator(
            size: size,
            color: plain ? scheme.onSurface : scheme.onPrimary,
          ),
          1 => GlyphSwap(
            value: playing,
            child: AppIcon(playing ? Icons.pause : Icons.play_arrow, fill: 1),
          ),
          _ => const AppIcon(Icons.skip_next, fill: 1),
        },
        iconSize: plain ? size * (main ? 1.5 : 1.25) : size,
        corners: _corners(shape, slot, rects[slot].size, playing),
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

  static (IconData, String) labelOf(BuildContext context, LookPart part) {
    final l10n = context.l10n;
    return switch (part) {
      LookPart.lyrics => (Icons.lyrics_outlined, l10n.nowPlayingTabLyrics),
      LookPart.upNext => (Icons.queue_music, l10n.nowPlayingUpNext),
      LookPart.shuffle => (Icons.shuffle, l10n.playerLookPartShuffle),
      LookPart.repeat => (Icons.repeat, l10n.playerLookPartRepeat),
      LookPart.devices => (Icons.speaker_outlined, l10n.linkDevicesTitle),
      LookPart.sleepTimer => (
        Icons.bedtime_outlined,
        l10n.nowPlayingSleepTimer,
      ),
      LookPart.speed => (Icons.speed, l10n.playbackTempoSpeed),
      LookPart.gain => (Icons.trending_up, l10n.playbackGainTitle),
      LookPart.volume => (Icons.volume_up_outlined, l10n.playerLookPartVolume),
      LookPart.lyricLine => (
        Icons.format_quote_outlined,
        l10n.playerLookPartLyricLine,
      ),
      LookPart.nextSong => (Icons.skip_next, l10n.playerLookPartNextSong),
      LookPart.quality => (Icons.graphic_eq, l10n.playerLookPartQuality),
      LookPart.cover => (Icons.image_outlined, l10n.playerLookTabCover),
      LookPart.title => (Icons.title, l10n.playerLookTabTitle),
      LookPart.timeline => (Icons.linear_scale, l10n.playerLookTabTimeline),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final host = LookHost.of(context);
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

      final (icon, name) = labelOf(context, part);
      switch (part) {
        case LookPart.shuffle || LookPart.repeat:
          final (:selected, :icon, :tooltip, :onPressed) = watchPlaybackMode(
            context,
            ref,
            part == LookPart.shuffle
                ? PlayerPlaybackMode.shuffle
                : PlayerPlaybackMode.repeat,
          );
          return key(
            icon: AppIcon(icon),
            tooltip: tooltip,
            onPressed: onPressed,
            on: selected,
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

  static const row = 60.0;
  static const step = row + 3;

  @override
  Widget build(BuildContext context) {
    final playback = LookPlayback.of(context);
    final rows = math.min(
      math.max(1, ((size.height + 3) / step).round()),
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
    this.height = LookNextSongs.row,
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
