part of 'files_settings_page.dart';

const _reorganizeExampleCount = 3;

/// Re-applies the folder and filename rules to tracks already on disk:
/// plan → confirm (with sample moves) → move with progress → summary. In the
/// Material style they are the pages of one sheet.
Future<void> _reorganizeExistingDownloads(
  BuildContext context,
  WidgetRef ref,
) async {
  final queue = ref.read(downloadQueueProvider.notifier);
  if (queue.hasActiveDownloads) {
    showAppSnackBar(context, content: Text(context.l10n.reorganizeLibraryBusy));
    return;
  }
  if (materialRefreshedLayout(context)) {
    await SheetFlow.run(
      context,
      (flow) => _reorganizeInPages(context, ref, flow),
    );
    return;
  }

  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(
    showAppDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ReorganizeScanningDialog(),
    ),
  );
  LibraryReorganizationPlan? plan;
  Object? planError;
  try {
    plan = await queue.planLibraryReorganization();
  } catch (e) {
    planError = e;
  }
  if (navigator.mounted) navigator.pop();
  if (!context.mounted) return;

  if (plan == null) {
    _sayReorganizeFailed(context, planError ?? 'unknown');
    return;
  }
  final ready = plan;

  if (ready.isEmpty) {
    await showAppDialog<void>(
      context: context,
      builder: (ctx) => AppAlertDialog(
        title: Text(ctx.l10n.reorganizeLibraryNothingTitle),
        content: Text(_nothingToReorganize(ctx.l10n, ready)),
        actions: [
          AppDialogAction(
            filled: true,
            isDefault: true,
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.l10n.dialogDone),
          ),
        ],
      ),
    );
    return;
  }

  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (ctx) => AppAlertDialog(
      title: Text(ctx.l10n.reorganizeLibraryConfirmTitle(ready.moves.length)),
      content: SingleChildScrollView(child: _ReorganizePlan(plan: ready)),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(ctx.l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: true,
          isDefault: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ctx.l10n.reorganizeLibraryConfirmAction),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  await _moveExistingDownloads(context, ref, ready);
}

/// Whether the files are being read, which shows only once it takes longer
/// than a moment: a second tap meanwhile starts nothing.
var _planning = false;

Future<void> _reorganizeInPages(
  BuildContext context,
  WidgetRef ref,
  SheetFlow flow,
) async {
  final l10n = context.l10n;
  final queue = ref.read(downloadQueueProvider.notifier);
  final LibraryReorganizationPlan? plan;
  if (_planning) return;
  _planning = true;
  try {
    plan = await flow.wait(
      queue.planLibraryReorganization(),
      title: l10n.reorganizeLibraryTitle,
      label: l10n.reorganizeLibraryScanning,
    );
  } catch (error) {
    if (context.mounted) _sayReorganizeFailed(context, error);
    return;
  } finally {
    _planning = false;
  }
  if (plan == null || !context.mounted) return;
  final ready = plan;
  if (ready.isEmpty) {
    await flow.step<void>((_) => _NothingToReorganizePage(plan: ready)).ask();
    return;
  }
  final confirmed = await flow
      .step<bool>(
        (_) => SheetQuestionPage(
          title: l10n.reorganizeLibraryConfirmTitle(ready.moves.length),
          content: _ReorganizePlan(plan: ready),
          confirmLabel: l10n.reorganizeLibraryConfirmAction,
          cancelLabel: l10n.dialogCancel,
          removes: false,
        ),
      )
      .ask();
  if (confirmed != true || !context.mounted) return;
  await _moveExistingDownloads(context, ref, ready, flow: flow);
}

void _sayReorganizeFailed(BuildContext context, Object error) =>
    showAppSnackBar(
      context,
      content: Text(
        context.l10n.reorganizeLibraryFailed(context.friendlyError(error)),
      ),
    );

Future<void> _moveExistingDownloads(
  BuildContext context,
  WidgetRef ref,
  LibraryReorganizationPlan ready, {
  SheetFlow? flow,
}) async {
  // Read up front: the page may be closed while files are still moving.
  final queue = ref.read(downloadQueueProvider.notifier);
  final history = ref.read(downloadHistoryProvider.notifier);
  final library = ref.read(localLibraryProvider.notifier);
  final collections = ref.read(libraryCollectionsProvider.notifier);
  final navigator = Navigator.of(context, rootNavigator: true);
  final l10n = context.l10n;
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    var told = false;
    final message = await BatchProgressDialog.run(
      context: context,
      title: l10n.reorganizeLibraryMoving,
      total: ready.moves.length,
      icon: Icons.drive_file_move_outlined,
      canMinimize: true,
      single: true,
      flow: flow,
      onTold: () => told = true,
      action: (work) async {
        final result = await queue.applyLibraryReorganization(
          ready,
          isCancelled: () => work.cancelled,
          onProgress: (done, move) =>
              work.update(current: done, detail: move.trackName),
        );
        await history.reloadFromStorage();
        await library.reloadFromStorage();
        await collections.reloadFromDatabase();
        container.invalidate(playbackResumeProvider);
        work.incomplete = result.failed + result.missing > 0;
        work.failed = result.moved == 0 && work.incomplete;
        return work.summary = reorganizeLibraryResultMessage(
          l10n,
          result,
          ready.moves.length,
        );
      },
    );
    if (!told && navigator.mounted) {
      showAppSnackBar(navigator.context, content: Text(message));
    }
  } catch (error) {
    if (context.mounted) _sayReorganizeFailed(context, error);
  }
}

/// The snackbar after moving files; a cancelled run says it stopped.
@visibleForTesting
String reorganizeLibraryResultMessage(
  AppLocalizations l10n,
  LibraryReorganizationResult result,
  int total,
) {
  final failed = result.failed + result.missing;
  if (result.cancelled) {
    return l10n.reorganizeLibraryStopped(result.moved, total, failed);
  }
  return failed == 0
      ? l10n.reorganizeLibraryDone(result.moved, total)
      : l10n.reorganizeLibraryDoneWithFailures(result.moved, total, failed);
}

String _nothingToReorganize(
  AppLocalizations l10n,
  LibraryReorganizationPlan plan,
) => [
  l10n.reorganizeLibraryNothingMessage(plan.alreadyOrganized),
  if (plan.outsideDownloadFolder > 0)
    l10n.reorganizeLibraryOutsideFolder(plan.outsideDownloadFolder),
  if (plan.missing > 0) l10n.reorganizeLibraryMissing(plan.missing),
  if (plan.untagged > 0) l10n.reorganizeLibraryUntagged(plan.untagged),
].join('\n\n');

class _NothingToReorganizePage extends StatelessWidget {
  const _NothingToReorganizePage({required this.plan});

  final LibraryReorganizationPlan plan;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final tokens = context.tokens;
    return AppBottomSheet(
      title: l10n.reorganizeLibraryNothingTitle,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(tokens.gapXl, 0, tokens.gapXl, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _nothingToReorganize(l10n, plan),
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: tokens.gapLg),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.dialogDone),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReorganizeScanningDialog extends StatelessWidget {
  const _ReorganizeScanningDialog();

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AppAlertDialog(
        content: Row(
          children: [
            const AppLoadingIndicator(size: 28),
            const SizedBox(width: 20),
            Expanded(child: Text(context.l10n.reorganizeLibraryScanning)),
          ],
        ),
      ),
    );
  }
}

/// Some of the moves and what to know about the rest.
class _ReorganizePlan extends StatelessWidget {
  const _ReorganizePlan({required this.plan});

  final LibraryReorganizationPlan plan;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final examples = plan.moves.take(_reorganizeExampleCount).toList();
    final remaining = plan.moves.length - examples.length;
    final pathStyle = theme.textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      color: colorScheme.onSurfaceVariant,
    );
    final arrowSize = MediaQuery.textScalerOf(
      context,
    ).scale(pathStyle?.fontSize ?? 12);
    final notes = <String>[
      if (plan.alreadyOrganized > 0)
        l10n.reorganizeLibraryAlreadyOrganized(plan.alreadyOrganized),
      if (plan.outsideDownloadFolder > 0)
        l10n.reorganizeLibraryOutsideFolder(plan.outsideDownloadFolder),
      if (plan.missing > 0) l10n.reorganizeLibraryMissing(plan.missing),
      if (plan.untagged > 0) l10n.reorganizeLibraryUntagged(plan.untagged),
      l10n.reorganizeLibraryScanHint,
    ];
    final warnings = <String>[
      if (plan.keepsPlaylistFolders) l10n.reorganizeLibraryKeepsPlaylistFolders,
      if (plan.dropsPlaylistFolders) l10n.reorganizeLibraryDropsPlaylistFolders,
      if (plan.safMode) l10n.reorganizeLibrarySafNote,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.reorganizeLibraryConfirmMessage),
        const SizedBox(height: 16),
        Text(l10n.reorganizeLibraryExamples, style: theme.textTheme.labelLarge),
        for (final move in examples)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(move.sourceDisplayPath, style: pathStyle),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Mirrors in right-to-left layouts, unlike a text arrow.
                    AppIcon(
                      context.isMornye
                          ? mornyeArrowForward
                          : Icons.arrow_forward_rounded,
                      size: arrowSize,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        move.targetDisplayPath,
                        style: pathStyle?.copyWith(color: colorScheme.primary),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (remaining > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l10n.reorganizeLibraryMoreChanges(remaining),
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final note in notes) ...[
          const SizedBox(height: 12),
          Text(note, style: theme.textTheme.bodySmall),
        ],
        for (final warning in warnings)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(
                  Icons.info_outline,
                  size: 16,
                  color: colorScheme.tertiary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(warning, style: theme.textTheme.bodySmall),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
