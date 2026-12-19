import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/batch_work.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/settings_group.dart';

class _BatchProgress {
  final int current;
  final String? detail;
  const _BatchProgress({this.current = 0, this.detail});
}

typedef _Minimized = ({
  ValueNotifier<_BatchProgress> progress,
  VoidCallback open,
  IconData icon,
});
final _minimized = ValueNotifier(<BatchWork, _Minimized>{});

/// A permanent way back to a minimized job from Library, including when
/// notifications are disabled or the app is running on a desktop.
class MinimizedBatchList extends StatelessWidget {
  const MinimizedBatchList({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _minimized,
    builder: (context, jobs, _) {
      if (jobs.isEmpty) return const SizedBox.shrink();
      final entries = jobs.entries.toList();
      return ListenableBuilder(
        listenable: Listenable.merge([
          for (final entry in entries) entry.value.progress,
        ]),
        // One group, as a settings list: the row's chevron opens the dialog.
        builder: (context, _) => SettingsGroup(
          children: [
            for (final (index, MapEntry(key: work, value: job))
                in entries.indexed)
              SettingsItem(
                key: ObjectKey(work),
                icon: job.icon,
                showIconInMornye: true,
                title: work.title,
                footer: _BatchRowProgress(
                  progress: job.progress.value,
                  total: work.total,
                ),
                showDivider: index < entries.length - 1,
                onTap: job.open,
              ),
          ],
        ),
      );
    },
  );
}

/// Done items over all, or null while the first one is still running.
double? _fraction(int current, int total) =>
    total > 0 && current > 1 ? (current - 1) / total : null;

/// The thin bar of each style: wavy in a Material dialog, flat in a row as
/// other progress rows are, a capsule in Mornye.
Widget _bar(
  BuildContext context,
  double? value, {
  double height = 6,
  bool wavy = true,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  if (context.isMornye) {
    return AppProgressIndicator.linear(
      value: value,
      trackColor: colorScheme.onSurface.withValues(alpha: 0.1),
      minHeight: height,
      borderRadius: BorderRadius.circular(height / 2),
      wavy: false,
    );
  }
  return ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: AppProgressIndicator.linear(
      value: value,
      trackColor: colorScheme.surfaceContainerHighest,
      minHeight: height,
      wavy: wavy,
    ),
  );
}

/// A minimized job's bar, then its count and current item on one line.
class _BatchRowProgress extends StatelessWidget {
  const _BatchRowProgress({required this.progress, required this.total});

  final _BatchProgress progress;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = progress.detail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bar(
          context,
          _fraction(progress.current, total),
          height: 4,
          wavy: false,
        ),
        const SizedBox(height: 6),
        Text(
          [
            '${progress.current} / $total',
            if (detail != null && detail.isNotEmpty) detail,
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style:
              (context.isMornye
                      ? theme.textTheme.bodySmall
                      : theme.textTheme.bodyMedium)
                  ?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
        ),
      ],
    );
  }
}

/// Each run owns its dialog and progress. A job finishing in the background
/// must never dismiss another screen or change another job's counter.
class BatchProgressDialog extends StatefulWidget {
  final String title;
  final int total;
  final IconData icon;
  final VoidCallback onCancel;
  final VoidCallback? onMinimize;
  final ValueNotifier<_BatchProgress> _progressNotifier;

  // ignore: prefer_const_constructors_in_immutables
  BatchProgressDialog._({
    required this.title,
    required this.total,
    required this.icon,
    required this.onCancel,
    required this.onMinimize,
    required ValueNotifier<_BatchProgress> progressNotifier,
  }) : _progressNotifier = progressNotifier;

  static Future<T> run<T>({
    required BuildContext context,
    required String title,
    required int total,
    required Future<T> Function(BatchWork work) action,
    VoidCallback? onCancel,
    bool canMinimize = false,
    bool single = false,
    IconData icon = Icons.transform,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final l10n = context.l10n;
    final notifier = ValueNotifier(const _BatchProgress());
    Route<void>? dialog;
    var finished = false;
    void close() {
      final route = dialog;
      dialog = null;
      if (route == null || !navigator.mounted || !route.isActive) return;
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }

    final work = BatchWork(
      title: title,
      total: total,
      single: single,
      l10n: l10n,
      onProgress: (current, detail) =>
          notifier.value = _BatchProgress(current: current, detail: detail),
      onCancel: () {
        close();
        onCancel?.call();
      },
    );

    void forget() {
      if (_minimized.value.containsKey(work)) {
        _minimized.value = {..._minimized.value}..remove(work);
      }
    }

    void open() {
      if (work.cancelled || finished || !navigator.mounted || dialog != null) {
        return;
      }
      forget();
      void minimize() {
        if (finished || work.cancelled) return;
        close();
        _minimized.value = {
          ..._minimized.value,
          work: (progress: notifier, open: open, icon: icon),
        };
      }

      final route = appDialogRoute<void>(
        context: navigator.context,
        navigator: navigator,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: BatchProgressDialog._(
            title: title,
            total: total,
            icon: icon,
            onCancel: work.cancel,
            onMinimize: canMinimize ? minimize : null,
            progressNotifier: notifier,
          ),
        ),
      );
      dialog = route;
      unawaited(navigator.push(route));
    }

    open();
    try {
      return await work.run(() => action(work));
    } finally {
      finished = true;
      forget();
      close();
    }
  }

  @override
  State<BatchProgressDialog> createState() => _BatchProgressDialogState();
}

class _BatchProgressDialogState extends State<BatchProgressDialog> {
  @override
  void initState() {
    super.initState();
    widget._progressNotifier.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget._progressNotifier.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final current = widget._progressNotifier.value.current;
    final detail = widget._progressNotifier.value.detail;
    final progress = _fraction(current, widget.total);
    // Running on is the expected choice, so it takes the confirm emphasis:
    // the end of a Material dialog, first in a Mornye alert.
    final actions = [
      AppDialogAction(
        onPressed: widget.onCancel,
        child: Text(context.l10n.dialogCancel),
      ),
      if (widget.onMinimize != null)
        AppDialogAction(
          filled: true,
          onPressed: widget.onMinimize,
          child: Text(context.l10n.batchRunInBackground),
        ),
    ];

    // A Material phone prompt: the badge, the title, the flat bar with the
    // count and percent, and the actions stacked at the foot.
    if (materialPhoneLayout(context)) {
      return AppAlertDialog(
        icon: AppIcon(widget.icon),
        title: Text(widget.title),
        content: Padding(
          padding: EdgeInsets.only(top: context.tokens.gapSm),
          child: PromptProgress(
            value: progress,
            label: '$current / ${widget.total}',
            detail: detail,
            semanticsLabel: widget.title,
          ),
        ),
        actions: actions,
      );
    }

    if (context.isMornye) {
      // An alert, on a phone and a computer: the title, a thin bar, then the
      // count and the current item in gray.
      final gray = isDesktopPlatform
          ? null
          : textTheme.bodyMedium?.copyWith(
              fontSize: 15,
              color: colorScheme.onSurfaceVariant,
            );
      return AppAlertDialog(
        title: Text(widget.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _bar(context, progress),
            const SizedBox(height: 8),
            Text(
              '$current / ${widget.total}',
              style: (gray ?? const TextStyle()).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (detail != null && detail.isNotEmpty)
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: gray,
              ),
          ],
        ),
        actions: actions,
      );
    }

    return AppAlertDialog(
      backgroundColor: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AppProgressIndicator.circular(
                  value: progress,
                  strokeWidth: 4,
                  trackColor: colorScheme.surfaceContainerHighest,
                ),
                Icon(widget.icon, color: colorScheme.primary, size: 24),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            widget.title,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            '$current / ${widget.total}',
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (detail != null && detail.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              detail,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 12),
          _bar(context, progress),
        ],
      ),
      actions: actions,
    );
  }
}
