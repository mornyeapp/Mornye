import 'package:material_ui/material_ui.dart';

/// Widest a Mornye computer step panel gets, a panel's reading width.
const double desktopStepPanelWidth = 440;

/// Tallest a Mornye computer step panel gets, so the buttons stay close to
/// the step instead of at the bottom of a tall window.
const double desktopStepPanelHeight = 380;

/// A Mornye computer walkthrough (setup, then the tutorial) as one small
/// centered panel: [body] above, step dots at the bottom left, then
/// [leadingActions], and push buttons at the bottom right with [actions].
class DesktopStepPanel extends StatelessWidget {
  const DesktopStepPanel({
    super.key,
    required this.body,
    required this.step,
    required this.count,
    this.actions = const [],
    this.leadingActions = const [],
  });

  final Widget body;
  final int step;
  final int count;
  final List<Widget> actions;
  final List<Widget> leadingActions;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: desktopStepPanelWidth,
          maxHeight: desktopStepPanelHeight,
        ),
        child: Column(
          children: [
            Expanded(child: body),
            const SizedBox(height: 20),
            Row(
              children: [
                DesktopStepDots(step: step, count: count),
                // The leading buttons give way first in a long language.
                Expanded(
                  child: Row(
                    children: [
                      for (final button in leadingActions) ...[
                        const SizedBox(width: 16),
                        Flexible(child: button),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                for (final (index, button) in actions.indexed) ...[
                  if (index > 0) const SizedBox(width: 12),
                  button,
                ],
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// One step of a [DesktopStepPanel], centered: [leading], a bold title, a
/// gray note and the step's control.
class DesktopStep extends StatelessWidget {
  const DesktopStep({
    super.key,
    required this.leading,
    required this.title,
    required this.message,
    this.titleSize = 17,
    this.child,
  });

  final Widget leading;
  final String title;
  final double titleSize;
  final String message;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              leading,
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: titleSize,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  height: 1.35,
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (child case final child?) ...[
                const SizedBox(height: 20),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A step's 40 pt gray glyph, as the Repo's first form shows.
class DesktopStepGlyph extends StatelessWidget {
  const DesktopStepGlyph(this.icon, {super.key});

  final Widget icon;

  @override
  Widget build(BuildContext context) => IconTheme.merge(
    data: IconThemeData(
      size: 40,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    child: icon,
  );
}

/// Where a walkthrough stands, as small dots: the current step in the
/// accent.
class DesktopStepDots extends StatelessWidget {
  const DesktopStepDots({super.key, required this.step, required this.count});

  final int step;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '${step + 1}/$count',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            Padding(
              padding: EdgeInsetsDirectional.only(end: i < count - 1 ? 6 : 0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == step
                      ? colors.primary
                      : colors.onSurface.withValues(alpha: 0.2),
                ),
                child: const SizedBox.square(dimension: 6),
              ),
            ),
        ],
      ),
    );
  }
}
