import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/app_localizations.dart';

/// Picked once per launch: the greeting holds still while browsing and
/// changes the next time the app opens.
final int _sessionVariant = Random().nextInt(1 << 16);

/// The hours the morning, afternoon, evening and night start at.
const _greetingHours = [5, 12, 17, 21];

/// Lets a test move the time; it also starts the timer test runs go without.
@visibleForTesting
DateTime Function()? debugGreetingClock;

/// The hour the current part of the day started at, read again when the next
/// one starts and when the app returns, so an open Home never greets late.
final greetingHourProvider = Provider<int>((ref) {
  final now = (debugGreetingClock ?? DateTime.now)();
  final hour = _greetingHours.lastWhere(
    (start) => start <= now.hour,
    orElse: () => _greetingHours.last,
  );
  if (debugGreetingClock == null &&
      Platform.environment.containsKey('FLUTTER_TEST')) {
    return hour;
  }
  final next = DateTime(
    now.year,
    now.month,
    now.day,
    _greetingHours.firstWhere(
      (start) => start > now.hour,
      orElse: () => 24 + _greetingHours.first,
    ),
  );
  final turns = Timer(
    next.difference(now) + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  // A sleeping phone holds the timer back: the return reads the time too.
  final returns = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(() {
    turns.cancel();
    returns.dispose();
  });
  return hour;
});

/// Home's greeting at [hour], addressed by the profile's first name when one
/// is set.
String homeGreeting(
  AppLocalizations l10n, {
  required int hour,
  String name = '',
  int? variant,
}) {
  final options = switch (hour) {
    >= 5 && < 12 => [
      l10n.homeGreetingMorning1,
      l10n.homeGreetingMorning2,
      l10n.homeGreetingMorning3,
    ],
    >= 12 && < 17 => [
      l10n.homeGreetingAfternoon1,
      l10n.homeGreetingAfternoon2,
      l10n.homeGreetingAfternoon3,
    ],
    >= 17 && < 21 => [
      l10n.homeGreetingEvening1,
      l10n.homeGreetingEvening2,
      l10n.homeGreetingEvening3,
    ],
    _ => [
      l10n.homeGreetingNight1,
      l10n.homeGreetingNight2,
      l10n.homeGreetingNight3,
    ],
  };
  final phrase = options[(variant ?? _sessionVariant) % options.length];
  final trimmed = name.trim();
  if (trimmed.isEmpty) return phrase;
  // A full name reads stiff in a headline.
  return l10n.homeGreetingNamed(phrase, trimmed.split(RegExp(r'\s+')).first);
}
