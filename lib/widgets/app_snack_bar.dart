import 'dart:math' as math;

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
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Applies the same transient-message policy to existing snackbar call sites.
/// A new message replaces the old one instead of building a stale FIFO queue:
/// the visible message plays its short exit and the new one follows it. A
/// message that arrives while another already waits cuts the exit and drops
/// the waiting one, so at most one message is ever queued. Reduced motion
/// cuts the visible message at once.
class AppScaffoldMessenger extends ScaffoldMessenger {
  const AppScaffoldMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _AppScaffoldMessengerState();
}

class _AppScaffoldMessengerState extends ScaffoldMessengerState {
  AnimationStyle _animationStyle({required bool reduced}) {
    if (reduced) {
      return const AnimationStyle(
        duration: Duration.zero,
        reverseDuration: Duration.zero,
      );
    }
    return AnimationStyle(
      duration: MotionPace.duration(const Duration(milliseconds: 250)),
      reverseDuration: MotionPace.duration(const Duration(milliseconds: 150)),
    );
  }

  /// The message on screen (entering, shown or leaving) and the one queued
  /// behind its exit. Both follow the controllers' `closed` futures, which
  /// complete a microtask late; a stale value only shortens an exit.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _current;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _waiting;

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final queue = !reduced && _waiting == null && _current != null;
    if (queue) {
      hideCurrentSnackBar(reason: SnackBarClosedReason.remove);
    } else {
      // Cut the visible message, then the one waiting behind it.
      if (_waiting != null) removeCurrentSnackBar();
      removeCurrentSnackBar();
    }
    final controller = super.showSnackBar(
      _TransientSnackBar(snackBar),
      snackBarAnimationStyle:
          snackBarAnimationStyle ?? _animationStyle(reduced: reduced),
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

class _TransientSnackBar extends SnackBar {
  _TransientSnackBar(this.original)
    : super(
        content: original.content,
        duration: original.duration > const Duration(seconds: 3)
            ? const Duration(seconds: 3)
            : original.duration,
        persist: false,
      );

  final SnackBar original;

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
    return _PlacedSnackBar(shown);
  }
}

/// The room a computer's floating Material player takes at the bottom of the
/// window; messages float above it.
final messageLift = ValueNotifier<double>(0);

/// In the Material style a message eases to its new place when the player's
/// room comes or goes at once, rising the mini player's 16 dp with it.
class _PlacedSnackBar extends SnackBar {
  _PlacedSnackBar(this.shown)
    : super(
        key: ObjectKey(shown),
        content: shown.content,
        duration: shown.duration,
        persist: shown.persist,
        behavior: shown.behavior,
        width: shown.width,
      );

  final SnackBar shown;

  @override
  State<SnackBar> createState() => _PlacedSnackBarState();
}

class _PlacedSnackBarState extends State<_PlacedSnackBar> {
  /// Whether a sheet or dialog shows the message in its own messenger, which
  /// covers the player.
  late final bool _inSheet =
      context
          .findAncestorStateOfType<_AppScaffoldMessengerState>()
          ?.context
          .findAncestorStateOfType<_AppScaffoldMessengerState>() !=
      null;

  @override
  Widget build(BuildContext context) => materialRefreshedLayout(context)
      ? EasedPlace(
          riseFrom: 16,
          child: _abovePlayer(context, _overPane(context, widget.shown)),
        )
      : widget.shown;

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

  /// A tablet's message takes the floating chrome's width, centred over the
  /// pane beside the rail, as the mini player and bar are.
  Widget _overPane(BuildContext context, SnackBar shown) {
    final frame = FloatingChromeFrame.maybeOf(context);
    final widest = frame?.maxWidth;
    if (frame == null || widest == null) return shown;
    final direction = Directionality.of(context);
    final rtl = direction == TextDirection.rtl;
    final pane = MediaQuery.sizeOf(context).width - frame.start;
    final side =
        (pane - math.min(pane, widest)) / 2 + FloatingChrome.sideMargin;
    // The message keeps its own margin; the rest is padding around it.
    final own = (shown.margin ?? const EdgeInsets.fromLTRB(15, 5, 15, 10))
        .resolve(direction);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: math.max(0, frame.start + side - (rtl ? own.right : own.left)),
        end: math.max(0, side - (rtl ? own.left : own.right)),
      ),
      child: shown,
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
