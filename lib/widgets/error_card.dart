import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/user_facing_error.dart' show isRateLimitMessage;
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopTextAction;
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopPushButtonScope;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialRefreshedLayout, settingsGroupColor;

/// Error card shown by detail screens: a dedicated rate-limit presentation
/// when the message looks like an HTTP 429, otherwise a generic error row.
///
/// Pass [onRetry] so the card offers a way out; a message with no action leaves
/// the user stuck on a dead screen.
///
/// On a Material phone a failure is a calm centered state: a round badge, a
/// plain title and Retry. A technical [error] stays behind a Details button.
/// A Material tablet or computer says it in the same words as one boxed row.
class ErrorCard extends StatelessWidget {
  const ErrorCard({
    super.key,
    required this.error,
    required this.colorScheme,
    this.onRetry,
    this.title,
    this.icon,
    this.inline = false,
  });

  final String error;
  final ColorScheme colorScheme;

  /// The badge's glyph on a Material phone, in place of the error mark.
  final IconData? icon;

  /// Re-runs whatever failed. Omit only when the failure is deterministic
  /// (e.g. an unrecognized URL), where retrying cannot help.
  final VoidCallback? onRetry;

  /// A plain sentence Material says first, such as "Couldn't load this
  /// album", with [error] under it. Mornye and TV show [error] alone.
  final String? title;

  /// On a Material phone, one boxed row for a part of a page that failed
  /// instead of the centered state. Wider Material is always one row.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final displayError = context.friendlyError(error);
    final isRateLimit = isRateLimitMessage(error);

    if (materialRefreshedLayout(context)) {
      final words = isRateLimit
          ? (
              title: context.l10n.errorRateLimited,
              message: context.l10n.errorRateLimitedMessage,
              detail: null,
            )
          : _failureWords(context, displayError, this.title);
      return _PhoneState(
        icon: isRateLimit ? Icons.timer_off : this.icon ?? Icons.error_outline,
        failure: true,
        title: words.title,
        message: words.message,
        detail: words.detail,
        // A wide pane keeps the box where the old red card stood.
        inline: inline || !materialPhoneLayout(context),
        action: onRetry == null
            ? null
            : ExpressiveButton(
                tonal: true,
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 18),
                child: Text(context.l10n.dialogRetry),
              ),
      );
    }

    final title = isRateLimit ? context.l10n.errorRateLimited : null;
    final message = isRateLimit
        ? context.l10n.errorRateLimitedMessage
        : displayError;
    if (context.isMornye && isDesktopPlatform) {
      // A computer says a failure in a gray line with a Retry text button.
      return _DesktopNotice(
        title: title,
        message: message,
        action: onRetry == null
            ? null
            : DesktopTextAction(
                label: context.l10n.dialogRetry,
                onPressed: onRetry,
              ),
      );
    }
    final icon = isRateLimit ? Icons.timer_off : Icons.error_outline;
    // A solid container with its paired on-color keeps text contrast.
    final background = colorScheme.errorContainer;
    final foreground = colorScheme.onErrorContainer;

    return AppContentCard(
      elevation: 0,
      color: background,
      mornyeSurface: false,
      shape: RoundedRectangleBorder(borderRadius: tokens.borderRadiusCard),
      child: Padding(
        padding: EdgeInsets.all(tokens.gapLg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon.adaptive(icon, color: foreground),
            SizedBox(width: tokens.gapMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null) ...[
                    Text(
                      title,
                      style: TextStyle(
                        color: foreground,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: tokens.gapXs),
                  ],
                  Text(
                    message,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: foreground),
                  ),
                  if (onRetry != null) ...[
                    SizedBox(height: tokens.gapMd),
                    ExpressiveButton(
                      tonal: true,
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh, size: 18),
                      child: Text(context.l10n.dialogRetry),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Empty-state block with an optional call to action.
/// [action] provides an optional recovery path.
///
/// On a Material phone it sits a little above the middle of its space and
/// leaves its badge out where the space is short.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.inline = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  /// On a Material phone, one boxed row for a section with nothing in it
  /// instead of the centered state. Other layouts ignore it.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (materialPhoneLayout(context)) {
      return _PhoneState(
        icon: icon,
        title: title,
        message: message,
        action: action,
        inline: inline,
      );
    }
    if (context.isMornye && isDesktopPlatform) {
      // A computer's empty page is a short gray line, with no picture.
      return _DesktopNotice(title: title, message: message, action: action);
    }
    return Center(
      child: Padding(
        padding: EdgeInsets.all(tokens.gapXl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (context.isMornye)
              AppIcon.adaptive(
                icon,
                size: 52,
                color: colorScheme.onSurfaceVariant,
              )
            else
              AppShapeBadge(
                kind: AppShapes.badge,
                size: 112,
                color: colorScheme.secondaryContainer,
                child: AppIcon(
                  icon,
                  size: 52,
                  color: colorScheme.onSecondaryContainer,
                ),
              ),
            SizedBox(height: tokens.gapLg),
            // Mornye takes the reference app's larger type and a text action.
            Text(
              title,
              textAlign: TextAlign.center,
              style: context.isMornye
                  ? theme.textTheme.titleLarge?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    )
                  : theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
            ),
            if (message != null) ...[
              SizedBox(height: tokens.gapSm),
              Text(
                message!,
                textAlign: TextAlign.center,
                style:
                    (context.isMornye
                            ? theme.textTheme.bodyLarge?.copyWith(fontSize: 17)
                            : theme.textTheme.bodyMedium)
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
            if (action != null)
              if (context.isMornye) ...[
                SizedBox(height: tokens.gapMd),
                MornyePlainActionScope(child: action!),
              ] else ...[
                SizedBox(height: tokens.gapXl),
                action!,
              ],
          ],
        ),
      ),
    );
  }
}

/// A Mornye computer's failure or empty line: centered gray text of at most
/// 420 pt, a 13 pt title over a 12 pt note, with [action] under it.
class _DesktopNotice extends StatelessWidget {
  const _DesktopNotice({this.title, this.message, this.action});

  final String? title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gray = theme.colorScheme.onSurfaceVariant;
    final family = theme.textTheme.bodyMedium?.fontFamily;
    final title = this.title;
    final message = this.message;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null)
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: family,
                    fontSize: 13,
                    height: 18 / 13,
                    fontWeight: message == null ? null : FontWeight.w600,
                    color: gray,
                  ),
                ),
              if (message != null) ...[
                if (title != null) const SizedBox(height: 2),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: family,
                    fontSize: title == null ? 13 : 12,
                    height: title == null ? 18 / 13 : 16 / 12,
                    color: gray,
                  ),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: 10),
                DesktopPushButtonScope(child: action!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The round badge of an empty or failed state on a Material phone, the
/// shape of the first-run pages: a tonal circle, or a faint wash of the error
/// colour with the glyph in it for a [failure].
class StateBadge extends StatelessWidget {
  const StateBadge({
    super.key,
    required this.icon,
    this.failure = false,
    this.size = pageSize,
  });

  /// A state that has the page or a section to itself.
  static const pageSize = 56.0;

  /// A state drawn as one boxed row.
  static const inlineSize = 40.0;

  final IconData icon;
  final bool failure;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: failure
              ? Color.alphaBlend(
                  colors.error.withValues(alpha: 0.14),
                  colors.surface,
                )
              : colors.secondaryContainer,
          shape: BoxShape.circle,
        ),
        child: AppIcon(
          icon,
          size: size / 2,
          color: failure ? colors.error : colors.onSecondaryContainer,
        ),
      ),
    );
  }
}

typedef _FailureWords = ({String title, String? message, String? detail});

/// What a failure says on a Material phone: [title] when given, else the
/// first sentence of a plain [error]. A technical [error] becomes the detail.
_FailureWords _failureWords(BuildContext context, String error, String? title) {
  final technical = _looksTechnical(error);
  if (title != null) {
    return technical
        ? (title: title, message: null, detail: error)
        : (title: title, message: error == title ? null : error, detail: null);
  }
  if (technical) {
    return (title: context.l10n.errorStateTitle, message: null, detail: error);
  }
  final (first, rest) = errorSentences(error);
  return (title: first, message: rest, detail: null);
}

/// The first sentence of [error] for a title, and what follows it.
(String, String?) errorSentences(String error) {
  final stop = RegExp(r'[.!?](?=\s)|[。！？]').firstMatch(error);
  final rest = stop == null ? '' : error.substring(stop.end).trim();
  return stop == null || rest.isEmpty
      ? (_withoutPeriod(error), null)
      : (_withoutPeriod(error.substring(0, stop.end)), rest);
}

String _withoutPeriod(String text) {
  final value = text.trim();
  return value.endsWith('.') || value.endsWith('。')
      ? value.substring(0, value.length - 1)
      : value;
}

/// Whether [text] reads as a program's message rather than a sentence: it
/// starts in lower case, or holds code names, ids, brackets or status codes.
bool _looksTechnical(String text) {
  final value = text.trim();
  if (value.isEmpty) return false;
  return RegExp(r'^[a-z]').hasMatch(value) ||
      RegExp(r'\b[a-z]{2,}[A-Z]\w*|\w_\w|\S:\S|[{}\[\]<>=]').hasMatch(value) ||
      RegExp(
        r'\b(?:null|nil|exception|errno|stack ?trace|panic)\b|'
        r'\b(?:http|status|code)\s*[45]\d\d\b',
        caseSensitive: false,
      ).hasMatch(value);
}

/// The Material phone look of [EmptyState] and [ErrorCard]: a round badge, a
/// bold title, one quiet line and one action, or one boxed row when [inline].
class _PhoneState extends StatefulWidget {
  const _PhoneState({
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.detail,
    this.failure = false,
    this.inline = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  /// A technical message kept behind a Details button, with a copy button.
  final String? detail;

  /// Draws the badge's glyph in the error colour.
  final bool failure;
  final bool inline;

  @override
  State<_PhoneState> createState() => _PhoneStateState();
}

class _PhoneStateState extends State<_PhoneState> {
  bool _detailShown = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final inline = widget.inline;
    final align = inline ? TextAlign.start : TextAlign.center;
    final message = widget.message;
    final detail = widget.detail;
    final badge = StateBadge(
      icon: widget.icon,
      failure: widget.failure,
      size: inline ? StateBadge.inlineSize : StateBadge.pageSize,
    );
    final actions = [
      ?widget.action,
      if (detail != null)
        ExpressiveButton(
          text: true,
          style: ButtonStyle(
            foregroundColor: WidgetStatePropertyAll(colors.onSurfaceVariant),
          ),
          onPressed: () => setState(() => _detailShown = !_detailShown),
          icon: Icon(
            _detailShown ? Icons.expand_less : Icons.expand_more,
            size: 18,
          ),
          child: Text(context.l10n.errorStateDetails),
        ),
    ];
    final opening = AppMotion.surface(context);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: inline
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          widget.title,
          textAlign: align,
          style: inline
              ? theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)
              : theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
        ),
        if (message != null) ...[
          SizedBox(height: inline ? 2 : tokens.gapSm),
          Text(
            message,
            textAlign: align,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        if (actions.isNotEmpty) ...[
          SizedBox(height: inline ? tokens.gapMd : tokens.gapXl),
          Wrap(
            alignment: inline ? WrapAlignment.start : WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: tokens.gapSm,
            runSpacing: tokens.gapSm,
            children: actions,
          ),
        ],
        if (detail != null)
          AnimatedSize(
            duration: opening.duration,
            curve: opening.curve,
            alignment: Alignment.topCenter,
            child: _detailShown
                ? Padding(
                    padding: EdgeInsets.only(top: tokens.gapMd),
                    child: _DetailText(detail: detail, filled: !inline),
                  )
                : const SizedBox(width: 0, height: 0),
          ),
      ],
    );

    final Widget state;
    if (inline) {
      state = DecoratedBox(
        decoration: BoxDecoration(
          color: settingsGroupColor(context),
          borderRadius: BorderRadius.circular(tokens.radiusCard),
        ),
        child: Padding(
          padding: EdgeInsets.all(tokens.gapLg),
          child: Row(
            crossAxisAlignment: actions.isEmpty
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              badge,
              SizedBox(width: tokens.gapLg),
              Expanded(child: body),
            ],
          ),
        ),
      );
    } else {
      state = Padding(
        padding: EdgeInsets.all(tokens.gapXl),
        child: _StateColumn(
          gap: tokens.gapLg,
          badge: badge,
          body: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: body,
          ),
        ),
      );
    }
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (fade.duration == Duration.zero) return state;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: fade.duration,
      curve: fade.curve,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: state,
    );
  }
}

/// A failure's technical message, selectable, with a button that copies it.
class _DetailText extends StatelessWidget {
  const _DetailText({required this.detail, required this.filled});

  final String detail;

  /// Sets the text on a quiet well, for a centered state on the page.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? colors.surfaceContainerHigh : null,
        borderRadius: BorderRadius.circular(tokens.radiusControl),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: filled ? tokens.gapMd : 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: tokens.gapMd),
                child: SelectableText(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            AppIconButton(
              icon: const AppIcon(Icons.copy),
              tooltip: context.l10n.errorStateCopyDetails,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: detail));
                if (!context.mounted) return;
                showAppSnackBar(
                  context,
                  content: Text(context.l10n.trackCopiedToClipboard),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// [badge] over [body], the pair a little above the middle of a bounded
/// space. Where the pair does not fit, the badge steps out and only [body]
/// shows; a parent that measures intrinsic sizes counts [body] alone.
class _StateColumn extends MultiChildRenderObjectWidget {
  _StateColumn({required Widget badge, required Widget body, required this.gap})
    : super(children: [badge, body]);

  final double gap;

  @override
  _RenderStateColumn createRenderObject(BuildContext context) =>
      _RenderStateColumn(gap: gap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderStateColumn renderObject,
  ) {
    renderObject.gap = gap;
  }
}

class _StateColumnParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderStateColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StateColumnParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StateColumnParentData> {
  _RenderStateColumn({required double gap}) : _gap = gap;

  double _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  bool _badgeShown = true;

  RenderBox get _badge => firstChild!;
  RenderBox get _body => lastChild!;

  /// How far down the free space the pair sits: a little above the middle.
  static const _rise = 0.4;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StateColumnParentData) {
      child.parentData = _StateColumnParentData();
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _badge.getMinIntrinsicWidth(double.infinity),
    _body.getMinIntrinsicWidth(height),
  );

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(
    _badge.getMaxIntrinsicWidth(double.infinity),
    _body.getMaxIntrinsicWidth(height),
  );

  @override
  double computeMinIntrinsicHeight(double width) =>
      _body.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _body.getMaxIntrinsicHeight(width);

  ({Size size, Size badge, Size body, bool badgeShown}) _measure(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) sizeOf,
  ) {
    final inner = BoxConstraints(maxWidth: constraints.maxWidth);
    final badge = sizeOf(_badge, inner);
    final body = sizeOf(_body, inner);
    final full = badge.height + _gap + body.height;
    final badgeShown =
        !constraints.hasBoundedHeight || full <= constraints.maxHeight;
    final used = badgeShown ? full : body.height;
    final size = constraints.constrain(
      Size(
        constraints.hasBoundedWidth
            ? constraints.maxWidth
            : math.max(badge.width, body.width),
        constraints.hasBoundedHeight ? constraints.maxHeight : used,
      ),
    );
    return (size: size, badge: badge, body: body, badgeShown: badgeShown);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _measure(constraints, (child, inner) => child.getDryLayout(inner)).size;

  @override
  void performLayout() {
    final measured = _measure(constraints, (child, inner) {
      child.layout(inner, parentUsesSize: true);
      return child.size;
    });
    size = measured.size;
    _badgeShown = measured.badgeShown;
    final used =
        (_badgeShown ? measured.badge.height + _gap : 0) + measured.body.height;
    var y = math.max(0.0, (size.height - used) * _rise);
    if (_badgeShown) {
      (_badge.parentData! as _StateColumnParentData).offset = Offset(
        (size.width - measured.badge.width) / 2,
        y,
      );
      y += measured.badge.height + _gap;
    }
    (_body.parentData! as _StateColumnParentData).offset = Offset(
      (size.width - measured.body.width) / 2,
      y,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    void paintChild(RenderBox child) => context.paintChild(
      child,
      offset + (child.parentData! as _StateColumnParentData).offset,
    );
    if (_badgeShown) paintChild(_badge);
    paintChild(_body);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in [_body, if (_badgeShown) _badge]) {
      final offset = (child.parentData! as _StateColumnParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_badgeShown) visitor(_badge);
    visitor(_body);
  }
}
