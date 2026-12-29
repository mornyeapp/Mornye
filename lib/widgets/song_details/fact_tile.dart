import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/on_screen_listener.dart';
import 'package:mornye/widgets/song_details/fact_run.dart';

/// The way the page turned last, 1 to the next song and -1 to the one before:
/// words that change roll that way. Read when they change.
class SongTurn extends InheritedWidget {
  const SongTurn({super.key, required this.step, required super.child});

  final int step;

  static int of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SongTurn>()?.step ?? 1;

  @override
  bool updateShouldNotify(SongTurn oldWidget) => false;
}

/// Words that roll away for the next ones.
class RollingWords extends StatelessWidget {
  const RollingWords(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.step,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;

  /// Overrides the way the page turned.
  final int? step;

  @override
  Widget build(BuildContext context) => StepSwap(
    value: text,
    step: step ?? SongTurn.of(context),
    child: Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    ),
  );
}

/// The text styles of the page's tiles and cards.
abstract final class SongTextStyles {
  static TextStyle _base(BuildContext context) =>
      Theme.of(context).textTheme.bodyLarge ?? const TextStyle();

  static TextStyle value(BuildContext context) => _base(context).copyWith(
    color: Theme.of(context).colorScheme.onSurface,
    fontSize: isDesktopPlatform ? 15 : 16.5,
    height: isDesktopPlatform ? 20 / 15 : 22 / 16.5,
    letterSpacing: -0.1,
    fontWeight: FontWeight.w600,
  );

  static TextStyle label(BuildContext context) => _base(context).copyWith(
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    fontSize: 13,
    height: 18 / 13,
    letterSpacing: 0,
    fontWeight: FontWeight.w400,
  );

  static TextStyle heading(BuildContext context) => _base(context).copyWith(
    color: Theme.of(context).colorScheme.onSurface,
    fontSize: isDesktopPlatform ? 18 : 21,
    height: 1.2,
    letterSpacing: -0.25,
    fontWeight: FontWeight.w700,
  );
}

/// What the page does with a fact that is tapped or held.
@immutable
class FactActions {
  const FactActions({required this.copy, required this.menu});

  final void Function(String value) copy;

  /// Asks how to copy it: at the pointer's place, or in a sheet after a hold.
  final void Function(String label, String value, Offset? position) menu;

  /// The tile of a fact that copies itself. [copied] is what goes to the
  /// clipboard where that differs from the words on the tile.
  FactCell cell(
    Object id,
    String label,
    String value, {
    String? copied,
    bool wide = false,
    Widget? leading,
    Widget? trailing,
    Widget? details,
    VoidCallback? onTap,
  }) => FactCell(
    id,
    FactTile(
      label: label,
      value: value,
      leading: leading,
      trailing: trailing,
      details: details,
      onTap: onTap,
      onCopy: () => copy(copied ?? value),
      onMenu: (position) => menu(label, copied ?? value, position),
    ),
    wide: wide,
  );
}

/// One fact: its value over its name. A tap copies the value, or does
/// [onTap]; a hold or a right click asks for [onMenu].
class FactTile extends StatefulWidget {
  const FactTile({
    super.key,
    required this.label,
    this.value,
    this.details,
    this.leading,
    this.trailing,
    this.onTap,
    this.onCopy,
    this.onMenu,
    this.color,
    this.ink,
    this.above,
  });

  final String label;
  final String? value;

  /// Replaces the label under the value.
  final Widget? details;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Copies the value. The label says so for a moment when it returns.
  final VoidCallback? onCopy;

  /// Asks what to copy: the pointer's place, or null after a hold.
  final void Function(Offset? position)? onMenu;
  final Color? color;
  final Color? ink;

  /// Drawn over the value across the tile, as a barcode's bars.
  final Widget? above;

  static Color fill(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerHigh;

  static Color hoverFill(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerHighest;

  static const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(FactRun.innerRadius)),
  );
  static const pressedShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(FactRun.outerRadius)),
  );

  @override
  State<FactTile> createState() => _FactTileState();
}

class _FactTileState extends State<FactTile> {
  static const _copiedFor = Duration(milliseconds: 1300);

  Timer? _copied;
  bool _hovered = false;

  @override
  void didUpdateWidget(FactTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The next song's fact was not copied.
    if (oldWidget.value != widget.value) _endCopied();
  }

  void _endCopied() {
    _copied?.cancel();
    _copied = null;
  }

  @override
  void dispose() {
    _endCopied();
    super.dispose();
  }

  void _copy() {
    widget.onCopy!();
    if (widget.details != null) return;
    _copied?.cancel();
    setState(() {
      _copied = Timer(_copiedFor, () => setState(_endCopied));
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = widget.value;
    final ink = widget.ink;
    final menu = widget.onMenu;
    final onTap = widget.onTap ?? (widget.onCopy == null ? null : _copy);
    final valueStyle = SongTextStyles.value(context).copyWith(color: ink);
    final labelStyle = SongTextStyles.label(
      context,
    ).copyWith(color: ink?.withValues(alpha: 0.85));
    final copies = widget.onCopy != null && widget.onTap == null;
    Widget body = Row(
      children: [
        if (widget.leading case final leading?) ...[
          leading,
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (value != null) RollingWords(value, style: valueStyle),
              widget.details ??
                  RollingWords(
                    _copied == null ? widget.label : context.l10n.songCopied,
                    style: labelStyle,
                    step: _copied == null ? null : 1,
                  ),
            ],
          ),
        ),
        if (widget.trailing case final trailing?) ...[
          const SizedBox(width: 14),
          trailing,
        ],
      ],
    );
    if (widget.above case final above?) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [above, body],
      );
    }
    body = ConstrainedBox(
      constraints: BoxConstraints(minHeight: isDesktopPlatform ? 62 : 70),
      child: Padding(
        padding: isDesktopPlatform
            ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: body,
      ),
    );
    if (isDesktopPlatform && copies) {
      body = Stack(
        fit: StackFit.passthrough,
        children: [
          body,
          PositionedDirectional(
            end: 10,
            top: 10,
            child: AnimatedOpacity(
              opacity: _hovered ? 1 : 0,
              duration: MotionPace.duration(const Duration(milliseconds: 120)),
              child: AppIcon(
                Icons.content_copy_rounded,
                size: 16,
                color: ink ?? scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
    }
    final fill = widget.color ?? FactTile.fill(context);
    if (onTap == null && menu == null) {
      return Material(color: fill, shape: FactTile.shape, child: body);
    }
    Widget tile = ExpressivePressable(
      color: fill,
      shape: FactTile.shape,
      pressedShape: FactTile.pressedShape,
      pressedScale: 1,
      onTap: onTap,
      onLongPress: menu == null ? null : () => menu(null),
      child: body,
    );
    if (menu != null && isDesktopPlatform) {
      tile = GestureDetector(
        onSecondaryTapUp: (details) => menu(details.globalPosition),
        child: tile,
      );
    }
    if (isDesktopPlatform && copies) {
      tile = MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: tile,
      );
    }
    return MergeSemantics(
      child: Semantics(
        button: true,
        onTapHint: copies ? context.l10n.metadataCopyValue : null,
        child: tile,
      ),
    );
  }
}

/// Where a song stands among its album's: a mark for each, its own longer.
class TrackDial extends StatelessWidget {
  const TrackDial({super.key, required this.number, required this.total});

  final int number;
  final int total;

  /// More marks than this say nothing at a glance.
  static bool shows(int? number, int? total) =>
      number != null &&
      total != null &&
      number >= 1 &&
      total >= 2 &&
      number <= total &&
      total <= 16;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final many = total > 9;
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: many ? 3 : 4,
        children: [
          for (var i = 1; i <= total; i++)
            AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : MotionPace.duration(const Duration(milliseconds: 450)),
              curve: const Cubic(0.3, 1.5, 0.5, 1),
              width: i == number ? (many ? 14 : 19) : (many ? 4 : 5),
              height: 16,
              decoration: BoxDecoration(
                color: i == number
                    ? scheme.primary
                    : scheme.onSurfaceVariant.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

/// A dot that beats at the song's tempo while it plays.
class TempoDot extends StatefulWidget {
  const TempoDot({super.key, required this.bpm, required this.beats});

  final int bpm;
  final bool beats;

  @override
  State<TempoDot> createState() => _TempoDotState();
}

class _TempoDotState extends State<TempoDot> {
  late var _beat = _phase();
  bool _visible = true;
  bool _motion = false;

  bool get _beats => widget.beats && _motion;

  DecorativePhase _phase() => DecorativePhase(
    Duration(microseconds: Duration.microsecondsPerMinute ~/ widget.bpm),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion =
        MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(TempoDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bpm != widget.bpm) {
      _beat.dispose();
      _beat = _phase();
    }
    _sync();
  }

  void _sync() {
    _visible && _beats ? _beat.start() : _beat.stop();
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnScreenListener(
    onChanged: (visible) {
      _visible = visible;
      _sync();
    },
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: 24,
        child: CustomPaint(
          painter: _BeatPainter(
            _beats ? _beat : null,
            Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    ),
  );
}

class _BeatPainter extends CustomPainter {
  _BeatPainter(this.beat, this.color) : super(repaint: beat);

  final DecorativePhase? beat;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Large on the beat, then small until the next one.
    var scale = 1.0;
    if (beat case final pulse?) {
      final fall = Curves.easeOutCubic.transform(
        (pulse.value / 0.7).clamp(0.0, 1.0),
      );
      scale = 1.42 + (0.72 - 1.42) * fall;
    }
    canvas.drawCircle(
      size.center(Offset.zero),
      8 * scale,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BeatPainter oldDelegate) =>
      beat != oldDelegate.beat || color != oldDelegate.color;
}

/// The page's own button in a card: [quiet] once its work is done.
class SongPill extends StatelessWidget {
  const SongPill({
    super.key,
    required this.label,
    required this.onPressed,
    this.quiet = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool quiet;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = quiet || onPressed == null;
    final height = isDesktopPlatform ? 38.0 : 44.0;
    final surface = dim ? FactTile.hoverFill(context) : scheme.primary;
    final change = MaterialMotionScope.allows(context, MaterialMotionTier.mid)
        ? MotionPace.duration(const Duration(milliseconds: 200))
        : Duration.zero;
    Widget words = StepSwap(
      value: label,
      alignment: Alignment.center,
      child: Text(
        label,
        maxLines: 1,
        style: SongTextStyles.value(context).copyWith(
          color: dim ? scheme.onSurface : scheme.onPrimary,
          fontSize: isDesktopPlatform ? 14 : 15,
        ),
      ),
    );
    if (change > Duration.zero) {
      words = AnimatedSize(
        duration: change,
        curve: Curves.easeOutCubic,
        child: words,
      );
    }
    final pill = MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: surface),
          duration: change,
          builder: (context, color, child) => ExpressivePressable(
            color: color,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(height / 2),
            ),
            pressedShape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(13)),
            ),
            onTap: onPressed,
            child: child!,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: height,
              minWidth: isDesktopPlatform ? 82 : 92,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              child: Center(widthFactor: 1, heightFactor: 1, child: words),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? pill : Tooltip(message: tooltip!, child: pill);
  }
}

/// One of the equal buttons at the foot of a run.
class RunButton {
  const RunButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.tooltip,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? tooltip;
}

/// Up to three equal buttons side by side, joined as tiles are. Where their
/// words do not fit one line each, they stand under each other.
class RunButtons extends StatelessWidget {
  const RunButtons({super.key, required this.buttons, this.height, this.color});

  final List<RunButton> buttons;
  final double? height;
  final Color? color;

  /// The room each of the buttons needs for its words on one line.
  List<double> _needs(BuildContext context) {
    final style = _style(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    final needs = [
      for (final button in buttons)
        (painter
                  ..text = TextSpan(text: button.label, style: style)
                  ..layout())
                .width +
            (button.icon == null ? 18 : 45),
    ];
    painter.dispose();
    return needs;
  }

  static TextStyle _style(BuildContext context) => SongTextStyles.value(
    context,
  ).copyWith(fontSize: isDesktopPlatform ? 13 : 14, height: 1.2);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final least = height ?? (isDesktopPlatform ? 44.0 : 52.0);
    Widget button(RunButton button, {bool stacked = false}) {
      final enabled = button.onPressed != null;
      final ink = enabled
          ? scheme.onSurface
          : scheme.onSurface.withValues(alpha: 0.38);
      final face = MergeSemantics(
        child: Semantics(
          button: true,
          enabled: enabled,
          child: ExpressivePressable(
            color: color ?? FactTile.fill(context),
            shape: FactTile.shape,
            pressedShape: FactTile.pressedShape,
            pressedScale: 1,
            onTap: button.onPressed,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: least),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 8,
                  children: [
                    if (button.icon case final icon?)
                      AppIcon(
                        icon,
                        size: 19,
                        color: enabled ? scheme.onSurfaceVariant : ink,
                      ),
                    Flexible(
                      child: StepSwap(
                        value: button.label,
                        alignment: Alignment.center,
                        child: Text(
                          button.label,
                          maxLines: stacked ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: _style(context).copyWith(color: ink),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      return button.tooltip == null
          ? face
          : Tooltip(message: button.tooltip!, child: face);
    }

    final needs = _needs(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth - FactRun.gap * (buttons.length - 1);
        // Too long for one line together, each gets a line of its own.
        if (needs.fold(0.0, (sum, need) => sum + need) > room) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: FactRun.gap,
            children: [for (final item in buttons) button(item, stacked: true)],
          );
        }
        final even = needs.every((need) => need <= room / buttons.length);
        return Row(
          spacing: FactRun.gap,
          children: [
            for (final (index, item) in buttons.indexed)
              Expanded(
                flex: even ? 1 : (needs[index] * 10).ceil(),
                child: button(item),
              ),
          ],
        );
      },
    );
  }
}

/// A section's heading, with its round tools at the end.
class SongSectionHeading extends StatelessWidget {
  const SongSectionHeading(this.title, {super.key, this.note, this.tools});

  final String title;

  /// A quiet word at the end, such as where the lyrics are from.
  final String? note;
  final List<Widget>? tools;

  static double get height => isDesktopPlatform ? 42 : 48;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: height),
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SongTextStyles.heading(context),
              ),
            ),
          ),
          if (note case final note?)
            Expanded(
              child: Container(
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsetsDirectional.only(start: 12, end: 6),
                child: RollingWords(
                  note,
                  maxLines: 1,
                  style: SongTextStyles.label(context),
                ),
              ),
            ),
          ...?tools,
        ],
      ),
    ),
  );
}
