import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/widgets/control_surface.dart';

/// Text input for Material dialogs, sheets and settings. Expressive builds use
/// the M3E text field; Mornye and reduced motion keep the plain field with
/// [decoration], so their existing look is unchanged.
///
/// Inputs that disable autocorrect stay on plain fields because the M3E field
/// cannot honor that option. Credentials also keep their dedicated fields.
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.leading,
    this.errorText,
    this.decoration,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.maxLines = 1,
    this.maxLength,
    this.autofocus = false,
    this.outlined = false,
    this.onChanged,
    this.onSubmitted,
    this.validator,
    this.scrollPadding = const EdgeInsets.all(20),
    this.autocorrect = true,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final Widget? leading;
  final String? errorText;

  /// Plain-field decoration. Defaults to [label], [hint], [leading] and
  /// [errorText] on the theme's input decoration.
  final InputDecoration? decoration;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final int? maxLines;
  final int? maxLength;
  final bool autofocus;

  /// Outlined rather than filled container in the expressive style.
  final bool outlined;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Validates inside an enclosing [Form], like [TextFormField].
  final FormFieldValidator<String>? validator;

  /// Keyboard reveal margin of the plain field.
  final EdgeInsets scrollPadding;

  /// False keeps the plain field so keyboard correction stays disabled.
  final bool autocorrect;

  @override
  Widget build(BuildContext context) {
    if (!materialExpressiveEnabled(context) || !autocorrect) {
      return _plainField();
    }
    if (validator != null) return _ExpressiveTextFormField(field: this);
    return _expressiveField();
  }

  Widget _expressiveField({
    TextEditingController? fieldController,
    String? formError,
    ValueChanged<String>? onChanged,
    FocusNode? formFocusNode,
  }) => MaterialExpressiveScope(
    child: _ShownFieldFill(
      child: M3ETextField(
        // The dependency retains its initial controller for its lifetime.
        key: ObjectKey(fieldController ?? controller),
        controller: fieldController ?? controller,
        label: label,
        placeholder: hint,
        leading: leading,
        errorText: formError ?? errorText,
        variant: outlined
            ? M3ETextFieldVariant.outlined
            : M3ETextFieldVariant.filled,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        inputFormatters: inputFormatters,
        maxLines: maxLines,
        maxLength: maxLength,
        autofocus: autofocus,
        onChanged: onChanged ?? this.onChanged,
        onSubmitted: onSubmitted,
        focusNode: formFocusNode,
        onTapOutside: formFocusNode != null ? (_) {} : null,
      ),
    ),
  );

  Widget _plainField() {
    final base =
        this.decoration ??
        InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: leading,
          errorText: errorText,
        );
    // A long error wraps instead of ending in an ellipsis.
    final decoration = base.errorMaxLines == null
        ? base.copyWith(errorMaxLines: 6)
        : base;
    if (validator != null) {
      return _PlainTextFormField(field: this, decoration: decoration);
    }
    return TextField(
      controller: controller,
      decoration: decoration,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      inputFormatters: inputFormatters,
      maxLines: maxLines,
      maxLength: maxLength,
      autofocus: autofocus,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      scrollPadding: scrollPadding,
      autocorrect: autocorrect,
    );
  }
}

/// Gives the field a fill that shows where its own is the dialog's or the
/// box's colour, as in a light dialog.
class _ShownFieldFill extends StatelessWidget {
  const _ShownFieldFill({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final fill = restingFieldFill(context, strong: true);
    if (fill == theme.colorScheme.surfaceContainerHighest) return child;
    return M3ETheme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(surfaceContainerHighest: fill),
      ),
      child: child,
    );
  }
}

class _PlainTextFormField extends StatefulWidget {
  const _PlainTextFormField({required this.field, required this.decoration});

  final AppTextField field;
  final InputDecoration decoration;

  @override
  State<_PlainTextFormField> createState() => _PlainTextFormFieldState();
}

class _PlainTextFormFieldState extends State<_PlainTextFormField> {
  final _fieldKey = GlobalKey<FormFieldState<String>>();

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    return TextFormField(
      key: _fieldKey,
      controller: field.controller,
      decoration: widget.decoration,
      keyboardType: field.keyboardType,
      textInputAction: field.textInputAction,
      inputFormatters: field.inputFormatters,
      maxLines: field.maxLines,
      maxLength: field.maxLength,
      autofocus: field.autofocus,
      onChanged: (value) {
        // An error shown follows the typing instead of waiting for submit.
        final state = _fieldKey.currentState;
        if (state != null && state.hasError) state.validate();
        field.onChanged?.call(value);
      },
      onFieldSubmitted: field.onSubmitted,
      validator: field.validator,
      scrollPadding: field.scrollPadding,
      autocorrect: field.autocorrect,
    );
  }
}

class _ExpressiveTextFormField extends FormField<String> {
  _ExpressiveTextFormField({required this.field})
    : super(
        initialValue: field.controller?.text ?? '',
        validator: field.validator,
        builder: (state) => field._expressiveField(
          fieldController: (state as _ExpressiveTextFormFieldState)._controller,
          formError: state.errorText,
          // The button that submits the form is outside the field: a
          // rejected value must leave the cursor and keyboard in place.
          formFocusNode: state._focusNode,
          onChanged: (value) {
            state.didChange(value);
            // An error shown follows the typing instead of waiting for
            // submit.
            if (state.hasError) state.validate();
            field.onChanged?.call(value);
          },
        ),
      );

  final AppTextField field;

  @override
  FormFieldState<String> createState() => _ExpressiveTextFormFieldState();
}

class _ExpressiveTextFormFieldState extends FormFieldState<String> {
  late TextEditingController _controller;
  final _focusNode = FocusNode();

  @override
  bool validate() {
    final valid = super.validate();
    // The submit button takes focus when pressed, which would close the
    // keyboard under the error: the field asks for it back.
    if (!valid && _focusNode.hasFocus) _focusNode.requestFocus();
    return valid;
  }

  @override
  _ExpressiveTextFormField get widget =>
      super.widget as _ExpressiveTextFormField;

  @override
  void initState() {
    super.initState();
    _controller = widget.field.controller ?? TextEditingController(text: value);
  }

  @override
  void didUpdateWidget(_ExpressiveTextFormField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.field.controller != widget.field.controller) {
      final previous = _controller;
      _controller =
          widget.field.controller ??
          TextEditingController.fromValue(previous.value);
      if (oldWidget.field.controller == null) previous.dispose();
      setValue(_controller.text);
    }
  }

  @override
  void reset() {
    _controller.text = widget.initialValue ?? '';
    super.reset();
  }

  @override
  void dispose() {
    if (widget.field.controller == null) _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }
}
