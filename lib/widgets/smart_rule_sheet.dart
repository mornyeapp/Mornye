import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/smart_playlist.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/smart_playlist_labels.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Day counts offered beside the field of a rule that counts days back.
const smartRuleDayChoices = [7, 30, 90, 365];

/// Genres and other known values shown under a text rule at once.
const _suggestionLimit = 12;

/// Sets one rule: its field, its condition and the value the condition
/// takes. Returns the rule, or null when the sheet is closed without one.
Future<SmartRule?> showSmartRuleSheet(
  BuildContext context, {
  required List<SmartRuleField> fields,
  SmartRule? rule,
}) => showAppScrollableBottomSheet<SmartRule>(
  context: context,
  title: context.l10n.smartPlaylistRuleTitle,
  builder: (sheetContext, controller) =>
      _SmartRuleForm(fields: fields, rule: rule, controller: controller),
);

class _SmartRuleForm extends StatefulWidget {
  const _SmartRuleForm({
    required this.fields,
    required this.rule,
    required this.controller,
  });

  final List<SmartRuleField> fields;
  final SmartRule? rule;
  final ScrollController controller;

  @override
  State<_SmartRuleForm> createState() => _SmartRuleFormState();
}

class _SmartRuleFormState extends State<_SmartRuleForm> {
  late SmartRuleField _field;
  late SmartRuleOperator _operator;
  final _first = TextEditingController();
  final _second = TextEditingController();

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _field =
        widget.fields.where((f) => f.id == rule?.field).firstOrNull ??
        widget.fields.first;
    _operator =
        _field.operators.where((op) => op.id == rule?.operator).firstOrNull ??
        _field.operators.first;
    if (rule != null && rule.field == _field.id) {
      if (rule.values.isNotEmpty) _first.text = rule.values[0];
      if (rule.values.length > 1) _second.text = rule.values[1];
    }
    _first.addListener(_changed);
    _second.addListener(_changed);
  }

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _setField(SmartRuleField field) {
    if (field.id == _field.id) return;
    final operator =
        field.operators.where((op) => op.id == _operator.id).firstOrNull ??
        field.operators.first;
    // A genre is not a year: values only carry over between like inputs.
    if (operator.input != _operator.input) {
      _first.clear();
      _second.clear();
    }
    setState(() {
      _field = field;
      _operator = operator;
    });
  }

  void _setOperator(SmartRuleOperator operator) {
    if (operator.id == _operator.id) return;
    if (operator.input != _operator.input) _first.clear();
    if (operator.values < 2) _second.clear();
    setState(() => _operator = operator);
  }

  /// Whether [text] can stand as a value of the chosen condition.
  bool _valid(String text) => switch (_operator.input) {
    SmartRuleInput.none => true,
    SmartRuleInput.text => text.isNotEmpty,
    SmartRuleInput.year => switch (int.tryParse(text)) {
      final year? => year > 0 && year < 10000,
      null => false,
    },
    SmartRuleInput.days => (int.tryParse(text) ?? 0) > 0,
  };

  bool get _reversed =>
      _operator.values == 2 &&
      _operator.input == SmartRuleInput.year &&
      _valid(_first.text.trim()) &&
      _valid(_second.text.trim()) &&
      int.parse(_first.text.trim()) > int.parse(_second.text.trim());

  /// The rule as it stands, or null while a value is missing.
  SmartRule? get _rule {
    final values = [
      if (_operator.values > 0) _first.text.trim(),
      if (_operator.values > 1) _second.text.trim(),
    ];
    if (!values.every(_valid) || _reversed) return null;
    return SmartRule(field: _field.id, operator: _operator.id, values: values);
  }

  void _done() {
    final rule = _rule;
    if (rule != null) Navigator.pop(context, rule);
  }

  List<String> get _suggestions {
    if (_operator.input != SmartRuleInput.text) return const [];
    final typed = _first.text.trim().toLowerCase();
    return [
      for (final value in _field.suggestions)
        if (typed.isEmpty || value.toLowerCase().contains(typed)) value,
    ].take(_suggestionLimit).toList();
  }

  List<TextInputFormatter> get _formatters => switch (_operator.input) {
    SmartRuleInput.year => [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(4),
    ],
    SmartRuleInput.days => [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(5),
    ],
    _ => const [],
  };

  Key _valueKey(TextEditingController controller) => ValueKey(
    identical(controller, _first) ? 'smart-rule-value' : 'smart-rule-value-to',
  );

  String _valueLabel(AppLocalizations l10n) =>
      _operator.input == SmartRuleInput.days
      ? l10n.smartPlaylistRuleDays
      : l10n.smartPlaylistRuleValue;

  @override
  Widget build(BuildContext context) {
    if (context.isMornye && isDesktopPlatform) return _buildDesktop(context);
    final l10n = context.l10n;
    final edge = context.tokens.gapXl;
    final heading = Theme.of(
      context,
    ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600);
    // A phone: quiet labels over boxed chips, which need the box's fill to
    // show on the sheet, with the sheet groups' side margin.
    final phone = materialPhoneLayout(context);
    Widget label(String text) => phone
        ? Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          )
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(text, style: heading),
          );
    Widget chips(List<Widget> children) {
      // Each set is a single choice, so its selection travels.
      final wrap = AppChoiceChipGroup(
        child: Wrap(spacing: 8, runSpacing: 8, children: children),
      );
      if (!phone) return wrap;
      return SettingsGroup(
        connected: true,
        margin: EdgeInsets.zero,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            child: wrap,
          ),
        ],
      );
    }

    final numeric = _operator.input != SmartRuleInput.text;
    Widget field(TextEditingController controller, String label) =>
        KeyedSubtree(
          key: _valueKey(controller),
          child: AppTextField(
            controller: controller,
            label: label,
            keyboardType: numeric ? TextInputType.number : TextInputType.text,
            textInputAction: TextInputAction.done,
            inputFormatters: _formatters,
            onSubmitted: (_) => _done(),
          ),
        );
    return SingleChildScrollView(
      controller: widget.controller,
      // The same start edge as the sheet's title; a phone's boxes take the
      // groups' margin instead.
      padding: phone
          ? EdgeInsets.fromLTRB(
              context.tokens.gapLg,
              8,
              context.tokens.gapLg,
              16,
            )
          : EdgeInsets.fromLTRB(edge, 8, edge, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label(l10n.smartPlaylistRuleField),
          chips([
            for (final option in widget.fields)
              AppChoiceChip(
                label: Text(smartRuleFieldLabel(l10n, option.id) ?? ''),
                selected: option.id == _field.id,
                singleChoice: true,
                onSelected: (_) => _setField(option),
              ),
          ]),
          const SizedBox(height: 16),
          label(l10n.smartPlaylistRuleCondition),
          chips([
            for (final option in _field.operators)
              AppChoiceChip(
                label: Text(smartRuleOperatorLabel(l10n, option) ?? ''),
                selected: option.id == _operator.id,
                singleChoice: true,
                onSelected: (_) => _setOperator(option),
              ),
          ]),
          if (_operator.values == 1) ...[
            const SizedBox(height: 16),
            field(_first, _valueLabel(l10n)),
          ] else if (_operator.values == 2) ...[
            const SizedBox(height: 16),
            Row(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: field(_first, l10n.smartPlaylistRuleFrom)),
                Expanded(child: field(_second, l10n.smartPlaylistRuleTo)),
              ],
            ),
          ],
          if (_reversed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.smartPlaylistIssueRangeReversed,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          if (_quickValues(l10n) case final quick when quick.isNotEmpty) ...[
            const SizedBox(height: 12),
            chips([
              for (final (value, label) in quick)
                AppChoiceChip(
                  label: Text(label),
                  selected: _first.text.trim() == value,
                  singleChoice: true,
                  onSelected: (_) => _first.text = value,
                ),
            ]),
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: AppDialogAction(
              filled: true,
              onPressed: _rule == null ? null : _done,
              child: Text(l10n.dialogDone),
            ),
          ),
        ],
      ),
    );
  }

  /// Values one tap sets: the Library's own for text, round counts for days.
  List<(String, String)> _quickValues(AppLocalizations l10n) =>
      switch (_operator.input) {
        SmartRuleInput.text => [
          for (final value in _suggestions) (value, value),
        ],
        SmartRuleInput.days => [
          for (final days in smartRuleDayChoices)
            ('$days', l10n.smartPlaylistDaysCount(days)),
        ],
        _ => const [],
      };

  /// Mornye on a computer: right-aligned labels with a pop-up or a field
  /// each, as the Library filters, and Cancel and Done below.
  Widget _buildDesktop(BuildContext context) {
    final l10n = context.l10n;
    final note = desktopInfoNoteStyle(context);
    final edge = context.tokens.gapXl;
    Widget row(String label, Widget control) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: desktopInfoLabelWidth,
            child: Text(label, textAlign: TextAlign.end, style: note),
          ),
          const SizedBox(width: desktopInfoLabelGap),
          Flexible(child: control),
        ],
      ),
    );
    Widget field(TextEditingController controller) => KeyedSubtree(
      key: _valueKey(controller),
      child: SettingsFormTextField(
        controller: controller,
        maxLength: switch (_operator.input) {
          SmartRuleInput.year => 4,
          SmartRuleInput.days => 5,
          _ => null,
        },
        onSubmitted: (_) => _done(),
      ),
    );
    final quick = _quickValues(l10n);
    return Column(
      key: const ValueKey('smart-rule-desktop'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            controller: widget.controller,
            padding: EdgeInsets.fromLTRB(edge, 8, edge, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row(
                  l10n.smartPlaylistRuleField,
                  SettingsFormPopUp(
                    labels: [
                      for (final option in widget.fields)
                        smartRuleFieldLabel(l10n, option.id) ?? '',
                    ],
                    selectedIndex: widget.fields.indexOf(_field),
                    semanticLabel: l10n.smartPlaylistRuleField,
                    onChanged: (index) => _setField(widget.fields[index]),
                  ),
                ),
                row(
                  l10n.smartPlaylistRuleCondition,
                  SettingsFormPopUp(
                    labels: [
                      for (final option in _field.operators)
                        smartRuleOperatorLabel(l10n, option) ?? '',
                    ],
                    selectedIndex: _field.operators.indexOf(_operator),
                    semanticLabel: l10n.smartPlaylistRuleCondition,
                    onChanged: (index) => _setOperator(_field.operators[index]),
                  ),
                ),
                if (_operator.values == 1)
                  row(_valueLabel(l10n), field(_first))
                else if (_operator.values == 2) ...[
                  row(l10n.smartPlaylistRuleFrom, field(_first)),
                  row(l10n.smartPlaylistRuleTo, field(_second)),
                ],
                if (_reversed)
                  row(
                    '',
                    Text(
                      l10n.smartPlaylistIssueRangeReversed,
                      style: note.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (quick.isNotEmpty)
                  row(
                    '',
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (value, label) in quick)
                          DesktopPushButton(
                            label: label,
                            onPressed: () => _first.text = value,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: edge),
          child: DesktopSheetButtons(
            children: [
              const Spacer(),
              DesktopPushButton(
                label: l10n.dialogCancel,
                onPressed: () => Navigator.pop(context),
              ),
              DesktopPushButton(
                label: l10n.dialogDone,
                onPressed: _rule == null ? null : _done,
                accent: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
