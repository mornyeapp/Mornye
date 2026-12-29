import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/expressive_button.dart';

/// Something to do, offered by the large buttons at the foot of a page.
class ExpressiveAction {
  const ExpressiveAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;

  /// Null while it cannot be done yet.
  final VoidCallback? onTap;
}

/// The one large button of a page, or a quieter one in its place.
class ExpressiveLeadButton extends StatelessWidget {
  const ExpressiveLeadButton({
    super.key,
    required this.action,
    this.tonal = false,
    this.color,
    this.ink,
  });

  final ExpressiveAction action;
  final bool tonal;

  /// Its own colours, where the page does not have the app's.
  final Color? color;
  final Color? ink;

  @override
  Widget build(BuildContext context) => ExpressiveButton(
    tonal: tonal,
    onPressed: action.onTap == null
        ? null
        : () {
            HapticFeedback.mediumImpact();
            action.onTap!();
          },
    style: ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size.fromHeight(tonal ? 56 : 64)),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      backgroundColor: _whenSet(color),
      foregroundColor: _whenSet(ink),
      iconColor: _whenSet(ink),
      textStyle: tonal
          ? null
          : WidgetStatePropertyAll(
              Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
    ),
    icon: Icon(action.icon, size: tonal ? 20 : 24),
    child: Text(action.label, textAlign: TextAlign.center),
  );
}

WidgetStateProperty<Color>? _whenSet(Color? color) => color == null
    ? null
    : WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? color.withValues(alpha: color.a * .6)
            : color,
      );

/// Two connected buttons with round ends, or one round button.
class ExpressiveButtonPair extends StatelessWidget {
  const ExpressiveButtonPair({
    super.key,
    required this.actions,
    this.color,
    this.ink,
  });

  final List<ExpressiveAction> actions;
  final Color? color;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(28);
    const inner = Radius.circular(8);
    // Large text needs the whole width for one label.
    final stacked = MediaQuery.textScalerOf(context).scale(14) > 19;
    final buttons = [
      for (final (index, action) in actions.indexed)
        ExpressiveButton(
          key: ValueKey(action.icon.codePoint),
          tonal: true,
          onPressed: action.onTap,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size.fromHeight(56)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            backgroundColor: _whenSet(color),
            foregroundColor: _whenSet(ink),
            iconColor: _whenSet(ink),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: stacked
                    ? const BorderRadius.all(round)
                    : BorderRadiusDirectional.horizontal(
                        start: index == 0 ? round : inner,
                        end: index == actions.length - 1 ? round : inner,
                      ),
              ),
            ),
          ),
          icon: Icon(action.icon, size: 20),
          child: Text(
            action.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: buttons,
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 3,
        children: [for (final button in buttons) Expanded(child: button)],
      ),
    );
  }
}
