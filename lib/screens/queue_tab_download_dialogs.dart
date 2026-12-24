part of 'queue_tab.dart';

extension _QueueTabDownloadDialogs on _QueueTabState {
  Future<void> _confirmCancelDownload(
    BuildContext context,
    DownloadItem item,
  ) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppAlertDialog(
        title: Text(context.l10n.cancelDownloadTitle),
        content: Text(context.l10n.cancelDownloadContent(item.track.name)),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.cancelDownloadKeep),
          ),
          AppDialogAction(
            isDestructive: true,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.l10n.dialogCancel),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      // cancelItem (not dismissItem): the item stays in the queue as
      // cancelled so it can be retried without re-searching the track.
      ref.read(downloadQueueProvider.notifier).cancelItem(item.id);
    }
  }

  Future<void> _showDownloadErrorDialog(
    BuildContext context,
    DownloadItem item,
  ) async {
    final colorScheme = Theme.of(context).colorScheme;
    final isRateLimit = item.errorType == DownloadErrorType.rateLimit;
    final isCancelled = item.status == DownloadStatus.skipped;
    final errorMessage = _downloadErrorForDisplay(item);
    final isFolderAccessLost = _requiresFolderReselection(item);
    final title = isCancelled
        ? context.l10n.queueCancelledTitle
        : isRateLimit
        ? context.l10n.queueRateLimitTitle
        : context.l10n.updateDownloadFailed;
    final message = isCancelled
        ? context.l10n.queueCancelledMessage
        : isRateLimit
        ? context.l10n.queueRateLimitMessage
        : (errorMessage.trim().isNotEmpty
              ? _localizedDownloadError(context, errorMessage)
              : context.l10n.updateDownloadFailed);
    final action = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AppAlertDialog(
        // Material opens the report with the prompt badge.
        icon: !materialRefreshedLayout(context)
            ? null
            : isCancelled
            ? const AppIcon(Icons.cancel_outlined)
            : AppIcon(Icons.error_outline_rounded, color: colorScheme.error),
        title: Text(title),
        content: SingleChildScrollView(
          // Reads the theme under the dialog, whose text is smaller on a
          // Mornye computer.
          child: Builder(
            builder: (inner) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.track.name,
                  style: Theme.of(
                    inner,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                SelectableText(
                  message,
                  style: Theme.of(inner).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
        actions: [
          AppDialogAction(
            isDestructive: true,
            onPressed: () => Navigator.of(ctx).pop('remove'),
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            child: Text(context.l10n.dialogRemove),
          ),
          AppDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.l10n.dialogCancel),
          ),
          if (isFolderAccessLost)
            AppDialogAction(
              filled: true,
              onPressed: () => Navigator.of(ctx).pop('reselect'),
              child: Text(context.l10n.downloadFolderReselect),
            )
          else
            AppDialogAction(
              filled: true,
              onPressed: () => Navigator.of(ctx).pop('retry'),
              child: Text(context.l10n.dialogRetry),
            ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'retry') {
      ref.read(downloadQueueProvider.notifier).retryItem(item.id);
    } else if (action == 'remove') {
      ref.read(downloadQueueProvider.notifier).removeItem(item.id);
    } else if (action == 'reselect') {
      final reselected = await _reselectDownloadFolder();
      if (reselected && mounted) {
        ref.read(downloadQueueProvider.notifier).retryItem(item.id);
      }
    }
  }

  /// Reopen the platform folder picker to restore download folder access,
  /// then persist the new location. Returns true when a folder was saved.
  Future<bool> _reselectDownloadFolder() async {
    if (isDesktopPlatform) {
      String? picked;
      final title = context.l10n.setupDownloadLocationTitle;
      try {
        picked = await pickDesktopDirectoryPath(
          dialogTitle: title,
          initialDirectory: await resolveDesktopPickerInitialDirectory(
            ref.read(settingsProvider).downloadDirectory,
          ),
        );
      } catch (e) {
        if (mounted) {
          showAppSnackBar(
            context,
            content: Text(
              context.l10n.snackbarFolderPickerFailed(context.friendlyError(e)),
            ),
          );
        }
        return false;
      }
      if (picked == null || picked.isEmpty || !mounted) return false;
      await ref.read(settingsProvider.notifier).useAppFolderStorage(picked);
      return true;
    }
    if (Platform.isAndroid) {
      return pickAndStoreSafDownloadTree(ref);
    }
    if (Platform.isIOS) {
      IosPickedDirectory? picked;
      try {
        picked = await PlatformBridge.pickIosDirectory();
      } catch (e) {
        if (mounted) {
          showAppSnackBar(
            context,
            content: Text(
              context.l10n.snackbarFolderPickerFailed(context.friendlyError(e)),
            ),
          );
        }
        return false;
      }
      if (picked == null || !mounted) return false;
      final problem = validateIosPath(picked.path, bookmark: picked.bookmark);
      if (problem != null) {
        if (mounted) {
          showAppSnackBar(
            context,
            content: Text(problem.message(context.l10n)),
          );
        }
        return false;
      }
      ref
          .read(settingsProvider.notifier)
          .setDownloadDirectory(picked.path, iosBookmark: picked.bookmark);
      return true;
    }
    return false;
  }
}
