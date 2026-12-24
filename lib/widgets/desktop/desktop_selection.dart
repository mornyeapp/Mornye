import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/ordered_range_selection.dart';

/// How a desktop click changes a list selection.
enum DesktopClick {
  /// A plain click: the item becomes the whole selection.
  replace,

  /// Cmd-click on macOS, Ctrl-click elsewhere: adds or removes the item.
  toggle,

  /// Shift-click: selects the range from the anchor to the item.
  extend,
}

/// A key that moves a list's selection on a computer.
enum DesktopArrow { up, down, left, right, home, end }

/// Moves a list's selection for [arrow], growing it with [extend]; [from]
/// is the control in the list the key was pressed on, if any. Returns
/// whether it moved.
typedef DesktopArrowHandler =
    bool Function(
      DesktopArrow arrow, {
      required bool extend,
      BuildContext? from,
    });

/// Applies a desktop click of [kind] on [target] to [selected] and returns
/// the new range anchor. [orderedIds] lists the visible items in display
/// order. A Shift range replaces the selection and keeps [anchor], as in
/// Finder and Explorer.
T? applyDesktopClickTo<T>(
  Set<T> selected, {
  required T target,
  required DesktopClick kind,
  required List<T> orderedIds,
  required T? anchor,
}) {
  switch (kind) {
    case DesktopClick.replace:
      selected
        ..clear()
        ..add(target);
      return target;
    case DesktopClick.toggle:
      return toggleOrderedSelection(selected: selected, target: target);
    case DesktopClick.extend:
      selected.clear();
      addOrderedSelectionRange(
        selected: selected,
        visibleItems: orderedIds,
        target: target,
        anchor: anchor,
      );
      return anchor ?? target;
  }
}

/// Command on macOS, Control elsewhere.
bool get desktopPrimaryModifierPressed {
  final keyboard = HardwareKeyboard.instance;
  return defaultTargetPlatform == TargetPlatform.macOS
      ? keyboard.isMetaPressed
      : keyboard.isControlPressed;
}

/// The selection change for a click made with the modifiers held right now.
DesktopClick desktopClickKind() {
  if (HardwareKeyboard.instance.isShiftPressed) return DesktopClick.extend;
  if (desktopPrimaryModifierPressed) return DesktopClick.toggle;
  return DesktopClick.replace;
}

/// Whether [event] is Shift+F10 or the Menu key, which open the context menu
/// of the focused item.
bool isContextMenuKey(KeyEvent event) {
  if (event is! KeyDownEvent) return false;
  final key = event.logicalKey;
  if (key == LogicalKeyboardKey.contextMenu) return true;
  return key == LogicalKeyboardKey.f10 &&
      HardwareKeyboard.instance.isShiftPressed;
}

/// Detects double clicks on rows that rebuild between the two clicks, which
/// would reset a per-widget recognizer.
abstract final class DesktopDoubleClick {
  /// The macOS default; Windows uses 500 ms as well.
  static const timeout = Duration(milliseconds: 500);

  static Object? _lastTarget;
  static DateTime? _lastAt;

  /// Records a plain click on [target] and returns true when it completes a
  /// double click on the same target.
  static bool register(Object target) {
    final now = DateTime.now();
    final last = _lastAt;
    final isDouble =
        _lastTarget == target &&
        last != null &&
        now.difference(last) <= timeout;
    _lastTarget = isDouble ? null : target;
    _lastAt = isDouble ? null : now;
    return isDouble;
  }

  /// Forgets the last click, so the next one starts a new sequence.
  static void reset() {
    _lastTarget = null;
    _lastAt = null;
  }
}

/// Applies a desktop click on a row: a plain click runs [activate], as a tap
/// does on a phone, and Cmd/Ctrl-click or Shift-click runs [select] with the
/// click kind. The second click of a double click does nothing, so it never
/// activates the row twice. Returns the click kind, or null for a plain
/// click.
DesktopClick? handleDesktopRowClick(
  Object target, {
  required ValueChanged<DesktopClick> select,
  required VoidCallback activate,
}) {
  final kind = desktopClickKind();
  if (kind == DesktopClick.replace) {
    if (!DesktopDoubleClick.register(target)) activate();
    return null;
  }
  DesktopDoubleClick.reset();
  select(kind);
  return kind;
}

/// Applies a desktop click on a row that is marked before it plays: a plain
/// click runs [mark], the second click of a double click runs [activate],
/// and Cmd/Ctrl-click or Shift-click runs [select] with the click kind.
void handleDesktopRowMarkClick(
  Object target, {
  required ValueChanged<DesktopClick> select,
  required VoidCallback mark,
  required VoidCallback activate,
}) {
  final kind = desktopClickKind();
  if (kind != DesktopClick.replace) {
    DesktopDoubleClick.reset();
    select(kind);
  } else if (DesktopDoubleClick.register(target)) {
    activate();
  } else {
    mark();
  }
}

/// An item that can open its context menu from the keyboard.
abstract interface class DesktopContextMenuTarget {
  bool get mounted;

  void openContextMenuFromKeyboard();
}

/// Keyboard handling for a selectable desktop list or grid.
///
/// A click anywhere inside takes keyboard focus for the list (the scope node
/// itself, so Space still toggles playback). While it has focus:
/// Cmd/Ctrl+A runs [onSelectAll], Escape runs [onClearSelection], Delete or
/// Backspace runs [onDelete], Enter runs [onActivate], and Shift+F10 or the
/// Menu key opens the context menu of the item clicked last, and Up, Down,
/// Home and End go to a list that asked for them with [markArrows]. Text
/// fields keep their own keys. Phones and tablets get [child] unchanged.
class DesktopListScope extends StatefulWidget {
  const DesktopListScope({
    super.key,
    required this.child,
    this.onSelectAll,
    this.onClearSelection,
    this.onDelete,
    this.onActivate,
  });

  final Widget child;
  final VoidCallback? onSelectAll;

  /// Null while nothing is selected, so Escape falls through and closes the
  /// page.
  final VoidCallback? onClearSelection;

  /// Removes the selection; null where the list has no removal.
  final VoidCallback? onDelete;

  /// Plays or opens the selection anchor.
  final VoidCallback? onActivate;

  /// Records [target] as the item Shift+F10 opens a menu for.
  static void markCurrent(
    BuildContext context,
    DesktopContextMenuTarget target,
  ) {
    context.findAncestorStateOfType<_DesktopListScopeState>()?._current =
        target;
  }

  /// Lets [handler] answer Enter before [onActivate], for a list that marks
  /// a row without selecting it. It returns whether it played a row.
  static void markActivation(BuildContext context, bool Function() handler) {
    context.findAncestorStateOfType<_DesktopListScopeState>()?._activate =
        handler;
  }

  /// Lets [handler] answer the arrow keys, Home and End, with whether Shift
  /// is held and, for a key pressed on a control in the list, that control;
  /// it returns whether the selection moved. Call the returned function to
  /// let go again.
  static VoidCallback? markArrows(
    BuildContext context,
    DesktopArrowHandler handler,
  ) {
    final scope = context.findAncestorStateOfType<_DesktopListScopeState>();
    if (scope == null) return null;
    // Rows that arrive after the page shows take its resting focus then.
    if (scope._arrows == null) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => scope._takeIdleFocus(),
      );
    }
    scope._arrows = handler;
    return () {
      if (scope._arrows == handler) scope._arrows = null;
    };
  }

  /// Whether the list around [context] has focus in an active window, with
  /// no text field being edited. Null on phones, tablets and outside a scope.
  static ValueListenable<bool>? focusOf(BuildContext context) {
    if (!isDesktopPlatform) return null;
    return context.findAncestorStateOfType<_DesktopListScopeState>()?._focused;
  }

  @override
  State<DesktopListScope> createState() => _DesktopListScopeState();
}

class _DesktopListScopeState extends State<DesktopListScope> {
  final _node = FocusScopeNode(debugLabel: 'DesktopListScope');
  final _focused = ValueNotifier(false);
  late final AppLifecycleListener _lifecycle;
  DesktopContextMenuTarget? _current;
  bool Function()? _activate;
  DesktopArrowHandler? _arrows;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_updateFocused);
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _updateFocused());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown && !_shown) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _takeIdleFocus());
    }
    _shown = shown;
  }

  // Whether this list's page or tab is the one on screen.
  bool _shown = false;

  /// On a Material computer a list shown that the arrows move in takes focus
  /// resting above it, as after a click on its tab: the first arrow acts.
  void _takeIdleFocus() {
    if (!mounted || !_shown || _arrows == null) return;
    if (!isDesktopPlatform || context.isMornye) return;
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null || !_node.ancestors.contains(primary)) return;
    _node.requestScopeFocus();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_updateFocused);
    _lifecycle.dispose();
    _focused.dispose();
    _node.dispose();
    super.dispose();
  }

  void _updateFocused() {
    // Focus that goes back up (a field letting go, a page opening, a menu
    // closing) comes to the list shown, even in a window in the background.
    final primary = FocusManager.instance.primaryFocus;
    final above = primary != null && _node.ancestors.contains(primary);
    if (above) scheduleMicrotask(_takeIdleFocus);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      _focused.value = false;
      return;
    }
    if (_editingText) {
      _focused.value = false;
      return;
    }
    if (_node.hasFocus) {
      _focused.value = true;
      return;
    }
    if (primary == null || above) _focused.value = false;
  }

  bool get _editingText =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>() !=
      null;

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_editingText) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (isContextMenuKey(event)) {
      final current = _current;
      if (current == null || !current.mounted) return KeyEventResult.ignored;
      current.openContextMenuFromKeyboard();
      return KeyEventResult.handled;
    }
    final onSelectAll = widget.onSelectAll;
    if (key == LogicalKeyboardKey.keyA &&
        desktopPrimaryModifierPressed &&
        !keyboard.isShiftPressed &&
        !keyboard.isAltPressed &&
        onSelectAll != null) {
      onSelectAll();
      return KeyEventResult.handled;
    }
    final onClear = widget.onClearSelection;
    if (key == LogicalKeyboardKey.escape && onClear != null) {
      onClear();
      return KeyEventResult.handled;
    }
    // Page Up and Down keep scrolling the page.
    final arrow = switch (key) {
      LogicalKeyboardKey.arrowUp => DesktopArrow.up,
      LogicalKeyboardKey.arrowDown => DesktopArrow.down,
      LogicalKeyboardKey.arrowLeft => DesktopArrow.left,
      LogicalKeyboardKey.arrowRight => DesktopArrow.right,
      LogicalKeyboardKey.home => DesktopArrow.home,
      LogicalKeyboardKey.end => DesktopArrow.end,
      _ => null,
    };
    if (arrow != null &&
        !context.isMornye &&
        !desktopPrimaryModifierPressed &&
        !keyboard.isAltPressed) {
      final primary = FocusManager.instance.primaryFocus;
      final onRows = primary != _node;
      if (_arrows?.call(
            arrow,
            extend: keyboard.isShiftPressed,
            from: onRows ? primary?.context : null,
          ) ??
          false) {
        // The selection moved: the list holds focus again, off the control.
        if (onRows) _node.requestScopeFocus();
        return KeyEventResult.handled;
      }
      // Arrows move between controls as before, but never into a text field.
      final direction = switch (arrow) {
        DesktopArrow.up => TraversalDirection.up,
        DesktopArrow.down => TraversalDirection.down,
        DesktopArrow.left => TraversalDirection.left,
        DesktopArrow.right => TraversalDirection.right,
        DesktopArrow.home || DesktopArrow.end => null,
      };
      if (direction != null && !keyboard.isShiftPressed) {
        _moveFocusPastFields(direction);
        return KeyEventResult.handled;
      }
    }
    // A focused button or row keeps Enter and Delete for itself.
    if (FocusManager.instance.primaryFocus != _node) {
      return KeyEventResult.ignored;
    }
    final onDelete = widget.onDelete;
    if ((key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace) &&
        onDelete != null) {
      onDelete();
      return KeyEventResult.handled;
    }
    final onActivate = widget.onActivate;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_activate?.call() ?? false) return KeyEventResult.handled;
      if (onActivate != null) {
        onActivate();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  /// Moves focus toward [direction] as the app's arrow keys do, passing over
  /// the list's text fields.
  void _moveFocusPastFields(TraversalDirection direction) {
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return;
    final fields = [
      for (final node in _node.traversalDescendants)
        if (node.context?.findAncestorStateOfType<EditableTextState>() != null)
          node,
    ];
    for (final field in fields) {
      field.skipTraversal = true;
    }
    try {
      primary.focusInDirection(direction);
    } finally {
      for (final field in fields) {
        field.skipTraversal = false;
      }
    }
  }

  void _claimFocus(PointerDownEvent event) {
    final primary = FocusManager.instance.primaryFocus;
    if (primary == _node) return;
    // Clicking inside a focused text field keeps its focus, so text
    // selection still works.
    if (_editingText) {
      final box = primary?.context?.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        // Compared in the layout's units, which the field's size is in.
        Offset layout(Offset window) =>
            AdaptiveUiScale.fromWindow(context, window);
        final field = layout(box.localToGlobal(Offset.zero)) & box.size;
        if (field.contains(layout(event.position))) return;
      }
      // A field that lets go on a click outside sends focus above the list,
      // so the list takes it once that has happened.
      scheduleMicrotask(() {
        if (mounted) _node.requestScopeFocus();
      });
      return;
    }
    _node.requestScopeFocus();
  }

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform) return widget.child;
    // A Material computer's Tab goes on past the list to the next pane.
    _node.traversalEdgeBehavior = context.isMornye
        ? TraversalEdgeBehavior.closedLoop
        : TraversalEdgeBehavior.parentScope;
    return FocusScope(
      node: _node,
      onKeyEvent: _handleKey,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _claimFocus,
        child: widget.child,
      ),
    );
  }
}
