import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/batch_work.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';
import 'package:mornye/widgets/picture_sheet/songs_picture.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow, SheetPageScope;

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
/// Material shows a [PictureSheet] instead of this dialog.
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

  /// Runs [action] behind the dialog. With a [flow] it is a page of its sheet
  /// instead, and closing that sheet leaves the work running, which [onHide]
  /// hears once.
  ///
  /// With [onTold] a Material sheet still open at the end says itself how it
  /// went, from the work's summary, and this completes once it was read. The
  /// caller then has no message to show, which is what [onTold] is told.
  static Future<T> run<T>({
    required BuildContext context,
    required String title,
    required int total,
    required Future<T> Function(BatchWork work) action,
    VoidCallback? onCancel,
    bool canMinimize = false,
    bool single = false,
    IconData icon = Icons.transform,
    SheetFlow? flow,
    VoidCallback? onHide,
    VoidCallback? onTold,
  }) {
    final job = _BatchJob(
      context,
      title: title,
      total: total,
      icon: icon,
      single: single,
      canMinimize: canMinimize,
      onCancel: onCancel,
      onHide: onHide,
      onTold: onTold,
    );
    if (flow == null || !materialRefreshedLayout(context)) {
      job.open();
      return job.start(action);
    }
    final result = job.start(action);
    if (!flow.isOpen) job.minimize();
    return flow.work(
      result,
      title: title,
      label: title,
      page: (_) => _BatchProgressPage(job: job, flow: flow, lookup: false),
    );
  }

  /// As [run], for a search the next page of [flow] shows. Null once it was
  /// given up: Cancel and Back both lead to the page before. With the sheet
  /// closed the search goes on, and [flow] is no longer open with its result.
  static Future<T?> find<T extends Object>({
    required BuildContext context,
    required SheetFlow flow,
    required String title,
    required int total,
    required Future<T?> Function(BatchWork work) action,
    VoidCallback? onCancel,
    VoidCallback? onHide,
    IconData icon = Icons.manage_search,
  }) async {
    if (!materialRefreshedLayout(context)) {
      return run<T?>(
        context: context,
        title: title,
        total: total,
        action: action,
        onCancel: onCancel,
        icon: icon,
      );
    }
    final job = _BatchJob(
      context,
      title: title,
      total: total,
      icon: icon,
      canMinimize: true,
      onCancel: onCancel,
      onHide: onHide,
    );
    final result = job.start(action);
    final found = await flow.wait<T?>(
      Future.any([result, job.stopped.then((_) => null)]),
      title: title,
      label: title,
      page: (_) => _BatchProgressPage(job: job, flow: flow, lookup: true),
    );
    if (found != null || job.over) return found;
    if (flow.isOpen) {
      job
        ..leave = null
        ..work.cancel();
      result.ignore();
      return null;
    }
    job.minimize();
    return result;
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
    final item = widget._progressNotifier.value.detail ?? '';
    // Its line keeps its room until the first item starts.
    final detail = item.isEmpty ? ' ' : item;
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
                Icon(
                  context.adaptiveIcon(widget.icon),
                  color: colorScheme.primary,
                  size: 24,
                ),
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
          const SizedBox(height: 12),
          _bar(context, progress),
        ],
      ),
      actions: actions,
    );
  }
}

/// One run: its work, what shows it now, and its row in the Library while
/// nothing else does.
class _BatchJob {
  _BatchJob(
    BuildContext context, {
    required this.title,
    required this.total,
    required this.icon,
    this.canMinimize = false,
    bool single = false,
    VoidCallback? onCancel,
    this.onHide,
    this.onTold,
  }) : _navigator = Navigator.of(context, rootNavigator: true) {
    work = BatchWork(
      title: title,
      total: total,
      single: single,
      l10n: context.l10n,
      onProgress: (current, detail) =>
          progress.value = _BatchProgress(current: current, detail: detail),
      onCancel: () {
        close();
        leave?.call();
        _stopped.complete();
        onCancel?.call();
      },
    );
  }

  final NavigatorState _navigator;
  final String title;
  final int total;
  final IconData icon;
  final bool canMinimize;

  /// Told when the work first goes on without its sheet.
  VoidCallback? onHide;
  final VoidCallback? onTold;
  final progress = ValueNotifier(const _BatchProgress());

  /// How it went, once the sheet that is still open says so.
  final outcome = ValueNotifier<String?>(null);
  final _read = Completer<void>();

  /// Whether a [_BatchSheet] shows it.
  bool shown = false;
  late final BatchWork work;

  /// Set by the page of a sheet: the way out of it after Cancel.
  VoidCallback? leave;
  final _stopped = Completer<void>();
  Route<Object?>? _dialog;
  bool _opened = false;
  bool _finished = false;

  Future<void> get stopped => _stopped.future;
  bool get over => _finished || work.cancelled;

  Future<T> start<T>(Future<T> Function(BatchWork work) action) async {
    try {
      final result = await work.run(() => action(work));
      _finished = true;
      _forget();
      await _tell();
      return result;
    } finally {
      _finished = true;
      _forget();
      close();
    }
  }

  /// Leaves the word to the sheet, if one is open and all went well.
  Future<void> _tell() async {
    final summary = work.summary;
    final onTold = this.onTold;
    if (onTold == null ||
        summary == null ||
        !shown ||
        work.cancelled ||
        work.failed ||
        work.incomplete) {
      return;
    }
    onTold();
    outcome.value = summary;
    await _read.future;
  }

  /// Its outcome was read, or the sheet is gone.
  void read() {
    if (_finished && !_read.isCompleted) _read.complete();
  }

  void close() {
    final route = _dialog;
    _dialog = null;
    if (route == null || !_navigator.mounted || !route.isActive) return;
    if (route.isCurrent) {
      _navigator.pop();
    } else {
      _navigator.removeRoute(route);
    }
  }

  void _forget() {
    if (_minimized.value.containsKey(work)) {
      _minimized.value = {..._minimized.value}..remove(work);
    }
  }

  void minimize() {
    if (over || _minimized.value.containsKey(work)) return;
    close();
    onHide?.call();
    onHide = null;
    _minimized.value = {
      ..._minimized.value,
      work: (progress: progress, open: open, icon: icon),
    };
  }

  void open() {
    if (over || !_navigator.mounted || _dialog != null || _opened) return;
    _forget();
    if (materialRefreshedLayout(_navigator.context)) {
      _opened = true;
      unawaited(
        showPictureSheet<void>(
          context: _navigator.context,
          dismissible: canMinimize,
          builder: (context) {
            _dialog = ModalRoute.of(context);
            // It was over before the sheet could open.
            if (over && outcome.value == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) => close());
            }
            return _BatchSheet(
              job: this,
              onHide: canMinimize ? minimize : null,
            );
          },
        ).then((_) {
          _dialog = null;
          _opened = false;
          read();
          if (canMinimize) minimize();
        }),
      );
      return;
    }
    final route = appDialogRoute<void>(
      context: _navigator.context,
      navigator: _navigator,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: BatchProgressDialog._(
          title: title,
          total: total,
          icon: icon,
          onCancel: work.cancel,
          onMinimize: canMinimize ? minimize : null,
          progressNotifier: progress,
        ),
      ),
    );
    _dialog = route;
    unawaited(_navigator.push(route));
  }
}

/// A batch as a page of a [SheetFlow].
class _BatchProgressPage extends StatefulWidget {
  const _BatchProgressPage({
    required this.job,
    required this.flow,
    required this.lookup,
  });

  final _BatchJob job;
  final SheetFlow flow;

  /// Whether Back gives it up. What is written has no way back.
  final bool lookup;

  @override
  State<_BatchProgressPage> createState() => _BatchProgressPageState();
}

class _BatchProgressPageState extends State<_BatchProgressPage> {
  SheetPageScope? _scope;

  @override
  void initState() {
    super.initState();
    widget.job.leave = _leave;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = SheetPageScope.of(context);
  }

  @override
  void dispose() {
    final job = widget.job;
    if (job.leave == _leave) job.leave = null;
    // The sheet was closed over it: the Library keeps the way back.
    WidgetsBinding.instance.addPostFrameCallback((_) => job.minimize());
    super.dispose();
  }

  void _leave() {
    if (!mounted || !widget.flow.isOpen) return;
    final scope = _scope;
    if (widget.lookup && scope != null && scope.depth > 0) {
      scope.pages.back();
    } else {
      widget.flow.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    return _BatchSheet(
      job: widget.job,
      lookup: widget.lookup,
      onHide: widget.flow.close,
    );
  }
}

/// The songs of a [_BatchJob] going by, with the count, the one in hand and
/// the ways out: letting it go on without the sheet, or stopping it. At the
/// end it may say how it went.
class _BatchSheet extends StatefulWidget {
  const _BatchSheet({
    required this.job,
    required this.onHide,
    this.lookup = false,
  });

  final _BatchJob job;

  /// Null keeps the sheet until the work is over.
  final VoidCallback? onHide;
  final bool lookup;

  @override
  State<_BatchSheet> createState() => _BatchSheetState();
}

class _BatchSheetState extends State<_BatchSheet> {
  @override
  void initState() {
    super.initState();
    widget.job.shown = true;
  }

  @override
  void dispose() {
    widget.job
      ..shown = false
      ..read();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    return ListenableBuilder(
      listenable: Listenable.merge([job.progress, job.outcome]),
      builder: (context, _) {
        final l10n = context.l10n;
        final onHide = widget.onHide;
        final outcome = job.outcome.value;
        final now = job.progress.value;
        final done = math.max(0, now.current - 1);
        final detail = now.detail ?? '';
        return PictureSheet(
          canClose: onHide != null,
          picture: SongsPicture(current: done, total: job.total),
          moment: outcome == null ? SheetMoment.working : SheetMoment.done,
          words: outcome == null
              ? SheetWords(
                  id: job,
                  title: job.title,
                  // Its line keeps its room until the first item starts.
                  text: detail.isEmpty ? ' ' : detail,
                  textLines: 1,
                  body: SheetProgress(
                    value: _fraction(now.current, job.total),
                    label: job.total > 1
                        ? l10n.liveActivityOf('$done', '${job.total}')
                        : null,
                    semanticsLabel: job.title,
                  ),
                  actions: [
                    if (onHide != null)
                      SheetAction(
                        l10n.batchRunInBackground,
                        onHide,
                        tone: SheetActionTone.tonal,
                      ),
                    SheetAction.quiet(
                      widget.lookup ? l10n.dialogCancel : l10n.actionStop,
                      job.work.cancel,
                    ),
                  ],
                )
              : SheetWords(
                  id: outcome,
                  title: l10n.batchAllDone,
                  text: outcome,
                  actions: [SheetAction(l10n.dialogDone, job.read)],
                ),
        );
      },
    );
  }
}
