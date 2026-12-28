import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/desktop/desktop_alert_panel.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopOwnTitleBarPlatform;
import 'package:mornye/widgets/error_card.dart' show StateBadge;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:mornye/widgets/prompt_sheet.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialWideLayout;
import 'package:mornye/widgets/sheet_pages.dart';

// Every dialog caller can reach the prompt sheet and its progress block.
export 'package:mornye/widgets/prompt_sheet.dart';

/// A Mornye dialog holds words to read, so the page behind it is only a hint
/// of color, never letters.
const double _mornyeTint = 0.92;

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
      builder: (context) => themes.wrap(
        // A tall dialog stops under the window buttons the app draws.
        desktopOwnTitleBarPlatform
            ? SafeArea(child: Builder(builder: builder))
            : Builder(builder: builder),
      ),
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

/// Lets a control that was just pressed show the question its action asks
/// beside itself instead of in a dialog.
abstract final class AnchoredQuestion {
  static Future<bool?> Function(SheetQuestionPage question)? _open;

  /// Runs [action]; the first question it asks goes to [open].
  static Future<void> during(
    Future<bool?> Function(SheetQuestionPage question) open,
    VoidCallback action,
  ) async {
    _open = open;
    try {
      // Actions are typed void; most still hand back the work they started.
      final Object? work = Function.apply(action, const []);
      if (work is Future<Object?>) await work;
    } finally {
      if (identical(_open, open)) _open = null;
    }
  }

  static Future<bool?>? _take(SheetQuestionPage question) {
    final open = _open;
    _open = null;
    return open?.call(question);
  }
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
  final question = SheetQuestionPage(
    title: title,
    content: content ?? (message == null ? null : Text(message)),
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel ?? context.l10n.dialogCancel,
    removes: destructive || errorConfirm,
    cancelIsDefault: cancelIsDefault,
    confirm: (context, onYes) => AppDialogAction(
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
      onPressed: onYes,
      child: Text(confirmLabel),
    ),
  );
  // Asked by a row of a menu or by a page of a sheet, it is the card that
  // sheet becomes. A menu beside its row asks it in there.
  if (SheetPagesController.takeQuestion(question) ??
          SheetFlow.confirm(context, question) ??
          AnchoredQuestion._take(question)
      case final answer?) {
    return await answer ?? false;
  }
  final result = await showAppDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (context) =>
        question.card(context, onAnswer: (yes) => Navigator.pop(context, yes)),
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
                refracts: false,
                tintOpacity: _mornyeTint,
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
class _MaterialDialogRoute<T> extends RawDialogRoute<T>
    with _DialogEntrance<T>, MaterialPopupMotion<T> {
  _MaterialDialogRoute({
    required BuildContext context,
    required WidgetBuilder builder,
    required super.barrierDismissible,
  }) : _scale = _entrance(context),
       _fade = AppMotion.effectsFast(context, _fallback),
       super(
         pageBuilder: (context, animation, secondaryAnimation) =>
             builder(context),
         barrierColor: DialogTheme.of(context).barrierColor ?? Colors.black54,
         barrierLabel: MaterialLocalizations.of(
           context,
         ).modalBarrierDismissLabel,
         transitionDuration: _entrance(context).duration,
       );

  static const _fallback = AppMotionSpec(Duration.zero, Curves.linear);

  /// A computer's dialog opens on the fast spatial spring, sized for a
  /// pointer; a touch screen keeps the default one.
  static AppMotionSpec _entrance(BuildContext context) => isDesktopPlatform
      ? AppMotion.spatialFast(context, _fallback)
      : AppMotion.spatial(context, _fallback);

  final AppMotionSpec _scale;
  final AppMotionSpec _fade;

  @override
  Widget buildModalBarrier() =>
      OverlayUnderlayRoute.paintBarrier(super.buildModalBarrier());

  static final Animatable<double> _exitFade = Tween<double>(
    begin: 1,
    end: 0,
  ).chain(CurveTween(curve: Easing.standardAccelerate));

  @override
  Duration get reverseTransitionDuration => _scale.duration == Duration.zero
      ? Duration.zero
      : MotionPace.duration(const Duration(milliseconds: 150));

  @override
  Widget buildMotion(
    BuildContext context,
    Animation<double> animation,
    Widget child,
  ) {
    if (_scale.duration == Duration.zero) return child;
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

/// Give a dialog its first frames even when building it runs late. Its
/// short dismissal still follows wall time, including on an early cancel.
mixin _DialogEntrance<T> on RawDialogRoute<T> {
  @override
  AnimationController createAnimationController() =>
      super.createAnimationController()..resync(
        SteadyStartTicks(
          navigator!,
          enabled: () => controller?.status == AnimationStatus.forward,
        ),
      );
}

class _MornyeDialogRoute<T> extends RawDialogRoute<T>
    with _DialogEntrance<T>, OverlayUnderlayRoute<T> {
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
    // A scrolling body finds its height in the first frame, which would show
    // the dialog as tall as the window.
    return ScaleTransition(
      scale: scale,
      child: AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, child) =>
            Visibility.maintain(visible: animation.value > 0, child: child!),
      ),
    );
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
    if (materialPhoneLayout(context)) return _phone(context);
    if (materialWideLayout(context)) return _wide(context);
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
        content: _onSurface(context),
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
          refracts: false,
          tintOpacity: _mornyeTint,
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

  /// The content, told the dialog's colour so its controls show on it.
  Widget? _onSurface(BuildContext context) => content == null
      ? null
      : DialogControlSurface(
          color:
              backgroundColor ??
              DialogTheme.of(context).backgroundColor ??
              Theme.of(context).colorScheme.surfaceContainerHigh,
          child: content!,
        );

  /// A Material phone prompt: the round badge, a start-aligned title, one
  /// sentence and full-width actions stacked at the foot.
  Widget _phone(BuildContext context) {
    final tokens = context.tokens;
    final badge = icon == null ? null : _badge(context, icon!);
    final title = this.title;
    final edge = tokens.gapXl;
    return AlertDialog(
      constraints: BoxConstraints(
        minWidth: 280,
        maxWidth: AppDialogSize.compact.width,
      ),
      insetPadding: EdgeInsets.all(edge),
      backgroundColor: backgroundColor,
      shape: shape,
      titlePadding: EdgeInsets.fromLTRB(edge, edge, edge, 0),
      title: title == null && badge == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ?badge,
                if (badge != null && title != null)
                  SizedBox(height: tokens.gapLg),
                ?title,
              ],
            ),
      titleTextStyle: promptTitleStyle(context),
      contentPadding: EdgeInsets.fromLTRB(
        edge,
        title == null && badge == null ? edge : tokens.gapSm,
        edge,
        0,
      ),
      contentTextStyle: promptMessageStyle(context),
      content: _onSurface(context),
      actionsPadding: EdgeInsets.fromLTRB(edge, edge, edge, tokens.gapLg),
      actions: actions.isEmpty
          ? null
          : [AppDialogActionStack(actions: actions)],
    );
  }

  /// A Material prompt on a tablet or a computer: the phone prompt's badge,
  /// title and message, with a quiet action and one filled or danger action
  /// at the end. Enter takes the default action unless it is destructive;
  /// Escape cancels.
  Widget _wide(BuildContext context) {
    final tokens = context.tokens;
    final badge = icon == null ? null : _badge(context, icon!);
    final title = this.title;
    final edge = tokens.gapXl;
    final scheme = Theme.of(context).colorScheme;
    // The weightiest action leads; a row of bare labels gives it a fill.
    final weights = [
      for (final action in actions)
        AppDialogActionStack._weight(action, scheme),
    ];
    var lead = -1;
    for (var i = 0; i < actions.length; i++) {
      if (lead < 0 || weights[i] >= weights[lead]) lead = i;
    }
    final dialog = AlertDialog(
      // M3 basic dialogs are 280 to 560dp wide: a short question or a single
      // field starts at the compact class, a long message stops at the cap.
      constraints: BoxConstraints(
        minWidth: AppDialogSize.compact.width,
        maxWidth: appSheetDialogMaxWidth,
      ),
      backgroundColor: backgroundColor,
      shape: shape,
      titlePadding: EdgeInsets.fromLTRB(edge, edge, edge, 0),
      title: title == null && badge == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ?badge,
                if (badge != null && title != null)
                  SizedBox(height: tokens.gapLg),
                ?title,
              ],
            ),
      titleTextStyle: promptTitleStyle(context),
      contentPadding: EdgeInsets.fromLTRB(
        edge,
        title == null && badge == null ? edge : tokens.gapSm,
        edge,
        0,
      ),
      contentTextStyle: promptMessageStyle(context),
      content: _onSurface(context),
      actionsPadding: EdgeInsets.all(edge),
      actions: actions.isEmpty
          ? null
          : [
              for (final (i, action) in actions.indexed)
                _WidePromptAction(
                  child: i == lead && weights[i] < 2
                      ? _PromptLead(
                          child: AppDialogActionStack._leading(action),
                        )
                      : action,
                ),
            ],
    );
    return _PromptKeys(
      confirm: _enterAction(scheme, lead >= 0 ? actions[lead] : null),
      child: dialog,
    );
  }

  /// What Enter does: the caller's default action, else the leading one,
  /// and nothing when that action is destructive.
  VoidCallback? _enterAction(ColorScheme scheme, Widget? lead) {
    Widget? target = lead;
    for (final action in actions) {
      if (action is AppDialogAction && action.isDefault) target = action;
    }
    return switch (target) {
      AppDialogAction(:final onPressed) when !target._dangerous(scheme) =>
        onPressed,
      ExpressiveButton(:final onPressed, :final style)
          when style?.foregroundColor?.resolve(const {}) != scheme.error &&
              style?.backgroundColor?.resolve(const {}) != scheme.error =>
        onPressed,
      _ => null,
    };
  }

  /// The caller's icon in the state badge; an icon drawn in the error colour
  /// gives the badge its failure tint.
  static Widget _badge(BuildContext context, Widget icon) {
    final error = Theme.of(context).colorScheme.error;
    final (glyph, color) = switch (icon) {
      AppIcon(:final icon, :final color) => (icon, color),
      Icon(:final icon, :final color) => (icon, color),
      _ => (null, null),
    };
    if (glyph == null) return icon;
    return StateBadge(icon: glyph, failure: color == error);
  }
}

/// Stacks a phone prompt's actions at full width: the emphasized action on
/// top, the quiet safe one at the bottom where the thumb rests.
class AppDialogActionStack extends StatelessWidget {
  const AppDialogActionStack({super.key, required this.actions});

  final List<Widget> actions;

  static int _weight(Widget action, ColorScheme scheme) => switch (action) {
    AppDialogAction(:final filled, :final outlined) =>
      action._dangerous(scheme)
          ? (filled ? 3 : (outlined ? 2 : 1))
          : (filled ? 4 : (outlined ? 2 : 0)),
    ExpressiveButton(:final text, :final outlined, :final tonal) =>
      text ? 0 : (outlined || tonal ? 2 : 4),
    _ => 0,
  };

  /// A bare label as the tonal button that leads a stack of bare labels.
  static Widget _leading(Widget action) => switch (action) {
    ExpressiveButton(
      :final key,
      :final onPressed,
      :final child,
      :final icon,
      :final style,
      text: true,
    ) =>
      ExpressiveButton(
        key: key,
        onPressed: onPressed,
        icon: icon,
        style: style,
        tonal: true,
        child: child,
      ),
    _ => action,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Material lists the confirming action last; the stack reads it first.
    final ordered = [...actions.reversed.indexed]
      ..sort((a, b) {
        final byWeight = _weight(b.$2, scheme) - _weight(a.$2, scheme);
        return byWeight != 0 ? byWeight : a.$1 - b.$1;
      });
    // Stacked bare labels all look alike, so the confirming one takes a fill.
    final lead = ordered.isNotEmpty && _weight(ordered.first.$2, scheme) < 2;
    return _PromptActionScope(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (_, action)) in ordered.indexed) ...[
            if (i > 0) SizedBox(height: context.tokens.gapSm),
            if (i == 0 && lead)
              _PromptLead(child: _leading(action))
            else
              action,
          ],
        ],
      ),
    );
  }
}

/// The actions under a bottom sheet's form: stacked at full width on a Material
/// phone, like its prompts, and at the end of a row elsewhere.
class AppSheetActions extends StatelessWidget {
  const AppSheetActions({super.key, this.helper, required this.actions});

  /// An action beside the answer itself, such as a link to a web page.
  final Widget? helper;

  /// Cancel first, the confirming action last.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (materialPhoneLayout(context)) {
      return AppDialogActionStack(
        actions: [...actions.take(actions.length - 1), ?helper, actions.last],
      );
    }
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 8,
      children: [?helper, ...actions],
    );
  }
}

/// Marks the action that leads a stack of bare labels, which an
/// [AppDialogAction] answers with a tonal fill.
class _PromptLead extends InheritedWidget {
  const _PromptLead({required super.child});

  static bool within(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PromptLead>() != null;

  @override
  bool updateShouldNotify(_PromptLead oldWidget) => false;
}

/// Marks the actions of an [AppDialogActionStack], which an [AppDialogAction]
/// answers with a full-width button.
class _PromptActionScope extends InheritedWidget {
  const _PromptActionScope({required super.child});

  static bool within(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PromptActionScope>() != null;

  @override
  bool updateShouldNotify(_PromptActionScope oldWidget) => false;
}

/// Marks an action at the end of a tablet or computer prompt, which an
/// [AppDialogAction] answers with a button of its natural width.
class _WidePromptAction extends InheritedWidget {
  const _WidePromptAction({required super.child});

  static bool within(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_WidePromptAction>() != null;

  @override
  bool updateShouldNotify(_WidePromptAction oldWidget) => false;
}

class _ConfirmPromptIntent extends Intent {
  const _ConfirmPromptIntent();
}

// Its own intent, as a text field answers DismissIntent itself.
class _CancelPromptIntent extends Intent {
  const _CancelPromptIntent();
}

/// Runs a prompt's Enter action while no field or button has focus; those
/// keep their own Enter.
class _ConfirmPromptAction extends Action<_ConfirmPromptIntent> {
  _ConfirmPromptAction(this.confirm);

  final VoidCallback? confirm;

  @override
  bool isEnabled(_ConfirmPromptIntent intent) {
    if (confirm == null) return false;
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return true;
    return focused.findAncestorStateOfType<EditableTextState>() == null &&
        Actions.maybeFind<ActivateIntent>(focused) == null;
  }

  @override
  Object? invoke(_ConfirmPromptIntent intent) {
    confirm!();
    return null;
  }
}

/// Enter runs [confirm]; Escape cancels, as the prompt's quiet action
/// would, even where a tap beside the prompt does not.
class _PromptKeys extends StatefulWidget {
  const _PromptKeys({required this.confirm, required this.child});

  final VoidCallback? confirm;
  final Widget child;

  @override
  State<_PromptKeys> createState() => _PromptKeysState();
}

class _PromptKeysState extends State<_PromptKeys> {
  final _node = FocusNode(debugLabel: 'Prompt keys', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    // The keys reach the prompt only from focus inside it. Once the first
    // frame's autofocus has settled, and whenever a field lets go, take the
    // focus that went back to the route.
    FocusManager.instance.addListener(_reclaim);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(_reclaim),
    );
  }

  void _reclaim() {
    final primary = FocusManager.instance.primaryFocus;
    if (!mounted || primary == null || primary == _node) return;
    if (_node.ancestors.contains(primary)) _node.requestFocus();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_reclaim);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.enter): _ConfirmPromptIntent(),
      SingleActivator(LogicalKeyboardKey.numpadEnter): _ConfirmPromptIntent(),
      SingleActivator(LogicalKeyboardKey.escape): _CancelPromptIntent(),
    },
    child: Actions(
      actions: {
        _ConfirmPromptIntent: _ConfirmPromptAction(widget.confirm),
        _CancelPromptIntent: CallbackAction<_CancelPromptIntent>(
          onInvoke: (_) => Navigator.maybePop(context),
        ),
      },
      child: Focus(focusNode: _node, child: widget.child),
    ),
  );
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

  /// Flagged destructive, or painted in the error colour by its caller.
  bool _dangerous(ColorScheme scheme) {
    final style = this.style;
    return isDestructive ||
        style?.backgroundColor?.resolve(const {}) == scheme.error ||
        style?.foregroundColor?.resolve(const {}) == scheme.error;
  }

  /// A button of a prompt: full width on a phone, its natural width at the
  /// end of a wider prompt. A destructive action keeps its weight: an error
  /// label on the faint red tint of a failure badge, never a saturated red
  /// fill.
  Widget _prompt(BuildContext context, {bool fullWidth = true}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A bare label that leads the stack is drawn as a tonal button.
    final lead = !this.filled && !outlined && _PromptLead.within(context);
    final filled = this.filled || lead;
    final size = fullWidth
        ? WidgetStatePropertyAll(Size.fromHeight(filled ? 52 : 48))
        : null;
    final label = fullWidth
        ? WidgetStatePropertyAll(
            theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          )
        : null;
    final quietOutline = outlined && !filled;
    if (_dangerous(scheme)) {
      return ExpressiveButton(
        onPressed: onPressed,
        tonal: filled,
        outlined: quietOutline,
        text: !filled && !outlined,
        style: ButtonStyle(
          minimumSize: size,
          textStyle: label,
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? scheme.onSurface.withValues(alpha: 0.38)
                : scheme.error,
          ),
          backgroundColor: filled
              ? WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.disabled)
                      ? scheme.onSurface.withValues(alpha: 0.12)
                      : promptDangerFill(scheme),
                )
              : null,
          side: quietOutline
              ? WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant))
              : null,
        ),
        child: child,
      );
    }
    return ExpressiveButton(
      onPressed: onPressed,
      outlined: quietOutline,
      tonal: lead,
      text: !filled && !outlined,
      style: fullWidth
          ? (style ?? const ButtonStyle()).copyWith(
              minimumSize: size,
              textStyle: label,
            )
          : style,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye && _PromptActionScope.within(context)) {
      return _prompt(context);
    }
    if (!context.isMornye && _WidePromptAction.within(context)) {
      return _prompt(context, fullWidth: false);
    }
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
