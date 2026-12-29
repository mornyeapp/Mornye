import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('LastQuality');

/// The quality last picked from each extension, by the extension's id. The
/// sheet that asks shows it as the one to tap.
final lastQualityProvider =
    NotifierProvider<LastQualityNotifier, Map<String, String>>(
      LastQualityNotifier.new,
    );

class LastQualityNotifier extends Notifier<Map<String, String>> {
  static const _key = 'download_last_quality';

  @override
  Map<String, String> build() {
    unawaited(_load());
    return const {};
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      final read = saved == null ? null : jsonDecode(saved);
      if (read is! Map || !ref.mounted) return;
      // What was picked before this was read is newer.
      state = {
        for (final MapEntry(:key, :value) in read.entries)
          if (key is String && value is String) key: value,
        ...state,
      };
    } catch (error) {
      _log.w('Could not read the last qualities: ${error.runtimeType}');
    }
  }

  void remember(String service, String quality) {
    if (state[service] == quality) return;
    state = {...state, service: quality};
    unawaited(_save(state));
  }

  Future<void> _save(Map<String, String> qualities) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(qualities));
    } catch (error) {
      _log.w('Could not save the last qualities: ${error.runtimeType}');
    }
  }
}
