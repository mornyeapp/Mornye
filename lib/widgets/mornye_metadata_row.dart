import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_group.dart' show SettingsSectionHeader;

/// A quiet label over one group of [rows] on a Mornye phone or tablet, on
/// the translucent fill that reads on a page as well as on a glass sheet.
class MornyeFactSection extends StatelessWidget {
  const MornyeFactSection({super.key, required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    // On the row text.
    final inset = EdgeInsets.symmetric(horizontal: context.tokens.gapLg);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: inset,
          child: SettingsSectionHeader(title: title, horizontalInset: false),
        ),
        Material(
          color: MornyeTheme.controlFill(context),
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: inset,
            child: DividerTheme(
              data: DividerTheme.of(
                context,
              ).copyWith(color: MornyeTheme.metadataDividerColor(context)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The row under a [MornyeFactSection]'s facts that does something with
/// them, in the accent color.
class MornyeFactAction extends StatelessWidget {
  const MornyeFactAction({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.symmetric(vertical: context.tokens.rowPaddingVCompact),
    minimumSize: Size.square(context.tokens.minTouchTarget),
    alignment: AlignmentDirectional.centerStart,
    onPressed: onPressed,
    child: Text(
      label,
      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

/// A label with its value at the trailing end, as in an iOS value cell. A
/// value too long to share the line goes under its label.
class MornyeMetadataRow extends StatelessWidget {
  const MornyeMetadataRow({
    super.key,
    required this.label,
    required this.value,
    this.showDivider = true,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });

  final String label;
  final String value;
  final bool showDivider;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final style = theme.textTheme.bodyLarge;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: tokens.rowPaddingVCompact),
            child: Row(
              spacing: tokens.gapMd,
              children: [
                Expanded(
                  child: OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    spacing: tokens.gapLg,
                    overflowSpacing: 2,
                    children: [
                      Text(label, style: style),
                      Text(
                        value,
                        style: style?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
        if (showDivider) const Divider(height: 0.5),
      ],
    );
    if (onTap == null && onLongPress == null) return content;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(8),
      child: content,
    );
  }
}
