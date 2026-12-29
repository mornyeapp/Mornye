import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_choice.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_head.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_lists.dart'
    show DeskForm;
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/rolling_time.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;

/// The figure of what is chosen, the line about it, and the controls that
/// choose the period. Only the words follow the pointer.
class DeskPanel extends StatelessWidget {
  const DeskPanel({
    super.key,
    required this.spans,
    required this.choice,
    required this.words,
    required this.form,
    required this.edge,
    required this.width,
    required this.periods,
    required this.arrows,
    required this.onOpenMonth,
  });

  final ListeningSpans spans;
  final DeskChoice choice;
  final ListeningWords words;
  final DeskForm form;
  final double edge;
  final double width;

  /// The periods, as wide as given or as their words.
  final Widget Function(double? width) periods;
  final Widget arrows;
  final ValueChanged<int> onOpenMonth;

  /// Whether the period before can be laid over the bars: thirty days would
  /// be too many lines.
  bool get _compares =>
      spans.before != null &&
      spans.longestBefore > 0 &&
      (spans.chart.window.byMonth ||
          spans.chart.window.span == ListeningSpan.week);

  BarSpan? get _span {
    final shown = choice.shown;
    return shown == null || shown.to >= spans.cells.length ? null : shown;
  }

  Widget _label(BuildContext context) {
    final span = _span;
    final window = spans.chart.window;
    return Semantics(
      liveRegion: true,
      child: Text(
        span == null
            ? words.window(window)
            : words.span(window, span.from, span.to),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          height: 1.375,
          letterSpacing: 0,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  double get _figureSize => form == DeskForm.narrow ? 54 : 60;

  Widget _figure() {
    final span = _span;
    return RollingTime(
      size: _figureSize,
      milliseconds: span == null
          ? spans.chart.summary.milliseconds
          : spans.of(span.from, span.to).milliseconds,
    );
  }

  Widget _details() {
    final span = _span;
    final chart = spans.chart;
    if (span == null) {
      return _DeskDetails(
        text: words.details(chart),
        choice: _compares && words.comparison(chart) != null ? choice : null,
      );
    }
    return _DeskDetails(
      text: words.mostly(
        spans.of(span.from, span.to).tracks.firstOrNull?.track,
      ),
    );
  }

  Widget _kept(BuildContext context) {
    final single = choice.single;
    final chart = spans.chart;
    return DeskKeptActions(
      kept: choice.kept != null,
      month:
          single != null &&
              single < chart.bars.length &&
              chart.window.byMonth &&
              chart.bars[single] > 0
          ? words.bar(chart.window, single)
          : null,
      onSeeMonth: () {
        if (choice.single case final bar?) onOpenMonth(bar);
      },
      onLetGo: choice.letGo,
    );
  }

  Widget _follow(Widget Function(BuildContext context) builder) =>
      ListenableBuilder(
        listenable: choice,
        builder: (context, _) => builder(context),
      );

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final labelHeight = scaler.scale(16) * 1.375;
    // The words that follow the pointer have places of a fixed size, so the
    // rest is neither laid out nor painted again with them.
    final figure = SizedBox(
      width: double.infinity,
      height: RollingTime.heightOf(context, _figureSize),
      child: RepaintBoundary(child: _follow((_) => _figure())),
    );
    final details = SizedBox(
      width: double.infinity,
      height: (scaler.scale(15) * 1.47).ceilToDouble(),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: _follow((_) => _details()),
      ),
    );
    if (form == DeskForm.narrow) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: edge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 14),
            periods(width - edge * 2),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: math.max(40, labelHeight),
              child: _follow(
                (context) => Row(
                  children: [
                    const SizedBox(width: 4),
                    Expanded(child: _label(context)),
                    const SizedBox(width: 8),
                    // The arrows make way for what a kept bar offers.
                    if (choice.kept == null)
                      arrows
                    else
                      Flexible(child: _kept(context)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [figure, details],
              ),
            ),
          ],
        ),
      );
    }
    final wide = form == DeskForm.wide;
    final figures = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          height: labelHeight,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _follow(_label),
          ),
        ),
        figure,
      ],
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (wide) ...[_follow(_kept), const SizedBox(width: 12)],
        RepaintBoundary(child: arrows),
        const SizedBox(width: 12),
        RepaintBoundary(child: periods(null)),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: edge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: figures),
              const SizedBox(width: 16),
              Padding(
                padding: EdgeInsets.only(top: wide ? labelHeight + 8 : 2),
                child: wide
                    ? controls
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          controls,
                          const SizedBox(height: 8),
                          _follow(_kept),
                        ],
                      ),
              ),
            ],
          ),
          details,
        ],
      ),
    );
  }
}

/// The line under the figure. A comparison with the period before is a
/// button: pointing at it lays that period over the bars, a click keeps it.
class _DeskDetails extends StatelessWidget {
  const _DeskDetails({required this.text, this.choice});

  final String text;

  /// Set where the period before can be shown.
  final DeskChoice? choice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final choice = this.choice;
    final style = theme.textTheme.bodyLarge!.copyWith(
      fontSize: 15,
      height: 1.47,
      letterSpacing: 0,
      fontWeight: FontWeight.w500,
      color: choice?.comparing ?? false
          ? colors.onSurface
          : colors.onSurfaceVariant,
    );
    final line = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (choice == null) return line;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(8)),
    );
    return Semantics(
      button: true,
      toggled: choice.keepsComparing,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: shape,
          hoverColor: Colors.transparent,
          onHover: choice.compare,
          onTap: () => choice.keepComparing(!choice.keepsComparing),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // As the lines it stands for.
              Container(
                width: 18,
                height: 4,
                decoration: ShapeDecoration(
                  color: colors.tertiary,
                  shape: const StadiumBorder(),
                ),
              ),
              const SizedBox(width: 9),
              Flexible(child: line),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fades and grows its child in once, when it comes.
class DeskArrival extends StatefulWidget {
  const DeskArrival({super.key, required this.child});

  final Widget child;

  @override
  State<DeskArrival> createState() => _DeskArrivalState();
}

class _DeskArrivalState extends State<DeskArrival> {
  @override
  Widget build(BuildContext context) {
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: fade.duration,
      curve: fade.curve,
      builder: (context, shown, child) =>
          Opacity(opacity: shown.clamp(0, 1), child: child),
      child: widget.child,
    );
  }
}

/// Where the figure and the line under it will stand, while they are read.
class DeskPanelSkeleton extends StatelessWidget {
  const DeskPanelSkeleton({super.key, required this.edge});

  final double edge;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('', style: Theme.of(context).textTheme.titleMedium),
          const SkeletonBox(width: 230, height: 48),
          const SizedBox(height: 16),
          const SkeletonBox(width: 260, height: 16),
          const SizedBox(height: 420),
        ],
      ),
    ),
  );
}
