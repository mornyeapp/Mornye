import 'dart:async';

import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EButtonGroup, M3ESlider;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/tv_focus_traversal.dart';

/// Keeps the touch behavior while making cover tiles reachable by a remote.
class TvTapTarget extends StatelessWidget {
  const TvTapTarget({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onLongPressUp,
    this.behavior,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// The release of a held press, which then does not count as a tap.
  final VoidCallback? onLongPressUp;
  final HitTestBehavior? behavior;

  @override
  Widget build(BuildContext context) => TvFocusable(
    onPressed: onTap,
    onMenu: onLongPress,
    child: GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressUp: onLongPressUp,
      behavior: behavior,
      child: child,
    ),
  );
}

/// Lets a remote select a surface that already owns its touch gestures.
/// [TvNavigation] runs [onPressed] on OK and [onMenu] on a held OK.
class TvFocusable extends StatelessWidget {
  const TvFocusable({
    super.key,
    required this.onPressed,
    required this.child,
    this.onMenu,
    this.focusNode,
    this.onKeyEvent,
    this.onFocusChange,
    this.autofocus = false,
    this.drawsFocus = false,
  });

  final VoidCallback? onPressed;
  final VoidCallback? onMenu;
  final FocusNode? focusNode;

  /// The arrows of a shelf or list that is one stop for the remote. What it
  /// leaves ignored moves the focus on.
  final FocusOnKeyEventCallback? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;
  final bool autofocus;

  /// Whether [child] shows the focus itself, without the remote's ring.
  final bool drawsFocus;
  final Widget child;

  @override
  Widget build(BuildContext context) => !isAndroidTv || onPressed == null
      ? child
      : Focus(
          focusNode: focusNode,
          onKeyEvent: onKeyEvent,
          onFocusChange: onFocusChange,
          autofocus: autofocus,
          child: child,
        );
}

/// The keys a remote, gamepad or keyboard presses an item with.
final _pressKeys = {
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.gameButtonA,
  LogicalKeyboardKey.space,
};

/// A press key on its way down on [node]. While it [waits], a release
/// presses the item and a repeat holds it.
class _TvPress {
  _TvPress(this.key, this.node, {required this.waits});

  final LogicalKeyboardKey key;
  final FocusNode node;
  bool waits;
}

/// Shared by every route, including setup, sheets and the full player.
class TvNavigation extends ConsumerStatefulWidget {
  const TvNavigation({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<TvNavigation> createState() => _TvNavigationState();
}

class _TvNavigationState extends ConsumerState<TvNavigation> {
  final _viewportKey = GlobalKey();
  final _idle = FocusNode(debugLabel: 'TV remote', skipTraversal: true);
  final _repaint = ValueNotifier<int>(0);
  final _policy = TvFocusTraversalPolicy();
  bool _repaintPending = false;
  Rect? _ring;
  Timer? _focusRecovery;
  int _focusRecoveryAttempts = 0;
  Listenable? _routeMotion;
  _TvPress? _press;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
    FocusManager.instance
      ..addEarlyKeyEventHandler(_followPress)
      ..addEarlyKeyEventHandler(_leaveSlider);
    _focusChanged();
    WidgetsBinding.instance.addPostFrameCallback(_followFocus);
  }

  static TraversalDirection? _directionOf(LogicalKeyboardKey key) =>
      switch (key) {
        LogicalKeyboardKey.arrowUp => TraversalDirection.up,
        LogicalKeyboardKey.arrowDown => TraversalDirection.down,
        LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
        LogicalKeyboardKey.arrowRight => TraversalDirection.right,
        _ => null,
      };

  /// The expressive slider changes with all four arrows, which would hold
  /// the remote. The two across it move on instead.
  KeyEventResult _leaveSlider(KeyEvent event) {
    final direction = _directionOf(event.logicalKey);
    final focused = FocusManager.instance.primaryFocus;
    if (direction == null || focused == null) return KeyEventResult.ignored;
    final axis = switch (direction) {
      TraversalDirection.up || TraversalDirection.down => Axis.vertical,
      TraversalDirection.left || TraversalDirection.right => Axis.horizontal,
    };
    final slider = focused.context?.findAncestorWidgetOfExactType<M3ESlider>();
    if (slider == null || slider.axis == axis) return KeyEventResult.ignored;
    if (event is! KeyUpEvent) _policy.inDirection(focused, direction);
    return KeyEventResult.handled;
  }

  void _focusChanged() {
    _scheduleRepaint();
    final focused = FocusManager.instance.primaryFocus;
    final focusedContext = focused?.context;
    _routeMotion?.removeListener(_routeChanged);
    final route = focusedContext == null ? null : ModalRoute.of(focusedContext);
    _routeMotion = Listenable.merge([
      route?.animation,
      route?.secondaryAnimation,
    ]);
    _routeMotion!.addListener(_routeChanged);
    if (focused is FocusScopeNode ||
        focusedContext == null ||
        focused == _idle) {
      _scheduleFocusRecovery(restart: true);
      return;
    }
    _focusRecovery?.cancel();
    _focusRecovery = null;
    // Directional traversal also requests this for most built-in controls;
    // this covers custom focusable covers and the first item after a route.
    unawaited(
      Scrollable.ensureVisible(
        focusedContext,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ),
    );
  }

  void _scheduleFocusRecovery({bool restart = false}) {
    if (restart) {
      _focusRecovery?.cancel();
      _focusRecovery = null;
      _focusRecoveryAttempts = 0;
    }
    _focusRecovery ??= Timer(
      _focusRecoveryAttempts < 10
          ? const Duration(milliseconds: 100)
          : const Duration(seconds: 1),
      _recoverFocus,
    );
  }

  void _recoverFocus() {
    _focusRecovery = null;
    final primary = FocusManager.instance.primaryFocus;
    if (primary != _idle && primary is! FocusScopeNode && primary != null) {
      return;
    }
    final scope = primary is FocusScopeNode ? primary : primary?.nearestScope;
    final start = tvStartOf(
      (scope?.traversalDescendants ?? const <FocusNode>[]).where(
        (node) => node != _idle,
      ),
    );
    if (start != null) return start.requestFocus();
    _focusRecoveryAttempts++;
    _scheduleFocusRecovery();
  }

  void _routeChanged() {
    _scheduleRepaint();
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null || primary == _idle || primary is FocusScopeNode) {
      _scheduleFocusRecovery(restart: true);
    }
  }

  void _scheduleRepaint() {
    if (_repaintPending) return;
    _repaintPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _repaintPending = false;
      if (mounted) _repaint.value++;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Checks after every drawn frame where the focused control is: a page can
  /// move it without a scroll, such as when something above it grows.
  void _followFocus(Duration _) {
    if (!mounted) return;
    final ring = _focusedRect(_viewportKey, _idle);
    if (ring != _ring) {
      _ring = ring;
      _repaint.value++;
    }
    WidgetsBinding.instance.addPostFrameCallback(_followFocus);
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final mediaKey =
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause ||
        key == LogicalKeyboardKey.mediaTrackNext ||
        key == LogicalKeyboardKey.mediaTrackPrevious;
    if (mediaKey) {
      if (!ref.read(playerUiEnabledProvider)) return KeyEventResult.ignored;
      if (event is KeyDownEvent) {
        final controller = ref.read(musicPlayerControllerProvider);
        final playing = ref.read(playbackPlayingProvider);
        if (key == LogicalKeyboardKey.mediaTrackNext) {
          unawaited(controller.next());
        } else if (key == LogicalKeyboardKey.mediaTrackPrevious) {
          unawaited(controller.previous());
        } else if (key == LogicalKeyboardKey.mediaPlayPause ||
            key == LogicalKeyboardKey.mediaPlay && !playing ||
            key == LogicalKeyboardKey.mediaPause && playing) {
          unawaited(controller.togglePlayPause(playing));
        }
      }
      return KeyEventResult.handled;
    }

    final direction = _directionOf(key);
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return KeyEventResult.ignored;
    if (focused == _idle || focused is FocusScopeNode) {
      if (event is! KeyDownEvent ||
          direction == null && key != LogicalKeyboardKey.select) {
        return KeyEventResult.ignored;
      }
      // A page can contain only gesture surfaces, or its previously focused
      // item can have been removed. Recover in the active route's scope.
      final scope = focused is FocusScopeNode ? focused : focused.nearestScope;
      scope?.nextFocus();
      return KeyEventResult.handled;
    }
    if (tvTextFieldOf(focused) case final field?) {
      return _handleFieldKey(focused, field, event, direction);
    }
    if (_pressKeys.contains(key)) return _handlePressKey(focused, event);
    // A menu region opens its own menu on this key; other items do not.
    if (key == LogicalKeyboardKey.contextMenu && event is KeyDownEvent) {
      if (_holdActionOf(focused) case final open?) {
        open();
        return KeyEventResult.handled;
      }
    }
    // A connected button group answers no arrow and would hold the remote.
    if (direction != null &&
        event is! KeyUpEvent &&
        focused.context?.findAncestorWidgetOfExactType<M3EButtonGroup>() !=
            null &&
        _policy.inDirection(focused, direction)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Text fields keep the arrows for the caret, which would hold a remote in
  /// them. Here an arrow the caret cannot follow leaves the field.
  KeyEventResult _handleFieldKey(
    FocusNode focused,
    EditableTextState field,
    KeyEvent event,
    TraversalDirection? direction,
  ) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.gameButtonA) {
      if (event is KeyDownEvent) field.requestKeyboard();
      return KeyEventResult.handled;
    }
    if (direction == null || event is KeyUpEvent) return KeyEventResult.ignored;
    // An arrow held to run through the text stops at its end.
    final sideways =
        direction == TraversalDirection.left ||
        direction == TraversalDirection.right;
    if (sideways && event is KeyRepeatEvent) return KeyEventResult.ignored;
    return _caretStops(field, direction) && focused.focusInDirection(direction)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  static bool _caretStops(
    EditableTextState field,
    TraversalDirection direction,
  ) {
    final TextEditingValue(:text, :selection) = field.textEditingValue;
    if (text.isEmpty || !selection.isValid) return true;
    final editable = field.renderEditable;
    switch (direction) {
      case TraversalDirection.up:
        return !editable
            .startVerticalCaretMovement(selection.extent)
            .movePrevious();
      case TraversalDirection.down:
        return !editable
            .startVerticalCaretMovement(selection.extent)
            .moveNext();
      case TraversalDirection.left:
      case TraversalDirection.right:
        final towardsStart =
            (direction == TraversalDirection.left) ==
            (editable.textDirection == TextDirection.ltr);
        return selection.isCollapsed &&
            selection.extentOffset == (towardsStart ? 0 : text.length);
    }
  }

  KeyEventResult _handlePressKey(FocusNode focused, KeyEvent event) {
    // The rest of an earlier press must not press what has focus now.
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final waits = _holdActionOf(focused) != null;
    _press = _TvPress(event.logicalKey, focused, waits: waits);
    if (waits) return KeyEventResult.handled;
    final tile = _tileOf(focused);
    // Buttons and rows take the framework's own activation.
    if (tile == null) return KeyEventResult.ignored;
    tile.onPressed?.call();
    return KeyEventResult.handled;
  }

  /// Sees the repeats and the release before any widget, so that a menu
  /// opened by a held OK does not choose a row with the same press.
  KeyEventResult _followPress(KeyEvent event) {
    final press = _press;
    if (press == null ||
        event is KeyDownEvent ||
        event.logicalKey != press.key) {
      return KeyEventResult.ignored;
    }
    if (event is KeyUpEvent) _press = null;
    if (press.waits && press.node.hasPrimaryFocus) {
      if (event is KeyRepeatEvent) {
        _holdActionOf(press.node)?.call();
      } else if (_tileOf(press.node) case final tile?) {
        tile.onPressed?.call();
      } else if (press.node.context case final context?) {
        Actions.maybeInvoke(context, const ActivateIntent());
      }
    }
    press.waits = false;
    return KeyEventResult.handled;
  }

  /// The [TvFocusable] whose own focus [node] is.
  static TvFocusable? _tileOf(FocusNode node) {
    TvFocusable? tile;
    node.context?.visitAncestorElements((element) {
      if (element.widget case final TvFocusable widget) tile = widget;
      return false;
    });
    return tile;
  }

  /// What a long press on [node]'s item does on a phone. The item ends at
  /// the next thing around it that takes focus.
  static VoidCallback? _holdActionOf(FocusNode node) {
    final edge = tvItemOf(node.ancestors)?.context;
    VoidCallback? action;
    node.context?.visitAncestorElements((element) {
      if (element == edge) return false;
      action = switch (element.widget) {
        TvFocusable(:final onMenu) => onMenu,
        InkResponse(:final onLongPress) => onLongPress,
        GestureDetector(:final onLongPress) => onLongPress,
        DesktopContextMenuRegion(onContextMenu: _?) =>
          ((element as StatefulElement).state as DesktopContextMenuTarget)
              .openContextMenuFromKeyboard,
        _ => null,
      };
      return action == null;
    });
    return action;
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusChanged);
    FocusManager.instance
      ..removeEarlyKeyEventHandler(_followPress)
      ..removeEarlyKeyEventHandler(_leaveSlider);
    _focusRecovery?.cancel();
    _routeMotion?.removeListener(_routeChanged);
    _idle.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    policy: _policy,
    child: Focus(
      focusNode: _idle,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: NotificationListener<ScrollNotification>(
        onNotification: (_) {
          _routeChanged();
          return false;
        },
        child: Stack(
          key: _viewportKey,
          fit: StackFit.passthrough,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _TvFocusPainter(
                      viewportKey: _viewportKey,
                      idle: _idle,
                      color: context.isMornye
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurface,
                      // Material draws one clear line around the control.
                      halo: context.isMornye,
                      repaint: _repaint,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Where the focused control is in the viewport, or null when none shows.
Rect? _focusedRect(GlobalKey viewportKey, FocusNode idle) {
  final focus = FocusManager.instance.primaryFocus;
  if (focus == null || focus == idle || focus is FocusScopeNode) return null;
  // A control on its way out keeps the focus for a frame, and may not be
  // asked about its place in the tree any more.
  final target = (focus.context as Element?)?.renderObject;
  final viewport = viewportKey.currentContext?.findRenderObject();
  if (target is! RenderBox ||
      viewport is! RenderBox ||
      !target.attached ||
      !target.hasSize ||
      !viewport.hasSize) {
    return null;
  }
  if (_TvNavigationState._tileOf(focus)?.drawsFocus ?? false) return null;
  // A bare field shows its caret alone.
  final field = focus.context?.findAncestorWidgetOfExactType<TextField>();
  if (field?.focusNode == focus && (field?.decoration?.isCollapsed ?? false)) {
    return null;
  }
  final rect = MatrixUtils.transformRect(
    target.getTransformTo(viewport),
    Offset.zero & target.size,
  ).intersect(Offset.zero & viewport.size);
  return rect.isEmpty || !rect.isFinite ? null : rect;
}

class _TvFocusPainter extends CustomPainter {
  _TvFocusPainter({
    required this.viewportKey,
    required this.idle,
    required this.color,
    required this.halo,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final GlobalKey viewportKey;
  final FocusNode idle;
  final Color color;
  final bool halo;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = _focusedRect(viewportKey, idle);
    if (rect == null) return;
    if (!halo) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect.inflate(1.5).intersect((Offset.zero & size).deflate(1.5)),
          const Radius.circular(14),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = color,
      );
      return;
    }
    final border = RRect.fromRectAndRadius(
      rect.deflate(2),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      border,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Colors.black,
    );
    canvas.drawRRect(
      border,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_TvFocusPainter oldDelegate) =>
      color != oldDelegate.color || halo != oldDelegate.halo;
}
