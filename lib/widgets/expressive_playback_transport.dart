import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/queue_end_nudge.dart';

/// Material 3 Expressive previous / play-pause / next row.
///
/// Play-pause rests round while paused and square while playing. Pressing a
/// button widens it and squishes its neighbours, keeping the row width fixed.
/// The mini player shows only play-pause and next ([mini]).
/// Callers use the standard transport row when expressive motion is off.
class ExpressivePlaybackTransport extends StatefulWidget {
  const ExpressivePlaybackTransport({
    super.key,
    required this.colorScheme,
    required this.playing,
    required this.loading,
    required this.playTooltip,
    required this.previousTooltip,
    required this.nextTooltip,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    this.leading,
    this.trailing,
    this.compact = false,
    this.dense = false,
    this.fill = false,
    this.mini = false,
    this.showNext = true,
    this.sideFill,
    this.previousIcon,
    this.nextIcon,
    this.wrapButton,
  });

  final ColorScheme colorScheme;

  /// Glyphs for the side slots in place of previous and next, as the skip
  /// by seconds of an episode or audiobook.
  final Widget? previousIcon;
  final Widget? nextIcon;
  final bool playing;
  final bool loading;
  final String playTooltip;
  final String previousTooltip;
  final String nextTooltip;

  /// A null callback disables its button, as before a song is loaded.
  final VoidCallback? onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// 48dp actions beside the group, such as shuffle and repeat.
  final Widget? leading;
  final Widget? trailing;
  final bool compact;

  /// The computer player's size: the [mini] pair's buttons with previous
  /// beside them, [denseWidth] wide.
  final bool dense;

  /// Stretches the group, in its resting proportions, so the row spans the
  /// full width and [leading] and [trailing] line up with its ends.
  final bool fill;

  /// The mini player's pair: play-pause and next at its cover's 44dp height,
  /// without previous, at a fixed size.
  final bool mini;

  /// False leaves the [mini] player its play-pause alone, in a narrow card.
  final bool showNext;

  /// Previous and next in this fill, with icons in the text colour, instead
  /// of the secondary container, as the Material phone player's veil.
  final Color? sideFill;

  /// Wraps the button in each slot: 0 is previous, 1 play and 2 next.
  final Widget Function(int slot, Widget button)? wrapButton;

  static const double _gap = 8;

  /// The [dense] group's slots and its width at rest.
  static const double denseSide = 44 + _gap;
  static const double densePlay = 60;
  static const double denseWidth = 2 * denseSide + densePlay;

  @override
  State<ExpressivePlaybackTransport> createState() =>
      _ExpressivePlaybackTransportState();
}

class _ExpressivePlaybackTransportState
    extends State<ExpressivePlaybackTransport>
    with ExpressivePressSquish {
  static const _gap = ExpressivePlaybackTransport._gap;
  static const _sideActionWidth = 48.0;
  static const _minTarget = 48.0;

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final dense = widget.dense;
    final mini = widget.mini;
    final height = mini || dense ? 44.0 : (compact ? 56.0 : 72.0);
    final alone = mini && !widget.showNext;
    final restingWidths = mini
        ? [0.0, 60.0, alone ? 0.0 : 44.0]
        : dense
        ? [44.0, ExpressivePlaybackTransport.densePlay, 44.0]
        : (compact ? [56.0, 80.0, 56.0] : [68.0, 104.0, 68.0]);
    final sideIconSize = mini || dense ? 24.0 : (compact ? 28.0 : 32.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideActions =
            (widget.leading == null ? 0 : 1) +
            (widget.trailing == null ? 0 : 1);
        final groupWidth = restingWidths.reduce((a, b) => a + b);
        final available =
            constraints.maxWidth -
            sideActions * (_sideActionWidth + _gap) -
            2 * _gap;
        var widths = [...restingWidths];
        // The mini pair and the computer's group keep their size.
        final adapts = !mini && !dense && constraints.hasBoundedWidth;
        if (adapts && available < groupWidth) {
          // Narrow phones: previous/next keep a 48dp target and play-pause
          // absorbs the remaining shortfall.
          final side = math.max(
            _minTarget,
            restingWidths.first * available / groupWidth,
          );
          widths = [side, math.max(_minTarget, available - 2 * side), side];
        } else if (adapts && widget.fill) {
          final scale = available / groupWidth;
          widths = [for (final width in restingWidths) width * scale];
        }
        final factors = [1.0, 1.0, 1.0];
        final pressed = pressedIndex;
        if (pressed != null) {
          // Neighbours give up exactly what the pressed button gains.
          final growth = restingWidths[pressed] * squishRatio;
          // An empty slot of the mini pair has no width to give.
          final neighbours = [pressed - 1, pressed + 1]
              .where(
                (index) =>
                    index >= 0 &&
                    index < widths.length &&
                    restingWidths[index] > 0,
              )
              .toList();
          factors[pressed] += squishRatio;
          for (final index in neighbours) {
            factors[index] -= growth / neighbours.length / restingWidths[index];
          }
        }
        final scheme = widget.colorScheme;
        final sideBackground = widget.sideFill ?? scheme.secondaryContainer;
        final sideForeground = widget.sideFill == null
            ? scheme.onSecondaryContainer
            : scheme.onSurface;
        final playIcon = widget.loading
            ? AppLoadingIndicator(
                size: dense ? 20 : 32,
                color: scheme.onSurfaceVariant,
              )
            : null;
        final buttons = [
          _button(
            tooltip: widget.previousTooltip,
            icon: widget.previousIcon ?? const AppIcon(Icons.skip_previous),
            iconSize: sideIconSize,
            round: false,
            background: sideBackground,
            foreground: sideForeground,
            onPressed: widget.onPrevious,
          ),
          _button(
            tooltip: widget.playTooltip,
            // One glyph slot, so the swap can show the old glyph leaving.
            icon:
                playIcon ??
                GlyphSwap(
                  value: widget.playing,
                  child: AppIcon(
                    widget.playing ? Icons.pause : Icons.play_arrow,
                  ),
                ),
            selected: widget.playing,
            iconSize: mini || dense ? 24 : (compact ? 32 : 40),
            round: true,
            background: scheme.primary,
            foreground: scheme.onPrimary,
            onPressed: widget.loading ? null : widget.onPlayPause,
          ),
          _button(
            tooltip: widget.nextTooltip,
            icon:
                widget.nextIcon ??
                const QueueEndNudge(child: AppIcon(Icons.skip_next)),
            iconSize: sideIconSize,
            round: false,
            background: sideBackground,
            foreground: sideForeground,
            onPressed: widget.onNext,
          ),
        ];
        final motion = pressMotion;
        // Spring only the press proportions. Resizing follows the parent
        // directly instead of restarting a width spring on every frame.
        return TweenAnimationBuilder<_SlotWidths>(
          tween: _SlotWidthsTween(end: (factors[0], factors[1], factors[2])),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, slots, _) {
            var previous = widths[0] * slots.$1;
            var play = widths[1] * slots.$2;
            var next = widths[2] * slots.$3;
            final total = previous + play + next;
            final restingTotal = widths.reduce((a, b) => a + b);
            if (total > 0 && total != restingTotal) {
              final scale = restingTotal / total;
              previous *= scale;
              play *= scale;
              next *= scale;
            }
            return Row(
              textDirection: TextDirection.ltr,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.leading case final leading?) ...[
                  leading,
                  const SizedBox(width: _gap),
                ],
                if (!mini) ...[
                  _slot(0, previous, height, buttons[0]),
                  const SizedBox(width: _gap),
                ],
                _slot(1, play, height, buttons[1]),
                if (!alone) ...[
                  const SizedBox(width: _gap),
                  _slot(2, next, height, buttons[2]),
                ],
                if (widget.trailing case final trailing?) ...[
                  const SizedBox(width: _gap),
                  trailing,
                ],
              ],
            );
          },
        );
      },
    );
  }

  @override
  bool slotEnabled(int index) => switch (index) {
    0 => !widget.mini && widget.onPrevious != null,
    1 => !widget.loading && widget.onPlayPause != null,
    _ => (!widget.mini || widget.showNext) && widget.onNext != null,
  };

  Widget _slot(int index, double width, double height, Widget child) =>
      pressSlot(
        index,
        SizedBox(
          width: math.max(0, width),
          height: height,
          child: widget.wrapButton?.call(index, child) ?? child,
        ),
      );

  Widget _button({
    required String tooltip,
    required Widget icon,
    bool? selected,
    required double iconSize,
    required bool round,
    required Color background,
    required Color foreground,
    required VoidCallback? onPressed,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return withIconButtonVariant(
      context,
      IconButton.filled(
        icon: icon,
        iconSize: iconSize,
        isSelected: selected,
        tooltip: tooltip,
        onPressed: onPressed,
        style: expressiveFill(scheme, foreground, background).copyWith(
          // The animated slot owns the whole target, including its width.
          minimumSize: const WidgetStatePropertyAll(Size.zero),
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          sizeVariant: widget.dense || widget.mini
              ? ButtonSizeVariant.small
              : widget.compact
              ? ButtonSizeVariant.medium
              : ButtonSizeVariant.large,
          shapeVariant: round
              ? ButtonShapeVariant.round
              : ButtonShapeVariant.square,
        ),
      ),
      expressive: materialExpressiveEnabled(context),
    );
  }
}

/// Relative widths of the previous, play-pause and next slots while pressed.
typedef _SlotWidths = (double, double, double);

class _SlotWidthsTween extends Tween<_SlotWidths> {
  _SlotWidthsTween({super.end});

  @override
  _SlotWidths lerp(double t) {
    final (b0, b1, b2) = begin!;
    final (e0, e1, e2) = end!;
    return (b0 + (e0 - b0) * t, b1 + (e1 - b1) * t, b2 + (e2 - b2) * t);
  }
}
