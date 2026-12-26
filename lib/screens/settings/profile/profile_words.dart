import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart';

/// Two lines about the listener: what they are, and what bears it out.
@immutable
class ProfileLine {
  const ProfileLine(this.icon, this.title, this.note);

  final IconData icon;
  final String title;
  final String note;
}

/// The words of the profile, worked out from the same numbers as its ring.
class ProfileWords {
  ProfileWords(
    this.context, {
    required this.overview,
    required this.rhythm,
    required this.figures,
    required this.now,
  }) : _locale = Localizations.localeOf(context).toLanguageTag();

  final BuildContext context;
  final ProfileOverview overview;
  final ProfileRhythm? rhythm;
  final ProfileFigures figures;
  final DateTime now;
  final String _locale;
  // The headline, the ring slider and the note measurement read the same
  // figures. Keep their words only for this snapshot and locale.
  final _lines = <(ProfileFace, int), ProfileLine>{};
  late final _hours = DateFormat.j(_locale);
  late final _days = DateFormat.EEEE(_locale);
  late final _initials = DateFormat.EEEEE(_locale);
  late final _monthDay = DateFormat.MMMEd(_locale);
  late final _percentages = NumberFormat.percentPattern(_locale);

  static TextStyle titleStyle(ThemeData theme) =>
      theme.textTheme.titleLarge!.copyWith(
        fontSize: 21,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: theme.colorScheme.primary,
      );

  static TextStyle noteStyle(ThemeData theme) =>
      theme.textTheme.bodyLarge!.copyWith(
        fontSize: 15.5,
        height: 1.32,
        letterSpacing: 0,
        color: theme.colorScheme.onSurfaceVariant,
      );

  /// How many lines the longest of [notes] takes in [width], two at most.
  static int noteLines(
    BuildContext context,
    Iterable<String> notes,
    double width, {
    required double textScale,
  }) {
    final style = noteStyle(Theme.of(context));
    for (final note in notes) {
      final line = TextPainter(
        text: TextSpan(text: note, style: style),
        textDirection: Directionality.of(context),
        textScaler: TextScaler.linear(textScale),
      )..layout();
      final wraps = line.width > width;
      line.dispose();
      if (wraps) return 2;
    }
    return 1;
  }

  AppLocalizations get _l10n => context.l10n;

  String _percent(double share) => _percentages.format(share);

  String _time(int milliseconds) => profileDuration(context, milliseconds);

  static IconData faceIcon(ProfileFace face) => switch (face) {
    ProfileFace.day => Icons.schedule,
    ProfileFace.week => Icons.calendar_view_week_outlined,
    ProfileFace.month => Icons.local_fire_department_outlined,
    ProfileFace.genres => Icons.music_note_outlined,
    ProfileFace.decades => Icons.history,
    ProfileFace.sound => Icons.graphic_eq,
  };

  static String faceName(AppLocalizations l10n, ProfileFace face) =>
      switch (face) {
        ProfileFace.day => l10n.profileFaceDay,
        ProfileFace.week => l10n.profileFaceWeek,
        ProfileFace.month => l10n.profileDays(ProfileHabits.recentDays),
        ProfileFace.genres => l10n.libraryGenres,
        ProfileFace.decades => l10n.profileDecades,
        ProfileFace.sound => l10n.songSound,
      };

  /// What [face] says about the listener.
  ProfileLine headline(ProfileFace face) =>
      _lines[(face, -1)] ??= switch (face) {
        ProfileFace.day => _day(),
        ProfileFace.week => _week(),
        ProfileFace.month => _month(),
        ProfileFace.genres => _genres(),
        ProfileFace.decades => _decades(),
        ProfileFace.sound => _sound(),
      };

  ProfileLine _trait(
    ProfileTrait trait, {
    double share = 0,
    int count = 0,
    String subject = '',
    String? title,
  }) {
    final fact = (trait: trait, share: share, count: count, subject: subject);
    return ProfileLine(
      profileTraitIcon(trait),
      title ?? profileTraitName(context, fact),
      profileTraitBody(context, fact),
    );
  }

  ProfileLine _day() {
    final rhythm = this.rhythm!;
    final part = rhythm.daypart!;
    final share = rhythm.dayparts[part]! / rhythm.playedThrough;
    // The same measure as [profileTraits]; under it the part is only named.
    final (trait, from, name) = switch (part) {
      ProfileDaypart.night => (
        ProfileTrait.nightOwl,
        .35,
        _l10n.profileDaypartNight,
      ),
      ProfileDaypart.morning => (
        ProfileTrait.earlyBird,
        .35,
        _l10n.profileDaypartMorning,
      ),
      ProfileDaypart.afternoon => (
        ProfileTrait.daytime,
        .45,
        _l10n.profileDaypartAfternoon,
      ),
      ProfileDaypart.evening => (
        ProfileTrait.sunset,
        .45,
        _l10n.profileDaypartEvening,
      ),
    };
    return _trait(trait, share: share, title: share < from ? name : null);
  }

  ProfileLine _week() {
    final days = overview.habits.weekdays;
    final total = days.fold(0, (sum, time) => sum + time);
    final weekend = (days[5] + days[6]) / total;
    switch (weekendLeads(days)) {
      case true:
        return _trait(ProfileTrait.weekender, share: weekend);
      case false:
        return _trait(ProfileTrait.workday, share: 1 - weekend);
      case null:
        final most = [
          for (var day = 0; day < 7; day++) day,
        ].reduce((a, b) => days[b] > days[a] ? b : a);
        return ProfileLine(
          Icons.calendar_view_week_outlined,
          _l10n.listeningRewindFavoriteDayTitle(_weekday(most)),
          _part(_time(days[most]), days[most] / total),
        );
    }
  }

  ProfileLine _month() {
    final streak = overview.habits.currentStreak;
    final time = _time(overview.month.summary.milliseconds);
    final change = overview.month.changePercent;
    return ProfileLine(
      Icons.local_fire_department_outlined,
      streak > 1
          ? _l10n.listeningRewindStreakDays(streak)
          : _l10n.profileLast30Days,
      [
        time,
        if (change == null) ...[
          if (streak > 1) _l10n.profileLast30Days,
        ] else if (change > 0)
          _l10n.listeningRewindMore(change)
        else if (change < 0)
          _l10n.listeningRewindLess(-change)
        else
          _l10n.listeningRewindSame,
      ].join(' · '),
    );
  }

  ProfileLine _genres() {
    final genres = overview.genres;
    final first = genres.first;
    final share = first.milliseconds / overview.genreMilliseconds;
    if (genres.length == 1) {
      return _trait(ProfileTrait.devotee, share: share, subject: first.name);
    }
    // Far enough ahead of the next one to stand for the listener.
    final leads =
        share >= .25 && first.milliseconds * 2 >= genres[1].milliseconds * 3;
    final names = genres.take(3).map((genre) => genre.name).join(', ');
    return leads || genres.length < 5
        ? ProfileLine(
            Icons.favorite_outline,
            _l10n.profileTraitDevotee(first.name),
            _l10n.profileTasteMix(names),
          )
        : _trait(ProfileTrait.eclectic, share: share, count: genres.length);
  }

  ProfileLine _decades() {
    final sound = overview.sound;
    final old = sound.before(2000);
    final fresh = sound.recentMilliseconds / sound.decadeMilliseconds;
    if (old >= .4) return _trait(ProfileTrait.throwback, share: old);
    if (fresh >= .4) return _trait(ProfileTrait.freshEars, share: fresh);
    final era = sound.era!.decade;
    final title = _l10n.profileMostlyDecade(_decade(era));
    // The note that belongs to the decade, unless it had nothing to tell.
    final news = era >= now.year - now.year % 10 && fresh >= .01;
    return old >= .01 && !news
        ? _trait(ProfileTrait.throwback, share: old, title: title)
        : _trait(ProfileTrait.freshEars, share: fresh, title: title);
  }

  ProfileLine _sound() {
    final sound = overview.sound;
    final hiRes = sound.share(ProfileQuality.hiRes);
    final lossless = hiRes + sound.share(ProfileQuality.lossless);
    final format = sound.formats.firstOrNull?.name;
    final most = ProfileQuality.values.reduce(
      (a, b) => sound.share(b) > sound.share(a) ? b : a,
    );
    final line = hiRes >= .5
        ? _trait(ProfileTrait.audiophile, share: hiRes)
        : _trait(
            ProfileTrait.losslessPurist,
            share: lossless,
            title: lossless >= .95 ? null : profileQualityName(context, most),
          );
    return ProfileLine(line.icon, line.title, [line.note, ?format].join(' · '));
  }

  /// What slice [index] of [face] stands for.
  ProfileLine slice(ProfileFace face, int index) =>
      _lines[(face, index)] ??= _slice(face, index);

  ProfileLine _slice(ProfileFace face, int index) {
    final slices = figures.slices[face]!;
    final slice = slices[index];
    final total = switch (face) {
      ProfileFace.genres => overview.genreMilliseconds,
      _ => slices.fold(0, (sum, slice) => sum + slice.amount),
    };
    final share = total == 0 ? 0.0 : slice.amount / total;
    final icon = faceIcon(face);
    switch (face) {
      case ProfileFace.day:
        return ProfileLine(
          icon,
          _hours.format(DateTime(2000, 1, 1, index)),
          _part(_l10n.listeningRewindPlays(slice.amount), share),
        );
      case ProfileFace.week:
        return ProfileLine(
          icon,
          _weekday(index),
          _part(_time(slice.amount), share),
        );
      case ProfileFace.month:
        final day = DateTime(
          now.year,
          now.month,
          now.day - (slices.length - 1 - index),
        );
        return ProfileLine(
          icon,
          _monthDay.format(day),
          slice.amount == 0 ? _l10n.profileQuietDay : _time(slice.amount),
        );
      case ProfileFace.genres:
        // Songs of several genres count under each, so the rest of them has
        // no share that adds up.
        return ProfileLine(
          icon,
          slice.name ?? _l10n.profileTasteOther,
          slice.name == null
              ? _time(slice.amount)
              : _part(_time(slice.amount), share),
        );
      case ProfileFace.decades:
        return ProfileLine(
          icon,
          _decade(figures.decades[index]),
          _part(_time(slice.amount), share),
        );
      case ProfileFace.sound:
        return ProfileLine(
          icon,
          profileQualityName(context, ProfileQuality.values[index]),
          _part(_time(slice.amount), share),
        );
    }
  }

  /// The names around the ring, one for each of [RingLayout.labels].
  String ringName(ProfileFace face, int slice) => switch (face) {
    ProfileFace.day => _hours.format(DateTime(2000, 1, 1, slice)),
    ProfileFace.week => _initials.format(DateTime(2024, 1, 1 + slice)),
    ProfileFace.decades => _decade(figures.decades[slice]),
    _ => '',
  };

  String _part(String amount, double share) =>
      _l10n.profilePart(amount, _percent(share));

  /// The first of January 2024 was a Monday.
  String _weekday(int day) => _days.format(DateTime(2024, 1, 1 + day));

  String _decade(int decade) => _l10n.profileDecade('$decade');
}
