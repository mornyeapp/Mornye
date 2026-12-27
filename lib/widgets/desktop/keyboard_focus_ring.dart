import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/desktop/clear_of_bars.dart';
import 'package:mornye/widgets/skip_autofocus.dart' show insideInvisibleCopy;

/// The Material 3 focus indicator on a computer: a 3 dp ring in the
/// secondary color, 2 dp outside the focused control's shape, while the
/// keyboard moves focus. Mornye draws its own; text fields show their own.
class KeyboardFocusRing extends StatefulWidget {
  const KeyboardFocusRing({super.key, required this.child});

  final Widget child;

  /// The ring's width and its gap from the control, from the M3 focus
  /// indicator.
  static const double width = 3;
  static const double gap = 2;

  @override
  State<KeyboardFocusRing> createState() => _KeyboardFocusRingState();
}

/// Where the ring sits, in the layer's coordinates, the control's shape, the
/// part of the layer it may paint in where bars cover the control, and the
/// ring's colour from the theme around the control.
typedef FocusRingTarget = ({
  Rect rect,
  ShapeBorder shape,
  Rect? clip,
  Color color,
});

class _KeyboardFocusRingState extends State<KeyboardFocusRing> {
  final _layer = GlobalKey();
  FocusRingTarget? _target;
  bool _material = true;

  /// Whether a key was the last thing pressed: a computer's highlight mode
  /// stays traditional under the mouse too, so it cannot tell.
  bool _keyboard = false;

  static final _modifiers = {
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.fn,
  };

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChange);
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    // Follows a control that moves, as in a scrolled list; a persistent
    // callback runs only on frames that happen anyway.
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      if (_keyboard) _track();
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChange);
    HardwareKeyboard.instance.removeHandler(_onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        !_keyboard &&
        !_modifiers.contains(event.logicalKey)) {
      _keyboard = true;
      _track();
    }
    return false;
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent && _keyboard) {
      _keyboard = false;
      _track();
    }
  }

  void _track() {
    if (!mounted) return;
    final target = _material && _keyboard ? _find() : null;
    if (target == _target) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _target = _keyboard ? _find() : null);
      });
    } else {
      setState(() => _target = target);
    }
  }

  FocusRingTarget? _find() {
    if (!_material ||
        FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return null;
    }
    final node = FocusManager.instance.primaryFocus;
    final context = node?.context;
    if (node == null || node is FocusScopeNode || context == null) return null;
    if (!context.mounted) return null;
    final box = context.findRenderObject();
    final layer = _layer.currentContext?.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        layer is! RenderBox ||
        !layer.attached) {
      return null;
    }
    final shape = _controlShape(context);
    if (shape == null) return null;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(layer),
      Offset.zero & box.size,
    );
    // Not the app's theme: a page can lie on a ground of its own.
    final color = Theme.of(context).colorScheme.secondary;
    // A bar drawn over the control's list hides the ring where it covers.
    final run = openRunAround(context, box);
    if (run == null) {
      return (rect: rect, shape: shape, clip: null, color: color);
    }
    final (top, bottom) = run;
    final clip = Rect.fromLTRB(
      0,
      layer.globalToLocal(Offset(0, top)).dy,
      layer.size.width,
      layer.globalToLocal(Offset(0, bottom)).dy,
    );
    if (clip.height <= 0 || !clip.overlaps(rect)) return null;
    return (rect: rect, shape: shape, clip: clip, color: color);
  }

  // The control the keyboard focused last, scrolled clear of bars once.
  FocusNode? _revealed;

  void _onFocusChange() {
    _track();
    final node = FocusManager.instance.primaryFocus;
    if (!_material || !_keyboard || node == null || node == _revealed) return;
    _revealed = node;
    if (node is FocusScopeNode) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final context = node.context;
      if (!mounted || context == null || !context.mounted) return;
      if (FocusManager.instance.primaryFocus != node) return;
      scrollClearOfBars(
        _drawnControl(context),
        margin: KeyboardFocusRing.gap + KeyboardFocusRing.width,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    _material = !context.isMornye;
    final target = _material ? _target : null;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              key: _layer,
              painter: FocusRingPainter(target: target),
            ),
          ),
        ),
      ],
    );
  }
}

/// The control as it is drawn: a text field's whole box, not only its text.
BuildContext _drawnControl(BuildContext context) {
  if (context.findAncestorWidgetOfExactType<EditableText>() == null) {
    return context;
  }
  BuildContext? field;
  context.visitAncestorElements((element) {
    if (element.widget is TextField) field = element;
    return field == null && element.widget is! Scrollable;
  });
  return field ?? context;
}

/// The shape of the control that owns [context]'s focus: its ink's border,
/// else the surface it sits on. Null for what is not a pressable control,
/// such as a text field or a whole list.
ShapeBorder? _controlShape(BuildContext context) {
  if (context.findAncestorWidgetOfExactType<EditableText>() != null ||
      insideInvisibleCopy(context)) {
    return null;
  }
  // Toggles and sliders show their own focus on the thumb.
  var toggle = false;
  var depth = 0;
  context.visitAncestorElements((element) {
    final widget = element.widget;
    toggle =
        widget is Switch ||
        widget is Checkbox ||
        widget is Radio ||
        widget is Slider;
    return !toggle && ++depth < 30;
  });
  if (toggle) return null;
  InkResponse? ink;
  depth = 0;
  context.visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is InkResponse) ink = widget;
    // The ink's own focus sits a few elements under it.
    return ink == null && ++depth < 8;
  });
  final found = ink;
  if (found == null) return null;
  if (found.customBorder case final border?) return border;
  if (found.borderRadius case final radius?) {
    return RoundedRectangleBorder(borderRadius: radius);
  }
  if (found.highlightShape == BoxShape.circle) return const CircleBorder();
  // A plain ink on a rounded surface takes the surface's corners.
  ShapeBorder? surface;
  depth = 0;
  context.visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is Material) {
      surface =
          widget.shape ??
          (widget.borderRadius == null
              ? null
              : RoundedRectangleBorder(borderRadius: widget.borderRadius!));
      return false;
    }
    return ++depth < 12;
  });
  return surface ?? const RoundedRectangleBorder();
}

/// Paints the ring around [target], if any.
class FocusRingPainter extends CustomPainter {
  const FocusRingPainter({required this.target});

  final FocusRingTarget? target;

  @override
  void paint(Canvas canvas, Size size) {
    final target = this.target;
    if (target == null) return;
    if (target.clip case final clip?) {
      canvas.save();
      canvas.clipRect(clip);
    }
    const out = KeyboardFocusRing.gap + KeyboardFocusRing.width / 2;
    var shape = target.shape;
    // Rounded corners grow with the ring, so it stays concentric.
    if (shape is RoundedRectangleBorder) {
      shape = shape.copyWith(
        borderRadius: shape.borderRadius.add(
          const BorderRadius.all(Radius.circular(out)),
        ),
      );
    }
    canvas.drawPath(
      shape.getOuterPath(target.rect.inflate(out)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = KeyboardFocusRing.width
        ..color = target.color,
    );
    if (target.clip != null) canvas.restore();
  }

  @override
  bool shouldRepaint(FocusRingPainter oldDelegate) =>
      oldDelegate.target != target;
}
