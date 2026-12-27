import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/error_card.dart' show StateBadge;
import 'package:mornye/widgets/sheet_pages.dart';

// The rare prompts of a Material phone (updates, notices, startup questions,
// confirmations and progress) share these pieces so they read as one family,
// opened by the [StateBadge] that empty and error states use too.

/// A prompt's title: short and bold, at the start edge.
TextStyle? promptTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurface,
    );

/// The fill of a destructive prompt action: the faint red tint of a failure
/// [StateBadge], faded until the error label on it keeps 4.5:1.
Color promptDangerFill(ColorScheme scheme) {
  final label = scheme.error.computeLuminance();
  for (var step = 7; step > 0; step--) {
    final fill = Color.alphaBlend(
      scheme.error.withValues(alpha: step * 0.02),
      scheme.surfaceContainerHigh,
    );
    final tint = fill.computeLuminance();
    final contrast =
        (math.max(label, tint) + 0.05) / (math.min(label, tint) + 0.05);
    if (contrast >= 4.5) return fill;
  }
  return scheme.surfaceContainerHigh;
}

/// A prompt's one plain sentence under the title.
TextStyle? promptMessageStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyLarge?.copyWith(
      height: 1.4,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

/// A bottom sheet prompt: a round badge, the title, one sentence, a body that
/// scrolls, and the actions pinned at the foot where the thumb is.
class PromptSheet extends StatefulWidget {
  const PromptSheet({
    super.key,
    required this.title,
    this.icon,
    this.error = false,
    this.message,
    this.body,
    this.footer,
    this.actions = const [],
    this.showHandle = true,
    this.goesBack = true,
  });

  final String title;

  /// The badge's glyph; [error] gives the badge its failure tint.
  final IconData? icon;
  final bool error;
  final String? message;

  /// Scrolls with the title when the sheet runs out of height.
  final Widget? body;

  /// Pinned above [actions]: a [PromptProgress] or a short notice.
  final Widget? footer;

  /// Stacked by [AppDialogActionStack]: the emphasized action first.
  final List<Widget> actions;

  /// Off for a sheet that cannot be dragged away.
  final bool showHandle;

  /// As a page of a menu's sheet it has the menu's header in place of the
  /// badge. False there while work runs, which has no way back.
  final bool goesBack;

  @override
  State<PromptSheet> createState() => _PromptSheetState();
}

class _PromptSheetState extends State<PromptSheet> {
  /// Whether text waits below the pinned foot, which a hairline then marks.
  bool _more = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The work goes on, so Back closes the sheet.
    if (!widget.goesBack) SheetPageScope.innerOf(context)?.stepsBack = _close;
  }

  bool _close() {
    Navigator.pop(context);
    return true;
  }

  bool _track(ScrollMetrics metrics) {
    final more = metrics.extentAfter > 0;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final inner = SheetPageScope.innerOf(context) != null;
    final PromptSheet(
      :title,
      :message,
      :icon,
      :error,
      :body,
      :footer,
      :actions,
      :showHandle,
    ) = widget;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHandle)
          const AppSheetHandle()
        else
          SizedBox(height: tokens.gapXl),
        if (inner) SheetPageHeader(title: title, goesBack: widget.goesBack),
        Flexible(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (notification) => _track(notification.metrics),
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (notification) => _track(notification.metrics),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  tokens.gapXl,
                  inner || !showHandle ? 0 : tokens.gapMd,
                  tokens.gapXl,
                  inner && message == null && body == null ? 0 : tokens.gapLg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (icon != null && !inner) ...[
                      StateBadge(icon: icon, failure: error),
                      SizedBox(height: tokens.gapLg),
                    ],
                    if (!inner)
                      Semantics(
                        header: true,
                        child: Text(title, style: promptTitleStyle(context)),
                      ),
                    if (message != null) ...[
                      if (!inner) SizedBox(height: tokens.gapSm),
                      Text(message, style: promptMessageStyle(context)),
                    ],
                    if (body != null) ...[
                      if (!inner || message != null)
                        SizedBox(height: tokens.gapXl),
                      body,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: _more
              ? Theme.of(context).colorScheme.outlineVariant
              : Colors.transparent,
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.gapXl,
            tokens.gapSm,
            tokens.gapXl,
            tokens.gapLg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (footer != null) ...[
                footer,
                if (actions.isNotEmpty) SizedBox(height: tokens.gapLg),
              ],
              if (actions.isNotEmpty) AppDialogActionStack(actions: actions),
            ],
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: content,
        ),
      ),
    );
  }
}

/// Opens a [PromptSheet] from the root navigator. A sheet that is not
/// [dismissible] ignores the scrim, a drag and the back gesture.
Future<T?> showPromptSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
}) => showAppModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  isDismissible: dismissible,
  enableDrag: dismissible,
  useRootNavigator: true,
  builder: (context) => PopScope(
    canPop: dismissible,
    child: Builder(builder: builder),
  ),
);

/// The task bar (the wave in Material, flat in Mornye), then what is done at
/// the start and the percent at the end in plain numbers. A null [value]
/// runs the bar without a percent.
class PromptProgress extends StatelessWidget {
  const PromptProgress({
    super.key,
    this.value,
    this.label,
    this.detail,
    this.semanticsLabel,
  });

  final double? value;

  /// What is done so far, such as "12.4 / 48.0 MB" or "9 / 24".
  final String? label;

  /// A second line, such as the item in hand; cut to one line.
  final String? detail;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final value = this.value;
    final label = this.label;
    final detail = this.detail;
    final percent = value == null
        ? null
        : '${(value.clamp(0.0, 1.0) * 100).floor()}%';
    const figures = [FontFeature.tabularFigures()];
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontFeatures: figures,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppProgressIndicator.linear(
          value: value,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
          trackColor: colorScheme.surfaceContainerHighest,
          semanticsLabel: semanticsLabel,
          semanticsValue: percent,
        ),
        SizedBox(height: tokens.gapSm),
        Row(
          children: [
            Expanded(
              child: Text(
                label ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: quiet,
              ),
            ),
            if (percent != null) ...[
              SizedBox(width: tokens.gapMd),
              Text(
                percent,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: figures,
                ),
              ),
            ],
          ],
        ),
        if (detail != null && detail.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: tokens.gapXs),
            child: Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: quiet,
            ),
          ),
      ],
    );
  }
}

/// A one-line problem report above a prompt's actions, read out when it
/// appears.
class PromptNotice extends StatelessWidget {
  const PromptNotice(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.error,
        ),
      ),
    );
  }
}
