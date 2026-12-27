import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/sheet_pages.dart';

/// Asks for one line of text in a menu's sheet, or in a step of a
/// [SheetFlow], and answers with it trimmed. Elsewhere the same question is a
/// dialog: `SheetPagesController.takeOver(...) ?? showAppDialog(...)`.
class TextPromptPage extends StatefulWidget {
  const TextPromptPage({
    super.key,
    required this.title,
    this.subtitle,
    required this.confirmLabel,
    this.initialText,
    this.hint,
    this.validator,
    this.keyboardType,
    this.inputFormatters,
    this.maxLines = 1,
    this.maxLength,
    this.autocorrect = true,
  });

  final String title;
  final String? subtitle;
  final String confirmLabel;
  final String? initialText;
  final String? hint;

  /// Says what is wrong with the text, which then is not taken.
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final int? maxLength;
  final bool autocorrect;

  @override
  State<TextPromptPage> createState() => _TextPromptPageState();
}

class _TextPromptPageState extends State<TextPromptPage> {
  // A name is mostly written anew, a note goes on.
  late final _controller = TextEditingController.fromValue(
    switch (widget.initialText ?? '') {
      final text => TextEditingValue(
        text: text,
        selection: TextSelection(
          baseOffset: widget.maxLines == 1 ? 0 : text.length,
          extentOffset: text.length,
        ),
      ),
    },
  );
  final _form = GlobalKey<FormState>();
  SheetPageScope? _scope;

  @override
  void initState() {
    super.initState();
    if (widget.maxLines > 1) _controller.addListener(_edited);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = SheetPageScope.of(context);
  }

  /// A text of several lines is not lost to a tap beside the sheet. One
  /// line is sooner typed again than asked about.
  void _edited() => _scope?.leaves =
      _controller.text.trim() == (widget.initialText ?? '').trim()
      ? null
      : _discards;

  Future<bool> _discards() => showDiscardChangesDialog(context);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState?.validate() != true) return;
    SheetFlow.answer(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final form = SheetPageFrame.of(context);
    final dialog = form == SheetPageForm.dialog;
    // In a dialog it looks like SheetPageAnswers, whose button would take
    // the focus from the field.
    final save = FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: dialog
            ? null
            : Size.fromHeight(form == SheetPageForm.panel ? 40 : 56),
        padding: dialog
            ? EdgeInsets.symmetric(
                horizontal: tokens.gapXl,
                vertical: tokens.gapSm,
              )
            : null,
      ),
      onPressed: _submit,
      child: Text(widget.confirmLabel, textAlign: TextAlign.center),
    );
    return AppBottomSheet(
      title: widget.title,
      subtitle: widget.subtitle,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          tokens.gapLg,
          tokens.gapXs,
          tokens.gapLg,
          tokens.gapLg,
        ),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: _controller,
                autofocus: true,
                hint: widget.hint,
                keyboardType: widget.keyboardType,
                inputFormatters: widget.inputFormatters,
                maxLines: widget.maxLines,
                maxLength: widget.maxLength,
                autocorrect: widget.autocorrect,
                textInputAction: widget.maxLines == 1
                    ? TextInputAction.done
                    : null,
                validator: widget.validator ?? (_) => null,
                onSubmitted: widget.maxLines == 1 ? (_) => _submit() : null,
              ),
              SizedBox(height: tokens.gapLg),
              if (dialog)
                Align(alignment: AlignmentDirectional.centerEnd, child: save)
              else
                save,
            ],
          ),
        ),
      ),
    );
  }
}
