import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/mornye_chrome.dart';

/// Widest a Mornye computer alert panel gets.
const double desktopAlertPanelWidth = 440;

/// An alert panel on a Mornye computer: [icon] at the top left, a bold
/// 13 pt [title], an 11 pt gray [message], [body] below, and push buttons
/// along the bottom with [actions] at the right and [leadingActions] at the
/// left. The last of [actions] is the default one.
class DesktopAlertPanel extends StatelessWidget {
  const DesktopAlertPanel({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.messageColor,
    this.body,
    this.actions = const [],
    this.leadingActions = const [],
  });

  final Widget icon;
  final String title;
  final String? message;

  /// Null keeps the message gray; an error passes its own color.
  final Color? messageColor;
  final Widget? body;
  final List<Widget> actions;
  final List<Widget> leadingActions;

  /// The icon slot's side, which the text column starts after.
  static const double iconSize = 48;
  static const double _gap = 16;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: desktopAlertPanelWidth),
        child: MornyeGlassPanel.overlay(
          radius: 16,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox.square(
                          dimension: iconSize,
                          child: Center(child: icon),
                        ),
                        const SizedBox(width: _gap),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  height: 1.3,
                                  color: colors.onSurface,
                                ),
                              ),
                              if (message case final message?) ...[
                                const SizedBox(height: 4),
                                Text(
                                  message,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    height: 1.35,
                                    color:
                                        messageColor ?? colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              if (body case final body?) ...[
                                const SizedBox(height: 12),
                                body,
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (actions.isNotEmpty || leadingActions.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 8,
                    children: [_ButtonRow(leadingActions), _ButtonRow(actions)],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ButtonRow extends StatelessWidget {
  const _ButtonRow(this.buttons);

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (index, button) in buttons.indexed) ...[
        if (index > 0) const SizedBox(width: 12),
        button,
      ],
    ],
  );
}
