import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:mornye/l10n/l10n.dart';

/// When a song arrived, as short as it stays clear: today, yesterday, the
/// day of the week for the last seven, then its month.
String arrivalDay(BuildContext context, DateTime at, {DateTime? now}) {
  final day = at.toLocal();
  final today = now ?? DateTime.now();
  // Calendar days, so late yesterday is not today.
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  final locale = Localizations.localeOf(context).toLanguageTag();
  return switch (days) {
    <= 0 => context.l10n.dateToday,
    1 => context.l10n.dateYesterday,
    < 7 => toBeginningOfSentenceCase(
      DateFormat('cccc', locale).format(day),
      locale,
    ),
    _ => toBeginningOfSentenceCase(
      (day.year == today.year
              ? DateFormat('LLLL', locale)
              : DateFormat.yMMMM(locale))
          .format(day),
      locale,
    ),
  };
}
