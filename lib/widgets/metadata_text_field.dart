import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// Width of the label column of the editor's fields in the desktop info
/// layout.
const double metadataEditorLabelWidth = 110;

/// Corners of the editor's fields and choices.
const double metadataEditorBoxRadius = 14;

Color metadataEditorFieldFill(BuildContext context, ColorScheme cs) {
  if (context.isMornye) return Colors.transparent;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return isDark
      ? Color.alphaBlend(Colors.white.withValues(alpha: 0.05), cs.surface)
      : cs.surface;
}

/// Marks the field that ends a Mornye section, which needs no line under it.
class MetadataLastField extends InheritedWidget {
  const MetadataLastField({
    super.key,
    required this.last,
    required super.child,
  });

  final bool last;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MetadataLastField>()?.last ??
      false;

  @override
  bool updateShouldNotify(MetadataLastField oldWidget) =>
      last != oldWidget.last;
}

class MetadataTextField extends StatelessWidget {
  final ColorScheme colorScheme;
  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboard;
  final int maxLines;
  final List<TextInputFormatter>? inputFormatters;

  /// Whether Mornye writes [label] over the field: not where the section's
  /// title says the same.
  final bool mornyeLabel;

  /// Used by the desktop info layout only.
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final bool autofocus;
  final bool autocorrect;

  const MetadataTextField(
    this.colorScheme,
    this.label,
    this.controller, {
    super.key,
    this.hint,
    this.keyboard,
    this.maxLines = 1,
    this.inputFormatters,
    this.mornyeLabel = true,
    this.onSubmitted,
    this.textInputAction,
    this.autofocus = false,
    this.autocorrect = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = colorScheme;
    if (desktopInfoLayout(context)) {
      // A right-aligned label beside a thin-rimmed field.
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: maxLines > 1
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: metadataEditorLabelWidth,
              child: Padding(
                padding: EdgeInsets.only(top: maxLines > 1 ? 5 : 0),
                child: Text(
                  label,
                  textAlign: TextAlign.end,
                  style: desktopInfoNoteStyle(context),
                ),
              ),
            ),
            const SizedBox(width: desktopInfoLabelGap),
            Expanded(
              child: TextField(
                controller: controller,
                keyboardType: keyboard,
                inputFormatters: inputFormatters,
                maxLines: maxLines,
                minLines: 1,
                onSubmitted: onSubmitted,
                textInputAction: textInputAction,
                autofocus: autofocus,
                autocorrect: autocorrect,
                cursorColor: cs.primary,
                style: desktopInfoValueStyle(context),
                decoration: desktopInfoFieldDecoration(context, hintText: hint),
              ),
            ),
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    final mornye = context.isMornye;
    final last = mornye && MetadataLastField.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mornye || mornyeLabel)
            Padding(
              // A phone lines the label up with the text in the box, and
              // Mornye with the section's edge.
              padding: EdgeInsetsDirectional.only(
                start: materialPhoneLayout(context)
                    ? 16
                    : mornye
                    ? 0
                    : 4,
                bottom: mornye ? 0 : 6,
              ),
              child: ExcludeSemantics(
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
            ),
          Semantics(
            label: label,
            child: mornye
                ? CupertinoTextField(
                    controller: controller,
                    keyboardType: keyboard,
                    inputFormatters: inputFormatters,
                    maxLines: maxLines,
                    placeholder: hint,
                    cursorColor: cs.primary,
                    style: theme.textTheme.bodyLarge,
                    padding: const EdgeInsets.only(top: 6, bottom: 12),
                    decoration: null,
                  )
                : TextField(
                    controller: controller,
                    keyboardType: keyboard,
                    inputFormatters: inputFormatters,
                    minLines: 1,
                    maxLines: maxLines,
                    cursorColor: cs.primary,
                    style: theme.textTheme.bodyLarge,
                    decoration: _boxDecoration(context),
                  ),
          ),
          if (mornye && !last) const Divider(height: 0.5),
        ],
      ),
    );
  }

  /// The box of a choice, outlined while it has focus.
  InputDecoration _boxDecoration(BuildContext context) {
    OutlineInputBorder box(BorderSide side) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(metadataEditorBoxRadius),
      borderSide: side,
    );
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: metadataEditorFieldFill(context, colorScheme),
      isDense: true,
      border: box(BorderSide.none),
      enabledBorder: box(BorderSide.none),
      focusedBorder: box(BorderSide(color: colorScheme.primary, width: 1.5)),
      // Material adds 4 on each side of a filled field.
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    );
  }
}
