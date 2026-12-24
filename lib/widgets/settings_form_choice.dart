import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart';
import 'package:mornye/widgets/mornye_context_menu.dart'
    show MornyeContextMenu, MornyeMenuAction, showMornyeContextMenu;
import 'package:mornye/widgets/settings_form.dart';

/// A setting with a few choices in the Settings form, as the reference
/// app's "Streaming:" row: the title right-aligned in the label column, a
/// pop-up button on the control column and the note under it. Outside a
/// group's label column the title sits above the button.
class SettingsFormChoiceRow extends StatelessWidget {
  const SettingsFormChoiceRow({
    super.key,
    required this.title,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.note,
    this.footer,
    this.enabled = true,
  });

  final String title;
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final String? note;
  final Widget? footer;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme.bodyLarge!.copyWith(
      fontSize: SettingsFormMetrics.textSize,
      color: theme.colorScheme.onSurface,
    );
    final note = this.note;
    final footer = this.footer;
    return SettingsFormTitledRow(
      title: title,
      enabled: enabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SettingsFormPopUp(
            labels: labels,
            selectedIndex: selectedIndex,
            onChanged: onChanged,
            enabled: enabled,
            semanticLabel: title,
          ),
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              note,
              style: text.copyWith(fontSize: SettingsFormMetrics.noteSize),
            ),
          ],
          if (footer != null) ...[const SizedBox(height: 6), footer],
        ],
      ),
    );
  }
}

/// A control with its title in the form: right-aligned before it as
/// "Title:" in a group's label column, else above it.
class SettingsFormTitledRow extends StatelessWidget {
  const SettingsFormTitledRow({
    super.key,
    required this.title,
    required this.child,
    this.enabled = true,
  });

  final String title;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme.bodyLarge!.copyWith(
      fontSize: SettingsFormMetrics.textSize,
      color: theme.colorScheme.onSurface,
    );
    final labelWidth = SettingsFormLabelColumn.maybeOf(context);
    final besideLabel = labelWidth != null && labelWidth >= 48;
    final column = besideLabel
        ? child
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: text),
              const SizedBox(height: 4),
              child,
            ],
          );
    if (!besideLabel) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: column,
      );
    }
    final label = ExcludeSemantics(
      child: Text(
        context.l10n.settingsFormLabel(title),
        textAlign: TextAlign.end,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: text.copyWith(
          height: 1.25,
          color: enabled
              ? null
              : theme.colorScheme.onSurface.withValues(alpha: 0.45),
        ),
      ),
    );
    const reach = SettingsFormMetrics.labelGap;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      // The label hangs into the room the group leaves before its controls
      // and still counts toward the row's height, so a wrapped one fits.
      child: LayoutBuilder(
        builder: (context, constraints) => OverflowBox(
          minWidth: constraints.maxWidth + labelWidth + reach,
          maxWidth: constraints.maxWidth + labelWidth + reach,
          fit: OverflowBoxFit.deferToChild,
          alignment: AlignmentDirectional.topEnd,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  top: (SettingsFormMetrics.controlHeight - 16.25) / 2,
                ),
                child: SizedBox(width: labelWidth, child: label),
              ),
              const SizedBox(width: reach),
              Expanded(child: column),
            ],
          ),
        ),
      ),
    );
  }
}

/// A pop-up button: the chosen option in a rounded fill with the up and
/// down chevrons, opening the options as a menu when pressed.
class SettingsFormPopUp extends StatefulWidget {
  const SettingsFormPopUp({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.enabled = true,
    this.semanticLabel,
  }) : _outlined = false;

  /// The wider, bordered button used for language selection during setup.
  const SettingsFormPopUp.outlined({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    required this.semanticLabel,
  }) : enabled = true,
       _outlined = true;

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool enabled;
  final String? semanticLabel;
  final bool _outlined;

  @override
  State<SettingsFormPopUp> createState() => _SettingsFormPopUpState();
}

class _SettingsFormPopUpState extends State<SettingsFormPopUp> {
  /// The chosen option's text starts this far into the button, as measured.
  double get _textInset => widget._outlined ? 10 : 12;

  bool _open = false;

  Future<void> _choose(BuildContext button) async {
    if (_open) return;
    setState(() => _open = true);
    // A native pop-up opens with the chosen row over the button and its
    // text on the button's text.
    final box = button.findRenderObject() as RenderBox?;
    final row = widget.selectedIndex.clamp(0, widget.labels.length - 1);
    final anchor = box == null || !box.hasSize
        ? null
        : box.localToGlobal(
                Offset(
                  _textInset - compactMenuCheckedTextStart,
                  (box.size.height - compactMenuRowHeight) / 2 -
                      compactMenuVerticalPadding -
                      row * compactMenuRowHeight,
                ),
              ) &
              Size.zero;
    final chosen = await showMornyeContextMenu<int>(
      context: button,
      anchor: anchor,
      builder: (menuContext) => MornyeContextMenu(
        dense: true,
        groups: [
          [
            for (final (index, label) in widget.labels.indexed)
              MornyeMenuAction(
                icon: null,
                label: label,
                selected: index == widget.selectedIndex,
                onPressed: () => Navigator.pop(menuContext, index),
              ),
          ],
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (chosen != null && chosen != widget.selectedIndex) {
      widget.onChanged(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final index = widget.selectedIndex;
    final label = index >= 0 && index < widget.labels.length
        ? widget.labels[index]
        : '';
    return Semantics(
      button: true,
      enabled: widget._outlined ? null : widget.enabled,
      label: widget.semanticLabel,
      value: label,
      excludeSemantics: true,
      child: Builder(
        builder: (button) => CompactMenuPress(
          onOpen: widget.enabled ? () => _choose(button) : null,
          builder: (context, onPressed) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: _button(context, label),
          ),
        ),
      ),
    );
  }

  Widget _button(BuildContext context, String label) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final outlined = widget._outlined;
    final foreground = outlined
        ? colors.onSurface
        : colors.onSurface.withValues(alpha: widget.enabled ? 1 : 0.35);
    final style = outlined
        ? theme.textTheme.bodyMedium
        : theme.textTheme.bodyLarge;
    final padding = EdgeInsetsDirectional.only(start: _textInset, end: 8);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: outlined
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style?.copyWith(
              fontSize: SettingsFormMetrics.textSize,
              color: foreground,
            ),
          ),
        ),
        SizedBox(width: outlined ? 16 : 12),
        Icon(
          CupertinoIcons.chevron_up_chevron_down,
          size: 12,
          color: outlined ? colors.onSurfaceVariant : foreground,
        ),
      ],
    );
    if (outlined) {
      return Container(
        constraints: BoxConstraints(
          minWidth: 200,
          minHeight: MediaQuery.textScalerOf(context).scale(24),
        ),
        padding: padding,
        decoration: BoxDecoration(
          color: colors.onSurface.withValues(alpha: _open ? 0.08 : 0),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colors.onSurface.withValues(alpha: 0.15)),
        ),
        child: content,
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      child: DecoratedBox(
        decoration: theme.brightness == Brightness.light
            ? settingsFormButtonFace(
                context,
                enabled: widget.enabled,
                held: _open,
              )
            : BoxDecoration(
                color: colors.onSurface.withValues(
                  alpha: !widget.enabled
                      ? 0.04
                      : _open
                      ? 0.13
                      : 0.075,
                ),
                borderRadius: BorderRadius.circular(6),
              ),
        child: SizedBox(
          height: SettingsFormMetrics.controlHeight,
          child: Padding(padding: padding, child: content),
        ),
      ),
    );
  }
}
