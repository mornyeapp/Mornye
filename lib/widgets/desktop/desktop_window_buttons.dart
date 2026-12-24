import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart'
    show RenderMouseRegion, RenderSemanticsGestureHandler;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

/// Minimize, maximize and close in the page's top row, for a window without
/// a native title bar ([desktopHasOwnTitleBar]).
///
/// Windows sends the pointer over them to the window itself, which is what
/// opens its layouts under the maximize button, so the runner clicks them
/// and reports hover and press ([desktopWindowButtonState]). They take
/// Flutter's own clicks too, for Linux and for screen readers.
class DesktopWindowButtons extends StatefulWidget {
  const DesktopWindowButtons({super.key});

  @override
  State<DesktopWindowButtons> createState() => _DesktopWindowButtonsState();
}

class _DesktopWindowButtonsState extends State<DesktopWindowButtons> {
  static final _listenable = Listenable.merge([
    desktopWindowActive,
    desktopWindowButtonState,
    desktopWindowButtonsShown,
    desktopWindowContrast,
    desktopWindowMaximized,
    DesktopTitleBarColor.dark,
  ]);

  Size? _sent;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = Size(
      desktopWindowButtonWidth,
      desktopWindowButtonHeight(mornye: context.isMornye),
    );
    if (size == _sent) return;
    _sent = size;
    unawaited(setDesktopWindowButtons(size));
  }

  @override
  Widget build(BuildContext context) {
    final scale = AdaptiveUiScale.of(context);
    final labels = {
      DesktopWindowButton.minimize: context.l10n.desktopMinimizeWindow,
      DesktopWindowButton.maximize: context.l10n.desktopZoomWindow,
      DesktopWindowButton.close: MaterialLocalizations.of(
        context,
      ).closeButtonTooltip,
    };
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) => Row(
        // Windows keeps their order in every language.
        textDirection: TextDirection.ltr,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final button in desktopWindowButtonsShown.value)
            _WindowButton(
              key: ValueKey('desktop-window-${button.name}'),
              button: button,
              label: labels[button]!,
              size:
                  Size(
                    desktopWindowButtonWidth,
                    desktopWindowButtonHeight(mornye: context.isMornye),
                  ) /
                  scale,
              scale: scale,
            ),
        ],
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    super.key,
    required this.button,
    required this.label,
    required this.size,
    required this.scale,
  });

  final DesktopWindowButton button;
  final String label;
  final Size size;
  final double scale;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  /// The close button's red under the pointer, as on every Windows window.
  static const _closeHover = Color(0xffc42b1c);
  static const _closePressed = Color(0xffb2271a);

  final _tooltip = GlobalKey<TooltipState>();
  Timer? _tooltipDelay;
  bool _wasHovered = false;
  bool _hovered = false;
  bool _pressed = false;

  bool get _isHovered =>
      _hovered || desktopWindowButtonState.value.hovered == widget.button;

  bool get _isPressed =>
      _pressed || desktopWindowButtonState.value.pressed == widget.button;

  @override
  void didUpdateWidget(_WindowButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _followHover();
  }

  @override
  void dispose() {
    _tooltipDelay?.cancel();
    super.dispose();
  }

  /// Shows the tooltip for the hover the runner reports; the tooltip only
  /// follows Flutter's own.
  void _followHover() {
    final state = desktopWindowButtonState.value;
    final hovered = state.hovered == widget.button && state.pressed == null;
    if (hovered == _wasHovered) return;
    _wasHovered = hovered;
    _tooltipDelay?.cancel();
    if (!hovered) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_wasHovered) Tooltip.dismissAllToolTips();
      });
    } else if (widget.button != DesktopWindowButton.maximize ||
        !desktopWindowSnapLayouts) {
      _tooltipDelay = Timer(
        const Duration(milliseconds: 800),
        () => _tooltip.currentState?.ensureTooltipVisible(),
      );
    }
  }

  void _press() {
    switch (widget.button) {
      case DesktopWindowButton.minimize:
        unawaited(minimizeDesktopWindow());
      case DesktopWindowButton.maximize:
        unawaited(zoomDesktopWindow());
      case DesktopWindowButton.close:
        unawaited(closeDesktopWindow());
    }
  }

  @override
  Widget build(BuildContext context) {
    final contrast = desktopWindowContrast.value;
    final hovered = _isHovered;
    final pressed = _isPressed;
    final close = widget.button == DesktopWindowButton.close;
    final Color fill;
    Color glyph;
    if (contrast != null) {
      final lit = hovered || pressed;
      fill = lit ? contrast.highlight : contrast.background;
      glyph = lit ? contrast.onHighlight : contrast.foreground;
    } else {
      final theme = Theme.of(context);
      final dark =
          DesktopTitleBarColor.dark.value ??
          theme.brightness == Brightness.dark;
      // Now Playing can be dark in a light theme, and the other way round.
      glyph = dark == (theme.brightness == Brightness.dark)
          ? theme.colorScheme.onSurface
          : dark
          ? Colors.white
          : Colors.black;
      fill = pressed
          ? (close ? _closePressed : glyph.withValues(alpha: 0.05))
          : hovered
          ? (close ? _closeHover : glyph.withValues(alpha: 0.09))
          : glyph.withValues(alpha: 0);
      if (close && (hovered || pressed)) {
        glyph = Colors.white.withValues(alpha: pressed ? 0.72 : 1);
      } else if (!desktopWindowActive.value && !hovered) {
        glyph = glyph.withValues(alpha: glyph.a * 0.4);
      }
    }
    return Semantics(
      button: true,
      label: widget.label,
      onTap: _press,
      excludeSemantics: true,
      child: Tooltip(
        key: _tooltip,
        message: widget.label,
        excludeFromSemantics: true,
        preferBelow: true,
        verticalOffset: widget.size.height / 2 + 4,
        child: MouseRegion(
          cursor: SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTapUp: (_) => setState(() => _pressed = false),
            onTap: _press,
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 100),
              width: widget.size.width,
              height: widget.size.height,
              color: fill,
              child: CustomPaint(
                painter: _WindowGlyph(
                  widget.button,
                  color: glyph,
                  restore: desktopWindowMaximized.value,
                  scale: widget.scale,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The caption glyphs of Windows 11: 10 px wide, in lines of 1 px.
class _WindowGlyph extends CustomPainter {
  const _WindowGlyph(
    this.button, {
    required this.color,
    required this.restore,
    required this.scale,
  });

  final DesktopWindowButton button;
  final Color color;
  final bool restore;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const corner = Radius.circular(1.2);
    canvas
      ..save()
      ..scale(1 / scale)
      ..translate(
        (size.width * scale - 10) / 2,
        (size.height * scale - 10) / 2,
      );
    switch (button) {
      case DesktopWindowButton.minimize:
        canvas.drawLine(const Offset(0, 5.5), const Offset(10, 5.5), paint);
      case DesktopWindowButton.maximize when restore:
        canvas
          ..drawRRect(RRect.fromLTRBR(0.5, 2.5, 7.5, 9.5, corner), paint)
          ..drawPath(
            Path()
              ..moveTo(2.5, 2.5)
              ..lineTo(2.5, 1.7)
              ..arcToPoint(const Offset(3.7, 0.5), radius: corner)
              ..lineTo(8.3, 0.5)
              ..arcToPoint(const Offset(9.5, 1.7), radius: corner)
              ..lineTo(9.5, 6.3)
              ..arcToPoint(const Offset(8.3, 7.5), radius: corner)
              ..lineTo(7.5, 7.5),
            paint,
          );
      case DesktopWindowButton.maximize:
        canvas.drawRRect(RRect.fromLTRBR(0.5, 0.5, 9.5, 9.5, corner), paint);
      case DesktopWindowButton.close:
        canvas
          ..drawLine(const Offset(0.3, 0.3), const Offset(9.7, 9.7), paint)
          ..drawLine(const Offset(9.7, 0.3), const Offset(0.3, 9.7), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WindowGlyph oldDelegate) =>
      button != oldDelegate.button ||
      color != oldDelegate.color ||
      restore != oldDelegate.restore ||
      scale != oldDelegate.scale;
}

/// Makes the empty parts of the window's top row work as a title bar: a drag
/// moves the window, a double click maximizes it and a right click opens the
/// system menu. Everything in the row keeps its presses, as the row only
/// takes the ones nothing below it wants.
class DesktopTopRowGestures extends StatefulWidget {
  const DesktopTopRowGestures({
    super.key,
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  State<DesktopTopRowGestures> createState() => _DesktopTopRowGesturesState();
}

class _DesktopTopRowGesturesState extends State<DesktopTopRowGestures> {
  /// How far the pointer moves before a press is a drag, as in Windows. With
  /// nothing else under the press the recognizer starts without a move.
  static const double _dragDistance = 4;

  Duration? _lastDown;
  Offset? _lastPosition;

  /// In the window's own pixels, as pointer positions are.
  double get _rowHeight => desktopWindowButtonHeight(mornye: context.isMornye);

  /// Whether a press at [position], in global coordinates, belongs to the
  /// row and not to something in it. A control says so with a cursor or a
  /// tap of its own; a cover or a list under the row is taller than that.
  bool _isEmptyRow(Offset position, int viewId) {
    if (!widget.enabled || !mounted) return false;
    if (position.dy < 0 || position.dy >= _rowHeight) return false;
    if (DesktopNoWindowDrag.covers(position, viewId)) return false;
    final tallest = desktopTitleBarHeightFor(context) * 2;
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, position, viewId);
    return !result.path.any((entry) {
      final target = entry.target;
      return switch (target) {
            RenderMouseRegion(:final cursor) => cursor != MouseCursor.defer,
            RenderSemanticsGestureHandler(:final onTap) => onTap != null,
            _ => false,
          } &&
          (target as RenderBox).size.height <= tallest;
    });
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryMouseButton ||
        !_isEmptyRow(event.position, event.viewId)) {
      _lastDown = null;
      return;
    }
    final lastDown = _lastDown;
    final lastPosition = _lastPosition;
    if (lastDown != null &&
        lastPosition != null &&
        event.timeStamp - lastDown <= kDoubleTapTimeout &&
        (event.position - lastPosition).distance <= kDoubleTapSlop) {
      _lastDown = null;
      unawaited(doubleClickDesktopTitleBar());
      return;
    }
    _lastDown = event.timeStamp;
    _lastPosition = event.position;
  }

  /// Where the button went down, until the drag has begun.
  Offset? _dragFrom;

  void _onDragUpdate(DragUpdateDetails details) {
    final from = _dragFrom;
    if (from == null ||
        (details.globalPosition - from).distance < _dragDistance) {
      return;
    }
    _dragFrom = null;
    _lastDown = null;
    unawaited(dragDesktopWindow());
  }

  _TopRowPanRecognizer? _pan;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _onPointerDown,
    // Before any recognizer sees the move.
    onPointerMove: (_) => _pan?.claim(),
    child: RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        _TopRowPanRecognizer:
            GestureRecognizerFactoryWithHandlers<_TopRowPanRecognizer>(
              () => _pan = _TopRowPanRecognizer(debugOwner: this),
              (recognizer) => recognizer
                ..isEmptyRow = _isEmptyRow
                ..dragStartBehavior = DragStartBehavior.down
                ..onStart = ((details) => _dragFrom = details.globalPosition)
                ..onUpdate = _onDragUpdate,
            ),
        _TopRowMenuRecognizer:
            GestureRecognizerFactoryWithHandlers<_TopRowMenuRecognizer>(
              () => _TopRowMenuRecognizer(debugOwner: this),
              (recognizer) => recognizer
                ..isEmptyRow = _isEmptyRow
                ..onSecondaryTapUp = (_) => unawaited(showDesktopSystemMenu()),
            ),
      },
      child: widget.child,
    ),
  );
}

/// A mouse drag of the window from an empty part of its top row.
class _TopRowPanRecognizer extends PanGestureRecognizer {
  // Not a touchpad's two-finger scroll, which arrives as a pan too.
  _TopRowPanRecognizer({super.debugOwner})
    : super(supportedDevices: const {PointerDeviceKind.mouse});

  bool Function(Offset position, int viewId)? isEmptyRow;

  /// Wins a press it follows over the page's list, which a mouse can pull
  /// down where that refreshes the page. Without a press it does nothing.
  void claim() => resolve(GestureDisposition.accepted);

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.buttons == kPrimaryButton &&
      (isEmptyRow?.call(event.position, event.viewId) ?? false) &&
      super.isPointerAllowed(event);
}

/// A right click on an empty part of the window's top row.
class _TopRowMenuRecognizer extends TapGestureRecognizer {
  _TopRowMenuRecognizer({super.debugOwner});

  bool Function(Offset position, int viewId)? isEmptyRow;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      event.buttons == kSecondaryButton &&
      (isEmptyRow?.call(event.position, event.viewId) ?? false) &&
      super.isPointerAllowed(event);
}
