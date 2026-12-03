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
    required Widget this.icon,
    required String this.title,
    this.message,
    this.messageColor,
    this.body,
    this.actions = const [],
    this.leadingActions = const [],
  }) : titleChild = null,
       messageChild = null;

  /// The shared alert dialog's layout: any [title] and [message] widgets in
  /// the title and message styles, and no icon slot when [icon] is null.
  const DesktopAlertPanel.widgets({
    super.key,
    this.icon,
    Widget? title,
    Widget? message,
    this.actions = const [],
  }) : title = null,
       titleChild = title,
       message = null,
       messageChild = message,
       messageColor = null,
       body = null,
       leadingActions = const [];

  final Widget? icon;
  final String? title;
  final Widget? titleChild;
  final String? message;
  final Widget? messageChild;

  /// Null keeps the message gray; an error passes its own color.
  final Color? messageColor;
  final Widget? body;
  final List<Widget> actions;
  final List<Widget> leadingActions;

  /// The icon slot's side, which the text column starts after.
  static const double iconSize = 48;
  static const double _gap = 16;

  /// A text field in the panel: a thin rim ringed in the accent while it
  /// has focus, with a small gray label on the rim.
  static InputDecorationTheme _compactField(ThemeData theme) {
    final colors = theme.colorScheme;
    final rim = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(
        color: colors.onSurface.withValues(alpha: 0.18),
        width: 0.5,
      ),
    );
    final note = TextStyle(fontSize: 11, color: colors.onSurfaceVariant);
    return InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: theme.brightness == Brightness.light
          ? Colors.white
          : colors.onSurface.withValues(alpha: 0.05),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      labelStyle: note.copyWith(fontSize: 13),
      floatingLabelStyle: note,
      hintStyle: note.copyWith(fontSize: 13),
      helperStyle: note,
      counterStyle: note,
      errorStyle: note.copyWith(color: colors.error),
      border: rim,
      enabledBorder: rim,
      disabledBorder: rim,
      focusedBorder: rim.copyWith(
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
      errorBorder: rim.copyWith(
        borderSide: BorderSide(color: colors.error, width: 1),
      ),
      focusedErrorBorder: rim.copyWith(
        borderSide: BorderSide(color: colors.error, width: 2),
      ),
    );
  }

  /// Phone text sizes brought down to the panel's: 13 pt fields and titles,
  /// 12 pt body text, 11 pt small print. Display sizes stay.
  static TextTheme _compactText(TextTheme text) => text.copyWith(
    titleLarge: text.titleLarge?.copyWith(fontSize: 13),
    titleMedium: text.titleMedium?.copyWith(fontSize: 13),
    titleSmall: text.titleSmall?.copyWith(fontSize: 13),
    bodyLarge: text.bodyLarge?.copyWith(fontSize: 13),
    bodyMedium: text.bodyMedium?.copyWith(fontSize: 12),
    bodySmall: text.bodySmall?.copyWith(fontSize: 11),
    labelLarge: text.labelLarge?.copyWith(fontSize: 12),
    labelMedium: text.labelMedium?.copyWith(fontSize: 11),
    labelSmall: text.labelSmall?.copyWith(fontSize: 11),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final titleStyle = theme.textTheme.titleSmall?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      height: 1.3,
      color: colors.onSurface,
    );
    final messageStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11,
      height: 1.35,
      color: messageColor ?? colors.onSurfaceVariant,
    );
    final hasTitle = title != null || titleChild != null;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title case final title?)
          Text(title, style: titleStyle)
        else if (titleChild case final title?)
          DefaultTextStyle.merge(style: titleStyle, child: title),
        if (message case final message?) ...[
          const SizedBox(height: 4),
          Text(message, style: messageStyle),
        ] else if (messageChild case final message?) ...[
          // Text sits close under the title; a field or a list gets room.
          if (hasTitle)
            SizedBox(
              height: message is Text || message is SelectableText ? 4 : 10,
            ),
          Theme(
            data: theme.copyWith(
              textTheme: _compactText(theme.textTheme),
              inputDecorationTheme: _compactField(theme),
            ),
            child: DefaultTextStyle.merge(
              // Without a title the content is the alert's only line.
              style: hasTitle
                  ? messageStyle
                  : titleStyle?.copyWith(fontWeight: FontWeight.w400),
              child: SizedBox(width: double.infinity, child: message),
            ),
          ),
        ],
        if (body case final body?) ...[const SizedBox(height: 12), body],
      ],
    );
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: desktopAlertPanelWidth),
        child: MornyeGlassPanel.overlay(
          radius: 16,
          tintOpacity: MornyeGlassPanel.desktopPanelTint,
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
                        if (icon case final icon?) ...[
                          SizedBox.square(
                            dimension: iconSize,
                            child: Center(
                              child: IconTheme.merge(
                                data: IconThemeData(
                                  size: 32,
                                  color: colors.primary,
                                ),
                                child: icon,
                              ),
                            ),
                          ),
                          const SizedBox(width: _gap),
                        ],
                        Expanded(child: text),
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

  // Wraps instead of overflowing when a panel carries many buttons.
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 12,
    runSpacing: 8,
    children: buttons,
  );
}

/// The app's mark in the accent, the icon of an alert panel that has none.
class DesktopAlertAppMark extends StatelessWidget {
  const DesktopAlertAppMark({super.key});

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/logo-transparent.png',
    width: 44,
    height: 44,
    color: Theme.of(context).colorScheme.primary,
    fit: BoxFit.contain,
  );
}
