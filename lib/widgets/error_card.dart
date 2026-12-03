import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopTextAction;
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopPushButtonScope;
import 'package:mornye/widgets/expressive_button.dart';

/// Error card shown by detail screens: a dedicated rate-limit presentation
/// when the message looks like an HTTP 429, otherwise a generic error row.
///
/// Pass [onRetry] so the card offers a way out; a message with no action leaves
/// the user stuck on a dead screen.
class ErrorCard extends StatelessWidget {
  const ErrorCard({
    super.key,
    required this.error,
    required this.colorScheme,
    this.onRetry,
  });

  final String error;
  final ColorScheme colorScheme;

  /// Re-runs whatever failed. Omit only when the failure is deterministic
  /// (e.g. an unrecognized URL), where retrying cannot help.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final displayError = context.friendlyError(error);
    final isRateLimit =
        error.contains('429') ||
        error.toLowerCase().contains('rate limit') ||
        error.toLowerCase().contains('too many requests');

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
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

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
