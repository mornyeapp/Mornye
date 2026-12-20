import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderMouseRegion;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Overrides [desktopTitleBarInContent] in tests.
bool? debugDesktopTitleBarInContentOverride;

/// Whether the window content reaches under a transparent title bar, with
/// the window controls over the top of the sidebar. The macOS
/// window does this (`macos/Runner/MainFlutterWindow.swift`); Windows and
/// Linux keep their native frame.
bool get desktopTitleBarInContent =>
    debugDesktopTitleBarInContentOverride ??
    (isDesktopPlatform &&
        Platform.isMacOS &&
        desktopWindowMode.value == DesktopWindowMode.windowed);

class DesktopWindowModeScope
    extends InheritedNotifier<ValueNotifier<DesktopWindowMode>> {
  DesktopWindowModeScope({super.key, required super.child})
    : super(notifier: desktopWindowMode);
}

bool desktopTitleBarInContentFor(BuildContext context) {
  context.dependOnInheritedWidgetOfExactType<DesktopWindowModeScope>();
  return desktopTitleBarInContent;
}

/// Height of the title bar row at the top of the window content. The
/// traffic lights sit centered in it, so the sidebar starts below it. Keep
/// in sync with `titleBarHeight` in `MainFlutterWindow.swift`.
const double desktopTitleBarHeight = 52;

/// Width the traffic lights take at the leading edge of the title bar row.
const double desktopWindowControlsWidth = 78;

/// [desktopTitleBarHeight] in the app's logical pixels. The traffic lights
/// keep their native size at every Interface size, so the row does too.
double desktopTitleBarHeightFor(BuildContext context) =>
    desktopTitleBarHeight / AdaptiveUiScale.of(context);

/// [desktopWindowControlsWidth] in the app's logical pixels.
double desktopWindowControlsWidthFor(BuildContext context) =>
    desktopWindowControlsWidth / AdaptiveUiScale.of(context);

const _windowChannel = MethodChannel('com.zarz.mornye/window');

void Function(int)? onDesktopHotKey;

/// A negative scan code removes just this registration.
Future<bool> setDesktopHotKey(int id, int code, int modifiers) async {
  try {
    return await _windowChannel.invokeMethod<bool>('setHotKey', {
          'id': id,
          'code': code,
          'modifiers': modifiers,
        }) ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

enum DesktopWindowMode { windowed, fullscreen, borderless }

final desktopWindowMode = ValueNotifier(DesktopWindowMode.windowed);
DesktopWindowMode _beforeFullScreen = DesktopWindowMode.windowed;
bool _changingWindowMode = false;
int _windowModeRevision = 0;

/// Actual native state, also used by the full screen lyrics presentation.
final desktopWindowFullScreen = ValueNotifier<bool>(false);

void _receiveWindowMode(DesktopWindowMode mode) {
  _windowModeRevision++;
  if (mode == DesktopWindowMode.fullscreen &&
      desktopWindowMode.value != DesktopWindowMode.fullscreen) {
    _beforeFullScreen = desktopWindowMode.value;
  }
  desktopWindowMode.value = mode;
  desktopWindowFullScreen.value = mode == DesktopWindowMode.fullscreen;
}

DesktopWindowMode? _parseWindowMode(Object? value) {
  for (final mode in DesktopWindowMode.values) {
    if (value == mode.name) return mode;
  }
  return null;
}

/// Follows the window in and out of full screen. Call once at startup.
void listenDesktopWindowFullScreen() {
  if (!isDesktopPlatform) return;
  final revision = _windowModeRevision;
  _windowChannel.setMethodCallHandler((call) async {
    if (call.method == 'hotKey' && call.arguments is int) {
      onDesktopHotKey?.call(call.arguments as int);
    } else if (call.method == 'windowModeChanged') {
      final mode = _parseWindowMode(call.arguments);
      if (mode != null) _receiveWindowMode(mode);
    } else if (call.method == 'fullScreenChanged') {
      final fullScreen = call.arguments == true;
      if (fullScreen || desktopWindowFullScreen.value) {
        _receiveWindowMode(
          fullScreen ? DesktopWindowMode.fullscreen : _beforeFullScreen,
        );
      }
    }
  });
  unawaited(() async {
    try {
      final mode = _parseWindowMode(
        await _windowChannel.invokeMethod<String>('getWindowMode'),
      );
      if (mode != null && revision == _windowModeRevision) {
        _receiveWindowMode(mode);
      }
    } on MissingPluginException {
      // Older runners only expose the fullscreen query.
      try {
        final fullScreen = await _windowChannel.invokeMethod<bool>(
          'isFullScreen',
        );
        if (revision == _windowModeRevision) {
          _receiveWindowMode(
            fullScreen == true
                ? DesktopWindowMode.fullscreen
                : DesktopWindowMode.windowed,
          );
        }
      } on MissingPluginException {
        // A runner without window state support.
      } on PlatformException {
        // The window may close while the call is in flight.
      }
    } on PlatformException {
      // The window may close while the call is in flight.
    }
  }());
}

/// Changes native mode and waits for its acknowledgement, including AppKit
/// and window-manager transitions. A rejected request never changes UI state.
Future<bool> setDesktopWindowMode(DesktopWindowMode mode) async {
  if (!isDesktopPlatform || _changingWindowMode) return false;
  if (desktopWindowMode.value == mode) return true;
  _changingWindowMode = true;
  final changed = Completer<void>();
  void receive() {
    if (desktopWindowMode.value == mode && !changed.isCompleted) {
      changed.complete();
    }
  }

  desktopWindowMode.addListener(receive);
  try {
    final accepted = await _windowChannel.invokeMethod<bool>('setWindowMode', {
      'mode': mode.name,
    });
    if (accepted != true) return false;
    receive();
    await changed.future.timeout(const Duration(seconds: 4));
    return true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  } on TimeoutException {
    try {
      final actualMode = _parseWindowMode(
        await _windowChannel.invokeMethod<String>('getWindowMode'),
      );
      if (actualMode != null) {
        _receiveWindowMode(actualMode);
        return actualMode == mode;
      }
    } on MissingPluginException {
      // The runner closed during the transition.
    } on PlatformException {
      // Keep the last state reported by the runner.
    }
    return false;
  } finally {
    desktopWindowMode.removeListener(receive);
    _changingWindowMode = false;
  }
}

Future<bool> toggleDesktopFullScreen() => setDesktopWindowMode(
  desktopWindowMode.value == DesktopWindowMode.fullscreen
      ? _beforeFullScreen
      : DesktopWindowMode.fullscreen,
);

Future<bool> toggleDesktopBorderless() => setDesktopWindowMode(
  desktopWindowMode.value == DesktopWindowMode.borderless
      ? DesktopWindowMode.windowed
      : DesktopWindowMode.borderless,
);

Future<bool> leaveDesktopWindowMode() => setDesktopWindowMode(
  desktopWindowMode.value == DesktopWindowMode.fullscreen
      ? _beforeFullScreen
      : DesktopWindowMode.windowed,
);

Future<void> minimizeDesktopWindow() => _invokeWindow('minimizeWindow');
Future<void> zoomDesktopWindow() => _invokeWindow('zoomWindow');
Future<void> closeDesktopWindow() => _invokeWindow('closeWindow');
Future<void> resizeDesktopWindow({required bool fromLeft}) => _invokeWindow(
  'startResize',
  {'edge': fromLeft ? 'bottomLeft' : 'bottomRight'},
);

/// Whether the window can turn into the mini player. Every desktop runner
/// implements it: `MainFlutterWindow.swift` on macOS, `flutter_window.cpp`
/// on Windows and `my_application.cc` on Linux.
bool get desktopMiniPlayerSupported => isDesktopPlatform;

/// Shrinks the window into the floating mini player panel of [size], or
/// resizes the panel. Returns false when the window cannot, such as in full
/// screen.
Future<bool> openDesktopMiniPlayerWindow(Size size) async {
  if (_changingWindowMode) return false;
  try {
    final opened = await _windowChannel.invokeMethod<bool>('openMiniPlayer', {
      'width': size.width,
      'height': size.height,
    });
    return opened ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

/// Returns the window from the mini player to its full size and place.
Future<void> closeDesktopMiniPlayerWindow() => _invokeWindow('closeMiniPlayer');

/// Whether the app is the active one. Like a native window's, Mornye's
/// desktop chrome dims while another app is in front.
ValueListenable<bool> get desktopWindowActive {
  _windowActivity ??= AppLifecycleListener(
    onStateChange: (state) => _windowActive.value =
        !isDesktopPlatform || state == AppLifecycleState.resumed,
  );
  return _windowActive;
}

final _windowActive = ValueNotifier<bool>(true);
AppLifecycleListener? _windowActivity;

Future<void> _invokeWindow(String method, [Object? arguments]) async {
  try {
    await _windowChannel.invokeMethod<void>(method, arguments);
  } on MissingPluginException {
    // A runner without the window channel.
  } on PlatformException {
    // The window may close while the call is in flight.
  }
}

/// Overrides [desktopNativeTitleBarColored] in tests.
bool? debugDesktopNativeTitleBarColoredOverride;

/// Whether the window keeps a native title bar that takes the app's color.
/// Windows does (`windows/runner/flutter_window.cpp`): left alone, the bar
/// follows the system theme and parts from the app under it.
bool get desktopNativeTitleBarColored =>
    debugDesktopNativeTitleBarColoredOverride ??
    (isDesktopPlatform && Platform.isWindows);

/// Gives the native title bar the color of what shows under it, so the
/// window reads as one piece. The highest [layer] mounted wins, then the
/// newest: the shell covers the app's page color and Now Playing covers the
/// shell.
class DesktopTitleBarColor extends StatefulWidget {
  const DesktopTitleBarColor({
    super.key,
    required this.color,
    this.layer = 0,
    required this.child,
  });

  final Color color;
  final int layer;
  final Widget child;

  static final _mounted = <_DesktopTitleBarColorState>[];
  static int? _sent;
  static bool _scheduled = false;

  /// Forgets the color the runner has, so the next one is sent again.
  @visibleForTesting
  static void debugReset() => _sent = null;

  static void _changed() {
    if (!desktopNativeTitleBarColored || _scheduled) return;
    _scheduled = true;
    // After the frame, so a page swap sends only the color it ends on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _DesktopTitleBarColorState? top;
      for (final state in _mounted) {
        if (top == null || state.widget.layer >= top.widget.layer) top = state;
      }
      if (top == null) return;
      final color = top.widget.color;
      final rgb = color.toARGB32() & 0xffffff;
      if (rgb == _sent) return;
      _sent = rgb;
      final luminance = color.computeLuminance();
      unawaited(
        _invokeWindow('setTitleBarColor', {
          'color': rgb,
          // A dark bar takes the light title and caption buttons.
          'dark': (luminance + 0.05) * (luminance + 0.05) <= 0.15,
        }),
      );
    });
  }

  @override
  State<DesktopTitleBarColor> createState() => _DesktopTitleBarColorState();
}

class _DesktopTitleBarColorState extends State<DesktopTitleBarColor> {
  @override
  void initState() {
    super.initState();
    DesktopTitleBarColor._mounted.add(this);
    DesktopTitleBarColor._changed();
  }

  @override
  void didUpdateWidget(DesktopTitleBarColor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color != widget.color || oldWidget.layer != widget.layer) {
      DesktopTitleBarColor._changed();
    }
  }

  @override
  void dispose() {
    DesktopTitleBarColor._mounted.remove(this);
    DesktopTitleBarColor._changed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Part of the title bar row: dragging it moves the window and, with
/// [zoomOnDoubleClick], a double click zooms it like a native title bar.
/// Widgets inside or behind it keep their clicks. Without a title bar in
/// the content ([desktopTitleBarInContent]) it only shows [child], unless
/// the window has no frame at all ([frameless]).
class DesktopWindowDragArea extends StatefulWidget {
  const DesktopWindowDragArea({
    super.key,
    this.child,
    this.zoomOnDoubleClick = false,
    this.frameless = false,
  });

  final Widget? child;

  /// The window has no frame to drag (the mini player), so the area moves
  /// it on every desktop platform.
  final bool frameless;

  /// Zooms (or minimizes, per the system setting) on a double click. Leave
  /// it off where buttons share the area, so their clicks never wait for a
  /// second one.
  final bool zoomOnDoubleClick;

  @override
  State<DesktopWindowDragArea> createState() => _DesktopWindowDragAreaState();
}

class _DesktopWindowDragAreaState extends State<DesktopWindowDragArea> {
  Duration? _lastDown;
  Offset? _lastPosition;

  /// Whether [position] is on a button inside this area, which sets a
  /// cursor of its own: a press there stays with it, as on a native toolbar
  /// button. Content scrolled under the area is larger than it.
  bool _onControl(Offset position, int viewId) {
    final area = context.findRenderObject();
    if (area is! RenderBox || !area.attached) return false;
    // Both rects in the layout's units; the hit test takes the window's.
    Rect onScreen(RenderBox box) =>
        AdaptiveUiScale.fromWindow(context, box.localToGlobal(Offset.zero)) &
        box.size;
    final bounds = onScreen(area).inflate(1);
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, position, viewId);
    for (final entry in result.path) {
      final target = entry.target;
      if (target is! RenderMouseRegion || target.cursor == MouseCursor.defer) {
        continue;
      }
      final rect = onScreen(target);
      if (bounds.contains(rect.topLeft) && bounds.contains(rect.bottomRight)) {
        return true;
      }
    }
    return false;
  }

  bool _pressing = false;
  bool _leftWhilePressing = false;

  @override
  void dispose() {
    // An area removed under the pointer gets no exit.
    DesktopNoWindowDrag._hover(this, false);
    super.dispose();
  }

  /// A press on a button that opens a menu leaves the area under the menu;
  /// the window stays still until that press ends.
  void _onExit(PointerExitEvent event) {
    if (_pressing) {
      _leftWhilePressing = true;
    } else {
      DesktopNoWindowDrag._hover(this, false);
    }
  }

  void _onPressEnd(PointerEvent event) {
    _pressing = false;
    if (_leftWhilePressing) {
      _leftWhilePressing = false;
      DesktopNoWindowDrag._hover(this, false);
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryMouseButton ||
        DesktopNoWindowDrag.covers(event.position, event.viewId)) {
      return;
    }
    final lastDown = _lastDown;
    final lastPosition = _lastPosition;
    if (lastDown != null &&
        lastPosition != null &&
        event.timeStamp - lastDown <= kDoubleTapTimeout &&
        (event.position - lastPosition).distance <= kDoubleTapSlop) {
      _lastDown = null;
      _lastPosition = null;
      unawaited(_invokeWindow('titleBarDoubleClick'));
      return;
    }
    _lastDown = event.timeStamp;
    _lastPosition = event.position;
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    if (!desktopTitleBarInContentFor(context) && !widget.frameless) {
      return child ?? const SizedBox.shrink();
    }
    Widget area = RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        _WindowPanRecognizer:
            GestureRecognizerFactoryWithHandlers<_WindowPanRecognizer>(
              () => _WindowPanRecognizer(debugOwner: this),
              (recognizer) => recognizer
                ..onControl = _onControl
                ..onStart = (_) => unawaited(_invokeWindow('startDrag')),
            ),
      },
      child: child,
    );
    if (!widget.frameless) {
      // macOS moves the window from its own title bar strip before Flutter
      // sees the press, so it stops while the pointer is on a button.
      area = MouseRegion(
        opaque: false,
        hitTestBehavior: HitTestBehavior.translucent,
        onHover: (event) => DesktopNoWindowDrag._hover(
          this,
          _onControl(event.position, event.viewId),
        ),
        onExit: _onExit,
        child: area,
      );
      area = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _pressing = true,
        onPointerUp: _onPressEnd,
        onPointerCancel: _onPressEnd,
        child: area,
      );
    }
    if (widget.zoomOnDoubleClick) {
      area = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        child: area,
      );
    }
    return area;
  }
}

/// A window drag that leaves a press on a [DesktopNoWindowDrag] or on a
/// button to the widget under it.
class _WindowPanRecognizer extends PanGestureRecognizer {
  _WindowPanRecognizer({super.debugOwner});

  bool Function(Offset position, int viewId)? onControl;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      !DesktopNoWindowDrag.covers(event.position, event.viewId) &&
      !(onControl?.call(event.position, event.viewId) ?? false) &&
      super.isPointerAllowed(event);
}

/// Keeps drags that start on [child] for it, inside a title bar row whose
/// drags move the window: a text field selects text there, as a native
/// toolbar field does.
class DesktopNoWindowDrag extends StatefulWidget {
  const DesktopNoWindowDrag({super.key, required this.child});

  final Widget child;

  static final _shown = <_DesktopNoWindowDragState>{};

  /// Regions, and drag areas with a button, under the pointer.
  static final _hovered = <State>{};
  static bool _blocking = false;

  /// macOS moves the window for a press in its own title bar strip before
  /// Flutter sees it, so the runner turns that off while one is hovered.
  static void _hover(State state, bool hovered) {
    hovered ? _hovered.add(state) : _hovered.remove(state);
    final blocking = _hovered.isNotEmpty;
    if (blocking == _blocking ||
        defaultTargetPlatform != TargetPlatform.macOS) {
      return;
    }
    _blocking = blocking;
    // Drags come back once no region is hovered.
    unawaited(_invokeWindow('setWindowDragsEnabled', !blocking));
  }

  /// Whether a press at [position], in global coordinates, lands on one of
  /// them. A hit test leaves out hidden pages that are still laid out.
  static bool covers(Offset position, int viewId) {
    if (_shown.isEmpty) return false;
    final boxes = {
      for (final state in _shown) state.context.findRenderObject(),
    };
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, position, viewId);
    return result.path.any((entry) => boxes.contains(entry.target));
  }

  @override
  State<DesktopNoWindowDrag> createState() => _DesktopNoWindowDragState();
}

class _DesktopNoWindowDragState extends State<DesktopNoWindowDrag> {
  @override
  void initState() {
    super.initState();
    DesktopNoWindowDrag._shown.add(this);
  }

  @override
  void dispose() {
    DesktopNoWindowDrag._shown.remove(this);
    // A region removed under the pointer gets no exit.
    DesktopNoWindowDrag._hover(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    opaque: false,
    onEnter: (_) => DesktopNoWindowDrag._hover(this, true),
    onExit: (_) => DesktopNoWindowDrag._hover(this, false),
    child: widget.child,
  );
}
