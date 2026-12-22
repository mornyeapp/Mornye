import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/settings_provider.dart';

/// Whether the winter holiday snow falls on [day]: from 15 December to the
/// end of the year, by the device's own calendar. It is gone on 1 January.
bool winterHolidayOn(DateTime day) =>
    day.month == DateTime.december && day.day >= 15;

/// Today, read again when the day turns and when the app returns, so the
/// season starts and ends on its own. A test run stays out of season unless
/// a case gives it a date.
final seasonalTodayProvider = Provider<DateTime>((ref) {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return DateTime(2000, DateTime.june);
  }
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final turns = Timer(
    midnight.difference(now) + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  // A sleeping phone holds the timer back: the return reads the day too.
  final returns = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(() {
    turns.cancel();
    returns.dispose();
  });
  return now;
});

/// Whether the holiday snow is in season: its switch shows only then.
final holidaySeasonProvider = Provider<bool>(
  (ref) => winterHolidayOn(ref.watch(seasonalTodayProvider)),
);

/// Whether the holiday snow falls: in season and not switched off.
final holidayDecorationProvider = Provider<bool>(
  (ref) =>
      ref.watch(holidaySeasonProvider) &&
      ref.watch(settingsProvider.select((s) => s.seasonalDecoration)),
);
