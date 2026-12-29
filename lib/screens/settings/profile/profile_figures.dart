import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mornye/providers/profile_overview_provider.dart';

/// The ways the ring around the picture tells about its listener.
enum ProfileFace { day, week, month, genres, decades, sound }

/// One part of a face: its share of the time, and its name where it has one.
@immutable
class ProfileSlice {
  const ProfileSlice(this.amount, {this.name, this.leads = false});

  /// Milliseconds, or songs on [ProfileFace.day].
  final int amount;

  /// A genre; null for the rest of them and on every other face.
  final String? name;

  /// Whether it is one of those the headline is about.
  final bool leads;

  @override
  bool operator ==(Object other) =>
      other is ProfileSlice &&
      other.amount == amount &&
      other.name == name &&
      other.leads == leads;

  @override
  int get hashCode => Object.hash(amount, name, leads);
}

/// What the ring is drawn from: the slices of each face with something to
/// tell. Empty for a listener who has heard nothing yet.
@immutable
class ProfileFigures {
  const ProfileFigures(this.slices, {this.decades = const []});

  static const empty = ProfileFigures({});

  factory ProfileFigures.of(ProfileOverview overview, ProfileRhythm? rhythm) {
    final habits = overview.habits;
    final slices = <ProfileFace, List<ProfileSlice>>{};
    if (rhythm != null && !rhythm.isEmpty && rhythm.playedThrough > 0) {
      final busiest = rhythm.daypart;
      slices[ProfileFace.day] = [
        for (final (hour, songs) in rhythm.hours.indexed)
          ProfileSlice(songs, leads: ProfileDaypart.of(hour) == busiest),
      ];
    }
    if (habits.weekdays.any((time) => time > 0)) {
      final weekend = weekendLeads(habits.weekdays);
      final most = habits.weekdays.reduce(math.max);
      slices[ProfileFace.week] = [
        for (final (day, time) in habits.weekdays.indexed)
          ProfileSlice(
            time,
            leads: switch (weekend) {
              true => day > 4,
              false => day < 5,
              null => time == most,
            },
          ),
      ];
    }
    if (habits.recent.any((time) => time > 0)) {
      // Today counts from its first song on.
      final last = habits.recent.length - 1;
      final streakEnd = habits.recent[last] > 0 ? last : last - 1;
      slices[ProfileFace.month] = [
        for (final (day, time) in habits.recent.indexed)
          ProfileSlice(
            time,
            leads:
                day <= streakEnd &&
                day > streakEnd - habits.currentStreak &&
                habits.currentStreak > 1,
          ),
      ];
    }
    final genres = overview.genres;
    if (genres.isNotEmpty) {
      final shown = genres.take(genres.length > 6 ? 5 : 6).toList();
      final rest = genres
          .skip(shown.length)
          .fold(0, (sum, genre) => sum + genre.milliseconds);
      slices[ProfileFace.genres] = [
        for (final (index, genre) in shown.indexed)
          ProfileSlice(genre.milliseconds, name: genre.name, leads: index == 0),
        if (rest > 0) ProfileSlice(rest),
      ];
    }
    final sound = overview.sound;
    final decades = _loudest(sound.decades);
    if (decades.isNotEmpty) {
      final era = sound.era?.decade;
      slices[ProfileFace.decades] = [
        for (final decade in decades)
          ProfileSlice(decade.milliseconds, leads: decade.decade == era),
      ];
    }
    if (sound.qualityMilliseconds > 0) {
      slices[ProfileFace.sound] = [
        for (final tier in ProfileQuality.values)
          ProfileSlice(sound.quality[tier] ?? 0),
      ];
    }
    return ProfileFigures(
      slices,
      decades: [for (final decade in decades) decade.decade],
    );
  }

  /// The most decades that fit around the picture, each with its name.
  static const mostDecades = 8;

  final Map<ProfileFace, List<ProfileSlice>> slices;

  /// The first year of each decade of [ProfileFace.decades].
  final List<int> decades;

  /// The faces with something to tell, in the order of their buttons.
  List<ProfileFace> get faces => [
    for (final face in ProfileFace.values)
      if (slices.containsKey(face)) face,
  ];

  bool get isEmpty => slices.isEmpty;

  /// The most heard decades, oldest first.
  static List<ProfileDecade> _loudest(List<ProfileDecade> decades) {
    if (decades.length <= mostDecades) return decades;
    final loudest =
        ([...decades]..sort((a, b) => b.milliseconds.compareTo(a.milliseconds)))
            .take(mostDecades);
    return loudest.toList()..sort((a, b) => a.decade.compareTo(b.decade));
  }

  @override
  bool operator ==(Object other) =>
      other is ProfileFigures &&
      listEquals(other.decades, decades) &&
      other.slices.length == slices.length &&
      slices.entries.every(
        (face) => listEquals(other.slices[face.key], face.value),
      );

  @override
  int get hashCode => Object.hashAll([
    ...decades,
    for (final face in slices.entries) ...[face.key, ...face.value],
  ]);
}

/// True for a listener of weekends and false for one of workdays, as
/// [profileTraits] has it; null for neither.
bool? weekendLeads(List<int> weekdays) {
  final week = weekdays.fold(0, (sum, time) => sum + time);
  if (week < 2 * Duration.millisecondsPerHour) return null;
  final weekend = (weekdays[5] + weekdays[6]) / week;
  if (weekend >= .45) return true;
  return 1 - weekend >= .88 ? false : null;
}

/// What a shape under "All time" counts.
enum ProfileGoal {
  listening,
  songs,
  artists,
  days,
  streak,
  longestStreak;

  /// The numbers it fills toward, one after another. Listening counts hours.
  List<int> get _steps => switch (this) {
    listening => const [1, 5, 10, 25, 50, 100, 250, 500, 1000, 2000, 3000],
    songs => const [10, 50, 100, 250, 500, 1000, 1500, 2000, 3000, 5000],
    artists => const [5, 10, 25, 50, 100, 200, 300, 500, 750, 1000],
    days => const [7, 14, 30, 50, 100, 200, 365, 500, 730, 1000],
    streak || longestStreak => const [3, 7, 14, 31, 50, 100, 200, 365],
  };

  /// The next number past [value].
  int after(num value) {
    for (final step in _steps) {
      if (step > value) return step;
    }
    // Past the last one it goes on in even steps.
    final step = this == songs || this == listening ? 1000 : 365;
    return (value ~/ step + 1) * step;
  }

  int get first => _steps.first;
}

/// How far a listener is toward each [ProfileGoal].
@immutable
class ProfileGoalFact {
  const ProfileGoalFact(this.goal, this.value, this.next);

  factory ProfileGoalFact.at(ProfileGoal goal, num value) =>
      ProfileGoalFact(goal, value, goal.after(value));

  static List<ProfileGoalFact> of(ProfileOverview? overview) {
    final all = overview?.allTime;
    final values = {
      ProfileGoal.listening:
          (all?.summary.milliseconds ?? 0) / Duration.millisecondsPerHour,
      ProfileGoal.songs: all?.summary.tracks.length ?? 0,
      ProfileGoal.artists: all?.topArtists.length ?? 0,
      ProfileGoal.days: all?.activeDays ?? 0,
      ProfileGoal.streak: overview?.habits.currentStreak ?? 0,
      ProfileGoal.longestStreak: all?.longestStreak ?? 0,
    };
    return [
      for (final goal in ProfileGoal.values)
        ProfileGoalFact.at(goal, values[goal]!),
    ];
  }

  final ProfileGoal goal;

  /// Hours for [ProfileGoal.listening], with their fraction.
  final num value;
  final int next;

  double get share => (value / next).clamp(0, 1).toDouble();
}
