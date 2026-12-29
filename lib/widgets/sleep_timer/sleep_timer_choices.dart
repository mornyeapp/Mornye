import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_reading.dart';

/// The flower as a slider for a screen reader, in steps of five minutes.
class SleepFlowerSemantics extends StatelessWidget {
  const SleepFlowerSemantics({
    super.key,
    required this.reading,
    required this.line,
    required this.onStep,
    required this.child,
  });

  final SleepTimerReading reading;

  /// What the timer does, spoken while it has no minutes.
  final String line;
  final ValueChanged<int> onStep;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final minutes = reading.turned ?? reading.minutesLeft;
    final up = SleepTimerReading.step(minutes ?? 0, 1);
    final down = SleepTimerReading.step(minutes ?? 0, -1);
    final rises = up > (minutes ?? 0);
    String spoken(int minutes) => l10n.nowPlayingSleepTimerMinutes(minutes);
    return Semantics(
      container: true,
      slider: true,
      label: l10n.nowPlayingSleepTimer,
      value: minutes == null ? line : spoken(minutes),
      increasedValue: rises ? spoken(up) : null,
      decreasedValue: down >= 5 ? spoken(down) : null,
      onIncrease: rises ? () => onStep(up) : null,
      onDecrease: down >= 5 ? () => onStep(down) : null,
      excludeSemantics: true,
      child: child,
    );
  }
}

/// The line under the flower: when the music stops, or what to do.
class SleepTimerLine extends StatelessWidget {
  const SleepTimerLine(this.text, {super.key, this.quiet = false});

  final String text;

  /// For words that say nothing is set yet.
  final bool quiet;

  static TextStyle? _style(BuildContext context) => Theme.of(
    context,
  ).textTheme.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w600);

  /// The height [text] takes in [width], for a place that keeps it while the
  /// words change.
  static double heightFor(BuildContext context, String text, double width) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _style(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final height = painter.height;
    painter.dispose();
    return math.max(24, height);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 24),
      child: Semantics(
        liveRegion: !quiet,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: _style(context)?.copyWith(
            color: quiet ? scheme.onSurfaceVariant : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// The choices under the sleep timer's flower: four lengths in a row and two
/// ends where the words fit, else two and one.
class SleepTimerChoices extends StatelessWidget {
  const SleepTimerChoices({
    super.key,
    required this.kind,
    required this.mode,
    required this.turning,
    required this.minutes,
    required this.offersItemEnd,
    required this.offersChapterEnd,
    this.dense = false,
    required this.onMinutes,
    required this.onItemEnd,
    required this.onChapterEnd,
    required this.onOff,
  });

  final MediaKind kind;
  final SleepTimerMode mode;

  /// Whether a hand is turning the flower, before it sets anything.
  final bool turning;

  /// The minutes set or turned to.
  final int? minutes;
  final bool offersItemEnd;
  final bool offersChapterEnd;

  /// A computer's lower buttons. Turning off never adds a row there: the
  /// card has another place for it, see [offFitsBeside].
  final bool dense;
  final ValueChanged<int> onMinutes;
  final VoidCallback onItemEnd;
  final VoidCallback onChapterEnd;
  final VoidCallback onOff;

  static const _quick = [15, 30, 45, 60];
  static const _gap = 3.0;

  static bool _fourWide(BuildContext context, double width) =>
      width / 4 >= MediaQuery.textScalerOf(context).scale(14) * 5;

  /// The height of the [dense] rows in [width].
  static double denseHeight(
    BuildContext context,
    double width, {
    required bool offersItemEnd,
    required bool offersChapterEnd,
  }) {
    final ends = offersItemEnd && offersChapterEnd
        ? (_twoWide(context, width) ? 1 : 2)
        : offersItemEnd || offersChapterEnd
        ? 1
        : 0;
    final rows = (_fourWide(context, width) ? 1 : 2) + ends;
    final row = math.max(
      SleepTimerChoice.denseHeight,
      MediaQuery.textScalerOf(context).scale(20) + 8,
    );
    return rows * row + (rows - 1) * _gap;
  }

  static bool _twoWide(BuildContext context, double width) =>
      width / 2 >= MediaQuery.textScalerOf(context).scale(14) * 8.5;

  /// Whether turning it off makes itself room beside the one end offered.
  static bool offFitsBeside(
    BuildContext context,
    double width, {
    required bool offersItemEnd,
    required bool offersChapterEnd,
  }) => offersItemEnd && !offersChapterEnd && _twoWide(context, width);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _rows(
      context,
      fourWide: _fourWide(context, box.maxWidth),
      twoWide: _twoWide(context, box.maxWidth),
      beside: offFitsBeside(
        context,
        box.maxWidth,
        offersItemEnd: offersItemEnd,
        offersChapterEnd: offersChapterEnd,
      ),
    ),
  );

  Widget _rows(
    BuildContext context, {
    required bool fourWide,
    required bool twoWide,
    required bool beside,
  }) {
    final l10n = context.l10n;
    final both = offersItemEnd && offersChapterEnd;
    SleepTimerChoice quick(int value) => SleepTimerChoice(
      key: ValueKey('sleep-timer-$value'),
      label: l10n.nowPlayingSleepTimerShortMinutes(value),
      chosen: minutes == value,
      first: value == _quick.first || !fourWide && value == _quick[2],
      last: value == _quick.last || !fourWide && value == _quick[1],
      dense: dense,
      onTap: () => onMinutes(value),
    );
    final itemEnd = SleepTimerChoice(
      key: const ValueKey('sleep-timer-item-end'),
      icon: kind.isSong ? Icons.music_note_outlined : Icons.bedtime_outlined,
      label: playerSleepEndOfItem(l10n, kind),
      chosen: !turning && mode == SleepTimerMode.endOfItem,
      last: !both || !twoWide,
      dense: dense,
      onTap: onItemEnd,
    );
    final chapterEnd = SleepTimerChoice(
      key: const ValueKey('sleep-timer-chapter-end'),
      icon: Icons.format_list_numbered,
      label: l10n.playerSleepEndOfChapter,
      chosen: !turning && mode == SleepTimerMode.endOfChapter,
      first: !both || !twoWide,
      dense: dense,
      onTap: onChapterEnd,
    );
    SleepTimerChoice off({bool first = true}) => SleepTimerChoice(
      key: const ValueKey('sleep-timer-off'),
      icon: Icons.close,
      label: l10n.nowPlayingSleepTimerTurnOff,
      first: first,
      dense: dense,
      onTap: onOff,
    );
    // Turning it off makes itself room beside a single choice, and has a row
    // of its own under two.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!fourWide)
          for (final pair in const [
            [15, 30],
            [45, 60],
          ]) ...[
            if (pair.first != _quick.first) const SizedBox(height: 3),
            _ChoiceRow(children: [for (final value in pair) quick(value)]),
          ]
        else
          _ChoiceRow(children: [for (final value in _quick) quick(value)]),
        if (beside) ...[
          const SizedBox(height: 3),
          _RoomForOff(
            shown: mode != SleepTimerMode.off || turning,
            choice: itemEnd,
            off: off(first: false),
          ),
        ] else ...[
          if (both && twoWide) ...[
            const SizedBox(height: 3),
            _ChoiceRow(children: [itemEnd, chapterEnd]),
          ] else
            for (final choice in [
              if (offersItemEnd) itemEnd,
              if (offersChapterEnd) chapterEnd,
            ]) ...[
              const SizedBox(height: 3),
              _ChoiceRow(children: [choice]),
            ],
          // It makes the sheet taller, so not under a finger on the flower.
          if (mode != SleepTimerMode.off && !dense) ...[
            const SizedBox(height: 3),
            _ChoiceRow(children: [off()]),
          ],
        ],
      ],
    );
  }
}

/// Choices joined in a row, equally wide.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.children});

  final List<SleepTimerChoice> children;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 3,
      children: [for (final child in children) Expanded(child: child)],
    ),
  );
}

/// [choice] across the row, giving half of it to [off] once [shown].
class _RoomForOff extends StatelessWidget {
  const _RoomForOff({
    required this.shown,
    required this.choice,
    required this.off,
  });

  final bool shown;
  final SleepTimerChoice choice;
  final SleepTimerChoice off;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return LayoutBuilder(
      builder: (context, box) => TweenAnimationBuilder<double>(
        tween: Tween(end: shown ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, value, _) {
          final half = (box.maxWidth - 3) / 2;
          final room = ((half + 3) * value).clamp(0.0, box.maxWidth * .6);
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: choice.joined(value > .5)),
                if (value > .001)
                  SizedBox(
                    width: room,
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: AlignmentDirectional.centerEnd,
                        minWidth: 0,
                        maxWidth: half,
                        // At its full width from the start, uncovered.
                        child: Opacity(
                          opacity: (value * 1.6 - .5).clamp(0.0, 1.0),
                          child: SizedBox(width: half, child: off),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A button under the flower. Its outer corners are round, the ones between
/// two of a row small, and a chosen one is filled and round all over.
class SleepTimerChoice extends StatelessWidget {
  const SleepTimerChoice({
    super.key,
    this.icon,
    required this.label,
    this.chosen = false,
    this.first = true,
    this.last = true,
    this.dense = false,
    required this.onTap,
  });

  final IconData? icon;
  final String label;
  final bool chosen;
  final bool first;
  final bool last;

  /// [denseHeight] high in place of 56.
  final bool dense;
  final VoidCallback onTap;

  static const denseHeight = 40.0;

  SleepTimerChoice joined(bool joined) => SleepTimerChoice(
    key: key,
    icon: icon,
    label: label,
    chosen: chosen,
    first: first,
    last: !joined,
    dense: dense,
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) {
    final height = dense ? denseHeight : 56.0;
    final round = Radius.circular(height / 2);
    const inner = Radius.circular(8);
    return MergeSemantics(
      child: Semantics(
        selected: chosen,
        child: ExpressiveButton(
          tonal: !chosen,
          onPressed: onTap,
          style: ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(0, height)),
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 8, vertical: dense ? 4 : 8),
            ),
            tapTargetSize: dense ? MaterialTapTargetSize.shrinkWrap : null,
            visualDensity: dense ? VisualDensity.standard : null,
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                // The focus ring draws this shape and knows no direction.
                borderRadius: BorderRadiusDirectional.horizontal(
                  start: first || chosen ? round : inner,
                  end: last || chosen ? round : inner,
                ).resolve(Directionality.of(context)),
              ),
            ),
          ),
          icon: icon == null ? null : AppIcon(icon, size: dense ? 18 : 20),
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
