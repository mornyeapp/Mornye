import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('MornyeLink');

/// The subscription owns only the hosting role of Android's Link service.
/// It confirms foreground promotion and ends if the service goes away.
class AndroidLinkHostService {
  const AndroidLinkHostService(this.label);

  final String label;
  static const _hosting = EventChannel('com.zarz.mornye/link/hosting');
  static const _link = MethodChannel('com.zarz.mornye/link');

  Stream<bool> start() => _hosting.receiveBroadcastStream(label).cast<bool>();

  Future<void> keepAwake(bool awake) =>
      _link.invokeMethod<void>('linkSetHostAwake', awake);
}

/// A phone shares while visible, playing, or protected by Android's foreground
/// service. Without that service [grace] still covers a quick app switch.
class LinkPhoneHostLifetime {
  LinkPhoneHostLifetime({
    required void Function(bool allowed, String reason) onChanged,
    bool foreground = true,
    bool playing = false,
    this.service,
    this.grace = const Duration(seconds: 10),
  }) : _onChanged = onChanged,
       _foreground = foreground,
       _playing = playing,
       _allowed = foreground || playing;

  final void Function(bool allowed, String reason) _onChanged;
  final Duration grace;
  final AndroidLinkHostService? service;
  bool _foreground;
  bool _playing;
  bool _hosting = false;
  bool _connected = false;
  bool _protected = false;
  bool _awake = false;
  StreamSubscription<bool>? _subscription;
  bool _allowed;
  bool _disposed = false;
  Timer? _timer;

  /// Whether the host may run now.
  bool get allowed => _allowed;

  set foreground(bool value) {
    if (value == _foreground) return;
    _foreground = value;
    if (value) _startService();
    _update();
  }

  set playing(bool value) {
    if (value == _playing) return;
    _playing = value;
    _update();
  }

  /// Ask while the activity is visible, before a slow server start or a
  /// screen lock. A rejected start can be retried on the next resume.
  set hosting(bool value) {
    if (_disposed || value == _hosting) return;
    _hosting = value;
    if (value) {
      _startService();
    } else {
      _stopService();
      _update();
    }
  }

  set connected(bool value) {
    if (_disposed || _connected == value) return;
    _connected = value;
    _updateAwake();
  }

  void _startService() {
    final background = service;
    if (background == null ||
        _disposed ||
        !_hosting ||
        !_foreground ||
        _subscription != null) {
      return;
    }
    void ended() {
      _subscription = null;
      _protected = false;
      _awake = false;
      _update();
    }

    _subscription = background.start().listen(
      (running) {
        _protected = running;
        _update();
      },
      onDone: ended,
      onError: (Object error) {
        _log.w('Link sharing service unavailable: $error');
        ended();
      },
      cancelOnError: true,
    );
  }

  void _stopService() {
    // Cancelling releases the native lock too, including during startup.
    unawaited(_subscription?.cancel());
    _subscription = null;
    _protected = false;
    _connected = false;
    _awake = false;
  }

  void _updateAwake() {
    // A listening socket with no peer should never keep the CPU awake.
    final needed = _protected && _connected && !_foreground;
    if (needed == _awake) return;
    _awake = needed;
    unawaited(
      service!.keepAwake(needed).catchError((Object error) {
        _log.w('Could not update Link power state: $error');
      }),
    );
  }

  /// Why the host may or may not run, for the log.
  String get reason => _foreground
      ? 'the app is open'
      : _playing
      ? 'the app plays in the background'
      : _protected
      ? 'the sharing service is active'
      : 'the app is in the background with nothing playing';

  bool get _canRun => _foreground || _playing || _protected;

  void _update() {
    if (_disposed) return;
    _updateAwake();
    if (_canRun) {
      _timer?.cancel();
      _timer = null;
      _set(true);
      return;
    }
    if (!_allowed || _timer != null) return;
    _timer = Timer(grace, () {
      _timer = null;
      if (!_canRun) _set(false);
    });
  }

  void _set(bool allowed) {
    if (allowed == _allowed) return;
    _allowed = allowed;
    _onChanged(allowed, reason);
  }

  void dispose() {
    _disposed = true;
    _stopService();
    _timer?.cancel();
    _timer = null;
  }
}
