import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// After how many minutes without a key the television goes quiet, 0 for
/// never.
final tvIdleMinutesProvider = NotifierProvider<TvIdleMinutes, int>(
  TvIdleMinutes.new,
);

class TvIdleMinutes extends Notifier<int> {
  static const prefsKey = 'tv_idle_minutes';
  static const choices = [0, 1, 3, 5, 10];
  static const usual = 5;

  @override
  int build() {
    unawaited(_load());
    return usual;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt(prefsKey);
    if (saved != null && choices.contains(saved) && ref.mounted) state = saved;
  }

  Future<void> choose(int minutes) async {
    state = minutes;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(prefsKey, minutes);
  }
}
