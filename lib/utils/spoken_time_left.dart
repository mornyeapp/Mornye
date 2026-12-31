import 'package:mornye/l10n/app_localizations.dart';

/// "12 min left" and the like, for [remaining] of an episode or audiobook.
String spokenTimeLeft(AppLocalizations l10n, Duration remaining) {
  final minutes = remaining.inMinutes;
  final String time;
  if (minutes < 1) {
    time = l10n.spokenSeconds(remaining.inSeconds);
  } else if (minutes < 60) {
    time = l10n.listeningStatsMinutes(minutes);
  } else {
    final (hours, rest) = (remaining.inHours, minutes % 60);
    time = rest == 0
        ? l10n.profileHours('$hours')
        : l10n.podcastHoursMinutes(hours, rest);
  }
  return l10n.spokenTimeLeft(time);
}

/// A length as "1 h 5 min", "1 h" or "42 min".
String spokenLength(AppLocalizations l10n, Duration length) {
  final minutes = (length.inSeconds / 60).ceil();
  if (minutes < 60) return l10n.podcastMinutes(minutes < 1 ? 1 : minutes);
  if (minutes % 60 == 0) return l10n.profileHours('${minutes ~/ 60}');
  return l10n.podcastHoursMinutes(minutes ~/ 60, minutes % 60);
}
