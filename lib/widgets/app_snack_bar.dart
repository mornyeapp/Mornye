import 'dart:math' as math;
import 'dart:ui' as ui show lerpDouble;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart'
    show FloatingChrome, FloatingChromeFrame;
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/motion/eased_place.dart';
import 'package:mornye/widgets/row_player.dart' show RowPlayer;
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Applies the same transient-message policy to existing snackbar call sites.
/// A new message replaces the old one instead of building a stale FIFO queue:
/// the visible message plays its short exit and the new one follows it. A
/// message that arrives while another already waits cuts the exit and drops
/// the waiting one, so at most one message is ever queued. Reduced motion
/// cuts the visible message at once. In the Material style nothing waits: the
/// new message rolls into the board that is already there.
class AppScaffoldMessenger extends ScaffoldMessenger {
  const AppScaffoldMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _AppScaffoldMessengerState();
}

class _AppScaffoldMessengerState extends ScaffoldMessengerState {
  AnimationStyle _animationStyle({
    required bool reduced,
    required bool material,
  }) {
    if (reduced) {
      return const AnimationStyle(
        duration: Duration.zero,
        reverseDuration: Duration.zero,
      );
    }
    return AnimationStyle(
      duration: material
          ? _boardEntrance(context).duration
          : MotionPace.duration(const Duration(milliseconds: 250)),
      reverseDuration: MotionPace.duration(const Duration(milliseconds: 150)),
    );
  }

  /// The message on screen (entering, shown or leaving) and the one queued
  /// behind its exit. Both follow the controllers' `closed` futures, which
  /// complete a microtask late; a stale value only shortens an exit.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _current;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _waiting;

  /// The message as each page draws it, the newest page last. That one hands
  /// its board to the next message.
  final _boards = <_PlacedSnackBarState>[];

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final material = materialRefreshedLayout(context);
    final left = material && !reduced ? _boards.lastOrNull?.handOver() : null;
    final queue = !reduced && !material && _waiting == null && _current != null;
    if (queue) {
      hideCurrentSnackBar(reason: SnackBarClosedReason.remove);
    } else {
      // Cut the visible message, then the one waiting behind it.
      if (_waiting != null) removeCurrentSnackBar();
      removeCurrentSnackBar();
    }
    final controller = super.showSnackBar(
      _TransientSnackBar(snackBar, left),
      snackBarAnimationStyle:
          snackBarAnimationStyle ??
          _animationStyle(reduced: reduced, material: material),
    );
    if (queue) {
      _waiting = controller;
    } else {
      _current = controller;
      _waiting = null;
    }
    controller.closed.then((_) {
      if (identical(_current, controller)) {
        _current = _waiting;
        _waiting = null;
      } else if (identical(_waiting, controller)) {
        _waiting = null;
      }
    });
    return controller;
  }

  /// Closes [controller] wherever it is. Flutter's own `close` asserts that
  /// the message is the first in the queue and then hides the first one, so
  /// on a message still waiting behind another's exit it would hide the
  /// leaving one again and let the stale message show for its full time.
  void closeSnackBar(
    ScaffoldFeatureController<SnackBar, SnackBarClosedReason> controller,
  ) {
    if (identical(_waiting, controller)) {
      // The leaving message is cut, then the waiting one is cancelled
      // before it appears; both `closed` futures complete.
      removeCurrentSnackBar();
      removeCurrentSnackBar(reason: SnackBarClosedReason.hide);
    } else if (identical(_current, controller)) {
      hideCurrentSnackBar();
    }
    // Otherwise it has already closed.
  }

  /// Flutter drops queued messages without completing their `closed`
  /// futures, which would leave a caller waiting on the message queued
  /// behind an exit (such as a playback notice) waiting forever. Cut both
  /// instead, so each completes with `remove`.
  @override
  void clearSnackBars() {
    if (_waiting == null) {
      super.clearSnackBars();
      return;
    }
    removeCurrentSnackBar();
    removeCurrentSnackBar();
  }
}

/// Closes a message shown through [ScaffoldMessenger.of] at [context], also
/// while it still waits behind another message's exit. Use it instead of
/// [ScaffoldFeatureController.close] for a message that may not be on screen
/// yet. A plain [ScaffoldMessenger] keeps Flutter's `close`.
void closeAppSnackBar(
  BuildContext context,
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> controller,
) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger is _AppScaffoldMessengerState) {
    messenger.closeSnackBar(controller);
  } else {
    controller.close();
  }
}

/// What a newer message takes over from the one on screen: its words, the
/// height of its board and how much of it showed.
typedef _LeftBoard = ({SnackBar message, double height, double opacity});

class _TransientSnackBar extends SnackBar {
  _TransientSnackBar(this.original, this.left)
    : super(
        content: original.content,
        duration: original.duration > const Duration(seconds: 3)
            ? const Duration(seconds: 3)
            : original.duration,
        persist: false,
      );

  final SnackBar original;
  final _LeftBoard? left;

  @override
  SnackBar withAnimation(Animation<double> newAnimation, {Key? fallbackKey}) {
    // Delegate first so custom glass animations remain intact.
    final animated = original.withAnimation(
      newAnimation,
      fallbackKey: fallbackKey,
    );
    final shown = SnackBar(
      key: animated.key,
      content: animated.content,
      backgroundColor: animated.backgroundColor,
      elevation: animated.elevation,
      margin: animated.margin,
      padding: animated.padding,
      width: animated.width,
      shape: animated.shape,
      hitTestBehavior: animated.hitTestBehavior,
      behavior: animated.behavior,
      action: animated.action,
      actionOverflowThreshold: animated.actionOverflowThreshold,
      showCloseIcon: animated.showCloseIcon ?? true,
      closeIconColor: animated.closeIconColor,
      duration: duration,
      persist: false,
      animation: animated.animation,
      onVisible: animated.onVisible,
      dismissDirection: animated.dismissDirection,
      clipBehavior: animated.clipBehavior,
    );
    return _PlacedSnackBar(shown, left);
  }
}

/// The room a computer's floating player takes at the bottom of the window;
/// messages float above it.
final messageLift = ValueNotifier<double>(0);

/// How far that player's pane keeps from the window's edges; messages stand
/// over the pane, not over the rail or the lyrics beside it.
final messagePane = ValueNotifier<({double start, double end})>((
  start: 0,
  end: 0,
));

/// How a Material message rises, and how its words change.
AppMotionSpec _boardEntrance(BuildContext context) => AppMotion.spatialFast(
  context,
  const AppMotionSpec(Duration.zero, Curves.linear),
);

/// In the Material style a message is one board: its words with the button
/// beside them. It eases to its new place when the player's room comes or
/// goes at once, rising the mini player's 16 dp with it.
class _PlacedSnackBar extends SnackBar {
  _PlacedSnackBar(this.shown, this.left)
    : super(
        key: ObjectKey(shown),
        content: shown.content,
        duration: shown.duration,
        persist: shown.persist,
        behavior: shown.behavior,
        width: shown.width,
      );

  final SnackBar shown;
  final _LeftBoard? left;

  @override
  State<SnackBar> createState() => _PlacedSnackBarState();
}

class _PlacedSnackBarState extends State<_PlacedSnackBar> {
  late final _AppScaffoldMessengerState? _messenger;

  /// Whether a sheet or dialog shows the message in its own messenger, which
  /// covers the player.
  late final bool _inSheet =
      _messenger?.context
          .findAncestorStateOfType<_AppScaffoldMessengerState>() !=
      null;

  final _words = GlobalKey();
  double _opacity = 0;

  @override
  void initState() {
    super.initState();
    _messenger = context.findAncestorStateOfType<_AppScaffoldMessengerState>();
    _messenger?._boards.add(this);
  }

  @override
  void dispose() {
    _messenger?._boards.remove(this);
    super.dispose();
  }

  /// This board for the next message, when any of it shows.
  _LeftBoard? handOver() {
    final box = _words.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || _opacity <= 0) return null;
    return (message: widget.shown, height: box.size.height, opacity: _opacity);
  }

  @override
  Widget build(BuildContext context) => materialRefreshedLayout(context)
      ? EasedPlace(
          riseFrom: 16,
          drop: _cardRoom,
          dropChanges: RowPlayer.instance.clearance,
          child: _abovePlayer(
            context,
            _moving(context, _overPane(context, _asBoard(context))),
          ),
        )
      // A computer's glass message keeps its look and stands over the player.
      : isDesktopPlatform && !_inSheet
      ? _abovePlayer(context, _overPane(context, widget.shown))
      : widget.shown;

  /// While a song row holds the player, the message stands in the place its
  /// floating card left.
  double _cardRoom() {
    final player = RowPlayer.instance;
    return !_inSheet && player.docksIn(_scaffold) ? player.clearedHeight : 0;
  }

  late final _scaffold = context.findAncestorStateOfType<ScaffoldState>();

  /// Rises into place and fades away. A board taken over from another
  /// message is there already.
  Widget _moving(BuildContext context, Widget board) {
    final animation = widget.shown.animation!;
    final curve = _boardEntrance(context).curve;
    return AnimatedBuilder(
      animation: animation,
      child: board,
      builder: (context, board) {
        final value = animation.value;
        var down = 0.0;
        var scale = 1.0;
        if (_leaving(animation)) {
          _opacity = value;
          down = 10 * (1 - value);
        } else if (widget.left case final left?) {
          _opacity = ui.lerpDouble(left.opacity, 1, value)!;
        } else {
          final risen = curve.transform(value);
          _opacity = math.min(1, value * 2.5);
          down = 24 * (1 - risen);
          scale = .94 + .06 * risen;
        }
        return Opacity(
          opacity: _opacity,
          child: Transform.translate(
            offset: Offset(0, down),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.bottomCenter,
              child: board,
            ),
          ),
        );
      },
    );
  }

  static bool _leaving(Animation<double> animation) =>
      animation.status == AnimationStatus.reverse ||
      animation.status == AnimationStatus.dismissed;

  SnackBar _asBoard(BuildContext context) {
    final shown = widget.shown;
    // A finger pulls the board down or taps it; a pointer and a screen
    // reader get a button.
    final showClose =
        shown.showCloseIcon != false &&
        (isDesktopPlatform || MediaQuery.accessibleNavigationOf(context));
    final row = AppMessageRow(message: shown, showClose: showClose);
    final behavior = shown.behavior ?? SnackBarTheme.of(context).behavior;
    const side = FloatingChrome.sideMargin;
    return SnackBar(
      key: shown.key,
      content: _BoardContent(
        message: shown,
        measured: _words,
        child: switch (widget.left) {
          null => row,
          final left => _RolledWords(
            animation: shown.animation!,
            curve: _boardEntrance(context).curve,
            height: left.height,
            old: AppMessageRow(message: left.message, showClose: showClose),
            child: row,
          ),
        },
      ),
      padding: EdgeInsets.zero,
      margin: shown.width != null || behavior != SnackBarBehavior.floating
          ? null
          : EdgeInsets.fromLTRB(
              side,
              5,
              side,
              shown.margin?.resolve(TextDirection.ltr).bottom ?? 10,
            ),
      width: shown.width,
      backgroundColor: shown.backgroundColor,
      elevation: shown.elevation,
      shape: shown.shape,
      behavior: shown.behavior,
      hitTestBehavior: shown.hitTestBehavior,
      dismissDirection: shown.dismissDirection,
      clipBehavior: shown.clipBehavior,
      duration: shown.duration,
      persist: false,
      showCloseIcon: false,
      // The board moves as one, above.
      animation: const AlwaysStoppedAnimation(1),
    );
  }

  Widget _abovePlayer(BuildContext context, Widget message) {
    if (!isDesktopPlatform || _inSheet) return message;
    final motion = AppMotion.surface(context);
    return ValueListenableBuilder<double>(
      valueListenable: messageLift,
      builder: (context, lift, message) => AnimatedPadding(
        duration: motion.duration,
        curve: motion.curve,
        padding: EdgeInsets.only(bottom: lift),
        child: message,
      ),
      child: message,
    );
  }

  /// A message on a tablet or computer takes the floating chrome's width,
  /// centred over the pane as the player is. A computer's page outside the
  /// shell centres it in the window.
  Widget _overPane(BuildContext context, SnackBar shown) {
    final frame = FloatingChromeFrame.maybeOf(context);
    final widest =
        frame?.maxWidth ??
        (isDesktopPlatform && !_inSheet
            ? FloatingChrome.computerWidth + 2 * FloatingChrome.sideMargin
            : null);
    if (widest == null) return shown;
    final before = frame?.start ?? 0;
    final after = frame?.end ?? 0;
    final direction = Directionality.of(context);
    final rtl = direction == TextDirection.rtl;
    final pane = math.max(
      0.0,
      MediaQuery.sizeOf(context).width - before - after,
    );
    final side =
        (pane - math.min(pane, widest)) / 2 + FloatingChrome.sideMargin;
    // The message keeps its own margin; the rest is padding around it.
    final own = (shown.margin ?? const EdgeInsets.fromLTRB(15, 5, 15, 10))
        .resolve(direction);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: math.max(0, before + side - (rtl ? own.right : own.left)),
        end: math.max(0, after + side - (rtl ? own.left : own.right)),
      ),
      child: shown,
    );
  }
}

/// The inside of a board. A page change matches the messages of two pages by
/// their content's text, so [measured] stays out of it and the words are in.
class _BoardContent extends StatelessWidget {
  const _BoardContent({
    required this.message,
    required this.measured,
    required this.child,
  });

  final SnackBar message;
  final GlobalKey measured;
  final Widget child;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<Widget>('message', message.content));
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: measured, child: child);
}

/// A Material message's words with its button beside them. A button too long
/// for the row goes under the words.
class AppMessageRow extends StatelessWidget {
  const AppMessageRow({
    super.key,
    required this.message,
    this.showClose = false,
  });

  final SnackBar message;
  final bool showClose;

  static const double _buttonPadding = 17;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = theme.textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w700,
    );
    void close() => ScaffoldMessenger.of(
      context,
    ).hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss);

    final action = switch (message.action) {
      null => null,
      final action => SnackBarTheme(
        data: SnackBarTheme.of(context).copyWith(
          actionTextColor: scheme.onSurface,
          actionBackgroundColor: scheme.surface,
          // It keeps its look while the message it closed leaves.
          disabledActionTextColor: scheme.onSurface,
          disabledActionBackgroundColor: scheme.surface,
        ),
        child: TextButtonTheme(
          data: TextButtonThemeData(
            style: ButtonStyle(
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: _buttonPadding),
              ),
              minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
              tapTargetSize: MaterialTapTargetSize.padded,
              visualDensity: VisualDensity.standard,
              shape: const WidgetStatePropertyAll(StadiumBorder()),
              textStyle: WidgetStatePropertyAll(label),
            ),
          ),
          child: action,
        ),
      ),
    };
    final closeButton = showClose
        ? AppIconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            color: message.closeIconColor ?? scheme.onInverseSurface,
            onPressed: close,
            icon: const AppIcon.adaptive(Icons.close, size: 20),
          )
        : null;

    final row = LayoutBuilder(
      builder: (context, constraints) {
        final below =
            action != null &&
            _widthOf(context, message.action!.label, label) >
                constraints.maxWidth * .45;
        final words = Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: message.content,
        );
        final trailing = [if (!below) ?action, ?closeButton];
        return Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            20,
            4,
            trailing.isEmpty && !below ? 20 : 8,
            4,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(child: words),
                    ...trailing,
                  ],
                ),
              ),
              if (below)
                Align(alignment: AlignmentDirectional.centerEnd, child: action),
            ],
          ),
        );
      },
    );
    if (showClose) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: close,
      child: row,
    );
  }

  static double _widthOf(BuildContext context, String label, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width + _buttonPadding * 2;
    painter.dispose();
    return width;
  }
}

/// The words of a new message coming up as the [old] ones leave, on a board
/// that grows from the old [height].
class _RolledWords extends StatelessWidget {
  const _RolledWords({
    required this.animation,
    required this.curve,
    required this.height,
    required this.old,
    required this.child,
  });

  final Animation<double> animation;
  final Curve curve;
  final double height;
  final Widget old;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final value = _PlacedSnackBarState._leaving(animation)
          ? 1.0
          : animation.value;
      final moved = curve.transform(value);
      return _HeightFrom(
        height: height,
        progress: moved,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Opacity(
              opacity: ((value - .2) / .5).clamp(0, 1),
              child: Transform.translate(
                offset: Offset(0, 18 * (1 - moved)),
                child: child,
              ),
            ),
            if (value < .4)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: Opacity(
                      opacity: 1 - value / .4,
                      child: Transform.translate(
                        offset: Offset(0, -14 * moved),
                        child: old,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Lays its child out in full and takes a height on the way from [height] to
/// the child's own.
class _HeightFrom extends SingleChildRenderObjectWidget {
  const _HeightFrom({
    required this.height,
    required this.progress,
    required Widget super.child,
  });

  final double height;
  final double progress;

  @override
  _RenderHeightFrom createRenderObject(BuildContext context) =>
      _RenderHeightFrom(height, progress);

  @override
  void updateRenderObject(BuildContext context, _RenderHeightFrom renderBox) =>
      renderBox
        ..height = height
        ..progress = progress;
}

class _RenderHeightFrom extends RenderProxyBox {
  _RenderHeightFrom(this._height, this._progress);

  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  double _progress;
  set progress(double value) {
    if (value == _progress) return;
    _progress = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child!..layout(constraints, parentUsesSize: true);
    size = constraints.constrain(
      Size(
        child.size.width,
        ui.lerpDouble(_height, child.size.height, _progress)!,
      ),
    );
  }
}

/// Reports a failure to open a local file using the active theme's snackbar.
void showCannotOpenFileSnackBar(BuildContext context, Object error) {
  showAppSnackBar(
    context,
    content: Text(
      context.l10n.snackbarCannotOpenFile(context.friendlyError(error)),
    ),
  );
}

/// Transient messages use the same glass as confirmation dialogs in Mornye.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showAppSnackBar(
  BuildContext context, {
  required Widget content,
  Duration duration = const Duration(seconds: 3),
  SnackBarBehavior? behavior,
  SnackBarAction? action,
}) {
  final messenger = ScaffoldMessenger.of(context);
  // A selection bar covers the place messages float in.
  final lift = behavior == SnackBarBehavior.fixed
      ? 0.0
      : SelectionOverlayHost.messageLiftOf(context);
  if (!context.isMornye) {
    return messenger.showSnackBar(
      SnackBar(
        content: content,
        duration: duration,
        behavior: behavior,
        margin: lift > 0 ? EdgeInsets.fromLTRB(15, 5, 15, 10 + lift) : null,
        action: action,
        persist: false,
        showCloseIcon: true,
      ),
    );
  }
  final theme = Theme.of(context);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final snackBar = _MornyeSnackBar(
    duration: duration,
    reduceMotion: reduceMotion,
    margin: EdgeInsets.fromLTRB(20, 8, 20, 12 + lift),
    content: Theme(
      data: theme,
      child: MornyeGlassPanel.overlay(
        radius: 24,
        // Messages have no modal scrim; let more of the page show through.
        tintOpacity: 0.48,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: DefaultTextStyle(
            style: theme.textTheme.bodyMedium!.copyWith(
              color: theme.colorScheme.onSurface,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final actionBelow =
                    action != null &&
                    (constraints.maxWidth < 280 ||
                        MediaQuery.textScalerOf(context).scale(14) > 18);
                final message = Row(
                  children: [
                    Expanded(child: content),
                    if (!actionBelow) ?action,
                    AppIconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      color: theme.colorScheme.onSurface,
                      onPressed: messenger.hideCurrentSnackBar,
                      icon: const AppIcon.adaptive(Icons.close, size: 20),
                    ),
                  ],
                );
                return actionBelow
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          message,
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: action,
                          ),
                        ],
                      )
                    : message;
              },
            ),
          ),
        ),
      ),
    ),
  );
  return messenger.showSnackBar(snackBar);
}

class _MornyeSnackBar extends SnackBar {
  const _MornyeSnackBar({
    required super.content,
    required super.duration,
    required this.reduceMotion,
    required EdgeInsets super.margin,
  }) : super(
         behavior: SnackBarBehavior.floating,
         backgroundColor: Colors.transparent,
         elevation: 0,
         clipBehavior: Clip.none,
         persist: false,
         showCloseIcon: false,
         padding: EdgeInsets.zero,
         shape: const RoundedRectangleBorder(
           borderRadius: BorderRadius.all(Radius.circular(24)),
         ),
       );

  final bool reduceMotion;

  @override
  SnackBar withAnimation(Animation<double> newAnimation, {Key? fallbackKey}) {
    // Keep the messenger's controller/timer for queuing and dismissal, but
    // replace Material's opacity layer with movement so blur samples the page.
    return SnackBar(
      key: key ?? fallbackKey,
      duration: duration,
      persist: false,
      showCloseIcon: false,
      behavior: behavior,
      backgroundColor: backgroundColor,
      elevation: elevation,
      clipBehavior: clipBehavior,
      padding: padding,
      margin: margin,
      shape: shape,
      animation: const AlwaysStoppedAnimation(1),
      content: AnimatedBuilder(
        animation: newAnimation,
        child: content,
        builder: (context, child) => Transform.translate(
          offset: Offset(
            0,
            reduceMotion
                ? 0
                : 8 *
                      (1 -
                          MornyeMotion.fast.curve.transform(
                            newAnimation.value,
                          )),
          ),
          child: child,
        ),
      ),
    );
  }
}
