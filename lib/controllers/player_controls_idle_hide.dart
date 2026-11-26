import 'dart:async';

import 'package:flutter/foundation.dart';

/// Hides the player's controls over a full screen animated cover after a
/// quiet spell, and on a tap. A touch on the player starts the wait over.
class PlayerControlsIdleHide extends ChangeNotifier {
  PlayerControlsIdleHide({
    required this.available,
    required this.autoHides,
    required this.blocked,
    this.delay = const Duration(seconds: 5),
  });

  /// Whether there is a full screen cover to show at all.
  final bool Function() available;

  /// Whether the controls may leave by themselves.
  final bool Function() autoHides;

  /// Something is open over the player: read as the wait ends, which then
  /// starts over.
  final bool Function() blocked;
  final Duration delay;

  bool _hidden = false;
  Timer? _timer;
  final _touches = <int>{};

  bool get hidden => _hidden;

  /// Call when what [available] or [autoHides] read has changed.
  void refresh() {
    if (!available()) {
      _timer?.cancel();
      _setHidden(false);
      return;
    }
    if (_hidden || !autoHides() || _touches.isNotEmpty) {
      _timer?.cancel();
      return;
    }
    // A change that is not the user's leaves a running wait alone.
    if (_timer?.isActive ?? false) return;
    _timer = Timer(delay, _onQuiet);
  }

  /// Starts the wait over, as after closing a menu.
  void restart() {
    _timer?.cancel();
    refresh();
  }

  void show() {
    _setHidden(false);
    restart();
  }

  void toggle() {
    if (!available()) return;
    if (_hidden) {
      show();
    } else {
      _timer?.cancel();
      _setHidden(true);
    }
  }

  void touchDown(int pointer) {
    _touches.add(pointer);
    _timer?.cancel();
  }

  void touchUp(int pointer) {
    if (_touches.remove(pointer) && _touches.isEmpty) restart();
  }

  void _onQuiet() {
    if (!available() || !autoHides()) return;
    if (blocked() || _touches.isNotEmpty) {
      _timer = Timer(delay, _onQuiet);
      return;
    }
    _setHidden(true);
  }

  void _setHidden(bool hidden) {
    if (_hidden == hidden) return;
    _hidden = hidden;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
