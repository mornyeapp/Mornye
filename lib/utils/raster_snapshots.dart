import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether a synchronous raster snapshot (`toImageSync`) is safe now.
///
/// Impeller's Android GLES backend can crash making one while no surface
/// shows the app, as on the first frames after a return from the background.
/// After [start], snapshots on Android wait until the engine has drawn a
/// frame to the current surface. Elsewhere, and in tests, they always may.
class RasterSnapshots with WidgetsBindingObserver {
  RasterSnapshots._();

  static final _gate = RasterSnapshots._();
  static const _channel = MethodChannel('com.zarz.mornye/surface');
  static final _ready = ValueNotifier<bool>(true);

  /// Changes when snapshots become safe or unsafe; listeners redraw then.
  static ValueListenable<bool> get readiness => _ready;

  static bool get ready => _ready.value;

  bool _started = false;
  bool _displayed = true;

  /// Follows the Android surface from now on. Call once, after the binding.
  static Future<void> start() async {
    final gate = _gate;
    if (gate._started) return;
    gate._started = true;
    gate._displayed = false;
    WidgetsBinding.instance.addObserver(gate);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'displayed') gate._show(call.arguments == true);
    });
    gate._update();
    try {
      gate._show(await _channel.invokeMethod<bool>('displayed') ?? true);
    } on MissingPluginException {
      gate._show(true);
    } on PlatformException {
      gate._show(true);
    }
  }

  void _show(bool displayed) {
    _displayed = displayed;
    _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _update();

  void _update() {
    final state = WidgetsBinding.instance.lifecycleState;
    final away =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    _ready.value = _displayed && !away;
  }

  @visibleForTesting
  static void debugReset() {
    final gate = _gate;
    if (gate._started) WidgetsBinding.instance.removeObserver(gate);
    gate._started = false;
    gate._displayed = true;
    _channel.setMethodCallHandler(null);
    _ready.value = true;
  }
}
