import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        ClipRectLayer,
        LayerHandle,
        PipelineOwner,
        RenderAbstractViewport,
        RenderProxyBox,
        RenderViewport,
        TransformLayer;
import 'package:flutter/scheduler.dart'
    show SchedulerBinding, SchedulerPhase, TickerFuture;
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoDynamicColor, kCupertinoModalBarrierColor;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart'
    show desktopPlainRule;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/output_waves_glyph.dart';
import 'package:mornye/widgets/player_underlay.dart'
    show OverlayUnderlayRoute, SheetRecede;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_choice_settle.dart';
import 'package:mornye/widgets/sheet_drag.dart';
import 'package:mornye/widgets/sheet_lift.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/theme/mornye_icons.dart';

/// The drag handle shown at the top of every modal sheet.
///
/// Sheets using Material's `showDragHandle` should not add this handle.
///
/// In the refreshed Material style it answers a finger moving the sheet
/// (published by [SheetDragScope], which every sheet from
/// [showAppModalBottomSheet] has): the line bends into a shallow chevron the
/// way the sheet goes, deepest once letting go would close it, and
/// straightens on a spring after. Its box never changes.
class AppSheetHandle extends StatefulWidget {
  const AppSheetHandle({super.key, this.margin});

  /// Overrides the default spacing around the handle. Sheets whose first row
  /// already carries top padding pass [EdgeInsets.zero].
  final EdgeInsetsGeometry? margin;

  static const double _width = 40;
  static const double _height = 4;

  /// How far the middle of the line dips once a release would close.
  static const double armedDepth = 5;

  /// The deepest a drag bends the line before it arms.
  static const double followDepth = 3;

  /// The drag, in logical pixels, over which the bend gets most of
  /// [followDepth]: about two thirds by this far, all of it by three times.
  static const double followDistance = 12;

  /// The middle's offset from the resting line for [drag], down positive.
  static double depthFor(SheetDrag drag) {
    if (!drag.held || drag.pull == 0) return 0;
    final sign = drag.pull.sign;
    if (drag.armed) return armedDepth * sign;
    final reach = 1 - math.exp(-drag.pull.abs() / followDistance);
    return followDepth * reach * sign;
  }

  @override
  State<AppSheetHandle> createState() => _AppSheetHandleState();
}

class _AppSheetHandleState extends State<AppSheetHandle>
    with SingleTickerProviderStateMixin {
  // Follows the finger closely, pops deeper as it arms, and lets go a
  // little slower so the straightening is seen.
  static const _followSpring = Springs.standardFastSpatial;
  static const _armSpring = Springs.expressiveFastSpatial;
  static final _releaseSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 200,
    ratio: 0.75,
  );

  // The bend steps toward a target the finger moves every frame; a spring
  // started again on each move would restart its clock and never leave.
  late final _ticker = createTicker(_step);
  final _bend = ValueNotifier<double>(0);
  double _velocity = 0;
  double _target = 0;
  SpringDescription _spring = _followSpring;
  Duration _last = Duration.zero;
  SheetDrag? _drag;
  bool _live = false;
  bool _armed = false;
  bool _popping = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _live =
        !isDesktopPlatform &&
        materialRefreshedLayout(context) &&
        !MediaQuery.disableAnimationsOf(context);
    final drag = SheetDragScope.maybeOf(context);
    if (drag != _drag) {
      _drag?.removeListener(_follow);
      _drag = drag?..addListener(_follow);
    }
    if (!_live) _settle(0);
  }

  @override
  void dispose() {
    _drag?.removeListener(_follow);
    _ticker.dispose();
    _bend.dispose();
    super.dispose();
  }

  void _settle(double value) {
    _ticker.stop();
    _popping = false;
    _target = value;
    _velocity = 0;
    _bend.value = value;
  }

  void _follow() {
    final drag = _drag;
    if (drag == null || !_live) return;
    final target = AppSheetHandle.depthFor(drag);
    if (drag.armed != _armed) _popping = true;
    _armed = drag.armed;
    _spring = MotionPace.spring(
      !drag.held
          ? _releaseSpring
          : _popping
          ? _armSpring
          : _followSpring,
    );
    if (target == _target) return;
    _target = target;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _step(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (seconds <= 0) return;
    final spring = SpringSimulation(_spring, _bend.value, _target, _velocity);
    final value = spring.x(seconds);
    _velocity = spring.dx(seconds);
    if ((value - _target).abs() < 0.01 && _velocity.abs() < 0.1) {
      _settle(_target);
      return;
    }
    _bend.value = value;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // Desktop shows sheets as dialogs, and a tablet's menu is a card, which
    // nothing drags.
    if (isDesktopPlatform ||
        SheetPageFrame.of(context) != SheetPageForm.sheet) {
      return SizedBox(height: tokens.gapMd);
    }
    final color = Theme.of(
      context,
    ).colorScheme.onSurfaceVariant.withValues(alpha: 0.4);
    final margin =
        widget.margin ??
        EdgeInsets.only(top: tokens.gapMd, bottom: tokens.gapSm);
    // Mornye and TV keep the still line.
    if (!materialRefreshedLayout(context)) {
      return ExcludeSemantics(
        child: Center(
          child: Container(
            width: AppSheetHandle._width,
            height: AppSheetHandle._height,
            margin: margin,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppSheetHandle._height / 2),
            ),
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: Center(
        child: Padding(
          padding: margin,
          // It bends under the finger while the rest of the sheet only moves.
          child: RepaintBoundary(
            child: CustomPaint(
              size: const Size(AppSheetHandle._width, AppSheetHandle._height),
              painter: _SheetHandlePainter(bend: _bend, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

/// The handle's line: a pill at rest, a stroked chevron with round caps and
/// join while bent, its middle [bend] below the resting line.
class _SheetHandlePainter extends CustomPainter {
  _SheetHandlePainter({required this.bend, required this.color})
    : super(repaint: bend);

  final ValueListenable<double> bend;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final depth = bend.value;
    final radius = size.height / 2;
    if (depth.abs() < 0.01) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
        paint,
      );
      return;
    }
    final path = Path()
      ..moveTo(radius, radius)
      ..lineTo(size.width / 2, radius + depth)
      ..lineTo(size.width - radius, radius);
    canvas.drawPath(
      path,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.height
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SheetHandlePainter oldDelegate) =>
      oldDelegate.bend != bend || oldDelegate.color != color;
}

/// Standard chrome for modal sheet content: drag handle, optional title block,
/// height cap, keyboard inset and bottom safe area, so each sheet only supplies
/// its own body.
class AppBottomSheet extends StatelessWidget {
  const AppBottomSheet({
    super.key,
    required this.child,
    this.showHandle = true,
    this.title,
    this.titleTrailing,
    this.subtitle,
    this.maxHeightFactor,
  });

  final Widget child;
  final bool showHandle;

  /// Leading title row. Rendered with the app's single sheet-title style
  /// instead of the three variants that had accumulated across sheets.
  final String? title;

  /// Optional action beside [title], outside the scrolling body.
  final Widget? titleTrailing;

  /// Secondary line under [title], e.g. the track a sheet is acting on.
  final String? subtitle;

  /// Caps the sheet at this fraction of the screen height.
  final double? maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    // Material desktop dialogs end their header with a close button for the
    // pointer; Esc and a click outside close them too. In a menu's panel the
    // way back does.
    final closes =
        titleTrailing == null &&
        isDesktopPlatform &&
        !context.isMornye &&
        SheetPageFrame.of(context) != SheetPageForm.panel;
    final trailing = closes ? const SheetDialogCloseButton() : titleTrailing;
    // A page after the first has the way back beside its title.
    final inner = title != null && SheetPageScope.innerOf(context) != null;

    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHandle) const AppSheetHandle(),
        if (inner)
          SheetPageHeader(
            title: title!,
            subtitle: subtitle,
            trailing: titleTrailing,
          )
        else if (title != null)
          Padding(
            // The close button's touch target is taller than the title, so
            // its row starts higher to keep the title where it sat before.
            padding: EdgeInsetsDirectional.fromSTEB(
              tokens.gapXl,
              closes ? tokens.gapXs : tokens.gapLg,
              closes ? tokens.gapMd : tokens.gapXl,
              subtitle == null ? tokens.gapSm : tokens.gapXs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title!,
                    // A Mornye computer panel's title is 15 pt bold.
                    // A Material phone sheet leads with a bold heading.
                    style: isDesktopPlatform && context.isMornye
                        ? theme.textTheme.titleMedium?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          )
                        : materialPhoneLayout(context)
                        ? theme.textTheme.titleLarge
                        : theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                  ),
                ),
                if (trailing != null) ...[
                  SizedBox(width: tokens.gapSm),
                  trailing,
                ],
              ],
            ),
          ),
        if (subtitle != null && !inner)
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.gapXl,
              0,
              tokens.gapXl,
              tokens.gapMd,
            ),
            child: Text(
              subtitle!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              // A Mornye computer panel's note is 12 pt.
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: isDesktopPlatform && context.isMornye ? 12 : null,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        Flexible(child: child),
      ],
    );

    // Sheets containing text fields must lift above the keyboard; doing it here
    // means no call site has to remember `viewInsets`.
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    if (maxHeightFactor != null) {
      final height = MediaQuery.sizeOf(context).height;
      var most = height * maxHeightFactor!;
      if (keyboardInset > 0) {
        // A sheet's own top padding is gone, so the page's names the status
        // bar, which a lifted sheet stays under.
        final page = Navigator.maybeOf(context)?.context ?? context;
        final top = MediaQuery.viewPaddingOf(page).top;
        most = math.max(0, math.min(most, height - keyboardInset - top));
      }
      content = ConstrainedBox(
        constraints: BoxConstraints(maxHeight: most),
        child: content,
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: SafeArea(top: false, child: content),
    );
  }
}

/// Closes a computer's dialog, also from a page after its first.
class SheetDialogCloseButton extends StatelessWidget {
  const SheetDialogCloseButton({super.key});

  @override
  Widget build(BuildContext context) => AppIconButton(
    icon: const AppIcon(Icons.close_rounded),
    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
    onPressed: switch (SheetPageScope.of(context)) {
      final scope? => scope.pages.dismiss,
      null => () => Navigator.of(context).maybePop(),
    },
  );
}

/// Opens a modal bottom sheet wrapped in [AppBottomSheet].
///
/// The shape comes from `ThemeData.bottomSheetTheme`, which is derived from
/// [AppTokens.radiusSheet]; call sites no longer pass a `shape` and therefore
/// cannot drift from the scale. [dialogSize] picks the width of the dialog
/// that replaces the sheet on desktop.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? title,
  String? subtitle,
  double? maxHeightFactor,
  bool useRootNavigator = false,
  Color? backgroundColor,
  bool keepBackgroundColor = false,
  AppDialogSize dialogSize = AppDialogSize.medium,
}) {
  return showAppModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: useRootNavigator,
    backgroundColor: backgroundColor,
    keepBackgroundColor: keepBackgroundColor,
    dialogSize: dialogSize,
    builder: (sheetContext) => AppBottomSheet(
      title: title,
      subtitle: subtitle,
      maxHeightFactor: maxHeightFactor,
      child: builder(sheetContext),
    ),
  );
}

/// Fits short content and coordinates scrolling/dragging for longer sheets.
class AppScrollableSheet extends StatefulWidget {
  const AppScrollableSheet({
    super.key,
    required this.builder,
    this.initialSize = 0.85,
    this.maxSize = 0.95,
    this.keyboardInside = false,
  });

  final ScrollableWidgetBuilder builder;

  /// Whether what [builder] gives leaves the keyboard's room below itself, as
  /// an [AppBottomSheet] does.
  final bool keyboardInside;

  /// The most of the screen the sheet opens at.
  final double initialSize;

  /// The most of the screen a drag up grows the sheet to.
  final double maxSize;

  @override
  State<AppScrollableSheet> createState() => _AppScrollableSheetState();
}

class _AppScrollableSheetState extends State<AppScrollableSheet>
    with SingleTickerProviderStateMixin {
  final _contentKey = GlobalKey();
  final _sheetController = DraggableScrollableController();

  // One retargeted resize: new sizes replace the sheet's extent, so animateTo
  // runs stack, and an older, smaller target drags the sheet shut.
  late final _resize = AnimationController.unbounded(vsync: this)
    ..addListener(_followResize);
  ScrollController? _scrollController;
  double _availableHeight = 0;
  double _contentHeight = 0;
  double _keyboard = 0;
  late double _initialSize = widget.initialSize;
  late double _maxSize = widget.maxSize;
  bool _fitScheduled = false;
  bool _hasInitialFit = false;

  // The content stays the same widget while only the sheet's size changes, so
  // finding its height does not build it again.
  Widget? _content;
  ScrollController? _contentScroll;
  Widget _contentFor(ScrollController scroll) {
    if (_content == null || scroll != _contentScroll) {
      _contentScroll = scroll;
      _content = Builder(builder: (context) => widget.builder(context, scroll));
    }
    return _content!;
  }

  @override
  void didUpdateWidget(AppScrollableSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    _content = null;
  }

  // The list under a finger. One replaced mid-drag sends no end of scroll,
  // and must not stop the sheet from fitting for the rest of its life.
  BuildContext? _dragged;
  bool get _userDragging {
    if (_dragged?.mounted ?? false) return true;
    _dragged = null;
    return false;
  }

  void _followResize() {
    if (!_sheetController.isAttached || _userDragging) {
      _resize.stop();
      return;
    }
    _sheetController.jumpTo(_resize.value.clamp(0.0, 1.0));
  }

  // A list shorter than the sheet sends no scroll metrics when its rows
  // change height, so the room it leaves empty is checked after each frame.
  double _lastUnused = 0;
  void _watchUnused(Duration _) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback(_watchUnused);
    final scroll = _scrollController;
    if (scroll == null || !scroll.hasClients) return;
    final unused = _unusedViewport(scroll);
    if ((unused - _lastUnused).abs() < 1) return;
    _lastUnused = unused;
    _scheduleFit();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_watchUnused);
  }

  /// Moves the sheet with a [keyboard] that takes some of its [room], or
  /// lifts the content in it: its size is a part of that room.
  void _followRoom(double room, double keyboard) {
    final before = _availableHeight;
    final lifted = keyboard - _keyboard;
    _availableHeight = room;
    _keyboard = keyboard;
    if (!_hasInitialFit || room <= 0) return;
    if (room == before && lifted == 0) return;
    _contentHeight += lifted;
    final fitted =
        _resize.isAnimating ||
        _sheetController.isAttached &&
            (_sheetController.size - _initialSize).abs() * before < 1;
    _initialSize = (_contentHeight / room).clamp(0.01, widget.initialSize);
    _maxSize = (_contentHeight / room).clamp(_initialSize, widget.maxSize);
    if (!fitted || _userDragging) return;
    _resize.stop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_sheetController.isAttached || _userDragging) return;
      _sheetController.jumpTo(_initialSize);
    });
  }

  void _scheduleFit() {
    if (_fitScheduled) return;
    _fitScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fitScheduled = false;
      if (!mounted || _availableHeight <= 0) return;
      final box = _contentKey.currentContext?.findRenderObject();
      final scroll = _scrollController;
      if (box is! RenderBox || !box.hasSize || scroll == null) return;
      final overflow = scroll.hasClients && scroll.position.hasContentDimensions
          ? (scroll.position.maxScrollExtent - scroll.position.minScrollExtent)
                .clamp(0.0, double.infinity)
          : 0.0;
      // Align lets the header/body shrink below the allocated sheet height.
      // Adding the scroll overflow recovers the full content height without
      // an intrinsic-layout pass or a second hidden copy of the form.
      final contentHeight =
          box.size.height +
          overflow -
          (scroll.hasClients ? _unusedViewport(scroll) : 0.0);
      _contentHeight = contentHeight;
      final contentFraction = contentHeight / _availableHeight;
      final initial = contentFraction.clamp(0.01, widget.initialSize);
      final maximum = contentFraction.clamp(initial, widget.maxSize);
      final wasInitialFit = !_hasInitialFit;
      _hasInitialFit = true;
      if ((initial - _initialSize).abs() * _availableHeight < 1 &&
          (maximum - _maxSize).abs() * _availableHeight < 1) {
        if (wasInitialFit) setState(() {});
        return;
      }
      final resize = (initial - _initialSize).abs() * _availableHeight >= 1;
      setState(() {
        _initialSize = initial;
        _maxSize = maximum;
      });
      // A field or search result can change after the user has dragged. The
      // framework otherwise preserves that old extent when content grows.
      // Fit immediately on the first measurement; animate later content
      // changes smoothly on the surface spring instead of snapping.
      if (resize && !_userDragging) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_sheetController.isAttached || _userDragging) return;
          final motion = AppMotion.surface(context);
          if (wasInitialFit || motion.duration == Duration.zero) {
            _resize.stop();
            _sheetController.jumpTo(_initialSize);
            return;
          }
          _resize.value = _sheetController.size;
          unawaited(
            _resize.animateTo(
              _initialSize,
              duration: motion.duration,
              curve: motion.curve,
            ),
          );
        });
      }
    });
  }

  @override
  void dispose() {
    _resize.dispose();
    _sheetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SheetPageFrame.of(context) == SheetPageForm.sheet
      ? _draggable()
      : _FittedScroll(builder: widget.builder);

  Widget _draggable() => LayoutBuilder(
    builder: (context, constraints) {
      _followRoom(
        constraints.maxHeight,
        widget.keyboardInside ? MediaQuery.viewInsetsOf(context).bottom : 0,
      );
      _scheduleFit();
      return NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) {
            if (notification is ScrollStartNotification &&
                notification.dragDetails != null) {
              _dragged = notification.context;
            } else if (notification is ScrollEndNotification) {
              _dragged = null;
            }
          }
          return false;
        },
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) _scheduleFit();
            return false;
          },
          child: NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              _scheduleFit();
              return false;
            },
            child: DraggableScrollableSheet(
              controller: _sheetController,
              expand: false,
              initialChildSize: _initialSize,
              minChildSize: (_initialSize * 0.6).clamp(0.0, 0.5),
              maxChildSize: _maxSize,
              snap: true,
              snapSizes: [_initialSize],
              builder: (context, controller) {
                _scrollController = controller;
                // Shorter content stays under the handle; only before the
                // first fit is the foot of the sheet its place.
                return Align(
                  alignment: _hasInitialFit
                      ? Alignment.topCenter
                      : Alignment.bottomCenter,
                  child: SizeChangedLayoutNotifier(
                    key: _contentKey,
                    child: _contentFor(controller),
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );
}

/// The height a list leaves empty when it fills the sheet with fewer rows
/// than fit; a shrink-wrapped or single-child body leaves none.
double _unusedViewport(ScrollController scroll) {
  if (scroll.positions.length != 1) return 0;
  final position = scroll.position;
  if (position.axis != Axis.vertical) return 0;
  // The first viewport under the scrollable is its own.
  RenderAbstractViewport? viewport;
  void visit(RenderObject object) {
    if (viewport != null) return;
    if (object is RenderAbstractViewport) {
      viewport = object;
      return;
    }
    object.visitChildren(visit);
  }

  position.context.notificationContext?.findRenderObject()?.visitChildren(
    visit,
  );
  final list = viewport;
  if (list is! RenderViewport || !list.hasSize) return 0;
  var content = 0.0;
  for (
    var sliver = list.firstChild;
    sliver != null;
    sliver = list.childAfter(sliver)
  ) {
    content += sliver.geometry?.scrollExtent ?? 0;
  }
  return (list.size.height - content).clamp(0.0, double.infinity);
}

/// An [AppScrollableSheet] on a page of a card or a panel, which nothing
/// drags: as tall as its content, and scrolling past the room there is.
class _FittedScroll extends StatefulWidget {
  const _FittedScroll({required this.builder});

  final ScrollableWidgetBuilder builder;

  @override
  State<_FittedScroll> createState() => _FittedScrollState();
}

class _FittedScrollState extends State<_FittedScroll> {
  final _scroll = ScrollController();
  final _contentKey = GlobalKey();

  /// The height of a list that would else fill all the room.
  double? _fit;
  int _frames = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_look);
  }

  void _look(Duration _) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback(_look);
    // Later changes of height ease; the first ones find the page's own.
    if (_frames < 3 && ++_frames == 3) setState(() {});
    final box = _contentKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !_scroll.hasClients) return;
    final unused = _unusedViewport(_scroll);
    if (_fit == null && unused < 1) return;
    final position = _scroll.position;
    final over = position.hasContentDimensions
        ? position.maxScrollExtent - position.minScrollExtent
        : 0.0;
    final fit = box.size.height + over - unused;
    if (_fit case final was? when (was - fit).abs() < 1) return;
    setState(() => _fit = fit);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.surface(context);
    final content = ConstrainedBox(
      key: _contentKey,
      constraints: BoxConstraints(maxHeight: _fit ?? double.infinity),
      child: widget.builder(context, _scroll),
    );
    // Without a duration AnimatedSize would end inside its own layout.
    if (_frames < 3 || motion.duration == Duration.zero) return content;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: motion.duration,
      curve: motion.curve,
      child: content,
    );
  }
}

/// A fixed handle/header above a body that scrolls and drags the same sheet.
Future<T?> showAppScrollableBottomSheet<T>({
  required BuildContext context,
  required ScrollableWidgetBuilder builder,
  required String title,
  String? subtitle,
  AppDialogSize dialogSize = AppDialogSize.medium,
}) => showAppModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  dialogSize: dialogSize,
  builder: (context) => AppScrollableSheet(
    keyboardInside: true,
    builder: (context, controller) => AppBottomSheet(
      title: title,
      subtitle: subtitle,
      child: builder(context, controller),
    ),
  ),
);

/// One row of [showAppChoiceSheet].
class AppChoice<T> {
  const AppChoice(this.value, this.icon, this.title, {this.subtitle});

  final T value;
  final IconData? icon;
  final String title;
  final String? subtitle;
}

/// A single-choice sheet: tapping a row reports its value through
/// [onSelected], then closes the sheet. [bottomSpacing] of 0 adds no gap.
///
/// On a Material phone the check moves to the row picked and the sheet
/// closes once it has, one effects beat later; taps meanwhile wait.
Future<void> showAppChoiceSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required T selected,
  required List<AppChoice<T>> choices,
  required ValueChanged<T> onSelected,
  double bottomSpacing = 16,
}) => SheetFlow.choose<void>(
  context,
  (_) => AppScrollableSheet(
    keyboardInside: true,
    builder: (_, controller) => AppBottomSheet(
      title: title,
      subtitle: subtitle,
      child: _AppChoiceSheetBody<T>(
        controller: controller,
        selected: selected,
        choices: choices,
        onSelected: onSelected,
        bottomSpacing: bottomSpacing,
      ),
    ),
  ),
);

class _AppChoiceSheetBody<T> extends StatefulWidget {
  const _AppChoiceSheetBody({
    required this.controller,
    required this.selected,
    required this.choices,
    required this.onSelected,
    required this.bottomSpacing,
  });

  final ScrollController controller;
  final T selected;
  final List<AppChoice<T>> choices;
  final ValueChanged<T> onSelected;
  final double bottomSpacing;

  @override
  State<_AppChoiceSheetBody<T>> createState() => _AppChoiceSheetBodyState<T>();
}

class _AppChoiceSheetBodyState<T> extends State<_AppChoiceSheetBody<T>>
    with SingleTickerProviderStateMixin, SheetChoiceSettle {
  /// The row checked: the caller's choice, then the one picked.
  late T _shown = widget.selected;

  void _choose(T value) => settleThen(() {
    widget.onSelected(value);
    SheetFlow.answer(context);
  }, show: () => _shown = value);

  @override
  void didUpdateWidget(_AppChoiceSheetBody<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected && !choiceSettling) {
      _shown = widget.selected;
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: widget.controller,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSheetOptions(
          children: [
            for (final choice in widget.choices)
              AppSheetOption.choice(
                leading: choice.icon == null ? null : AppIcon(choice.icon),
                title: Text(choice.title),
                subtitle: choice.subtitle == null
                    ? null
                    : Text(choice.subtitle!),
                selected: choice.value == _shown,
                onTap: () => _choose(choice.value),
              ),
          ],
        ),
        if (widget.bottomSpacing > 0) SizedBox(height: widget.bottomSpacing),
      ],
    ),
  );
}

/// Adaptive surface for sheets which already supply their own header/layout.
///
/// Desktop windows present the sheet as a centered dialog instead
/// ([showAppSheetDialog]) of [dialogSize]; there is no edge to slide from or
/// drag to. Mornye draws the sheet on overlay glass unless [mornyeGlass] is
/// false for content that brings its own; [mornyeSolid] keeps the page out
/// of that glass, for a tall form whose text needs an even ground.
///
/// A Material phone ignores [backgroundColor] and takes the theme's sheet
/// colour, which its groups sit one step off; [keepBackgroundColor] keeps
/// the caller's colour for a sheet that has no groups and needs its own.
///
/// While a phone's menu waits for the sheet one of its rows opens, [builder]
/// becomes the next page of that menu's sheet ([SheetPagesController]).
/// [sizesItself] is for a sheet that eases its own height.
Future<T?> showAppModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = false,
  bool useSafeArea = false,
  bool? showDragHandle,
  bool mornyeGlass = true,
  bool mornyeSolid = false,
  BoxConstraints? constraints,
  Color? backgroundColor,
  bool keepBackgroundColor = false,
  bool sizesItself = false,
  AppDialogSize dialogSize = AppDialogSize.medium,
}) {
  if (SheetPagesController.takeOver<T>(
        showDragHandle == true
            ? (_) => _SheetHandleBand(child: Builder(builder: builder))
            : builder,
      )
      case final page?) {
    return page;
  }
  if (isDesktopPlatform) {
    return showAppSheetDialog<T>(
      context: context,
      builder: builder,
      isScrollControlled: isScrollControlled,
      isDismissible: isDismissible,
      topInset: showDragHandle == true,
      mornyeGlass: mornyeGlass,
      backgroundColor: backgroundColor,
      sizesItself: sizesItself,
      dialogSize: dialogSize,
    );
  }
  final mornye = context.isMornye;
  // A Material phone sheet keeps the theme's sheet colour, so its groups
  // show one step off it; a caller's colour stays only on request.
  final sheetColor = materialPhoneLayout(context) && !keepBackgroundColor
      ? Theme.of(context).colorScheme.surfaceContainerLow
      : backgroundColor;
  final resizes = materialRefreshedLayout(context);
  // The refreshed style draws the shared handle in the same 48 dp band, so
  // it answers a drag as every other sheet's does.
  final sharedHandle = resizes && showDragHandle == true;
  if (resizes) {
    // Its own route, whose scrim also follows a scrolling sheet's pull.
    final navigator = Navigator.of(context, rootNavigator: true);
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    // The sheet itself always follows a finger. Moving another sheet costs
    // less than scaling the entire live page underneath both of them.
    final stacks =
        materialPhoneLayout(context) &&
        MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.pages,
        );
    final recedes =
        stacks &&
        MaterialMotionScope.of(
          context,
          MotionArea.pages,
        ).atLeast(MaterialMotionTier.high);
    final motion = AppMotion.materialSheet;
    final position = _SheetPosition(navigator, motion);
    late final _AppSheetRoute<T> route;
    route = _AppSheetRoute<T>(
      recedes: recedes,
      stacks: stacks,
      builder: (context) {
        final content = sharedHandle
            ? _SheetHandleBand(child: Builder(builder: builder))
            : Builder(builder: builder);
        final sheet = _sheetSurface(
          context,
          sheetColor,
          ModalSheetDragSource(
            entrance: enableDrag ? position : null,
            onPullCancelled: route._cancelPull,
            sheetOpen: route.sheetOpen,
            child: sizesItself ? content : _SheetResize(child: content),
          ),
        );
        if (!recedes) return sheet;
        final screen = MediaQuery.sizeOf(context).height;
        return _SheetHeight(
          onHeight: (height) => route._sized(screen > 0 ? height / screen : 0),
          child: sheet,
        );
      },
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      isScrollControlled: isScrollControlled,
      barrierLabel: localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
      backgroundColor: sheetColor,
      constraints: constraints,
      isDismissible: isDismissible,
      modalBarrierColor:
          theme.bottomSheetTheme.modalBarrierColor ??
          // The default sheet scrim, 32 % rounded to a whole alpha step.
          (theme.useMaterial3
              ? theme.colorScheme.scrim.withAlpha((255 * 0.32).round())
              : Colors.black54),
      enableDrag: enableDrag,
      showDragHandle: sharedHandle ? false : showDragHandle,
      useSafeArea: useSafeArea,
      transitionAnimationController: position,
      sheetAnimationStyle: motion.copyWith(
        curve: Curves.linear,
        reverseCurve: Curves.linear,
      ),
    );
    return navigator.push(route);
  }
  // A choice sheet opened from Settings covers the whole page sheet.
  final rootNavigator =
      useRootNavigator || MornyePageSheetScope.maybeOf(context) != null;
  if (mornye) {
    final navigator = Navigator.of(context, rootNavigator: rootNavigator);
    final localizations = MaterialLocalizations.of(context);
    return navigator.push(
      _MornyeSheetRoute<T>(
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        sheetAnimationStyle: AppMotion.surfaceEntrance(context),
        isScrollControlled: isScrollControlled,
        isDismissible: isDismissible,
        enableDrag: enableDrag,
        useSafeArea: useSafeArea,
        showDragHandle: showDragHandle,
        constraints: constraints,
        barrierLabel: localizations.scrimLabel,
        barrierOnTapHint: localizations.scrimOnTapHint(
          localizations.bottomSheetLabel,
        ),
        modalBarrierColor: CupertinoDynamicColor.resolve(
          kCupertinoModalBarrierColor,
          context,
        ),
        builder: (_) {
          final content = Builder(builder: builder);
          final sheet = sizesItself ? content : _SheetResize(child: content);
          // It can cover the screen, so its glass is the blur, not the lens.
          return mornyeGlass
              ? MornyeGlassPanel.overlay(
                  refracts: false,
                  blurEnabled: !mornyeSolid,
                  tintOpacity: mornyeSolid ? 1 : 0.78,
                  child: SettingsGroupOnSheet(child: sheet),
                )
              : sheet;
        },
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: AppMotion.surfaceEntrance(context),
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useRootNavigator: rootNavigator,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    constraints: constraints,
    backgroundColor: sheetColor,
    builder: (context) =>
        _sheetSurface(context, sheetColor, Builder(builder: builder)),
  );
}

/// Tells the boxes and controls on a sheet of [color], else of the theme's
/// colour, what they sit on. The sheet moves by layout on every frame, so its
/// contents have a layer of their own inside its shape and shadow.
Widget _sheetSurface(BuildContext context, Color? color, Widget child) {
  final theme = Theme.of(context);
  return SettingsGroupOnSheet(
    child: ControlSurface(
      color:
          color ??
          theme.bottomSheetTheme.backgroundColor ??
          theme.colorScheme.surfaceContainerLow,
      onSheet: true,
      child: RepaintBoundary(child: child),
    ),
  );
}

/// Paint only the changing tint, keeping the dismissal target and its
/// accessibility actions in place while the sheet slides or follows a drag.
class _MornyeSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _MornyeSheetRoute({
    required super.builder,
    super.capturedThemes,
    required super.isScrollControlled,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.constraints,
    super.isDismissible,
    super.modalBarrierColor,
    super.enableDrag,
    super.showDragHandle,
    super.useSafeArea,
    super.sheetAnimationStyle,
  }) : super(backgroundColor: Colors.transparent, elevation: 0);

  @override
  Widget buildModalBarrier() =>
      OverlayUnderlayRoute.paintBarrier(super.buildModalBarrier());

  // Keep the route's drag controller and account for a late first layout.
  @override
  AnimationController createAnimationController() =>
      super.createAnimationController()..resync(SteadyStartTicks(navigator!));
}

/// Flutter switches a modal sheet from curved motion to the raw controller
/// on drag start. Keep the spring on the controller itself so the finger,
/// the sheet and the page behind it all see the same distance. Its bounds
/// also keep the bottom edge on screen when the spring overshoots.
class _SheetPosition extends AnimationController {
  _SheetPosition(TickerProvider vsync, AnimationStyle motion)
    : enter = motion.curve ?? Curves.linear,
      leave = motion.reverseCurve?.flipped ?? Curves.linear,
      super(
        vsync: SteadyStartTicks(vsync, smoothGaps: true),
        duration: motion.duration,
        reverseDuration: motion.reverseDuration,
      );

  final Curve enter;
  final Curve leave;

  @override
  TickerFuture forward({double? from}) {
    if (from != null) value = from;
    return animateTo(upperBound, curve: enter);
  }

  @override
  TickerFuture reverse({double? from}) {
    if (from != null) value = from;
    return animateBack(lowerBound, curve: leave);
  }
}

/// The refreshed Material sheet's route. Its scrim follows a scrolling
/// sheet inside being pulled toward closing as it follows the route's drag.
class _AppSheetRoute<T> extends ModalBottomSheetRoute<T>
    with MaterialPopupMotion<T>
    implements SheetLiftRoute {
  _AppSheetRoute({
    required this.recedes,
    required this.stacks,
    required super.builder,
    super.capturedThemes,
    required super.isScrollControlled,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.backgroundColor,
    super.constraints,
    super.isDismissible,
    super.modalBarrierColor,
    super.enableDrag,
    super.showDragHandle,
    super.useSafeArea,
    required super.sheetAnimationStyle,
    required super.transitionAnimationController,
  });

  /// See [ModalSheetDragSource.sheetOpen].
  final sheetOpen = ValueNotifier<double>(1);

  @override
  late final lift = SheetLift(navigator!);

  // A vertical drag that already won can report a drag end even on pointer
  // cancellation. Let the sheet settle back up instead of dismissing it.
  bool _interrupted = false;

  void _cancelPull() {
    final clock = controller!;
    if (!isCurrent || clock.isAnimating || clock.isCompleted) return;
    _interrupted = true;
    SchedulerBinding.instance.addPostFrameCallback((_) => _interrupted = false);
  }

  @override
  RoutePopDisposition get popDisposition =>
      _interrupted ? RoutePopDisposition.doNotPop : super.popDisposition;

  /// Whether the page under it recedes as it opens, as under the player.
  final bool recedes;

  /// The most a page recedes, under a sheet that fills the screen.
  static const recedeDepth = 0.06;

  /// A sheet shorter than this share of the screen moves nothing under it.
  static const recedeFrom = 0.2;

  /// A sheet this share of the screen or taller gives the whole depth.
  static const recedeFull = 0.9;

  /// The page receding under it, and its own share of the screen's height.
  Object? _page;
  double _share = 0;

  // MaterialPopupMotion can temporarily set both controller durations to
  // zero. Read the original timing when Reduce Motion is turned off again.
  @override
  Duration get transitionDuration =>
      sheetAnimationStyle?.duration ?? super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      sheetAnimationStyle?.reverseDuration ?? super.reverseTransitionDuration;

  @override
  AnimationController createAnimationController() {
    final clock = super.createAnimationController();
    // The controller supplied above belongs to this route alone.
    willDisposeAnimationController = true;
    return clock;
  }

  @override
  void install() {
    super.install();
    if (recedes) animation!.addListener(_recede);
    if (stacks) {
      animation!
        ..addListener(_stackMoved)
        ..addStatusListener(_stackStatus);
    }
  }

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    super.didChangePrevious(previousRoute);
    if (!recedes) return;
    // Over another sheet, the lower one keeps moving the page.
    _page = previousRoute is ModalRoute && previousRoute is! _AppSheetRoute
        ? SheetRecede.find(previousRoute)
        : null;
    _recede();
  }

  void _sized(double share) {
    if (share == _share) return;
    _share = share;
    _recede();
  }

  // Only change paint. Removing the wrappers would also remove an active
  // text field, its draft and the sheet's drag recognizer.
  @override
  void motionChanged() {
    if (recedes) {
      if (reducedMotion) {
        SheetRecede.drive(this, null, 0);
      } else {
        _recede();
      }
    }
    if (stacks) _restack();
  }

  // Follows the route's own opening and drag, and the sheet's height.
  void _recede() {
    if (reducedMotion) return;
    final reach = ((_share - recedeFrom) / (recedeFull - recedeFrom)).clamp(
      0.0,
      1.0,
    );
    final open = (animation?.value ?? 0).clamp(0.0, 1.0);
    SheetRecede.drive(
      this,
      _page,
      recedeDepth * reach * open,
      moving: open < 1,
    );
  }

  @override
  Widget buildModalBarrier() => ValueListenableBuilder<double>(
    valueListenable: sheetOpen,
    child: OverlayUnderlayRoute.paintBarrier(super.buildModalBarrier()),
    builder: (context, open, barrier) => Opacity(
      opacity: barrierCurve.transform(open.clamp(0.0, 1.0)),
      alwaysIncludeSemantics: true,
      child: barrier,
    ),
  );

  /// How much narrower and shorter a sheet stands for each sheet over it.
  static const stackShrink = 0.05;

  /// How far a sheet lifts as a sheet opens over it.
  static const stackLift = 8.0;

  /// How much of a sheet's top shows above the sheet open over it.
  static const stackPeek = 10.0;

  /// How much of the scrim colour a sheet takes for each sheet over it.
  static const stackDim = 0.08;

  /// The most steps a sheet stands back, however many sheets are over it.
  static const stackFloor = 2.0;

  /// Whether it stands back under a sheet: a phone with motion.
  final bool stacks;

  /// The sheet it opened over, the sheet open over it, and its own parts.
  _AppSheetRoute<dynamic>? _below;
  _AppSheetRoute<dynamic>? _above;
  RenderBox? _box;
  _RenderSheetStack? _stack;

  // The sheet tells the route where it lies each time it lays out.
  @override
  WidgetBuilder get builder => (context) {
    final sheet = super.builder(context);
    if (!stacks) return sheet;
    return _SheetBox(route: this, child: sheet);
  };

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    // A sheet over it that is closing moves it until it is gone.
    if (!stacks || nextRoute is! _AppSheetRoute || !nextRoute.stacks) return;
    _above = nextRoute;
    nextRoute._below = this;
    _restack();
  }

  void _stackMoved() {
    if (!reducedMotion) _below?._restack();
  }

  void _stackStatus(AnimationStatus status) {
    // Pulling to the bottom can reach zero before release. The finger can
    // still move back up, or a PopScope can keep both sheets open.
    if (status == AnimationStatus.dismissed && !isActive) _unlinkBelow();
  }

  void _unlinkBelow() {
    final below = _below;
    if (below == null) return;
    _below = null;
    if (!identical(below._above, this)) return;
    below._above = null;
    below._restack();
  }

  /// Repaints this sheet and every sheet under it where they stand.
  void _restack() {
    for (
      _AppSheetRoute<dynamic>? sheet = this;
      sheet != null;
      sheet = sheet._below
    ) {
      sheet._stack?.markNeedsPaint();
    }
  }

  /// The sheet's top as laid out in its page, before it stands back.
  double? get _laidTop {
    final box = _box;
    final page = _stack?.child;
    if (box == null || page == null || !box.attached || !box.hasSize) {
      return null;
    }
    return MatrixUtils.transformPoint(box.getTransformTo(page), Offset.zero).dy;
  }

  /// Where the sheet's top is drawn and how many steps it stands back for
  /// the sheets over it, which it follows as they open, move and leave.
  ({double laid, double top, double steps})? _standing(double inset) {
    if (reducedMotion) return null;
    final laid = _laidTop;
    if (laid == null) return null;
    final over = _above?._standing(inset);
    final open = (_above?.animation?.value ?? 0).clamp(0.0, 1.0);
    if (over == null || open == 0) {
      return (laid: laid, top: laid, steps: 0);
    }
    // A short sheet over it only lifts it; a tall one pushes it up ahead.
    final top = math.min(laid - stackLift * open, over.top - stackPeek * open);
    return (
      laid: laid,
      top: math.max(top, math.min(laid, inset)),
      steps: math.min(open + over.steps, stackFloor),
    );
  }

  // Inert until a sheet opens over it.
  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final theme = Theme.of(context);
    final page = super.buildPage(context, animation, secondaryAnimation);
    return SheetLiftView(
      lift: lift,
      route: animation,
      child: !stacks
          ? page
          : _SheetStack(
              route: this,
              inset: MediaQuery.paddingOf(context).top,
              shape:
                  theme.bottomSheetTheme.shape ??
                  const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                  ),
              dim: theme.colorScheme.scrim,
              child: page,
            ),
    );
  }

  @override
  void dispose() {
    if (stacks) {
      animation
        ?..removeListener(_stackMoved)
        ..removeStatusListener(_stackStatus);
      _unlinkBelow();
      if (identical(_above?._below, this)) _above?._below = null;
    }
    if (recedes) {
      animation?.removeListener(_recede);
      SheetRecede.drive(this, null, 0);
    }
    lift.dispose();
    sheetOpen.dispose();
    super.dispose();
  }
}

/// Tells its sheet route how tall the sheet is, each time it lays out.
class _SheetHeight extends SingleChildRenderObjectWidget {
  const _SheetHeight({required this.onHeight, super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSheetHeight(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSheetHeight renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderSheetHeight extends RenderProxyBox {
  _RenderSheetHeight(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

/// The band Material's `showDragHandle` keeps above a sheet's content, with
/// the shared handle in it and the same close action for screen readers.
class _SheetHandleBand extends StatelessWidget {
  const _SheetHandleBand({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        container: true,
        button: true,
        onTap: () => Navigator.of(context).maybePop(),
        child: const AppSheetHandle(
          margin: EdgeInsets.symmetric(
            vertical: (kMinInteractiveDimension - 4) / 2,
          ),
        ),
      ),
      Flexible(child: child),
    ],
  );
}

/// Eases a sheet or dialog in view to its content's new height; one that
/// drags its own height, a moving keyboard and reduced motion snap.
class _SheetResize extends StatefulWidget {
  const _SheetResize({required this.child});

  final Widget child;

  @override
  State<_SheetResize> createState() => _SheetResizeState();
}

class _SheetResizeState extends State<_SheetResize>
    with SingleTickerProviderStateMixin {
  late final _resize = AnimationController(vsync: this);
  Animation<double>? _route;
  bool _risen = false;
  bool _held = false;
  bool _sizesItself = false;
  double? _inset;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context)?.animation;
    if (route == _route) return;
    _stopWatching();
    _route = route?..addStatusListener(_onStatus);
    _risen = route?.isCompleted ?? true;
    _held = route?.status == AnimationStatus.reverse;
    if (!_risen && !_held) route?.addListener(_onRise);
  }

  void _stopWatching() => _route
    ?..removeListener(_onRise)
    ..removeStatusListener(_onStatus);

  // While a drag or Back moves the route, keep the height under the finger.
  // A cancelled drag can resume the resize once the route is back in place.
  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.forward) _route!.removeListener(_onRise);
    final held =
        !status.isCompleted &&
        (_risen || _held || status == AnimationStatus.reverse);
    if (status.isCompleted != _risen || held != _held) {
      setState(() {
        _risen = status.isCompleted;
        _held = held;
      });
    }
  }

  // Content that comes while the sheet still rises eases it too. The first
  // frames only find the height it opens with.
  void _onRise() {
    if (_route!.value <= .1) return;
    _route!.removeListener(_onRise);
    setState(() => _risen = true);
  }

  bool _onSheetDrag(DraggableScrollableNotification _) {
    if (_sizesItself) return false;
    _sizesItself = true;
    // Within a frame's build or layout the rebuild waits for its end.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
    return false;
  }

  @override
  void dispose() {
    _stopWatching();
    _resize.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardMoved = _inset != null && inset != _inset;
    _inset = inset;
    if (keyboardMoved) {
      // Eases again once the keyboard has stopped.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    final motion = AppMotion.surface(context);
    _resize.duration = motion.duration;
    final canEase =
        !_sizesItself && !keyboardMoved && motion.duration > Duration.zero;
    return NotificationListener<DraggableScrollableNotification>(
      onNotification: _onSheetDrag,
      child: SheetResizeBox(
        animation: _resize,
        curve: motion.curve,
        eases: _risen && canEase,
        held: _held && canEase,
        child: widget.child,
      ),
    );
  }
}

/// A sheet's own height: its child's, eased from the last one on [animation]
/// while [eases].
class SheetResizeBox extends SingleChildRenderObjectWidget {
  const SheetResizeBox({
    super.key,
    required this.animation,
    required this.curve,
    required this.eases,
    this.held = false,
    this.pageKey,
    required super.child,
  });

  final AnimationController animation;
  final Curve curve;
  final bool eases;

  /// Keep the visible height while the route itself moves away.
  final bool held;

  /// A new page can arrive on the very next frame. Its height change is
  /// independent of the previous page's own layout animation.
  final Key? pageKey;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSheetResize(
    animation,
    curve: curve,
    eases: eases,
    held: held,
    pageKey: pageKey,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderSheetResize)
      ..curve = curve
      ..pageKey = pageKey
      ..held = held
      ..eases = eases;
  }
}

/// Takes its child's height on [animation], top aligned and clipped while it
/// grows, or at once when it must not ease, which AnimatedSize cannot do.
class _RenderSheetResize extends RenderProxyBox {
  _RenderSheetResize(
    this._animation, {
    required this.curve,
    required bool eases,
    required bool held,
    required Key? pageKey,
  }) : _eases = eases,
       _held = held,
       _pageKey = pageKey;

  final AnimationController _animation;
  Curve curve;
  bool _eases;
  bool _held;
  Key? _pageKey;
  double? _from;
  double? _to;

  set pageKey(Key? value) {
    if (value == _pageKey) return;
    _pageKey = value;
    _lastStep = 0;
    markNeedsLayout();
  }

  set held(bool value) {
    if (_held == value) return;
    _held = value;
    markNeedsLayout();
  }

  set eases(bool value) {
    if (value == _eases) return;
    _eases = value;
    if (!value && _from != _to) markNeedsLayout();
  }

  /// A child's own height animation moves in consecutive small steps.
  double _lastStep = 0;
  bool _laying = false;
  final _clip = LayerHandle<ClipRectLayer>();

  double get _height {
    final from = _from!, to = _to!;
    if (from == to) return to;
    return from + (to - from) * curve.transform(_animation.value);
  }

  void _tick() {
    if (!_laying) markNeedsLayout();
  }

  void _run() {
    _laying = true;
    _animation.forward(from: 0);
    _laying = false;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(_tick);
  }

  @override
  void detach() {
    _animation.removeListener(_tick);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    final target = child.size.height;
    final step = target - (_to ?? target);
    if (_held && hasSize) {
      _animation.stop();
      _from = _to = size.height;
    } else if (_to == null || !_eases) {
      _animation.stop();
      _from = _to = target;
    } else if (step * _lastStep > 0 && step.abs() <= kMinInteractiveDimension) {
      // Follow a moving child. A reversal or a whole new block of content
      // needs its own resize, even if it arrived on the very next frame.
      _from = _from! + step;
      _to = target;
      if (!_animation.isAnimating) {
        // The ticks notice when the content has stopped.
        _from = target;
        _run();
      }
    } else if (step != 0) {
      _from = _height;
      _to = target;
      _run();
    }
    _lastStep = _eases && !_held ? step : 0;
    size = constraints.constrain(Size(child.size.width, _height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (child.size.height <= size.height) {
      _clip.layer = null;
      super.paint(context, offset);
      return;
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      super.paint,
      oldLayer: _clip.layer,
    );
  }
}

/// Width of a [AppDialogSize.medium] sheet dialog, the default class.
const double appSheetDialogMaxWidth = 560;

/// Width classes of a sheet presented as a desktop dialog. Each is the
/// widest the dialog grows; a narrower window shrinks it.
enum AppDialogSize {
  /// A confirmation or a single field.
  compact(440),

  /// A list or a picker.
  medium(appSheetDialogMaxWidth),

  /// An editor or a reference page.
  wide(720);

  const AppDialogSize(this.width);

  final double width;
}

/// Presents sheet content as a centered modal dialog, as desktop windows do
/// with every sheet that is not an action menu. The dialog takes the width
/// of [dialogSize] and a height cap (85% of the window for scroll-controlled
/// sheets, 60% otherwise), so content built for a sheet, including a
/// [DraggableScrollableSheet], lays out unchanged: its header stays put and
/// its body scrolls.
///
/// Mornye draws the dialog on overlay glass unless [mornyeGlass] is false
/// for content that brings its own; Material uses `surfaceContainerHigh`.
/// [topInset] replaces the space of a drag handle the sheet would show.
Future<T?> showAppSheetDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool isDismissible = true,
  bool topInset = false,
  bool mornyeGlass = true,
  Color? backgroundColor,
  bool sizesItself = false,
  AppDialogSize dialogSize = AppDialogSize.medium,
}) {
  // Presented like [showAppDialog], so Mornye glass is frosted from the
  // first frame (no opacity layer over its backdrop) and Material shares
  // the expressive dialog motion.
  return showAppDialog<T>(
    context: context,
    barrierDismissible: isDismissible,
    builder: (dialogContext) => SafeArea(
      child: AppSheetDialog(
        isScrollControlled: isScrollControlled,
        topInset: topInset,
        mornyeGlass: mornyeGlass,
        backgroundColor: backgroundColor,
        dialogSize: dialogSize,
        child: sizesItself
            ? Builder(builder: builder)
            : _SheetResize(child: Builder(builder: builder)),
      ),
    ),
  );
}

/// The dialog surface of [showAppSheetDialog].
class AppSheetDialog extends StatelessWidget {
  const AppSheetDialog({
    super.key,
    required this.child,
    this.isScrollControlled = false,
    this.topInset = false,
    this.mornyeGlass = true,
    this.backgroundColor,
    this.dialogSize = AppDialogSize.medium,
  });

  final Widget child;
  final bool isScrollControlled;
  final bool topInset;
  final bool mornyeGlass;
  final Color? backgroundColor;
  final AppDialogSize dialogSize;

  /// Mornye's sheet token is the 32pt iOS sheet corner; its dialogs keep
  /// the corner they have always had.
  static const double _mornyeRadius = 28;
  static const double _margin = 24;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final radius = mornye ? _mornyeRadius : context.tokens.radiusSheet;
    final window = MediaQuery.sizeOf(context);
    final width = (window.width - _margin * 2).clamp(0.0, dialogSize.width);
    final maxHeight =
        (window.height - _margin * 2) * (isScrollControlled ? 0.85 : 0.6);
    final dialogColor =
        backgroundColor ?? Theme.of(context).colorScheme.surfaceContainerHigh;
    Widget content = MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      child: Padding(
        padding: EdgeInsets.only(top: topInset ? context.tokens.gapLg : 0),
        child: child,
      ),
    );
    if (mornye && mornyeGlass) {
      content = isDesktopPlatform
          ? MornyeGlassPanel.desktopPanel(radius: radius, child: content)
          : MornyeGlassPanel.overlay(radius: radius, child: content);
    } else if (!mornye) {
      // Desktop scrollbars normally fade out when idle. In a dialog the
      // body's bar stays visible, so a cut-off list reads as scrollable.
      content = ScrollbarTheme(
        data: ScrollbarTheme.of(
          context,
        ).copyWith(thumbVisibility: const WidgetStatePropertyAll(true)),
        child: DialogControlSurface(color: dialogColor, child: content),
      );
    }
    return Dialog(
      key: const ValueKey('app-sheet-dialog'),
      insetPadding: const EdgeInsets.all(_margin),
      backgroundColor: mornye ? Colors.transparent : dialogColor,
      surfaceTintColor: Colors.transparent,
      elevation: mornye ? 0 : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: width,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: content,
        ),
      ),
    );
  }
}

/// The options of a sheet as one group: Material joins them as connected
/// rows, Mornye lists them on the sheet's glass.
class AppSheetOptions extends StatelessWidget {
  const AppSheetOptions({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye) {
      return SettingsGroup(connected: true, children: children);
    }
    // A computer's panel parts its rows with hairlines.
    final rule = isDesktopPlatform
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SizedBox(
              height: 1,
              child: ColoredBox(
                color: desktopPlainRule(Theme.of(context).colorScheme),
              ),
            ),
          )
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, child) in children.indexed) ...[
          if (rule != null && index > 0) rule,
          child,
        ],
      ],
    );
  }
}

/// Flat rows sit directly on a sheet's glass; Material keeps its ListTile,
/// a row of the connected group when it sits in [AppSheetOptions].
class AppSheetOption extends StatelessWidget {
  const AppSheetOption({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.contentPadding,
    this.enabled = true,
    this.selected,
  }) : _isChoice = false;

  /// A choice with the sheet's adaptive checkmark and selection semantics.
  const AppSheetOption.choice({
    super.key,
    required this.title,
    required bool this.selected,
    required VoidCallback this.onTap,
    this.subtitle,
    this.leading,
  }) : trailing = null,
       contentPadding = null,
       enabled = true,
       _isChoice = true;

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? contentPadding;
  final bool enabled;
  final bool _isChoice;

  /// Announces a checkmark choice's state to screen readers; null for
  /// options that are actions rather than choices.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Material keeps the check's place, so it eases in and out with a pick.
    final trailing = _isChoice
        ? materialRefreshedLayout(context)
              ? SettingsChoiceMark(selected: selected == true)
              : selected == true
              ? AppIcon(Icons.check, color: scheme.primary)
              : null
        : this.trailing;
    if (!context.isMornye) {
      // On a phone the option's box, or the option alone, gives under a
      // press, as a settings row does.
      final live = enabled && onTap != null;
      final boxPress = settingsRowPress(context);
      final tile = ListTile(
        title: this.title,
        subtitle: subtitle,
        leading: leading == null ? null : symbolIconWidget(leading!),
        trailing: trailing == null ? null : symbolIconWidget(trailing),
        onTap: onTap,
        // In a group the row starts where a settings row does.
        contentPadding:
            contentPadding ??
            (settingsRowsConnected(context)
                ? EdgeInsets.symmetric(horizontal: context.tokens.rowPaddingH)
                : null),
        enabled: enabled,
        // The checkmark already shows the choice; selection only feeds
        // screen readers, so the row keeps its ordinary text color.
        selected: selected ?? false,
        selectedColor: scheme.onSurface,
      );
      if (boxPress != null) {
        return PressTracker(
          enabled: live,
          onHighlightChanged: boxPress,
          child: tile,
        );
      }
      return PhonePressGive(enabled: live, child: tile);
    }
    // Annotated on the title so it merges into the option's button node.
    final title = selected == null
        ? this.title
        : Semantics(
            selected: selected,
            inMutuallyExclusiveGroup: true,
            child: this.title,
          );
    Widget adaptedIcon(Widget widget, double size, {Color? fallback}) {
      final plain = fallback ?? scheme.primary;
      final (icon, color) = switch (widget) {
        Icon(:final icon?, :final color) => (icon, color),
        AppIcon(:final icon?, :final color) => (icon, color),
        _ => (null, null),
      };
      if (icon != null) {
        return Icon(
          mornyeIconFor(icon),
          size: size,
          color: enabled ? color ?? plain : theme.disabledColor,
        );
      }
      // A drawn glyph takes the row's size and color as an icon does.
      if (widget case OutputWavesGlyph(:final color)) {
        return OutputWavesGlyph(
          size: size,
          color: enabled ? color ?? plain : theme.disabledColor,
        );
      }
      return widget;
    }

    if (isDesktopPlatform) {
      // A computer's panel row: 16 pt gray glyph, 13 pt title, 11 pt note.
      return CupertinoButton(
        onPressed: enabled ? onTap : null,
        minimumSize: Size.zero,
        padding:
            contentPadding ??
            const EdgeInsets.symmetric(horizontal: 24, vertical: 7),
        child: Row(
          children: [
            if (leading != null)
              SizedBox(
                width: 30,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: adaptedIcon(
                    leading!,
                    16,
                    fallback: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle(
                    style: theme.textTheme.bodyMedium!.copyWith(
                      fontSize: 13,
                      height: 16 / 13,
                      color: enabled ? scheme.onSurface : theme.disabledColor,
                    ),
                    child: title,
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 1),
                    DefaultTextStyle(
                      style: theme.textTheme.bodySmall!.copyWith(
                        fontSize: 11,
                        height: 14 / 11,
                        color: enabled
                            ? scheme.onSurfaceVariant
                            : theme.disabledColor,
                      ),
                      child: subtitle!,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              adaptedIcon(trailing, 14, fallback: scheme.onSurfaceVariant),
            ],
          ],
        ),
      );
    }

    return CupertinoButton(
      onPressed: enabled ? onTap : null,
      padding:
          contentPadding ??
          const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      child: Row(
        children: [
          if (leading != null) ...[
            adaptedIcon(leading!, 24),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DefaultTextStyle(
                  style: theme.textTheme.bodyLarge!.copyWith(
                    color: enabled ? scheme.onSurface : theme.disabledColor,
                    fontWeight: FontWeight.w500,
                  ),
                  child: title,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  DefaultTextStyle(
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: enabled
                          ? scheme.onSurfaceVariant
                          : theme.disabledColor,
                    ),
                    child: subtitle!,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            adaptedIcon(trailing, 20),
          ],
        ],
      ),
    );
  }
}

/// Tells its sheet route where the sheet lies, each time it lays out.
class _SheetBox extends SingleChildRenderObjectWidget {
  const _SheetBox({required this.route, super.child});

  final _AppSheetRoute<dynamic> route;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSheetBox(route);
}

class _RenderSheetBox extends RenderProxyBox {
  _RenderSheetBox(this.route);

  final _AppSheetRoute<dynamic> route;

  @override
  void performLayout() {
    super.performLayout();
    route
      .._box = this
      .._restack();
  }
}

/// A sheet's page, standing back as a card in a stack while a sheet is
/// open over it: smaller about its top, lifted, a step darker. Only painted.
class _SheetStack extends SingleChildRenderObjectWidget {
  const _SheetStack({
    required this.route,
    required this.inset,
    required this.shape,
    required this.dim,
    super.child,
  });

  final _AppSheetRoute<dynamic> route;

  /// The status bar's height, which a lifted sheet stays below.
  final double inset;
  final ShapeBorder shape;
  final Color dim;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSheetStack(route, inset: inset, shape: shape, dim: dim);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSheetStack renderObject,
  ) {
    renderObject
      ..inset = inset
      ..shape = shape
      ..dim = dim;
  }
}

class _RenderSheetStack extends RenderProxyBox {
  _RenderSheetStack(
    this.route, {
    required double inset,
    required ShapeBorder shape,
    required Color dim,
  }) : _inset = inset,
       _shape = shape,
       _dim = dim;

  final _AppSheetRoute<dynamic> route;

  double _inset;
  set inset(double value) {
    if (_inset == value) return;
    _inset = value;
    markNeedsPaint();
  }

  ShapeBorder _shape;
  set shape(ShapeBorder value) {
    if (_shape == value) return;
    _shape = value;
    markNeedsPaint();
  }

  Color _dim;
  set dim(Color value) {
    if (_dim == value) return;
    _dim = value;
    markNeedsPaint();
  }

  /// Where the sheet was last drawn, for hits and positions; null as laid out.
  Matrix4? _transform;
  final _layer = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    route._stack = this;
  }

  @override
  void detach() {
    if (identical(route._stack, this)) route._stack = null;
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // A solitary sheet never has to walk the render tree for its transform.
    final standing = route._above == null ? null : route._standing(_inset);
    final box = route._box;
    if (child == null ||
        box == null ||
        standing == null ||
        (standing.steps == 0 && standing.top == standing.laid)) {
      _transform = null;
      _layer.layer = null;
      super.paint(context, offset);
      return;
    }
    final scale = 1 - _AppSheetRoute.stackShrink * standing.steps;
    final centre = size.width / 2;
    final transform = _transform = Matrix4.identity()
      ..translateByDouble(centre, standing.top, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-centre, -standing.laid, 0, 1);
    final alpha = _AppSheetRoute.stackDim * standing.steps;
    final sheet = Rect.fromLTWH(
      0,
      standing.laid,
      size.width,
      box.size.height,
    ).shift(offset);
    _layer.layer = context.pushTransform(needsCompositing, offset, transform, (
      context,
      offset,
    ) {
      context.paintChild(child!, offset);
      if (alpha <= 0) return;
      context.canvas.drawPath(
        _shape.getOuterPath(sheet),
        Paint()..color = _dim.withValues(alpha: _dim.a * alpha),
      );
    }, oldLayer: _layer.layer);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final moved = _transform;
    if (moved != null) transform.multiply(moved);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: _transform,
        position: position,
        hitTest: (result, position) =>
            super.hitTestChildren(result, position: position),
      );
}
