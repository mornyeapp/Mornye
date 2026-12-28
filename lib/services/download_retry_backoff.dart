import 'dart:async';

import 'package:mornye/models/download_result.dart';
import 'package:mornye/utils/user_facing_error.dart';

final _retryAfter = RegExp(
  r'\bretry[-_ ]?after(?:[_ ]seconds)?[:= ]+(\d+)',
  caseSensitive: false,
);

int? _retrySeconds(String message) {
  final value = _retryAfter.firstMatch(message)?.group(1);
  return value == null ? null : int.tryParse(value);
}

/// A completed attempt may have exhausted its own retry budget. Keep new
/// songs from immediately hitting the same service during its cooldown.
class DownloadProviderCooldown {
  DownloadProviderCooldown({Stopwatch? clock})
    : _clock = clock ?? (Stopwatch()..start());

  final Stopwatch _clock;
  final _deadlines = <String, Duration>{};
  static final _unavailable = RegExp(
    r'\bhttp(?: error| status(?: code)?)?[:= ]+50[234]\b',
    caseSensitive: false,
  );

  void record(String requestedService, DownloadFailure failure) {
    final reported = failure.service?.trim() ?? '';
    recordError(
      reported.isEmpty ? requestedService : reported,
      failure.message,
      kind: failure.backendType.trim().toLowerCase(),
      retryAfterSeconds: failure.retryAfterSeconds,
    );
  }

  void recordError(
    String service,
    String message, {
    String kind = 'unknown',
    int? retryAfterSeconds,
  }) {
    if (service.isEmpty) return;
    final int fallback;
    switch (kind) {
      case 'rate_limit':
      case 'rate_limited':
      case 'server_busy':
        fallback = 30;
      case 'network':
      case 'timeout':
      case 'provider_unavailable':
      case 'unknown':
      case '':
        final lower = message.toLowerCase();
        if (lower.contains('cached dns lookup failure') ||
            isRateLimitMessage(message)) {
          fallback = 30;
        } else if (_unavailable.hasMatch(message) ||
            lower.contains('http response header timeout')) {
          fallback = 5;
        } else {
          return;
        }
      default:
        return;
    }
    // Reject zero delays and keep an oversized hint from wrapping Duration.
    final seconds = (retryAfterSeconds ?? _retrySeconds(message) ?? fallback)
        .clamp(1, 0x7fffffff);
    final now = _clock.elapsed;
    _deadlines.removeWhere((_, until) => until <= now);
    final deadline = now + Duration(seconds: seconds);
    if (deadline > (_deadlines[service] ?? Duration.zero)) {
      _deadlines[service] = deadline;
    }
  }

  Duration remaining(String service) {
    final deadline = _deadlines[service];
    if (deadline == null) return Duration.zero;
    final remaining = deadline - _clock.elapsed;
    if (remaining > Duration.zero) return remaining;
    _deadlines.remove(service);
    return Duration.zero;
  }
}

/// Releases retry delays immediately when their queue item stops waiting.
class DownloadRetryBackoff {
  final _waiters =
      <String, ({Timer timer, Completer<bool> finished, String service})>{};

  // Waiting occupies one slot. Other slots may still use other services.
  bool waitingForService(String service) =>
      _waiters.isNotEmpty &&
      service.isNotEmpty &&
      _waiters.values.any((waiter) => waiter.service == service);

  static Duration? rateLimitDelay(String message) {
    final seconds = _retrySeconds(message) ?? 30;
    if (seconds > 300) return null;
    return Duration(seconds: seconds.clamp(5, 300));
  }

  Future<bool> wait(String itemId, Duration delay, {String service = ''}) {
    cancelItem(itemId);
    final finished = Completer<bool>();
    final timer = Timer(delay, () {
      _waiters.remove(itemId);
      finished.complete(true);
    });
    _waiters[itemId] = (timer: timer, finished: finished, service: service);
    return finished.future;
  }

  void cancelItem(String itemId) {
    final waiter = _waiters.remove(itemId);
    if (waiter == null) return;
    waiter.timer.cancel();
    waiter.finished.complete(false);
  }

  void cancelAll() {
    for (final itemId in _waiters.keys.toList()) {
      cancelItem(itemId);
    }
  }
}
