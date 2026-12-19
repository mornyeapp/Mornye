import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_alert_panel.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/player_underlay.dart';

/// Dialog presentation follows the selected design, including on Android.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return navigator.push<T>(
    appDialogRoute<T>(
      context: context,
      navigator: navigator,
      builder: builder,
      barrierDismissible: barrierDismissible,
    ),
  );
}

/// Keep the route for work that may finish after another screen has opened.
Route<T> appDialogRoute<T>({
  required BuildContext context,
  required NavigatorState navigator,
  required WidgetBuilder builder,
  required bool barrierDismissible,
}) {
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  if (context.isMornye) {
    return _MornyeDialogRoute<T>(
      context: context,
      builder: (context) => themes.wrap(Builder(builder: builder)),
      barrierDismissible: barrierDismissible,
    );
  }
  return _MaterialDialogRoute<T>(
    context: context,
    builder: (context) =>
        themes.wrap(SafeArea(child: Builder(builder: builder))),
    barrierDismissible: barrierDismissible,
  );
}

/// Asks a yes/no question: the cancel action pops false, the confirm action
/// pops true, and dismissing the dialog counts as cancel. [content] replaces
/// the plain [message] text; the flags map onto the two [AppDialogAction]s.
/// [errorConfirm] paints the confirm action in the dialog theme's error
/// color: the fill when [filled], the label otherwise.
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  Widget? content,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  bool filled = true,
  bool cancelIsDefault = false,
  bool confirmIsDefault = false,
  ButtonStyle? confirmStyle,
  bool errorConfirm = false,
  bool barrierDismissible = true,
}) async {
  assert(message == null || content == null, 'Pass message or content.');
  assert(!errorConfirm || confirmStyle == null, 'Pass one confirm style.');
  final result = await showAppDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (context) => AppAlertDialog(
      title: Text(title),
      content: content ?? (message == null ? null : Text(message)),
      actions: [
        AppDialogAction(
          isDefault: cancelIsDefault,
          onPressed: () => Navigator.pop(context, false),
          child: Text(cancelLabel ?? context.l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: filled,
          isDefault: confirmIsDefault,
          isDestructive: destructive,
          style: !errorConfirm
              ? confirmStyle
              : filled
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                )
              : TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// The confirmation glass also hosts larger dialogs such as release notes.
class AppDialogSurface extends StatelessWidget {
  const AppDialogSurface({
    super.key,
    required this.child,
    this.maxWidth = 480,
    this.backgroundColor,
    this.shape,
  });

  final Widget child;
  final double maxWidth;
  final Color? backgroundColor;
  final ShapeBorder? shape;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    return Dialog(
      backgroundColor: mornye ? Colors.transparent : backgroundColor,
      surfaceTintColor: mornye ? Colors.transparent : null,
      elevation: mornye ? 0 : null,
      shape: shape,
      insetPadding: EdgeInsets.symmetric(
        horizontal: context.tokens.dialogInsetH,
        vertical: 24,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: mornye
            ? MornyeGlassPanel.overlay(
                child: SingleChildScrollView(child: child),
              )
            : child,
      ),
    );
  }
}

/// The expressive Material dialog: it scales in on a spatial spring while an
/// effects spring fades it, keeping opacity within range. The exit is a
/// short accelerating fade with no scale, rather than the spring played
/// backwards at entrance length. A dismissal during the entrance plays the
/// entrance back instead of jumping to the exit's start.
class _MaterialDialogRoute<T> extends RawDialogRoute<T> {
  _MaterialDialogRoute({
    required BuildContext context,
    required WidgetBuilder builder,
    required super.barrierDismissible,
  }) : _scale = AppMotion.spatial(context, _fallback),
       _fade = AppMotion.effectsFast(context, _fallback),
       super(
         pageBuilder: (context, animation, secondaryAnimation) =>
             builder(context),
         barrierColor: DialogTheme.of(context).barrierColor ?? Colors.black54,
         barrierLabel: MaterialLocalizations.of(
           context,
         ).modalBarrierDismissLabel,
         transitionDuration: AppMotion.spatial(context, _fallback).duration,
       );

  static const _fallback = AppMotionSpec(Duration.zero, Curves.linear);

  final AppMotionSpec _scale;
  final AppMotionSpec _fade;

  static final Animatable<double> _exitFade = Tween<double>(
    begin: 1,
    end: 0,
  ).chain(CurveTween(curve: Easing.standardAccelerate));

  @override
  Duration get reverseTransitionDuration => _scale.duration == Duration.zero
      ? Duration.zero
      : MotionPace.duration(const Duration(milliseconds: 150));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (_scale.duration == Duration.zero ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final fadeShare =
        (_fade.duration.inMicroseconds / _scale.duration.inMicroseconds).clamp(
          0.0,
          1.0,
        );
    return DualTransitionBuilder(
      animation: animation,
      forwardBuilder: (context, animation, child) => FadeTransition(
        opacity: animation.drive(
          CurveTween(curve: Interval(0, fadeShare, curve: _fade.curve)),
        ),
        child: ScaleTransition(
          scale: animation.drive(
            Tween<double>(
              begin: 0.85,
              end: 1,
            ).chain(CurveTween(curve: _scale.curve)),
          ),
          filterQuality: animation.isCompleted ? null : FilterQuality.low,
          child: child,
        ),
      ),
      reverseBuilder: (context, animation, child) =>
          FadeTransition(opacity: _exitFade.animate(animation), child: child),
      child: child,
    );
  }
}

class _MornyeDialogRoute<T> extends RawDialogRoute<T>
    with OverlayUnderlayRoute<T> {
  _MornyeDialogRoute({
    required BuildContext context,
    required WidgetBuilder builder,
    required super.barrierDismissible,
  }) : super(
         pageBuilder: (context, animation, secondaryAnimation) =>
             builder(context),
         barrierColor: CupertinoDynamicColor.resolve(
           kCupertinoModalBarrierColor,
           context,
         ),
         barrierLabel: CupertinoLocalizations.of(
           context,
         ).modalBarrierDismissLabel,
         transitionDuration: MediaQuery.disableAnimationsOf(context)
             ? Duration.zero
             : MornyeMotion.fast.duration,
       );

  // Use a short timed exit instead of the entrance's settling spring.
  @override
  Duration get reverseTransitionDuration => transitionDuration == Duration.zero
      ? Duration.zero
      : MotionPace.duration(const Duration(milliseconds: 160));

  CurvedAnimation? _scaleAnimation;
  Animation<double>? _mornyeScale;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    // Keep the backdrop in the page's compositing context. A fading dialog
    // creates an opacity layer that hides the page from its BackdropFilter.
    // It grows on the fast spring and retreats fastest-first on the same
    // spring's leaving curve.
    final scaleAnimation = _scaleAnimation ??= CurvedAnimation(
      parent: animation,
      curve: MornyeMotion.fast.curve,
      reverseCurve: MornyeMotion.fast.leaving,
    );
    final scale = _mornyeScale ??= scaleAnimation.drive(
      Tween<double>(begin: 0.96, end: 1),
    );
    return ScaleTransition(scale: scale, child: child);
  }

  @override
  void dispose() {
    _mornyeScale = null;
    _scaleAnimation?.dispose();
    super.dispose();
  }
}

class AppAlertDialog extends StatelessWidget {
  const AppAlertDialog({
    super.key,
    this.icon,
    this.title,
    this.content,
    this.actions = const [],
    this.backgroundColor,
    this.shape,
  });

  final Widget? icon;
  final Widget? title;
  final Widget? content;
  final List<Widget> actions;
  final Color? backgroundColor;
  final ShapeBorder? shape;

  @override
  Widget build(BuildContext context) {
    if (context.isMornye && isDesktopPlatform) {
      // A computer alert panel: the app's mark beside a titled alert, the
      // content as its gray message, and the actions as push buttons.
      return DesktopAlertPanel.widgets(
        icon: icon ?? (title == null ? null : const DesktopAlertAppMark()),
        title: title,
        message: content,
        actions: [
          for (final action in actions)
            _DesktopAlertAction(child: _desktopAction(action)),
        ],
      );
    }
    if (!context.isMornye) {
      return AlertDialog(
        // M3 basic dialogs are 280 to 560dp wide; without a cap, a long
        // message stretches the dialog across a wide window. Desktop starts
        // at the compact class, so a short question or a single field is
        // not squeezed to the minimum.
        constraints: BoxConstraints(
          minWidth: isDesktopPlatform ? AppDialogSize.compact.width : 280,
          maxWidth: appSheetDialogMaxWidth,
        ),
        backgroundColor: backgroundColor,
        shape: shape,
        icon: icon == null ? null : symbolIconWidget(icon!),
        title: title,
        content: content,
        actions: actions,
      );
    }
    final theme = Theme.of(context);
    final primaryActions = actions.where(
      (action) =>
          action is AppDialogAction && (action.isDestructive || action.filled),
    );
    final secondaryActions = actions.where(
      (action) =>
          action is! AppDialogAction ||
          (!action.isDestructive && !action.filled),
    );
    final orderedActions = [...primaryActions, ...secondaryActions];
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: MornyeGlassPanel.overlay(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (icon != null || title != null || content != null)
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (icon != null) ...[
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: icon!,
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (title != null)
                            DefaultTextStyle(
                              style: theme.textTheme.titleLarge!.copyWith(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurface,
                              ),
                              child: title!,
                            ),
                          if (title != null && content != null)
                            const SizedBox(height: 10),
                          if (content != null)
                            DefaultTextStyle(
                              style: theme.textTheme.bodyLarge!.copyWith(
                                fontSize: 17,
                                height: 1.35,
                                color: theme.colorScheme.onSurface,
                              ),
                              child: content!,
                            ),
                        ],
                      ),
                    ),
                  ),
                for (var i = 0; i < orderedActions.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  orderedActions[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Maps a phone-style action onto a computer push button: a filled button
/// becomes the accent one and a spinner icon its busy state.
Widget _desktopAction(Widget action) => switch (action) {
  ExpressiveButton(
    :final key,
    :final onPressed,
    :final child,
    :final icon,
    :final text,
    :final outlined,
    :final tonal,
  ) =>
    DesktopPushButton(
      key: key,
      onPressed: onPressed,
      accent: !text && !outlined && !tonal,
      busy: icon is AppLoadingIndicator,
      child: child,
    ),
  _ => action,
};

/// Marks an action inside a computer alert panel, which an [AppDialogAction]
/// answers by drawing a push button.
class _DesktopAlertAction extends InheritedWidget {
  const _DesktopAlertAction({required super.child});

  static bool within(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_DesktopAlertAction>() != null;

  @override
  bool updateShouldNotify(_DesktopAlertAction oldWidget) => false;
}

class AppDialogAction extends StatelessWidget {
  const AppDialogAction({
    super.key,
    required this.onPressed,
    required this.child,
    this.isDestructive = false,
    this.isDefault = false,
    this.filled = false,
    this.outlined = false,
    this.style,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool isDestructive;
  final bool isDefault;
  final bool filled;
  final bool outlined;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    if (_DesktopAlertAction.within(context)) {
      // Order stays as passed; a destructive action is never the accent.
      return DesktopPushButton(
        onPressed: onPressed,
        accent: filled && !isDestructive,
        destructive: isDestructive,
        child: child,
      );
    }
    if (context.isMornye) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final destructiveColor = theme.brightness == Brightness.dark
          ? CupertinoColors.systemRed.darkColor
          : CupertinoColors.systemRed.highContrastColor;
      final emphasized = filled && !isDestructive && onPressed != null;
      final color = onPressed == null
          ? scheme.onSurfaceVariant
          : isDestructive
          ? destructiveColor
          : emphasized
          ? scheme.onPrimary
          : scheme.onSurface;
      return CupertinoButton(
        onPressed: onPressed,
        color: emphasized ? scheme.primary : MornyeTheme.controlFill(context),
        disabledColor: MornyeTheme.controlFill(context, enabled: false),
        borderRadius: BorderRadius.circular(28),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: DefaultTextStyle(
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge!.copyWith(
            color: color,
            fontSize: 17,
            fontWeight: isDestructive || isDefault || filled
                ? FontWeight.w600
                : FontWeight.w500,
          ),
          child: IconTheme(
            data: IconThemeData(color: color, size: 20),
            child: child,
          ),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final resolvedStyle =
        style ??
        (!isDestructive
            ? null
            : filled
            ? FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              )
            : outlined
            ? OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error),
              )
            : TextButton.styleFrom(foregroundColor: scheme.error));
    return ExpressiveButton(
      onPressed: onPressed,
      style: resolvedStyle,
      outlined: !filled && outlined,
      text: !filled && !outlined,
      child: child,
    );
  }
}
