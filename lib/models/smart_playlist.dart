import 'package:flutter/foundation.dart' show immutable, listEquals;

/// How a rule's value is entered, which picks its editor.
enum SmartRuleInput {
  /// The operator says it all, as "Loved: yes".
  none,
  text,
  year,

  /// A number of days counted back from today.
  days,
}

/// Field ids the editor has a label for.
abstract final class SmartRuleFields {
  static const genre = 'genre';
  static const year = 'year';
  static const loved = 'loved';
  static const dateAdded = 'date_added';
  static const lastPlayed = 'last_played';
}

/// Operator ids the editor has a label for.
abstract final class SmartRuleOperators {
  static const isValue = 'is';
  static const isNot = 'is_not';
  static const contains = 'contains';
  static const notContains = 'not_contains';
  static const before = 'before';
  static const after = 'after';
  static const between = 'between';
  static const inLast = 'in_last';
  static const notInLast = 'not_in_last';
  static const isTrue = 'is_true';
  static const isFalse = 'is_false';
  static const never = 'never';
}

/// One comparison a field offers.
@immutable
class SmartRuleOperator {
  const SmartRuleOperator(this.id, this.input, {this.values = 1});

  final String id;
  final SmartRuleInput input;

  /// How many values it takes: none for a flag, two for a range.
  final int values;
}

/// A song property rules can test, with the comparisons it offers.
@immutable
class SmartRuleField {
  const SmartRuleField(this.id, this.operators, {this.suggestions = const []});

  final String id;
  final List<SmartRuleOperator> operators;

  /// Values the Library already holds, such as its genres.
  final List<String> suggestions;
}

@immutable
class SmartRule {
  const SmartRule({
    required this.field,
    required this.operator,
    this.values = const [],
  });

  factory SmartRule.fromJson(Map<String, Object?> json) => SmartRule(
    field: json['field'] as String? ?? '',
    operator: json['operator'] as String? ?? '',
    values: [
      if (json['values'] case final List<Object?> values)
        for (final value in values)
          if (value is String) value,
    ],
  );

  final String field;
  final String operator;

  /// Text as typed, a year as digits, days as digits.
  final List<String> values;

  Map<String, Object?> toJson() => {
    'field': field,
    'operator': operator,
    'values': values,
  };

  @override
  bool operator ==(Object other) =>
      other is SmartRule &&
      other.field == field &&
      other.operator == operator &&
      listEquals(other.values, values);

  @override
  int get hashCode => Object.hash(field, operator, Object.hashAll(values));
}

enum SmartRuleMatch { all, any }

@immutable
class SmartPlaylistRules {
  const SmartPlaylistRules({
    this.match = SmartRuleMatch.all,
    this.rules = const [],
  });

  factory SmartPlaylistRules.fromJson(Map<String, Object?> json) =>
      SmartPlaylistRules(
        match: json['match'] == 'any' ? SmartRuleMatch.any : SmartRuleMatch.all,
        rules: [
          if (json['rules'] case final List<Object?> rules)
            for (final rule in rules)
              if (rule is Map<Object?, Object?>)
                SmartRule.fromJson(rule.cast<String, Object?>()),
        ],
      );

  final SmartRuleMatch match;
  final List<SmartRule> rules;

  Map<String, Object?> toJson() => {
    'match': match.name,
    'rules': [for (final rule in rules) rule.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is SmartPlaylistRules &&
      other.match == match &&
      listEquals(other.rules, rules);

  @override
  int get hashCode => Object.hash(match, Object.hashAll(rules));
}

/// A saved smart playlist. A new one has an empty [id] until it is saved.
@immutable
class SmartPlaylist {
  const SmartPlaylist({this.id = '', required this.name, required this.rules});

  final String id;
  final String name;
  final SmartPlaylistRules rules;
}

/// Why a rule cannot run. [rule] is its place in the list.
@immutable
class SmartRuleIssue {
  const SmartRuleIssue(this.rule, this.code);

  static const valueMissing = 'value_missing';
  static const valueInvalid = 'value_invalid';
  static const rangeReversed = 'range_reversed';

  final int rule;
  final String code;
}
