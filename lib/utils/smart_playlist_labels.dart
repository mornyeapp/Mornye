import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/smart_playlist.dart';

/// The name of a rule field, or null for one the editor does not know.
String? smartRuleFieldLabel(AppLocalizations l10n, String id) => switch (id) {
  SmartRuleFields.genre => l10n.trackGenre,
  SmartRuleFields.year => l10n.smartPlaylistFieldYear,
  SmartRuleFields.loved => l10n.collectionLoved,
  SmartRuleFields.dateAdded => l10n.smartPlaylistFieldDateAdded,
  SmartRuleFields.lastPlayed => l10n.smartPlaylistFieldLastPlayed,
  _ => null,
};

/// How many values an operator must take for the editor to offer it.
int? _knownValues(String id) => switch (id) {
  SmartRuleOperators.isValue ||
  SmartRuleOperators.isNot ||
  SmartRuleOperators.contains ||
  SmartRuleOperators.notContains ||
  SmartRuleOperators.before ||
  SmartRuleOperators.after ||
  SmartRuleOperators.inLast ||
  SmartRuleOperators.notInLast => 1,
  SmartRuleOperators.between => 2,
  SmartRuleOperators.isTrue ||
  SmartRuleOperators.isFalse ||
  SmartRuleOperators.never => 0,
  _ => null,
};

/// The short name of an operator, or null for one the editor cannot edit.
String? smartRuleOperatorLabel(AppLocalizations l10n, SmartRuleOperator op) {
  if (_knownValues(op.id) != op.values) return null;
  if ((op.values == 0) != (op.input == SmartRuleInput.none)) return null;
  final days = op.input == SmartRuleInput.days;
  return switch (op.id) {
    SmartRuleOperators.isValue => l10n.smartPlaylistOpIs,
    SmartRuleOperators.isNot => l10n.smartPlaylistOpIsNot,
    SmartRuleOperators.contains => l10n.smartPlaylistOpContains,
    SmartRuleOperators.notContains => l10n.smartPlaylistOpNotContains,
    SmartRuleOperators.before => l10n.smartPlaylistOpBefore,
    SmartRuleOperators.after => l10n.smartPlaylistOpAfter,
    SmartRuleOperators.between => l10n.smartPlaylistOpBetween,
    SmartRuleOperators.inLast when days => l10n.smartPlaylistOpInLast,
    SmartRuleOperators.notInLast when days => l10n.smartPlaylistOpNotInLast,
    SmartRuleOperators.isTrue => l10n.smartPlaylistOpYes,
    SmartRuleOperators.isFalse => l10n.smartPlaylistOpNo,
    SmartRuleOperators.never => l10n.smartPlaylistOpNever,
    _ => null,
  };
}

/// The fields the editor can show, each with the operators it can edit.
List<SmartRuleField> editableSmartRuleFields(
  AppLocalizations l10n,
  List<SmartRuleField> fields,
) => [
  for (final field in fields)
    if (smartRuleFieldLabel(l10n, field.id) != null)
      if ([
            for (final op in field.operators)
              if (smartRuleOperatorLabel(l10n, op) != null) op,
          ]
          case final operators when operators.isNotEmpty)
        SmartRuleField(field.id, operators, suggestions: field.suggestions),
];

/// A rule as one line, such as "Genre is Rock".
String smartRuleSentence(AppLocalizations l10n, SmartRule rule) {
  final field = smartRuleFieldLabel(l10n, rule.field) ?? rule.field;
  String value(int index) =>
      index < rule.values.length ? rule.values[index] : '';
  int days() => int.tryParse(value(0)) ?? 0;
  return switch (rule.operator) {
    SmartRuleOperators.isValue => l10n.smartPlaylistRuleIs(field, value(0)),
    SmartRuleOperators.isNot => l10n.smartPlaylistRuleIsNot(field, value(0)),
    SmartRuleOperators.contains => l10n.smartPlaylistRuleContains(
      field,
      value(0),
    ),
    SmartRuleOperators.notContains => l10n.smartPlaylistRuleNotContains(
      field,
      value(0),
    ),
    SmartRuleOperators.before => l10n.smartPlaylistRuleBefore(field, value(0)),
    SmartRuleOperators.after => l10n.smartPlaylistRuleAfter(field, value(0)),
    SmartRuleOperators.between => l10n.smartPlaylistRuleBetween(
      field,
      value(0),
      value(1),
    ),
    SmartRuleOperators.inLast => l10n.smartPlaylistRuleInLast(field, days()),
    SmartRuleOperators.notInLast => l10n.smartPlaylistRuleNotInLast(
      field,
      days(),
    ),
    SmartRuleOperators.isTrue => l10n.smartPlaylistRuleYes(field),
    SmartRuleOperators.isFalse => l10n.smartPlaylistRuleNo(field),
    SmartRuleOperators.never => l10n.smartPlaylistRuleNever(field),
    _ => field,
  };
}

/// What to say under a rule the Library turned down.
String smartRuleIssueLabel(AppLocalizations l10n, SmartRuleIssue issue) =>
    switch (issue.code) {
      SmartRuleIssue.valueMissing => l10n.smartPlaylistIssueValueMissing,
      SmartRuleIssue.valueInvalid => l10n.smartPlaylistIssueValueInvalid,
      SmartRuleIssue.rangeReversed => l10n.smartPlaylistIssueRangeReversed,
      _ => l10n.smartPlaylistIssueOther,
    };
