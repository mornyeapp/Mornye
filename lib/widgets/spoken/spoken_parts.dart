import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/editorial_notes.dart';
import 'package:mornye/widgets/album_description.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/pane_head_frost.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;

/// The words [phrase] sets before and after its value, so the value can
/// stand apart from them in any language.
(String, String) wordsAround(String Function(String value) phrase) {
  const mark = '\uFFFC';
  final text = phrase(mark);
  final at = text.indexOf(mark);
  if (at < 0) return ('', text.trim());
  return (text.substring(0, at).trim(), text.substring(at + 1).trim());
}

final _number = RegExp(r'\d[\d.,\u00A0\u202F]*\d|\d');

/// The number in [text] and the words around it, as "3" and "new episodes".
({String before, String number, String after}) splitCount(String text) {
  final match = _number.firstMatch(text);
  if (match == null) return (before: '', number: text, after: '');
  return (
    before: text.substring(0, match.start).trim(),
    number: match.group(0)!,
    after: text.substring(match.end).trim(),
  );
}

/// [phrase] with its value in a heavier weight, as "Go on with **Salt**".
TextSpan emphasized(
  String Function(String value) phrase,
  String value,
  TextStyle emphasis,
) {
  const mark = '\uFFFC';
  final text = phrase(mark);
  final at = text.indexOf(mark);
  if (at < 0) return TextSpan(text: phrase(value));
  return TextSpan(
    children: [
      TextSpan(text: text.substring(0, at)),
      TextSpan(text: value, style: emphasis),
      TextSpan(text: text.substring(at + 1)),
    ],
  );
}

/// What a page counts, large: the time a book has left, the new episodes of
/// a show. Beside a phone's cover each part of [value] has a line of its own;
/// elsewhere it is one line.
class SpokenFigure extends StatelessWidget {
  const SpokenFigure({
    super.key,
    required this.value,
    this.before = '',
    this.after = '',
    this.phoneSize = 35,
    this.size = 34,
  });

  /// "2 h" and "49 min", or a count.
  final List<String> value;

  /// The words around it.
  final String before;
  final String after;
  final double phoneSize;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final stacked = HeroScope.maybeOf(context)?.form == CollectionForm.over;
    final number = (theme.textTheme.headlineMedium ?? const TextStyle())
        .copyWith(
          color: scheme.primary,
          fontSize: stacked ? phoneSize : size,
          fontWeight: FontWeight.w700,
          letterSpacing: -.6,
          height: stacked ? 1.12 : 1.2,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final word = theme.textTheme.titleMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
      fontSize: stacked ? 16 : 17,
    );
    if (stacked) {
      Widget line(String text, TextStyle? style) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: RollingCountText(text, style: style, maxLines: 1),
      );
      return MergeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (before.isNotEmpty) line(before, word),
            for (final part in value) line(part, number),
            if (after.isNotEmpty)
              Text(
                after,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: word?.copyWith(height: 1.2),
              ),
          ],
        ),
      );
    }
    return MergeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: 9,
          children: [
            if (before.isNotEmpty) Text(before, style: word),
            RollingCountText(value.join(' '), style: number, maxLines: 1),
            if (after.isNotEmpty) Text(after, style: word),
          ],
        ),
      ),
    );
  }
}

/// The tools beside the figure, over the foot of the cover: they share the
/// room beside a phone's cover and are [width] wide elsewhere.
class SpokenTools extends StatelessWidget {
  const SpokenTools({super.key, required this.width, required this.children});

  final double width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final fills = HeroScope.maybeOf(context)?.form == CollectionForm.over;
    return Row(
      mainAxisSize: fills ? MainAxisSize.max : MainAxisSize.min,
      spacing: 6,
      children: [
        for (final child in children)
          fills
              ? Expanded(child: child)
              : ConstrainedBox(
                  constraints: BoxConstraints(minWidth: width),
                  child: child,
                ),
      ],
    );
  }
}

/// One of the page's tools, a pill as tall as a button.
class SpokenPill extends StatelessWidget {
  const SpokenPill({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
    this.fill,
    this.ink,
    this.selected,
    this.height = 48,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color? fill;
  final Color? ink;

  /// Makes it a toggle.
  final bool? selected;
  final double height;

  /// Its glyph, its words or both.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onPressed != null;
    final tone = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final color = enabled
        ? ink ?? scheme.onSurface
        : scheme.onSurface.withValues(alpha: .38);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: enabled,
        toggled: selected,
        label: label,
        excludeSemantics: true,
        onTap: onPressed,
        child: ExpressivePressable.tracking(
          enabled: enabled,
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: fill ?? scheme.surfaceContainerHigh),
            duration: tone.duration,
            curve: tone.curve,
            builder: (context, fill, child) => Material(
              color: fill,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
            child: InkWell(
              onTap: onPressed,
              child: SizedBox(
                height: height,
                child: Center(
                  widthFactor: 1,
                  child: IconTheme.merge(
                    data: IconThemeData(color: color, size: 23),
                    child: DefaultTextStyle.merge(
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: color,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      child: child,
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

/// What a page says about its book or show, a few lines that open the whole
/// text.
class SpokenAbout extends StatelessWidget {
  const SpokenAbout({super.key, required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final line = editorialNotesLine(text);
    if (line.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    void open() => showFullDescription(context, title: title, text: text);
    return Semantics(
      button: true,
      label: line,
      onTap: open,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text(
              line,
              maxLines: HeroScope.maybeOf(context)?.form == CollectionForm.over
                  ? 2
                  : 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice of [SpokenChips], with how many rows it leads to.
typedef SpokenChip<T> = ({T value, String label, int? count});

/// What the rows under it show, as a row of buttons joined like the rows
/// are, of which one is on.
class SpokenChips<T> extends StatelessWidget {
  const SpokenChips({
    super.key,
    required this.chips,
    required this.selected,
    required this.onSelected,
  });

  final List<SpokenChip<T>> chips;
  final T selected;
  final ValueChanged<T> onSelected;

  static double get height => isDesktopPlatform ? 40 : 46;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        for (final (index, chip) in chips.indexed)
          _Chip(
            label: chip.label,
            count: chip.count,
            on: chip.value == selected,
            first: index == 0,
            last: index == chips.length - 1,
            onTap: () => onSelected(chip.value),
          ),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.count,
    required this.on,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final String label;
  final int? count;
  final bool on;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final height = SpokenChips.height;
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final count = this.count;
    return Semantics(
      button: true,
      selected: on,
      inMutuallyExclusiveGroup: true,
      label: [label, if (count != null) '$count'].join(' '),
      onTap: onTap,
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: on ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, along, _) {
          final tone = along.clamp(0.0, 1.0);
          final ink = Color.lerp(
            scheme.onSurfaceVariant,
            scheme.onPrimary,
            tone,
          )!;
          Radius corner(bool outer) => Radius.circular(
            math.max(0, outer ? height / 2 : mix(8, height / 2, along)),
          );
          final start = corner(first);
          final end = corner(last);
          return Material(
            // The same spring already moves the corners and changes the ink.
            animationDuration: Duration.zero,
            color: Color.lerp(
              settingsGroupColor(context),
              scheme.primary,
              tone,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadiusDirectional.horizontal(
                start: start,
                end: end,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                height: height,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Center(
                    widthFactor: 1,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 7,
                      children: [
                        Text(
                          label,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (count != null)
                          RollingCountText(
                            '$count',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: ink.withValues(alpha: .75),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// How far an episode was heard.
enum HeardState { fresh, unheard, partly, heard }

/// The play button of an episode, with the minutes it takes. One heard in
/// part has only the slice that is left in colour; one heard has a check.
class MinutesDisc extends StatelessWidget {
  const MinutesDisc({
    super.key,
    required this.state,
    required this.minutes,
    required this.left,
    required this.label,
    required this.onTap,
    this.hovered = false,
    this.radius,
  });

  final HeardState state;

  /// Null without a known length, which leaves a play glyph.
  final int? minutes;

  /// The share still to hear.
  final double left;
  final String label;
  final VoidCallback? onTap;

  /// Shows what a click does in place of the minutes.
  final bool hovered;
  final double? radius;

  static double get sideOnPage => isDesktopPlatform ? 36 : 54;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final side = radius == null ? sideOnPage : radius! * 2;
    final small = side < 44;
    final quiet = scheme.surfaceContainerHighest;
    final (Color fill, Color ink) = switch (state) {
      HeardState.fresh => (scheme.primary, scheme.onPrimary),
      HeardState.unheard => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      HeardState.partly => (quiet, scheme.onPrimaryContainer),
      HeardState.heard => (quiet, scheme.onSurfaceVariant),
    };
    final minutes = this.minutes;
    final Widget face;
    if (hovered || minutes == null && state != HeardState.heard) {
      face = AppIcon(Icons.play_arrow_rounded, size: side * .5, color: ink);
    } else if (state == HeardState.heard) {
      face = AppIcon(Icons.check_rounded, size: side * .42, color: ink);
    } else {
      final unit = splitCount(context.l10n.audiobookMinutes(minutes!));
      face = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            unit.number,
            textScaler: TextScaler.noScaling,
            style: theme.textTheme.labelLarge?.copyWith(
              color: ink,
              fontSize: small ? 13 : 18,
              height: 1.05,
              fontWeight: FontWeight.w700,
              letterSpacing: -.2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (!small)
            Text(
              unit.after.isEmpty ? unit.before : unit.after,
              textScaler: TextScaler.noScaling,
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: ink.withValues(alpha: .85),
                fontSize: 10.5,
                height: 1.1,
              ),
            ),
        ],
      );
    }
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: ExpressivePressable.tracking(
        enabled: onTap != null,
        child: SizedBox.square(
          dimension: side,
          child: CustomPaint(
            painter: _SlicePainter(
              fill: fill,
              slice: state == HeardState.partly
                  ? scheme.primaryContainer
                  : null,
              left: left,
              textDirection: Directionality.of(context),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                customBorder: const CircleBorder(),
                child: Center(
                  child: GlyphSwap(value: (hovered, state), child: face),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlicePainter extends CustomPainter {
  _SlicePainter({
    required this.fill,
    required this.slice,
    required this.left,
    required this.textDirection,
  });

  final Color fill;
  final Color? slice;
  final double left;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final circle = Offset.zero & size;
    canvas.drawOval(circle, Paint()..color = fill);
    final slice = this.slice;
    if (slice == null || left <= 0) return;
    // The part heard is cut from the top, the way a clock goes.
    final heard = (1 - left.clamp(0.04, 1.0)) * math.pi * 2;
    canvas.drawArc(
      circle,
      -math.pi / 2 + (textDirection == TextDirection.rtl ? 0 : heard),
      math.pi * 2 - heard,
      true,
      Paint()..color = slice,
    );
  }

  @override
  bool shouldRepaint(_SlicePainter oldDelegate) =>
      fill != oldDelegate.fill ||
      slice != oldDelegate.slice ||
      left != oldDelegate.left ||
      textDirection != oldDelegate.textDirection;
}

/// What stands over the rows in their own column beside the cover: it stays
/// under the bar while the rows go under it.
class SpokenPaneHead extends StatelessWidget {
  const SpokenPaneHead({super.key, required this.child});

  final Widget child;

  /// How far the head fades over the rows, which start below it at rest.
  static const fade = 18.0;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final head = Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: child,
    );
    return PinnedHeaderSliver(
      child: PaneHeadFrost(
        builder: (context, frost) => frost == null
            ? CustomPaint(painter: _GroundPainter(surface), child: head)
            : Stack(
                clipBehavior: Clip.none,
                children: [
                  frost,
                  // The rows under it take no taps through it.
                  ColoredBox(color: Colors.transparent, child: head),
                ],
              ),
      ),
    );
  }
}

/// The page's own colour behind the head, a little past its sides, and a
/// fade under it.
class _GroundPainter extends CustomPainter {
  _GroundPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const past = 6.0;
    final foot = Rect.fromLTRB(
      -past,
      size.height,
      size.width + past,
      size.height + SpokenPaneHead.fade,
    );
    canvas
      ..drawRect(
        Rect.fromLTRB(-past, 0, size.width + past, size.height + .5),
        Paint()..color = color,
      )
      ..drawRect(
        foot,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(foot),
      );
  }

  @override
  bool shouldRepaint(_GroundPainter oldDelegate) => color != oldDelegate.color;
}

/// Fades [sliver] in where it takes the place of another, as the rows of a
/// new choice of [SpokenChips] do. Give each its own key.
class SpokenFade extends StatefulWidget {
  const SpokenFade({super.key, required this.fades, required this.sliver});

  /// Off for the rows the page opens with.
  final bool fades;
  final Widget sliver;

  @override
  State<SpokenFade> createState() => _SpokenFadeState();
}

class _SpokenFadeState extends State<SpokenFade>
    with SingleTickerProviderStateMixin {
  AnimationController? _fade;
  Animation<double>? _opacity;
  bool _first = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final start = _first && widget.fades;
    _first = false;
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid) ||
        !TickerMode.valuesOf(context).enabled) {
      _fade?.value = 1;
      return;
    }
    if (!start) return;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final fade = _fade = AnimationController(
      vsync: this,
      duration: motion.duration,
    );
    _opacity = fade.drive(CurveTween(curve: motion.curve));
    fade.forward();
  }

  @override
  void dispose() {
    _fade?.dispose();
    super.dispose();
  }

  // The opacity layer can update on its own while the list stays painted.
  @override
  Widget build(BuildContext context) {
    final opacity = _opacity;
    return opacity == null
        ? widget.sliver
        : SliverFadeTransition(opacity: opacity, sliver: widget.sliver);
  }
}

/// A button back to the place before a jump, which comes in over [child]
/// while there is one.
class SpokenReturn extends StatefulWidget {
  const SpokenReturn({
    super.key,
    required this.to,
    required this.label,
    required this.onReturn,
    required this.child,
  });

  final ValueNotifier<Duration?> to;
  final String Function(Duration to) label;
  final VoidCallback onReturn;
  final Widget child;

  @override
  State<SpokenReturn> createState() => _SpokenReturnState();
}

class _SpokenReturnState extends State<SpokenReturn> {
  /// Kept while the button leaves.
  String? _said;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final spatial = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return ValueListenableBuilder(
      valueListenable: widget.to,
      builder: (context, to, child) {
        if (to != null) _said = widget.label(to);
        final label = _said;
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: to == null ? 0 : 1),
          duration: spatial.duration,
          curve: spatial.curve,
          builder: (context, shown, button) {
            final fade = shown.clamp(0.0, 1.0);
            return Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                if (fade < 1) Opacity(opacity: 1 - fade, child: child),
                if (fade > 0)
                  Opacity(
                    key: const ValueKey('return'),
                    opacity: fade,
                    child: Transform.translate(
                      offset: Offset((shown - 1) * 24, 0),
                      child: button,
                    ),
                  ),
              ],
            );
          },
          child: label == null
              ? null
              : IgnorePointer(
                  ignoring: to == null,
                  child: Material(
                    color: scheme.primaryContainer,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.onReturn,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          12,
                          9,
                          16,
                          9,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 7,
                          children: [
                            AppIcon(
                              Icons.undo_rounded,
                              size: 20,
                              color: scheme.onPrimaryContainer,
                            ),
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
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
      },
      child: widget.child,
    );
  }
}

/// Names the rows under it, as the month they came out in.
class SpokenHeading extends StatelessWidget {
  const SpokenHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(6, 18, 6, 10),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// A short line where a list has nothing to show.
class SpokenEmpty extends StatelessWidget {
  const SpokenEmpty({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 36),
      child: Column(
        spacing: 12,
        children: [
          AppIcon(icon, size: 32, color: theme.colorScheme.primary),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
