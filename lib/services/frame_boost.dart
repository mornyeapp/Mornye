import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/utils/view_display.dart';

/// Android's performance hint session for the threads that draw.
abstract interface class HintSession {
  /// How long the UI thread's part of a frame may take.
  void target(int nanos);

  /// Work starts after a rest.
  void reset();

  /// The next frame is heavier than the ones before it.
  void increase();

  /// How long the UI thread's part of the last frame took.
  void report(int nanos);

  void close();
}

/// Half a frame: the raster thread works after the UI thread and needs the
/// rest, and Flutter reports its time too late to be of use here.
int uiWorkTarget(double refreshRate) {
  final rate = refreshRate.isFinite && refreshRate >= 1 ? refreshRate : 60.0;
  return (1e9 / rate / 2).round();
}

/// Asks Android for processor speed at the start of a movement.
///
/// After a rest the processor runs slowly, and the first frames of a page
/// that opens are late before the system notices the load. A finger on the
/// screen or the back button announces that load, and the frames that follow
/// report their time for [tail]. At rest nothing is asked or reported.
class FrameBoost {
  FrameBoost({
    required this.open,
    required this.refreshRate,
    int Function()? clock,
  }) : _clock = clock ?? _uptime();

  static int Function() _uptime() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMicroseconds;
  }

  /// Longer than any page transition, short enough to end with it.
  static const tail = Duration(seconds: 1);

  /// Opening waits until the app has started or returned.
  static const openDelay = Duration(seconds: 2);

  /// A short trip to another app keeps the session, unused.
  static const closeDelay = Duration(seconds: 30);

  /// Opens a session with a target, or null where the phone has none.
  final Future<HintSession?> Function(int targetNanos) open;
  final double Function() refreshRate;

  /// Microseconds.
  final int Function() _clock;

  HintSession? _session;
  Timer? _wait;
  bool _shown = false;
  bool _wanted = true;
  bool _asked = false;
  int _target = 0;
  int _until = 0;
  int? _frameStart;

  bool get _allowed => _shown && _wanted;

  /// Whether the app shows and battery saver is off.
  void allow(bool allowed) {
    _shown = allowed;
    _follow();
  }

  /// Whether performance mode is on in Settings.
  void want(bool wanted) {
    if (wanted == _wanted) return;
    _wanted = wanted;
    _follow();
  }

  void _follow() {
    _until = 0;
    _wait?.cancel();
    _wait = _allowed ? Timer(openDelay, _open) : Timer(closeDelay, _close);
  }

  Future<void> _open() async {
    // A phone without support is asked once.
    if (_asked) return;
    _asked = true;
    final target = uiWorkTarget(refreshRate());
    final session = await open(target);
    if (session == null) return;
    _session = session;
    _target = target;
    // The app left for good while the session opened.
    if (!_allowed && _wait?.isActive != true) _wait = Timer(closeDelay, _close);
  }

  void _close() {
    final session = _session;
    if (session == null) return;
    _session = null;
    _asked = false;
    session.close();
  }

  /// A finger touches the screen or moves on it.
  void touch() => _move(heavier: false);

  /// A finger lifts or the back button is pressed: a page may open now.
  void act() => _move(heavier: true);

  /// A list runs on after the finger: the movement lasts longer.
  void keep() {
    final now = _clock();
    if (now < _until) _until = now + tail.inMicroseconds;
  }

  void _move({required bool heavier}) {
    final session = _session;
    if (session == null || !_allowed) return;
    final now = _clock();
    final rested = now >= _until;
    _until = now + tail.inMicroseconds;
    if (rested) {
      final target = uiWorkTarget(refreshRate());
      if (target != _target) session.target(_target = target);
      session.reset();
    } else if (heavier) {
      session.increase();
    }
  }

  void frameStarted() {
    _frameStart = null;
    if (_session == null || !_allowed) return;
    final now = _clock();
    if (now < _until) _frameStart = now;
  }

  void frameEnded() {
    final start = _frameStart;
    if (start == null) return;
    _frameStart = null;
    final spent = (_clock() - start) * 1000;
    // A page that opens is light here and heavy for the raster thread, whose
    // time is not known yet. Less than the target would slow both down.
    _session?.report(spent < _target ? _target : spent);
  }
}

FrameBoost? _running;

final _supported = ValueNotifier(false);

/// Whether this phone takes such hints: Android 13 or later, and a session
/// that opened if one was asked for.
final frameBoostSupportedProvider = Provider<bool>((ref) {
  _supported.addListener(ref.invalidateSelf);
  ref.onDispose(() => _supported.removeListener(ref.invalidateSelf));
  return _supported.value;
});

/// Follows performance mode in Settings.
void setFrameBoostWanted(bool wanted) => _running?.want(wanted);

/// Tells the boost about lists in [child] that run on after a finger. A list
/// that the app moves by itself does not count.
class FrameBoostScrolls extends StatefulWidget {
  const FrameBoostScrolls({super.key, this.boost, required this.child});

  /// The one [startFrameBoost] made, if null.
  @visibleForTesting
  final FrameBoost? boost;
  final Widget child;

  @override
  State<FrameBoostScrolls> createState() => _FrameBoostScrollsState();
}

class _FrameBoostScrollsState extends State<FrameBoostScrolls> {
  bool _byHand = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification is UserScrollNotification) {
      _byHand = notification.direction != ScrollDirection.idle;
    } else if (_byHand && notification is ScrollUpdateNotification) {
      (widget.boost ?? _running)?.keep();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
}

/// Follows the activity from now on. Call once, before `runApp`, so that the
/// back button is seen before the app handles it.
void startFrameBoost() {
  final dispatcher = PlatformDispatcher.instance;
  var hooked = false;
  var asked = false;
  late final FrameBoost boost;
  boost = FrameBoost(
    refreshRate: () =>
        displayOf(dispatcher.views.firstOrNull)?.refreshRate ?? 60,
    open: (target) async {
      final session = await _openHintSession(target);
      if (session != null && !hooked) {
        hooked = true;
        _hook(dispatcher, boost);
      }
      _supported.value = session != null;
      return session;
    },
  );
  _running = boost;
  const MethodChannel('com.zarz.mornye/frame_boost').setMethodCallHandler((
    call,
  ) async {
    if (call.method != 'allow') return;
    // Only Android 13 and later sends this.
    if (!asked) _supported.value = asked = true;
    boost.allow(call.arguments == true);
  });
  WidgetsBinding.instance.addObserver(_BackPress(boost));
}

/// Wraps the binding's callbacks: they come before any widget's work.
void _hook(PlatformDispatcher dispatcher, FrameBoost boost) {
  final pointer = dispatcher.onPointerDataPacket;
  final begin = dispatcher.onBeginFrame;
  final draw = dispatcher.onDrawFrame;
  if (pointer == null || begin == null || draw == null) return;
  dispatcher
    ..onPointerDataPacket = (packet) {
      for (final data in packet.data) {
        if (data.change == PointerChange.up) {
          boost.act();
        } else if (data.change == PointerChange.down ||
            data.change == PointerChange.move) {
          boost.touch();
        }
      }
      pointer(packet);
    }
    ..onBeginFrame = (time) {
      boost.frameStarted();
      begin(time);
    }
    ..onDrawFrame = () {
      draw();
      boost.frameEnded();
    };
}

class _BackPress with WidgetsBindingObserver {
  _BackPress(this._boost);

  final FrameBoost _boost;

  @override
  Future<bool> didPopRoute() {
    _boost.act();
    return SynchronousFuture(false);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    _boost.act();
    return false;
  }
}

Future<HintSession?> _openHintSession(int target) async {
  try {
    final ui = DynamicLibrary.process()
        .lookupFunction<Int32 Function(), int Function()>('gettid')();
    // Reading the thread names and the calls to the system take milliseconds.
    final address = await Isolate.run(() => _createSession(ui, target));
    return address == 0 ? null : _NativeSession(Pointer.fromAddress(address));
  } on Object {
    return null;
  }
}

int _createSession(int uiThread, int target) {
  final android = DynamicLibrary.open('libandroid.so');
  if (!android.providesSymbol('APerformanceHint_createSession')) return 0;
  final manager = android
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'APerformanceHint_getManager',
      )();
  if (manager == nullptr) return 0;
  final updateRate = android
      .lookupFunction<
        Int64 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('APerformanceHint_getPreferredUpdateRateNanos')(manager);
  // Not positive where the phone has no hint sessions.
  if (updateRate <= 0) return 0;
  final raster = _rasterThreads();
  if (raster.isEmpty) return 0;
  final threads = [uiThread, ...raster];
  return using((arena) {
    final ids = arena<Int32>(threads.length);
    ids.asTypedList(threads.length).setAll(0, threads);
    return android
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Int32>, UintPtr, Int64),
          Pointer<Void> Function(Pointer<Void>, Pointer<Int32>, int, int)
        >('APerformanceHint_createSession')(
          manager,
          ids,
          threads.length,
          target,
        )
        .address;
  });
}

/// The engine names them "1.raster", "2.raster" and so on. A second engine's
/// thread sleeps while this one draws, so having it in the session is free.
List<int> _rasterThreads() {
  final threads = <int>[];
  for (final thread in Directory('/proc/self/task').listSync()) {
    try {
      final name = File('${thread.path}/comm').readAsStringSync().trim();
      if (name.endsWith('.raster')) {
        threads.add(int.parse(thread.path.split('/').last));
      }
    } on FileSystemException {
      // The thread ended meanwhile.
    }
  }
  return threads;
}

typedef _SetNanos = int Function(Pointer<Void>, int);
typedef _NativeSetNanos = Int Function(Pointer<Void>, Int64);
typedef _Notify = int Function(Pointer<Void>, bool, bool, Pointer<Utf8>);
typedef _NativeNotify = Int Function(Pointer<Void>, Bool, Bool, Pointer<Utf8>);

/// Every call returns an error code, which needs no answer: a hint that was
/// refused only leaves the processor as it is.
class _NativeSession implements HintSession {
  _NativeSession(this._session);

  final Pointer<Void> _session;
  final Pointer<Utf8> _name = 'movement'.toNativeUtf8();

  static final _android = DynamicLibrary.open('libandroid.so');
  static final _SetNanos _target = _android
      .lookupFunction<_NativeSetNanos, _SetNanos>(
        'APerformanceHint_updateTargetWorkDuration',
      );
  static final _SetNanos _report = _android
      .lookupFunction<_NativeSetNanos, _SetNanos>(
        'APerformanceHint_reportActualWorkDuration',
      );
  static final _Notify? _reset = _notify(
    'APerformanceHint_notifyWorkloadReset',
  );
  static final _Notify? _increase = _notify(
    'APerformanceHint_notifyWorkloadIncrease',
  );

  /// Android 16 and later; before it only the reported times help.
  static _Notify? _notify(String symbol) => _android.providesSymbol(symbol)
      ? _android.lookupFunction<_NativeNotify, _Notify>(symbol)
      : null;

  @override
  void target(int nanos) => _target(_session, nanos);

  @override
  void reset() => _reset?.call(_session, true, false, _name);

  @override
  void increase() => _increase?.call(_session, true, false, _name);

  @override
  void report(int nanos) => _report(_session, nanos);

  @override
  void close() {
    _android.lookupFunction<
      Void Function(Pointer<Void>),
      void Function(Pointer<Void>)
    >('APerformanceHint_closeSession')(_session);
    malloc.free(_name);
  }
}
