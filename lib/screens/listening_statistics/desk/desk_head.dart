import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart'
    show desktopShortcutLabel;
import 'package:mornye/widgets/desktop/desktop_selection.dart'
    show isContextMenuKey;
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// The small round buttons beside the periods.
ButtonStyle deskRoundStyle(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  final card = settingsGroupColor(context);
  return ButtonStyle(
    backgroundColor: WidgetStatePropertyAll(card),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? colors.onSurface.withValues(alpha: .38)
          : colors.onSurface,
    ),
  );
}

/// Grows its child in and out of place. What is on its way out can no longer
/// be reached.
class DeskReveal extends StatefulWidget {
  const DeskReveal({
    super.key,
    required this.visible,
    required this.child,
    this.from = .8,
  });

  final bool visible;
  final double from;
  final Widget child;

  @override
  State<DeskReveal> createState() => _DeskRevealState();
}

class _DeskRevealState extends State<DeskReveal> {
  late Widget _child = widget.child;

  @override
  void didUpdateWidget(DeskReveal old) {
    super.didUpdateWidget(old);
    // Its words stay as they were while it leaves.
    if (widget.visible) _child = widget.child;
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.visible;
    final move = AppMotion.spatialFast(context, _still);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: visible ? 1 : 0),
      duration: move.duration,
      curve: move.curve,
      builder: (context, shown, child) => Visibility(
        visible: visible || shown > .01,
        maintainState: true,
        maintainSize: true,
        maintainAnimation: true,
        child: Opacity(
          opacity: shown.clamp(0, 1),
          child: Transform.scale(
            scale: widget.from + (1 - widget.from) * shown,
            child: child,
          ),
        ),
      ),
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeFocus(
          excluding: !visible,
          child: ExcludeSemantics(excluding: !visible, child: _child),
        ),
      ),
    );
  }
}

/// 7 days, 30 days and the year, and the month opened out of it as a fourth.
class DeskPeriods extends StatelessWidget {
  const DeskPeriods({
    super.key,
    required this.selected,
    required this.year,
    required this.month,
    required this.onSelected,
    this.width,
  });

  final ListeningSpan selected;

  /// The year the third one stands for.
  final int year;

  /// The name of the opened month, or of the last one while it leaves.
  final String month;
  final ValueChanged<ListeningSpan> onSelected;

  /// The width they share, or null to be as wide as their words.
  final double? width;

  static const double height = 40;
  static const double _gap = 3;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final style = theme.textTheme.labelLarge!.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final labels = {
      ListeningSpan.week: l10n.listeningStatsDays(7),
      ListeningSpan.thirtyDays: l10n.listeningStatsDays(30),
      ListeningSpan.year: '$year',
      ListeningSpan.month: month,
    };
    double natural(String label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return math.max(86, width + 32);
    }

    final widths = {
      for (final MapEntry(:key, :value) in labels.entries)
        key: width == null
            ? natural(value) + (key == ListeningSpan.month ? 14 : 0)
            : 0.0,
    };
    final move = AppMotion.spatial(context, _still);
    final open = selected == ListeningSpan.month;
    final tall = heightOf(context);
    final buttons = {
      for (final MapEntry(:key, :value) in labels.entries)
        key: _DeskPeriod(
          label: value,
          tooltip: switch (key) {
            ListeningSpan.week => l10n.desktopShortcutTooltip(
              l10n.listeningStatsLastDays(7),
              '1',
            ),
            ListeningSpan.thirtyDays => l10n.desktopShortcutTooltip(
              l10n.listeningStatsLastDays(30),
              '2',
            ),
            ListeningSpan.year => l10n.desktopShortcutTooltip('$year', '3'),
            ListeningSpan.month => null,
          },
          style: style,
          selected: key == selected,
          first: key == ListeningSpan.week,
          last: open ? key == ListeningSpan.month : key == ListeningSpan.year,
          onTap: () => onSelected(key),
        ),
    };
    return Semantics(
      container: true,
      label: l10n.listeningStats,
      child: SizedBox(
        height: tall,
        width: width,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: open ? 1 : 0),
          duration: move.duration,
          curve: move.curve,
          builder: (context, opened, _) {
            final along = math.max(0.0, opened);
            final shared = width == null
                ? null
                : math.max(0.0, (width! - _gap * (2 + along)) / (3 + along));
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final MapEntry(:key, value: button) in buttons.entries)
                  if (key != ListeningSpan.month) ...[
                    if (key != ListeningSpan.week) const SizedBox(width: _gap),
                    SizedBox(width: shared ?? widths[key], child: button),
                  ] else if (along > .01) ...[
                    SizedBox(width: _gap * math.min(1, along)),
                    SizedBox(
                      width: (shared ?? widths[key]!) * along,
                      child: ExcludeFocus(
                        excluding: !open,
                        child: ExcludeSemantics(
                          excluding: !open,
                          child: button,
                        ),
                      ),
                    ),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }

  static double heightOf(BuildContext context) =>
      math.max(height, MediaQuery.textScalerOf(context).scale(14.5) * 1.4 + 16);
}

class _DeskPeriod extends StatelessWidget {
  const _DeskPeriod({
    required this.label,
    required this.tooltip,
    required this.style,
    required this.selected,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final String label;
  final String? tooltip;
  final TextStyle style;
  final bool selected;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final card = settingsGroupColor(context);
    final move = AppMotion.spatialFast(context, _still);
    final button = TweenAnimationBuilder<double>(
      tween: Tween(end: selected ? 1 : 0),
      duration: move.duration,
      curve: move.curve,
      builder: (context, chosen, _) {
        final shown = chosen.clamp(0.0, 1.0);
        final round = DeskPeriods.heightOf(context) / 2;
        Radius corner(bool outer) =>
            Radius.circular(outer ? round : 8 + (round - 8) * shown);
        final corners = BorderRadiusDirectional.horizontal(
          start: corner(first),
          end: corner(last),
        ).resolve(Directionality.of(context));
        return Material(
          animationDuration: Duration.zero,
          color: Color.lerp(card, colors.primary, shown),
          borderRadius: corners,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: RoundedRectangleBorder(borderRadius: corners),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: style.copyWith(
                      color: Color.lerp(
                        colors.onSurface,
                        colors.onPrimary,
                        shown,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: tooltip == null
          ? button
          : Tooltip(
              message: tooltip,
              excludeFromSemantics: true,
              child: button,
            ),
    );
  }
}

/// Opens the longest Rewind there is, dressed in three of its covers: a
/// button beside the title, or a card in a narrow window. A right click
/// offers the shorter ones.
class DeskRewindButton extends ConsumerWidget {
  const DeskRewindButton({super.key, required this.periods, this.card = false});

  final List<ListeningRewindPeriod> periods;
  final bool card;

  static const _shapes = [SoftShape.cookie9, SoftShape.flower, SoftShape.sun];

  static double heightOf(BuildContext context, {required bool card}) {
    final scaler = MediaQuery.textScalerOf(context);
    return card
        ? math.max(72, scaler.scale(16) * 1.4 + scaler.scale(14) * 1.4 + 28)
        : math.max(44, scaler.scale(14.5) * 1.4 + 20);
  }

  String _title(BuildContext context, ListeningRewindPeriod period) =>
      period == ListeningRewindPeriod.year
      ? context.l10n.listeningRewindYearTitle('${DateTime.now().year}')
      : '${context.l10n.listeningRewind} · '
            '${listeningRewindPeriodLabel(context, period)}';

  void _menu(BuildContext context, Offset position) => showContextMenu(
    context,
    position: position,
    groups: [
      [
        for (final period in periods.reversed)
          ContextMenuAction(
            icon: Icons.auto_awesome_outlined,
            label: _title(context, period),
            onSelected: () => openListeningRewind(context, period),
          ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final period = periods.last;
    final covers =
        ref.watch(listeningRewindCoversProvider(period)).value ?? const [];
    final several = periods.length > 1;
    final year = period == ListeningRewindPeriod.year;
    final title = Text(
      _title(context, period),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelLarge?.copyWith(
        color: colors.onPrimaryContainer,
        fontSize: card ? 16 : 14.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
    );
    final height = heightOf(context, card: card);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(card ? 24 : height / 2),
    );
    void openMenu() {
      final box = context.findRenderObject()! as RenderBox;
      _menu(context, box.localToGlobal(box.size.bottomLeft(Offset.zero)));
    }

    final button = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (!several || !isContextMenuKey(event)) {
          return KeyEventResult.ignored;
        }
        openMenu();
        return KeyEventResult.handled;
      },
      child: Semantics(
        button: true,
        child: Material(
          color: colors.primaryContainer,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: shape,
            onTap: () => openListeningRewind(context, period),
            onSecondaryTapUp: several
                ? (details) => _menu(context, details.globalPosition)
                : null,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 20,
                  end: card ? 12 : 8,
                ),
                child: Row(
                  mainAxisSize: card ? MainAxisSize.max : MainAxisSize.min,
                  children: [
                    if (card)
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            title,
                            if (year)
                              Text(
                                context.l10n.listeningStatsRewindHint,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.onPrimaryContainer.withValues(
                                    alpha: .85,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      )
                    else
                      Flexible(child: title),
                    const SizedBox(width: 10),
                    _RewindCovers(covers: covers, shapes: _shapes),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return card || !year
        ? button
        : Tooltip(
            message: context.l10n.listeningStatsRewindHint,
            excludeFromSemantics: true,
            child: button,
          );
  }
}

class _RewindCovers extends StatelessWidget {
  const _RewindCovers({required this.covers, required this.shapes});

  final List<String> covers;
  final List<SoftShape> shapes;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final cacheWidth = (40 * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ExcludeSemantics(
      child: SizedBox(
        width: 88,
        height: 40,
        child: Stack(
          children: [
            for (final (index, shape) in shapes.indexed)
              PositionedDirectional(
                start: index * 24,
                top: 0,
                width: 40,
                height: 40,
                child: ClipPath(
                  clipper: SoftShapeClipper(shape),
                  child: ColoredBox(
                    // A rim that keeps the covers apart.
                    color: colors.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(2.5),
                      child: ClipPath(
                        clipper: SoftShapeClipper(shape),
                        child: AnimatedSwitcher(
                          duration: AppMotion.effectsFast(
                            context,
                            _still,
                          ).duration,
                          child: index < covers.length
                              ? SizedBox.expand(
                                  key: ValueKey(covers[index]),
                                  child: PlayerArtwork(
                                    artUri: covers[index],
                                    colorScheme: colors,
                                    cacheWidth: cacheWidth,
                                    iconSize: 14,
                                  ),
                                )
                              : ColoredBox(
                                  color: colors.onPrimaryContainer.withValues(
                                    alpha: .14,
                                  ),
                                  child: const SizedBox.expand(),
                                ),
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
  }
}

/// Earlier and Later.
class DeskArrows extends StatelessWidget {
  const DeskArrows({super.key, required this.onEarlier, required this.onLater});

  final VoidCallback? onEarlier;
  final VoidCallback? onLater;

  @override
  Widget build(BuildContext context) {
    final style = deskRoundStyle(context);
    Widget arrow(String tooltip, IconData icon, VoidCallback? onPressed) =>
        SizedBox.square(
          dimension: 40,
          child: AppIconButton.filledTonal(
            tooltip: tooltip,
            style: style,
            onPressed: onPressed,
            icon: AppIcon(icon),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      // Earlier is on the left in every language, as it is in the bars.
      textDirection: TextDirection.ltr,
      children: [
        arrow(
          context.l10n.listeningStatsEarlier,
          Icons.chevron_left,
          onEarlier,
        ),
        const SizedBox(width: 4),
        arrow(context.l10n.listeningStatsLater, Icons.chevron_right, onLater),
      ],
    );
  }
}

/// "See July" while a month is kept, and the way back to the whole period.
class DeskKeptActions extends StatelessWidget {
  const DeskKeptActions({
    super.key,
    required this.kept,
    required this.month,
    required this.onSeeMonth,
    required this.onLetGo,
  });

  final bool kept;

  /// The month whose days can be opened, or null.
  final String? month;
  final VoidCallback onSeeMonth;
  final VoidCallback onLetGo;

  static const double height = 36;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tall = math.max(
      height,
      MediaQuery.textScalerOf(context).scale(14) * 1.4 + 12,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: DeskReveal(
            visible: month != null,
            child: Semantics(
              button: true,
              child: Material(
                color: colors.secondaryContainer,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: onSeeMonth,
                  child: Tooltip(
                    message: l10n.desktopShortcutTooltip(
                      l10n.listeningStatsSeeMonth(month ?? ''),
                      'Enter',
                    ),
                    excludeFromSemantics: true,
                    child: SizedBox(
                      height: tall,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            l10n.listeningStatsSeeMonth(month ?? ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.onSecondaryContainer,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        DeskReveal(
          visible: kept,
          from: .6,
          child: SizedBox.square(
            dimension: height,
            child: AppIconButton.filledTonal(
              tooltip: l10n.desktopShortcutTooltip(
                l10n.listeningStatsWholePeriod,
                desktopShortcutLabel(
                  const SingleActivator(LogicalKeyboardKey.escape),
                ),
              ),
              style: ButtonStyle(
                padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                backgroundColor: WidgetStatePropertyAll(
                  colors.surfaceContainerHighest,
                ),
                foregroundColor: WidgetStatePropertyAll(colors.onSurface),
              ),
              onPressed: onLetGo,
              icon: const AppIcon(Icons.close, size: 20),
            ),
          ),
        ),
      ],
    );
  }
}
