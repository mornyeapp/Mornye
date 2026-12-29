import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopOwnTitleBarFor, desktopTitleBarHeightFor;

/// Height of one row of a [CompactMenu].
const double compactMenuRowHeight = 24;

/// Height of a row of a [CompactMenu] that has a subtitle.
const double compactMenuSubtitleRowHeight = 38;

/// Height of the separator between groups of a [CompactMenu].
const double compactMenuSeparatorHeight = 11;

/// Space above the first row and below the last.
const double compactMenuVerticalPadding = 5;

/// Narrowest and widest a [CompactMenu] gets, whatever its labels.
const double compactMenuMinWidth = 160;
const double compactMenuMaxWidth = 320;

/// Closest a menu comes to the window's edges.
const double _windowMargin = 4;

/// Gap between a control and the menu that opens under it.
const double _controlGap = 4;

/// A Mornye menu fades out over 11 frames, as measured.
const Duration _dismissFade = Duration(milliseconds: 190);

/// A chosen Mornye row loses its highlight for four frames and has it back
/// for three before the menu fades, as measured.
const Duration _blinkOff = Duration(milliseconds: 67);
const Duration _blinkOn = Duration(milliseconds: 50);

/// A press that opened a menu and is released on no row after this long
/// closes it; a shorter one was a click and leaves it open, as measured.
const Duration _clickHold = Duration(milliseconds: 430);

/// Ignore small mouse movements while pressing and releasing a menu button.
const double _dragDistance = 6;

const double _radius = 12;
const double _highlightRadius = 7;
const double _highlightInset = 5;
const double _iconStart = 16.5;
const double _iconSlot = 14;
const double _textStart = 39.5;
const double _endPadding = 16;

// A menu with checkmarks and no icons keeps a narrower column, as
// measured: the check's ink at 11.5, the text and separators at 28.5.
const double _checkStart = 10;
const double _checkTextStart = 28.5;

/// Where a row's text starts in a menu of checkable rows with no icons,
/// such as a pop-up's.
const double compactMenuCheckedTextStart = _checkTextStart;

/// One row of a [CompactMenu].
class CompactMenuItem {
  const CompactMenuItem({
    required this.label,
    required this.onPressed,
    this.icon,
    this.subtitle,
    this.checked = false,
    this.disclosure = false,
  });

  /// Null leaves the icon slot empty.
  final IconData? icon;
  final String label;
  final String? subtitle;

  /// Null shows the row disabled.
  final VoidCallback? onPressed;

  /// Draws a checkmark in the icon slot instead of [icon].
  final bool checked;

  /// Marks a row that leads to more choices with a trailing chevron.
  final bool disclosure;
}

/// Marks the subtree that [showCompactMenu] builds, so a menu inside draws
/// itself as a [CompactMenu].
class CompactMenuScope extends InheritedWidget {
  const CompactMenuScope({super.key, required super.child});

  static bool contains(BuildContext context) =>
      context.getInheritedWidgetOfExactType<CompactMenuScope>() != null;

  @override
  bool updateShouldNotify(CompactMenuScope oldWidget) => false;
}

/// On a Mornye computer, opens a button's menu as the button is pressed, as
/// the reference app's pull-down buttons do, and drops the click that ends
/// the press. [builder] gets the callback to give the button, which is
/// [onOpen] itself anywhere else.
class CompactMenuPress extends StatefulWidget {
  const CompactMenuPress({
    super.key,
    required this.onOpen,
    required this.builder,
  });

  final VoidCallback? onOpen;
  final Widget Function(BuildContext context, VoidCallback? onPressed) builder;

  @override
  State<CompactMenuPress> createState() => _CompactMenuPressState();
}

class _CompactMenuPressState extends State<CompactMenuPress> {
  bool _openedOnPress = false;

  @override
  Widget build(BuildContext context) {
    final onOpen = widget.onOpen;
    if (onOpen == null || !isDesktopPlatform || !context.isMornye) {
      return widget.builder(context, onOpen);
    }
    return Listener(
      onPointerDown: (event) {
        if (event.kind != PointerDeviceKind.mouse ||
            event.buttons != kPrimaryMouseButton) {
          return;
        }
        _openedOnPress = true;
        onOpen();
      },
      // The button's click lands after this callback, so clear the mark
      // once the release has been handled.
      onPointerUp: (_) => scheduleMicrotask(() => _openedOnPress = false),
      onPointerCancel: (_) => _openedOnPress = false,
      child: widget.builder(context, () {
        if (!_openedOnPress) onOpen();
      }),
    );
  }
}

/// Shows the menu [builder] returns as a compact desktop menu, which opens
/// in one frame and leaves in one. In Mornye a chosen row blinks first, and
/// the menu fades out however it closes. Its top-left corner sits at the
/// bottom-left of [anchor], or above it with [preferAbove] or when there is
/// no room below; a zero-size anchor is the pointer. [anchor] is a control's
/// top left on screen with its size in layout pixels, as Mornye menus take
/// it. Null centers the menu. Rows pop the menu's route with their value,
/// and the future completes in the frame after the menu starts to leave.
Future<T?> showCompactMenu<T>({
  required BuildContext context,
  required Rect? anchor,
  required WidgetBuilder builder,
  bool preferAbove = false,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  // Interface size scales the overlay, so screen points must be mapped in.
  final overlay = navigator.overlay?.context.findRenderObject();
  final target = anchor == null || overlay is! RenderBox
      ? anchor
      : overlay.globalToLocal(anchor.topLeft) & anchor.size;
  final value = await navigator.push<T>(
    _CompactMenuRoute<T>(
      anchor: target,
      preferAbove: preferAbove,
      fadeOut: context.isMornye,
      themes: themes,
      builder: builder,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
  // The chosen action runs once the route has started to leave.
  await SchedulerBinding.instance.endOfFrame;
  return value;
}

class _CompactMenuRoute<T> extends PopupRoute<T> {
  _CompactMenuRoute({
    required this.anchor,
    required this.preferAbove,
    required this.fadeOut,
    required this.themes,
    required this.builder,
    required this.barrierLabel,
  });

  final Rect? anchor;
  final bool preferAbove;
  final bool fadeOut;
  final CapturedThemes themes;
  final WidgetBuilder builder;
  CurvedAnimation? _opacity;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration =>
      fadeOut ? _dismissFade : Duration.zero;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Always wrapped, so the fade does not rebuild the menu under it.
    return FadeTransition(
      opacity: _opacity ??= CurvedAnimation(
        parent: animation,
        curve: Curves.linear,
        reverseCurve: Curves.easeOutQuad.flipped,
      ),
      child: child,
    );
  }

  @override
  void dispose() {
    _opacity?.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    namesRoute: true,
    explicitChildNodes: true,
    label: MaterialLocalizations.of(context).popupMenuLabel,
    child: CustomSingleChildLayout(
      delegate: _CompactMenuLayout(
        anchor: anchor,
        preferAbove: preferAbove,
        textDirection: Directionality.of(context),
        // The app's own window buttons stay above every menu.
        top:
            _windowMargin +
            (desktopOwnTitleBarFor(context)
                ? desktopTitleBarHeightFor(context)
                : 0),
      ),
      child: CompactMenuScope(child: themes.wrap(Builder(builder: builder))),
    ),
  );
}

class _CompactMenuLayout extends SingleChildLayoutDelegate {
  const _CompactMenuLayout({
    required this.anchor,
    required this.preferAbove,
    required this.textDirection,
    required this.top,
  });

  final Rect? anchor;
  final bool preferAbove;
  final TextDirection textDirection;

  /// The highest a menu starts.
  final double top;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(
          0.0,
          math.min(
            compactMenuMaxWidth,
            constraints.maxWidth - _windowMargin * 2,
          ),
        ),
        maxHeight: math.max(0.0, constraints.maxHeight - top - _windowMargin),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxX = math.max(
      _windowMargin,
      size.width - _windowMargin - childSize.width,
    );
    final maxY = math.max(top, size.height - _windowMargin - childSize.height);
    final anchor = this.anchor;
    if (anchor == null) {
      return Offset(
        ((size.width - childSize.width) / 2).clamp(_windowMargin, maxX),
        (size.height * 0.18).clamp(top, maxY),
      );
    }
    final rtl = textDirection == TextDirection.rtl;
    // Leading edges line up; a menu that would run past the window flips to
    // the anchor's trailing edge, as a menu at the pointer does.
    var x = rtl ? anchor.right - childSize.width : anchor.left;
    final overflows = rtl ? x < _windowMargin : x > maxX;
    if (overflows) x = rtl ? anchor.left : anchor.right - childSize.width;
    final gap = anchor.isEmpty ? 0.0 : _controlGap;
    final below = anchor.bottom + gap;
    final above = anchor.top - gap - childSize.height;
    final fitsBelow = below <= maxY;
    final fitsAbove = above >= top;
    final y = preferAbove
        ? (fitsAbove || !fitsBelow ? above : below)
        : (fitsBelow || !fitsAbove ? below : above);
    return Offset(x.clamp(_windowMargin, maxX), y.clamp(top, maxY));
  }

  @override
  bool shouldRelayout(_CompactMenuLayout oldDelegate) =>
      top != oldDelegate.top ||
      anchor != oldDelegate.anchor ||
      preferAbove != oldDelegate.preferAbove ||
      textDirection != oldDelegate.textDirection;
}

/// A desktop menu drawn like the native one: 24 pt rows in 13 pt text, a
/// highlight in the theme's primary color that follows the pointer and the
/// arrow keys, and thin separators between [groups]. Enter or Space chooses
/// the highlighted row and Escape closes the menu. Empty groups are dropped.
class CompactMenu extends StatefulWidget {
  const CompactMenu({super.key, required this.groups});

  final List<List<CompactMenuItem>> groups;

  @override
  State<CompactMenu> createState() => _CompactMenuState();
}

class _CompactMenuState extends State<CompactMenu>
    with SingleTickerProviderStateMixin {
  /// Index into [_items] of the highlighted row, if any.
  int? _highlighted;
  final _rowHighlights = <ValueNotifier<bool>>[];
  final _rowKeys = <GlobalKey>[];

  /// Whether the arrow keys moved last: rows they scroll under a resting
  /// pointer do not take the highlight.
  bool _byKeys = false;

  /// The row blinking before its action runs; the menu then ignores input.
  int? _chosen;
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: _blinkOff + _blinkOn,
  );

  /// Pointers pressed since the menu opened. The release of any other one
  /// ends the press that opened the menu.
  final Set<int> _laterPresses = {};
  final _dragStarts = <int, Offset>{};
  final Timer _clickWindow = Timer(_clickHold, () {});

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_trackPress);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_trackPress);
    _clickWindow.cancel();
    _blink.dispose();
    for (final highlight in _rowHighlights) {
      highlight.dispose();
    }
    super.dispose();
  }

  /// A tall menu can open with a row already under the mouse. Only a drag
  /// during the opening press can choose a row on release. Subsequent clicks
  /// go through the row's own tap handler.
  void _trackPress(PointerEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    if (event is PointerDownEvent) {
      _laterPresses.add(event.pointer);
    } else if (event is PointerMoveEvent &&
        !_laterPresses.contains(event.pointer)) {
      // The down event preceded this route. Recover the position before
      // the first move, including a drag delivered in a single event.
      _dragStarts[event.pointer] ??= event.position - event.delta;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      final start = _dragStarts.remove(event.pointer);
      if (_laterPresses.remove(event.pointer) ||
          event is PointerCancelEvent ||
          _chosen != null ||
          !(ModalRoute.isCurrentOf(context) ?? false)) {
        return;
      }
      final index = _highlighted;
      if (index != null &&
          start != null &&
          (event.position - start).distance >= _dragDistance) {
        _choose(index);
      } else if (!_clickWindow.isActive) {
        Navigator.maybePop(context);
      }
    }
  }

  List<List<CompactMenuItem>> get _groups => [
    for (final group in widget.groups)
      if (group.isNotEmpty) group,
  ];

  List<CompactMenuItem> get _items => [for (final group in _groups) ...group];

  // Pointer moves, arrow keys and the choice blink change only the two
  // affected rows. Keep the panel, its blur and the other rows in place.
  void _setHighlight(int? index) {
    final previous = _highlighted;
    if (previous == index) return;
    _highlighted = index;
    if (previous != null) _rowHighlights[previous].value = false;
    if (index != null) _rowHighlights[index].value = true;
  }

  void _highlight(int? index) {
    // A leaving menu fades with its highlight, as the reference app's does.
    if (_chosen == null &&
        _highlighted != index &&
        (ModalRoute.isCurrentOf(context) ?? true)) {
      _setHighlight(index);
    }
  }

  /// Runs a row's action; in Mornye the row blinks first, as measured.
  void _choose(int index) {
    final onPressed = _items[index].onPressed;
    if (onPressed == null || _chosen != null) return;
    if (!context.isMornye) {
      onPressed();
      return;
    }
    _chosen = index;
    _setHighlight(null);
    final lightsAt =
        _blinkOff.inMicroseconds / (_blinkOff + _blinkOn).inMicroseconds;
    _blink
      ..addListener(
        () => _setHighlight(_blink.value >= lightsAt ? index : null),
      )
      ..forward().then((_) {
        // Escape or a click outside may have closed the menu meanwhile.
        if (mounted && (ModalRoute.isCurrentOf(context) ?? true)) onPressed();
      });
  }

  void _move(int step) {
    final items = _items;
    final enabled = [
      for (var i = 0; i < items.length; i++)
        if (items[i].onPressed != null) i,
    ];
    if (enabled.isEmpty) return;
    final current = enabled.indexOf(_highlighted ?? -1);
    final next = current < 0
        ? (step > 0 ? 0 : enabled.length - 1)
        : (current + step).clamp(0, enabled.length - 1);
    _highlight(enabled[next]);
    _byKeys = true;
    final row = _rowKeys[enabled[next]].currentContext;
    if (row == null) return;
    Scrollable.ensureVisible(
      row,
      alignmentPolicy: step > 0
          ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
          : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_chosen != null) return KeyEventResult.handled;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      final index = _highlighted;
      if (event is KeyDownEvent && index != null) _choose(index);
    } else if (key == LogicalKeyboardKey.escape) {
      Navigator.maybePop(context);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = theme.textTheme.bodyLarge;
    final palette = _Palette(dark, theme.colorScheme.primary);
    final style = TextStyle(
      fontFamily: base?.fontFamily,
      fontFamilyFallback: base?.fontFamilyFallback,
      fontSize: 13,
      fontWeight: FontWeight.w400,
      letterSpacing: -0.08,
      decoration: TextDecoration.none,
    );
    final groups = _groups;
    final items = [for (final group in groups) ...group];
    while (_rowHighlights.length < items.length) {
      _rowHighlights.add(ValueNotifier(false));
      _rowKeys.add(GlobalKey());
    }
    // A checkmark anywhere sets every row's text past the icon column, as a
    // native menu does; otherwise a row without an icon starts at its edge.
    final checkColumn = items.any((item) => item.checked);
    final checkOnly = checkColumn && !items.any((item) => item.icon != null);
    Widget row(int index, CompactMenuItem item) => ValueListenableBuilder<bool>(
      key: _rowKeys[index],
      valueListenable: _rowHighlights[index],
      builder: (context, highlighted, _) => _row(
        index,
        item,
        style,
        palette,
        highlighted: highlighted,
        checkColumn: checkColumn,
        checkOnly: checkOnly,
      ),
    );
    var index = 0;
    final rows = <Widget>[
      const SizedBox(height: compactMenuVerticalPadding),
      for (final (position, group) in groups.indexed) ...[
        if (position > 0)
          _Separator(
            color: palette.separator,
            start: checkOnly ? _checkTextStart : _iconStart,
          ),
        for (final item in group) row(index++, item),
      ],
      const SizedBox(height: compactMenuVerticalPadding),
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: compactMenuMinWidth),
      child: IntrinsicWidth(
        child: Focus(
          autofocus: true,
          onKeyEvent: _handleKey,
          child: MouseRegion(
            onExit: (_) => _highlight(null),
            child: CustomPaint(
              painter: _PanelShadow(palette.shadow),
              foregroundPainter: _PanelEdges(palette),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_radius),
                child: BackdropFilter(
                  filter: palette.backdrop,
                  child: ColoredBox(
                    color: palette.fill,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: rows,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(
    int index,
    CompactMenuItem item,
    TextStyle style,
    _Palette palette, {
    required bool highlighted,
    required bool checkColumn,
    required bool checkOnly,
  }) {
    final slotStart = checkOnly ? _checkStart : _iconStart;
    final textStart = checkOnly ? _checkTextStart : _textStart;
    final enabled = item.onPressed != null;
    final lit = enabled && highlighted;
    final color = lit
        ? Colors.white
        : enabled
        ? palette.text
        : palette.disabled;
    final glyph = item.checked ? CupertinoIcons.checkmark : item.icon;
    final slot = glyph != null || checkColumn;
    final subtitle = item.subtitle;
    Widget label = Text(
      item.label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: style.copyWith(color: color),
    );
    if (subtitle != null) {
      label = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label,
          Text(
            subtitle,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(
              fontSize: 11,
              letterSpacing: 0.06,
              color: lit ? Colors.white : palette.disabled,
            ),
          ),
        ],
      );
    }
    return MouseRegion(
      onEnter: (_) {
        if (!_byKeys) _highlight(enabled ? index : null);
      },
      onHover: (_) {
        _byKeys = false;
        _highlight(enabled ? index : null);
      },
      child: MergeSemantics(
        child: Semantics(
          button: true,
          enabled: enabled,
          checked: item.checked ? true : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? () => _choose(index) : null,
            child: SizedBox(
              height: subtitle == null
                  ? compactMenuRowHeight
                  : compactMenuSubtitleRowHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _highlightInset,
                  vertical: 1,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: lit ? palette.accent : null,
                    borderRadius: BorderRadius.circular(_highlightRadius),
                  ),
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: slotStart - _highlightInset,
                      end: _endPadding - _highlightInset,
                    ),
                    child: Row(
                      children: [
                        if (slot) ...[
                          SizedBox(
                            width: _iconSlot,
                            child: glyph == null
                                ? null
                                : Icon(glyph, size: _iconSlot, color: color),
                          ),
                          SizedBox(width: textStart - slotStart - _iconSlot),
                        ],
                        Flexible(child: label),
                        if (item.disclosure) ...[
                          const SizedBox(width: 12),
                          Icon(
                            CupertinoIcons.chevron_forward,
                            size: 11,
                            color: color,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Colors measured from the native menu, in dark and light appearance.
class _Palette {
  _Palette(this.dark, this.accent);

  final bool dark;
  final Color accent;

  /// The reference app's dark menu lets about half of what is behind it
  /// show, blurred and a little more vivid: 54 to 58 over a 33 list.
  Color get fill => dark
      ? const Color(0xff50535a).withValues(alpha: 0.45)
      : const Color(0xfff6f6f6).withValues(alpha: 0.90);

  ImageFilter get backdrop {
    final blur = ImageFilter.blur(sigmaX: 20, sigmaY: 20);
    return dark ? ImageFilter.compose(outer: _vivid, inner: blur) : blur;
  }

  static final _vivid = _saturation(1.4);

  static ColorFilter _saturation(double amount) {
    const red = 0.2126, green = 0.7152, blue = 0.0722;
    final rest = 1 - amount;
    return ColorFilter.matrix([
      red * rest + amount, green * rest, blue * rest, 0, 0, //
      red * rest, green * rest + amount, blue * rest, 0, 0, //
      red * rest, green * rest, blue * rest + amount, 0, 0, //
      0, 0, 0, 1, 0, //
    ]);
  }

  Color get text => dark
      ? Colors.white.withValues(alpha: 0.88)
      : Colors.black.withValues(alpha: 0.85);
  Color get disabled => dark
      ? Colors.white.withValues(alpha: 0.25)
      : Colors.black.withValues(alpha: 0.25);
  Color get separator => dark
      ? Colors.white.withValues(alpha: 0.12)
      : Colors.black.withValues(alpha: 0.10);
  Color get outerEdge => dark
      ? Colors.black.withValues(alpha: 0.40)
      : Colors.black.withValues(alpha: 0.12);

  /// Light appearance has no inner edge.
  Color? get innerEdge => dark ? Colors.white.withValues(alpha: 0.10) : null;
  Color get shadow => Colors.black.withValues(alpha: dark ? 0.35 : 0.18);
}

class _Separator extends StatelessWidget {
  const _Separator({required this.color, required this.start});

  final Color color;

  /// Where a row with no icon starts its text.
  final double start;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.fromSTEB(
      start,
      (compactMenuSeparatorHeight - 0.5) / 2,
      _endPadding,
      (compactMenuSeparatorHeight - 0.5) / 2,
    ),
    child: ColoredBox(
      color: color,
      child: const SizedBox(height: 0.5, width: double.infinity),
    ),
  );
}

/// The panel's shadow, kept outside the panel so its translucent fill does
/// not darken.
class _PanelShadow extends CustomPainter {
  const _PanelShadow(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final panel = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(_radius),
    );
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(64))
        ..addRRect(panel),
    );
    canvas.drawRRect(
      panel.shift(const Offset(0, 8)),
      Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          Shadow.convertRadiusToSigma(24),
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PanelShadow oldDelegate) => color != oldDelegate.color;
}

/// A 0.5 pt edge just outside the panel and, in dark appearance, a lighter
/// one just inside it.
class _PanelEdges extends CustomPainter {
  const _PanelEdges(this.palette);

  final _Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final panel = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(_radius),
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;
    canvas.drawRRect(panel.inflate(0.25), stroke..color = palette.outerEdge);
    final inner = palette.innerEdge;
    if (inner != null) {
      canvas.drawRRect(panel.deflate(0.25), stroke..color = inner);
    }
  }

  @override
  bool shouldRepaint(_PanelEdges oldDelegate) =>
      palette.dark != oldDelegate.palette.dark;
}
