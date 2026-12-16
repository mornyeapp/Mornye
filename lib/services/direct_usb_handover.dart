import 'package:flutter/foundation.dart';

/// When Direct USB takes a DAC from Android or hands it back. Android can
/// report those moments as the DAC's output leaving and coming back, which
/// is neither an unplug nor a plug.
class DirectUsbHandover {
  /// How long after a hand-back Android may still report the DAC returning.
  static const settle = Duration(seconds: 5);

  /// The clock, replaceable in tests.
  @visibleForTesting
  DateTime Function() now = DateTime.now;

  final _holders = <Object>{};
  DateTime? _releasedAt;

  /// A Direct USB output is opening the DAC or holds it.
  bool get holds => _holders.isNotEmpty;

  /// The DAC is held, or was handed back less than [settle] ago.
  bool get active {
    if (holds) return true;
    final released = _releasedAt;
    if (released == null) return false;
    final elapsed = now().difference(released);
    return !elapsed.isNegative && elapsed < settle;
  }

  /// [owner] starts opening the DAC, including the wait for USB access.
  void claim(Object owner) => _holders.add(owner);

  /// [owner] closed its output or let go of the DAC. Nothing if it held none.
  void release(Object owner) {
    if (_holders.remove(owner)) _releasedAt = now();
  }

  @visibleForTesting
  void reset() {
    _holders.clear();
    _releasedAt = null;
    now = DateTime.now;
  }
}

/// The app's one Direct USB connection to a DAC.
final directUsbHandover = DirectUsbHandover();
