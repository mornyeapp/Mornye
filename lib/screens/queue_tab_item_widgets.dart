part of 'queue_tab.dart';

class _DismissQueueItemIntent extends Intent {
  const _DismissQueueItemIntent();
}

final _libraryRowDateFormats = <(String, bool), DateFormat>{};

/// A Material phone or tablet: boxed dense song rows, the phone's grid
/// cells and plain section headers. A computer keeps its pointer layouts.
bool _touchLibrary(BuildContext context) =>
    materialRefreshedLayout(context) && !isDesktopPlatform;

/// A Material computer: pointer layouts, sized for a wide pane.
bool _computerLibrary(BuildContext context) =>
    materialRefreshedLayout(context) && isDesktopPlatform;

/// Artists and Genres on a Material computer: two columns from 840, three
/// from 1400. Keep the same section list until a breakpoint changes.
Widget _browseColumns(
  BuildContext context, {
  required Widget Function(BuildContext context, int columns) builder,
}) {
  if (!_computerLibrary(context)) return builder(context, 1);
  return SliverLayoutInfoBuilder<int>(
    select: (constraints) {
      final width = constraints.crossAxisExtent;
      if (width >= 1400) return 3;
      if (width >= 840) return 2;
      return 1;
    },
    builder: builder,
  );
}

/// The striped desktop Songs table's columns, before any are hidden.
const _stripedSongColumns = [
  TrackTableColumn.title,
  TrackTableColumn.duration,
  TrackTableColumn.artist,
  TrackTableColumn.album,
  TrackTableColumn.genre,
  TrackTableColumn.favorite,
  TrackTableColumn.quality,
];

final _songTableSorts = <String, TrackTableSort>{
  'a-z': (column: TrackTableColumn.title, ascending: true),
  'z-a': (column: TrackTableColumn.title, ascending: false),
  for (final column in _stripedSongColumns)
    if (column != TrackTableColumn.title) ...{
      '${column.name}-asc': (column: column, ascending: true),
      '${column.name}-desc': (column: column, ascending: false),
    },
};

/// "May 5, 14:30" in the app language, for the date on a Library row, or
/// "May 5" without the [time].
String libraryRowDate(BuildContext context, DateTime date, {bool time = true}) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  return _libraryRowDateFormats
      .putIfAbsent((locale, time), () {
        final day = DateFormat.MMMd(locale);
        return time ? day.addPattern('Hm', ', ') : day;
      })
      .format(date);
}

extension _QueueTabItemWidgets on _QueueTabState {
  Widget _buildSelectionBottomBar(
    BuildContext context,
    ColorScheme colorScheme,
    List<UnifiedLibraryItem> unifiedItems,
    double bottomPadding,
  ) {
    // Count the selected songs this page lists, the ones the actions reach.
    final selectedItems = _selectedItemsFromAll(unifiedItems);
    final selectedCount = selectedItems.length;
    final allSelected =
        !_hasMoreSelectableTracks &&
        selectedCount == unifiedItems.length &&
        unifiedItems.isNotEmpty;
    final localOnlySelection =
        selectedItems.isNotEmpty &&
        selectedItems.every((item) => item.localItem != null);
    final flacEligibleCount = localOnlySelection
        ? selectedItems
              .where(
                (item) => LocalTrackRedownloadService.isFlacUpgradeEligible(
                  item.localItem!,
                ),
              )
              .length
        : 0;

    return LibraryTrackSelectionBar(
      playbackActions: LibrarySelectionPlaybackActions(
        items: selectedItems,
        onClose: _exitSelectionMode,
      ),
      selectedCount: selectedCount,
      allSelected: allSelected,
      onClose: _exitSelectionMode,
      onToggleSelectAll: () {
        if (allSelected) {
          _exitSelectionMode();
        } else {
          _selectAll(unifiedItems);
        }
      },
      bottomPadding: bottomPadding,
      flacEligibleCount: flacEligibleCount,
      onQueueFlac: () => _queueSelectedLocalAsFlac(unifiedItems),
      onReEnrich: (task) => _reEnrichSelectedFromQueue(unifiedItems, task),
      onConvert: () => _showBatchConvertSheet(context, unifiedItems),
      onReplayGain: ({required remove}) =>
          _runBatchReplayGain(unifiedItems, remove: remove),
      onDelete: () => _deleteSelected(unifiedItems),
    );
  }

  Widget _buildQueueItem(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
  ) {
    final isCompleted = item.status == DownloadStatus.completed;
    final isActive =
        item.status == DownloadStatus.queued ||
        item.status == DownloadStatus.downloading ||
        item.status == DownloadStatus.finalizing;

    Future<bool> confirmRemove() async {
      if (!isActive) return true;
      return await showAppDialog<bool>(
            context: context,
            builder: (ctx) => AppAlertDialog(
              title: Text(context.l10n.cancelDownloadTitle),
              content: Text(
                context.l10n.cancelDownloadContent(item.track.name),
              ),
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
          ) ??
          false;
    }

    Future<void> dismissNow() async {
      if (await confirmRemove() && context.mounted) {
        ref.read(downloadQueueProvider.notifier).dismissItem(item.id);
      }
    }

    return SmoothedProgressScope(
      value: item.progress,
      animate: _shouldAnimateDownloadProgress(context, item),
      child: Shortcuts(
        shortcuts: isDesktopPlatform
            ? const {
                SingleActivator(LogicalKeyboardKey.delete):
                    _DismissQueueItemIntent(),
                SingleActivator(LogicalKeyboardKey.backspace):
                    _DismissQueueItemIntent(),
              }
            : const {},
        child: Actions(
          actions: {
            _DismissQueueItemIntent: CallbackAction<_DismissQueueItemIntent>(
              onInvoke: (_) {
                unawaited(dismissNow());
                return null;
              },
            ),
          },
          child: SwipeDeleteDismissible(
            dismissKey: ValueKey('dismiss_${item.id}'),
            confirmDismiss: isActive ? (_) => confirmRemove() : null,
            onDismissed: (_) {
              ref.read(downloadQueueProvider.notifier).dismissItem(item.id);
            },
            child: context.isMornye && isDesktopPlatform
                ? _buildDesktopQueueRow(context, item, colorScheme)
                : TrackCard(
                    onTap: isCompleted
                        ? songRowTap(
                            ref,
                            openDetails: () => _navigateToMetadataScreen(item),
                            play: () => _playCompletedDownload(item),
                          )
                        : item.status == DownloadStatus.failed ||
                              item.status == DownloadStatus.skipped
                        ? () => _showDownloadErrorDialog(context, item)
                        : null,
                    onLongPress: () => _showDownloadItemMenu(context, item),
                    onContextMenu: (position) => _showDownloadItemMenu(
                      context,
                      item,
                      position: position,
                    ),
                    // Material keeps the hero in place, off until the song is
                    // done, so the cover's ring can leave instead of remounting.
                    leading: isCompleted || materialRefreshedLayout(context)
                        ? HeroMode(
                            enabled: isCompleted,
                            child: Hero(
                              tag: 'cover_${item.id}',
                              transitionOnUserGestures: heroFollowsBackSwipe(
                                context,
                              ),
                              child: _buildCoverArt(item, colorScheme),
                            ),
                          )
                        : _buildCoverArt(item, colorScheme),
                    title: item.track.name,
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClickableArtistName(
                          artistName: item.track.artistName,
                          artistId: item.track.artistId,
                          coverUrl: item.track.coverUrl,
                          extensionId: item.track.source,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        if (item.status == DownloadStatus.downloading) ...[
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              AppIcon(
                                Icons.download_rounded,
                                size: 12,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: _buildDownloadStatus(context, item),
                              ),
                            ],
                          ),
                        ],
                        if (item.status == DownloadStatus.finalizing &&
                            item.preparationStage == 'network_upload') ...[
                          const SizedBox(height: 4),
                          Text(
                            '${context.l10n.networkUploading}${item.bytesTotal > 0 ? ' • ${(100 * item.bytesReceived / item.bytesTotal).round()}%' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: colorScheme.primary),
                          ),
                        ],
                        if (item.status == DownloadStatus.failed) ...[
                          const SizedBox(height: 4),
                          _buildDownloadFailureMessage(
                            context,
                            item,
                            colorScheme,
                          ),
                        ],
                      ],
                    ),
                    trailing: DownloadStateSwitcher(
                      state: item.status,
                      child: _buildActionButtons(context, item, colorScheme),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildDownloadStatus(BuildContext context, DownloadItem item) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );
    // The displayed size and ETA can change between whole percentages.
    // Reuse the text only while the entire formatted line is unchanged.
    Text? previous;
    return SmoothedProgressBuilder(
      builder: (context, progress, _) {
        final label = _formatDownloadStatusLine(
          context,
          item,
          visualProgress: progress,
        );
        final current = previous;
        if (current != null && current.data == label) return current;
        final next = Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        previous = next;
        return next;
      },
    );
  }

  /// A download as a Mornye desktop list row: the status in its own quiet
  /// column and small gray glyphs in place of tonal circles.
  Widget _buildDesktopQueueRow(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
  ) {
    final cover = _buildDesktopCoverArt(item, colorScheme);
    return DesktopDownloadRow(
      cover: item.status == DownloadStatus.completed
          ? Hero(
              tag: 'cover_${item.id}',
              transitionOnUserGestures: heroFollowsBackSwipe(context),
              child: cover,
            )
          : cover,
      title: item.track.name,
      subtitle: ClickableArtistName(
        artistName: item.track.artistName,
        artistId: item.track.artistId,
        coverUrl: item.track.coverUrl,
        extensionId: item.track.source,
        style: TextStyle(
          fontSize: 11,
          height: 14 / 11,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      status: _buildDesktopDownloadStatus(context, item, colorScheme),
      actions: _buildDesktopDownloadActions(context, item, colorScheme),
      moreTooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onMenu: (position) =>
          _showDownloadItemMenu(context, item, position: position),
      onLongPress: () => _showDownloadItemMenu(context, item),
      onTap: switch (item.status) {
        DownloadStatus.completed => songRowTap(
          ref,
          openDetails: () => _navigateToMetadataScreen(item),
          play: () => _playCompletedDownload(item),
        ),
        DownloadStatus.failed ||
        DownloadStatus.skipped => () => _showDownloadErrorDialog(context, item),
        _ => null,
      },
    );
  }

  Widget _buildDesktopCoverArt(DownloadItem item, ColorScheme colorScheme) {
    final placeholder = ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: AppIcon.adaptive(
          Icons.music_note,
          size: 16,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final url = item.track.coverUrl;
    if (url == null) return placeholder;
    return CachedCoverImage(
      imageUrl: url,
      width: DesktopDownloadLayout.cover,
      height: DesktopDownloadLayout.cover,
      memCacheWidth: 102,
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }

  /// The row's status column: a thin bar over the progress line while it
  /// downloads, Waiting in line, or the error once it failed.
  Widget? _buildDesktopDownloadStatus(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
  ) {
    final l10n = context.l10n;
    final gray = TextStyle(
      fontSize: 11,
      height: 14 / 11,
      color: colorScheme.onSurfaceVariant,
    );
    Widget line(String text, {TextStyle? style, int maxLines = 1}) => Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style ?? gray,
    );
    Widget withBar(double value, String text) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopDownloadBar(value: value),
        const SizedBox(height: 5),
        line(text),
      ],
    );
    switch (item.status) {
      case DownloadStatus.downloading:
        return SmoothedProgressBuilder(
          builder: (context, progress, child) => withBar(
            progress,
            _formatDownloadStatusLine(context, item, visualProgress: progress),
          ),
        );
      case DownloadStatus.finalizing:
        final upload = item.preparationStage == 'network_upload';
        final uploaded = upload && item.bytesTotal > 0
            ? item.bytesReceived / item.bytesTotal
            : null;
        return withBar(
          uploaded ?? 1,
          upload
              ? '${l10n.networkUploading}${uploaded == null ? '' : ' • ${(100 * uploaded).round()}%'}'
              : l10n.queueFinalizingDownload,
        );
      case DownloadStatus.queued:
        return line(l10n.desktopDownloadsQueued);
      case DownloadStatus.failed:
        if (item.errorType == DownloadErrorType.rateLimit) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              line(
                l10n.queueRateLimitTitle,
                style: gray.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              line(l10n.queueRateLimitMessage, maxLines: 2),
            ],
          );
        }
        return line(
          _localizedDownloadError(context, _downloadErrorForDisplay(item)),
          style: gray.copyWith(color: colorScheme.error),
          maxLines: 2,
        );
      case DownloadStatus.skipped:
        return line(l10n.queueCancelledTitle);
      case DownloadStatus.completed:
        return null;
    }
  }

  /// Two glyph slots per row, so the buttons line up down the list: the
  /// row's second action (or a blank), then cancel, remove or a state mark.
  List<Widget> _buildDesktopDownloadActions(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
  ) {
    final l10n = context.l10n;
    final notifier = ref.read(downloadQueueProvider.notifier);
    const blank = SizedBox.square(dimension: DesktopDownloadLayout.glyphButton);
    Widget mark(IconData icon, String label, Color color) => Semantics(
      label: label,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: DesktopDownloadLayout.glyphButton,
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
    switch (item.status) {
      case DownloadStatus.queued:
        return [
          Consumer(
            builder: (context, ref, _) {
              // The download next in line has no Download next to offer.
              final isNext = ref.watch(
                downloadQueueProvider.select(
                  (state) => state.queuedItems.firstOrNull?.id == item.id,
                ),
              );
              return isNext
                  ? blank
                  : DesktopDownloadGlyphButton(
                      icon: CupertinoIcons.forward_fill,
                      size: 15,
                      tooltip: l10n.queueDownloadNext,
                      onPressed: () => notifier.downloadNext(item.id),
                    );
            },
          ),
          DesktopDownloadGlyphButton(
            icon: CupertinoIcons.xmark_circle_fill,
            tooltip: l10n.dialogCancel,
            onPressed: () => notifier.cancelItem(item.id),
          ),
        ];
      case DownloadStatus.downloading:
        return [
          blank,
          DesktopDownloadGlyphButton(
            icon: CupertinoIcons.xmark_circle_fill,
            tooltip: l10n.actionStop,
            onPressed: () => notifier.cancelItem(item.id),
          ),
        ];
      case DownloadStatus.finalizing:
        return [
          blank,
          Semantics(
            label: l10n.queueFinalizingDownload,
            child: SizedBox.square(
              dimension: DesktopDownloadLayout.glyphButton,
              child: Center(
                child: SizedBox.square(
                  dimension: 14,
                  child: AppProgressIndicator.circular(
                    strokeWidth: 2,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ];
      case DownloadStatus.completed:
        return [
          blank,
          ValueListenableBuilder<bool>(
            valueListenable: _fileExistsListenable(item.filePath),
            builder: (context, fileExists, _) => fileExists
                ? mark(
                    CupertinoIcons.checkmark_alt_circle_fill,
                    l10n.queueDownloadCompleted,
                    colorScheme.onSurfaceVariant,
                  )
                : mark(
                    CupertinoIcons.exclamationmark_circle_fill,
                    l10n.queueDownloadedFileMissing,
                    colorScheme.error,
                  ),
          ),
        ];
      case DownloadStatus.failed:
      case DownloadStatus.skipped:
        final reselect = _requiresFolderReselection(item);
        return [
          DesktopDownloadGlyphButton(
            icon: reselect
                ? CupertinoIcons.folder_circle_fill
                : CupertinoIcons.arrow_clockwise_circle_fill,
            tooltip: reselect ? l10n.downloadFolderReselect : l10n.dialogRetry,
            onPressed: reselect
                ? () => _showDownloadErrorDialog(context, item)
                : () => notifier.retryItem(item.id),
          ),
          DesktopDownloadGlyphButton(
            icon: CupertinoIcons.xmark_circle_fill,
            tooltip: l10n.dialogRemove,
            onPressed: () => notifier.removeItem(item.id),
          ),
        ];
    }
  }

  bool _requiresFolderReselection(DownloadItem item) =>
      item.status == DownloadStatus.failed &&
      item.networkDownloadFolder.isEmpty &&
      !isExtensionSandboxPathError(item.error) &&
      (item.errorType == DownloadErrorType.permission ||
          item.error == safPermissionLostErrorMessage ||
          item.error == downloadFolderAccessLostErrorMessage);

  /// Preserve folder recovery errors before the model's generic type mapping.
  /// Legacy permission failures also need the picker instead of another retry.
  String _downloadErrorForDisplay(DownloadItem item) {
    final raw = item.error;
    if (raw == safPermissionLostErrorMessage ||
        raw == downloadFolderAccessLostErrorMessage) {
      return raw!;
    }
    if (_requiresFolderReselection(item)) {
      return downloadFolderAccessLostErrorMessage;
    }
    return item.errorMessage;
  }

  /// Download error messages are stored as fixed English sentinels on the
  /// item (so code can match on them); translate the known ones for display.
  String _localizedDownloadError(BuildContext context, String raw) {
    if (raw.startsWith('SERVER_BUSY')) {
      return context.l10n.downloadServerBusy;
    }
    if (raw.contains('CLOCK_SKEW')) {
      return context.l10n.downloadClockSkew;
    }
    if (raw == safPermissionLostErrorMessage) {
      return context.l10n.downloadErrorSafPermissionLost;
    }
    if (raw == downloadFolderAccessLostErrorMessage) {
      return context.l10n.downloadErrorFolderAccessLost;
    }
    if (raw.startsWith(notFoundOnProviderPrefix)) {
      return context.l10n.downloadErrorNotFoundOnProvider(
        raw.substring(notFoundOnProviderPrefix.length),
      );
    }
    return context.friendlyError(
      raw,
      fallback: context.l10n.updateDownloadFailed,
    );
  }

  Widget _buildDownloadFailureMessage(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
  ) {
    if (item.errorType != DownloadErrorType.rateLimit) {
      return Text(
        _localizedDownloadError(context, _downloadErrorForDisplay(item)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(color: colorScheme.error),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: AppIcon(
            Icons.hourglass_top_rounded,
            size: 14,
            color: colorScheme.tertiary,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.l10n.queueRateLimitTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.tertiary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                context.l10n.queueRateLimitMessage,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.tertiary.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCoverArt(DownloadItem item, ColorScheme colorScheme) {
    final coverSize = _queueCoverSize();
    final radius = BorderRadius.circular(8);

    final cover = LocalOrNetworkCoverImage(
      url: item.track.coverUrl ?? '',
      width: coverSize,
      height: coverSize,
      borderRadius: radius,
      placeholder: (_) => TrackCoverPlaceholder(size: coverSize),
    );

    final isDownloading =
        item.status == DownloadStatus.downloading ||
        item.status == DownloadStatus.finalizing;
    final progress = item.progress.clamp(0.0, 1.0);
    final indeterminate =
        item.status == DownloadStatus.finalizing || progress <= 0;
    if (materialRefreshedLayout(context)) {
      // The scrim and ring come and go with the row's control beside them.
      return SizedBox(
        width: coverSize,
        height: coverSize,
        child: Stack(
          fit: StackFit.expand,
          children: [
            cover,
            _DownloadCoverScrim(shown: isDownloading, radius: radius),
            Center(
              child: DownloadStateSwitcher(
                state: isDownloading ? item.status : 'idle',
                child: isDownloading
                    ? _DownloadCoverProgress(
                        size: coverSize * 0.6,
                        determinate: !indeterminate,
                      )
                    : SizedBox.square(dimension: coverSize * 0.6),
              ),
            ),
          ],
        ),
      );
    }
    if (!isDownloading) return cover;

    return SizedBox(
      width: coverSize,
      height: coverSize,
      child: Stack(
        fit: StackFit.expand,
        children: [
          cover,
          ClipRRect(
            borderRadius: radius,
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
          ),
          Center(
            child: _DownloadCoverProgress(
              size: coverSize * 0.6,
              determinate: !indeterminate,
            ),
          ),
        ],
      ),
    );
  }

  /// A download's actions: a menu at [position] on desktop, a sheet
  /// elsewhere. Only a queued download is reordered or cancelled here.
  Future<void> _showDownloadItemMenu(
    BuildContext context,
    DownloadItem item, {
    Offset? position,
    DownloadHistoryItem? completed,
  }) {
    final notifier = ref.read(downloadQueueProvider.notifier);
    final track = item.track;
    final root = Navigator.of(context, rootNavigator: true).context;
    final isQueued = item.status == DownloadStatus.queued;
    final waiting = ref.read(downloadQueueProvider).queuedItems;
    // A lone waiting download has nowhere to move, and the next one in line
    // is already next.
    final canMove = isQueued && waiting.skip(1).isNotEmpty;
    final isNext = waiting.firstOrNull?.id == item.id;
    if (position != null && isDesktopPlatform) {
      final history = item.status == DownloadStatus.completed
          ? completed ??
                ref
                    .read(downloadHistoryProvider)
                    .getByFilePath(item.filePath ?? '')
          : null;
      return showContextMenu(
        context,
        position: position,
        groups: [
          if (history != null)
            desktopLinkTransferActions(context, ref, [
              UnifiedLibraryItem.fromDownloadHistory(history),
            ]),
          if (canMove)
            [
              if (!isNext)
                ContextMenuAction(
                  icon: Icons.skip_next,
                  label: context.l10n.queueDownloadNext,
                  onSelected: () => notifier.downloadNext(item.id),
                ),
              ContextMenuAction(
                icon: Icons.arrow_upward,
                label: context.l10n.queueMoveUp,
                onSelected: () => notifier.moveQueuedItem(item.id, -1),
              ),
              ContextMenuAction(
                icon: Icons.arrow_downward,
                label: context.l10n.queueMoveDown,
                onSelected: () => notifier.moveQueuedItem(item.id, 1),
              ),
            ],
          [
            ContextMenuAction(
              icon: Icons.album_outlined,
              label: context.l10n.homeGoToAlbum,
              onSelected: () => navigateToTrackAlbum(root, track),
            ),
            ContextMenuAction(
              icon: Icons.copy_all_rounded,
              label: context.l10n.trackOptionCopyTrackAndArtist,
              onSelected: () => copyTrackText(root, trackAndArtistText(track)),
            ),
          ],
          if (isQueued)
            [
              ContextMenuAction(
                icon: Icons.close,
                label: context.l10n.dialogCancel,
                destructive: true,
                onSelected: () => notifier.cancelItem(item.id),
              ),
            ],
        ],
      );
    }
    return showAppBottomSheet<void>(
      context: context,
      title: item.track.name,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: ctx.tokens.gapLg),
        child: SettingsGroup(
          children: [
            if (canMove) ...[
              if (!isNext)
                SettingsItem(
                  icon: Icons.skip_next,
                  showIconInMornye: true,
                  title: context.l10n.queueDownloadNext,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    notifier.downloadNext(item.id);
                  },
                ),
              SettingsItem(
                icon: Icons.arrow_upward,
                showIconInMornye: true,
                title: context.l10n.queueMoveUp,
                onTap: () {
                  Navigator.of(ctx).pop();
                  notifier.moveQueuedItem(item.id, -1);
                },
              ),
              SettingsItem(
                icon: Icons.arrow_downward,
                showIconInMornye: true,
                title: context.l10n.queueMoveDown,
                onTap: () {
                  Navigator.of(ctx).pop();
                  notifier.moveQueuedItem(item.id, 1);
                },
              ),
            ],
            SettingsItem(
              icon: Icons.album_outlined,
              showIconInMornye: true,
              title: context.l10n.homeGoToAlbum,
              onTap: () {
                Navigator.of(ctx).pop();
                navigateToTrackAlbum(root, track);
              },
            ),
            SettingsItem(
              icon: Icons.copy_all_rounded,
              showIconInMornye: true,
              title: context.l10n.trackOptionCopyTrackAndArtist,
              showDivider: false,
              onTap: () {
                Navigator.of(ctx).pop();
                copyTrackText(root, trackAndArtistText(track));
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openCompletedDownload(DownloadItem item) => _openFile(
    item.filePath!,
    title: item.track.name,
    artist: item.track.artistName,
    album: item.track.albumName,
    coverUrl: item.track.coverUrl ?? '',
  );

  /// A tap on a completed download that does what its play button does; a
  /// download whose file is missing has none and opens its details.
  void _playCompletedDownload(DownloadItem item) {
    final path = item.filePath;
    if (path == null || !_fileExistsListenable(path).value) {
      _navigateToMetadataScreen(item);
      return;
    }
    _LibraryPlaybackButton.run(ref, (
      id: '',
      path: _cleanFilePath(path),
    ), () => _openCompletedDownload(item));
  }

  Widget _buildActionButtons(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
  ) {
    switch (item.status) {
      case DownloadStatus.queued:
        return Consumer(
          builder: (context, ref, _) {
            // The download next in line has no Download next to offer.
            final isNext = ref.watch(
              downloadQueueProvider.select(
                (state) => state.queuedItems.firstOrNull?.id == item.id,
              ),
            );
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isNext) ...[
                  AppIconButton(
                    onPressed: () => ref
                        .read(downloadQueueProvider.notifier)
                        .downloadNext(item.id),
                    icon: Icon(
                      Icons.skip_next,
                      color: colorScheme.onPrimaryContainer,
                    ),
                    tooltip: context.l10n.queueDownloadNext,
                    style: IconButton.styleFrom(
                      backgroundColor: colorScheme.primaryContainer,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                AppIconButton(
                  onPressed: () => ref
                      .read(downloadQueueProvider.notifier)
                      .cancelItem(item.id),
                  icon: Icon(Icons.close, color: colorScheme.onErrorContainer),
                  tooltip: context.l10n.dialogCancel,
                  style: IconButton.styleFrom(
                    backgroundColor: colorScheme.errorContainer,
                  ),
                ),
              ],
            );
          },
        );
      case DownloadStatus.downloading:
        return AppIconButton(
          onPressed: () =>
              ref.read(downloadQueueProvider.notifier).cancelItem(item.id),
          icon: Icon(Icons.stop, color: colorScheme.onErrorContainer),
          tooltip: context.l10n.actionStop,
          style: IconButton.styleFrom(
            backgroundColor: colorScheme.errorContainer,
          ),
        );
      case DownloadStatus.finalizing:
        return Semantics(
          label: context.l10n.queueFinalizingDownload,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AppProgressIndicator.circular(
                  strokeWidth: 3,
                  color: colorScheme.tertiary,
                ),
                ExcludeSemantics(
                  child: AppIcon(
                    Icons.edit_note,
                    color: colorScheme.tertiary,
                    size: 16,
                  ),
                ),
              ],
            ),
          ),
        );
      case DownloadStatus.completed:
        return ValueListenableBuilder<bool>(
          valueListenable: _fileExistsListenable(item.filePath),
          builder: (context, fileExists, child) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (fileExists)
                  SongRowButton(
                    playButton: _LibraryPlaybackButton(
                      playbackKey: (
                        id: '',
                        path: _cleanFilePath(item.filePath!),
                      ),
                      playTooltip: context.l10n.a11yPlayTrackByArtist(
                        item.track.name,
                        item.track.artistName,
                      ),
                      onPlay: () => _openCompletedDownload(item),
                    ),
                    onOpenDetails: () => _navigateToMetadataScreen(item),
                  )
                else
                  Semantics(
                    label: context.l10n.queueDownloadedFileMissing,
                    child: ExcludeSemantics(
                      child: AppIcon(
                        Icons.error_outline,
                        color: colorScheme.error,
                        size: 20,
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Semantics(
                  label: context.l10n.queueDownloadCompleted,
                  child: ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: AppIcon(
                        Icons.check,
                        color: colorScheme.onPrimaryContainer,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      case DownloadStatus.failed:
      case DownloadStatus.skipped:
        final requiresFolderReselection = _requiresFolderReselection(item);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIconButton(
              onPressed: requiresFolderReselection
                  ? () => _showDownloadErrorDialog(context, item)
                  : () => ref
                        .read(downloadQueueProvider.notifier)
                        .retryItem(item.id),
              icon: Icon(
                requiresFolderReselection ? Icons.folder_open : Icons.refresh,
                color: colorScheme.onPrimaryContainer,
              ),
              tooltip: requiresFolderReselection
                  ? context.l10n.downloadFolderReselect
                  : context.l10n.dialogRetry,
              style: IconButton.styleFrom(
                backgroundColor: colorScheme.primaryContainer,
              ),
            ),
            const SizedBox(width: 4),
            AppIconButton(
              onPressed: () =>
                  ref.read(downloadQueueProvider.notifier).removeItem(item.id),
              icon: Icon(
                Icons.close,
                color: item.status == DownloadStatus.failed
                    ? colorScheme.onErrorContainer
                    : colorScheme.onSurfaceVariant,
              ),
              tooltip: context.l10n.dialogRemove,
              style: item.status == DownloadStatus.failed
                  ? IconButton.styleFrom(
                      backgroundColor: colorScheme.errorContainer,
                    )
                  : null,
            ),
          ],
        );
    }
  }

  /// How many information columns a tablet's song row sets before Play:
  /// the album, then from 840dp the quality and length as well.
  int _songRowColumns(BuildContext context) {
    if (!_touchLibrary(context) || materialPhoneLayout(context)) return 0;
    return MediaQuery.widthOf(context) >= expandedLayoutBreakpoint ? 3 : 1;
  }

  /// Fixed widths, so the columns line up down the list.
  Widget _songRowColumnCells(
    BuildContext context,
    UnifiedLibraryItem item,
    int count,
  ) {
    final seconds = item.historyItem?.duration ?? item.localItem?.duration;
    final quality = item.qualityForMode(_libraryQualityLabelMode);
    final gap = context.tokens.gapLg;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: (MediaQuery.widthOf(context) * 0.18).clamp(140.0, 260.0),
          child: Text(item.albumName),
        ),
        if (count > 1) ...[
          SizedBox(width: gap),
          SizedBox(width: 96, child: Text(quality ?? '')),
          SizedBox(width: gap),
          SizedBox(
            width: 44,
            child: Text(
              seconds != null && seconds > 0 ? formatClock(seconds) : '',
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// A phone's Filter tool: the badge counts the active filters, and a long
  /// press clears them.
  ToolButton _filterTool(BuildContext context) => ToolButton(
    // A filter added bumps the badge as a new download bumps the bar's.
    icon: AnimatedBadge(
      count: _activeFilterCount,
      child: Badge(
        isLabelVisible: _activeFilterCount > 0,
        label: RollingCountText('$_activeFilterCount'),
        child: const AppIcon(Icons.filter_list),
      ),
    ),
    tooltip: context.l10n.libraryFilterTitle,
    onPressed: (_) => _showFilterSheet(context),
    onLongPress: _activeFilterCount > 0 ? _resetFilters : null,
  );

  Widget _buildFilterButton(BuildContext context) {
    if (materialPhoneLayout(context)) {
      return _phoneTools(context, [_filterTool(context)]);
    }
    return GestureDetector(
      onLongPress: _activeFilterCount > 0 ? _resetFilters : null,
      child: ExpressiveButton(
        text: true,
        onPressed: () => _showFilterSheet(context),
        icon: Badge(
          isLabelVisible: _activeFilterCount > 0,
          label: Text('$_activeFilterCount'),
          child: const AppIcon(Icons.filter_list, size: 18),
        ),
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
        child: Text(context.l10n.libraryFilterTitle),
      ),
    );
  }

  /// When [size] is provided, renders at fixed dimensions (list mode).
  /// When [size] is null, fills the parent container (grid mode).
  Widget _buildUnifiedCoverImage(
    UnifiedLibraryItem item,
    ColorScheme colorScheme, [
    double? size,
    double radius = 8,
  ]) {
    final isDownloaded = item.source == LibraryItemSource.downloaded;
    // Grid badges line up with the card's other corner overlays.
    final badgeInset = size == null ? 4.0 : 0.0;
    Widget artwork(Widget child) => TrackArtworkThumbnail(
      source: item.historyItem?.originFilePath ?? item.filePath,
      title: item.trackName,
      artist: item.artistName,
      album: item.albumName,
      size: size,
      radius: size == null ? 0 : radius,
      child: child,
    );

    // Scanned SAF tracks also recover artwork after a transient provider error.
    if (isDownloaded || item.filePath.startsWith('content://')) {
      return OfflineAvailabilityCover(
        item: item,
        inset: badgeInset,
        child: artwork(
          ValueListenableBuilder<int>(
            valueListenable: _embeddedCoverListenable(item.filePath),
            builder: (context, _, child) => _buildUnifiedCoverImageInner(
              item,
              colorScheme,
              isDownloaded,
              size,
              radius,
            ),
          ),
        ),
      );
    }

    return OfflineAvailabilityCover(
      item: item,
      inset: badgeInset,
      child: artwork(
        _buildUnifiedCoverImageInner(
          item,
          colorScheme,
          isDownloaded,
          size,
          radius,
        ),
      ),
    );
  }

  Widget _buildUnifiedCoverImageInner(
    UnifiedLibraryItem item,
    ColorScheme colorScheme,
    bool isDownloaded, [
    double? size,
    double radius = 8,
  ]) {
    final corners = BorderRadius.circular(radius);
    final cacheSize = size != null ? (size * 2).toInt() : 200;
    final iconSize = size != null ? size * 0.4 : 32.0;

    Widget buildPlaceholder({
      bool isLocal = false,
      bool recoverDocument = true,
    }) {
      if (recoverDocument && item.filePath.startsWith('content://')) {
        final recovered = _resolveDownloadedEmbeddedCoverPath(item.filePath);
        if (recovered != null) {
          return ClipRRect(
            borderRadius: corners,
            child: Image.file(
              File(recovered),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: cacheSize,
              errorBuilder: (_, _, _) =>
                  buildPlaceholder(isLocal: isLocal, recoverDocument: false),
            ),
          );
        }
      }
      final bgColor = (isDownloaded && !isLocal)
          ? colorScheme.surfaceContainerHighest
          : colorScheme.secondaryContainer;
      final fgColor = (isDownloaded && !isLocal)
          ? colorScheme.onSurfaceVariant
          : colorScheme.onSecondaryContainer;
      return Container(
        width: size,
        height: size,
        decoration: size != null
            ? BoxDecoration(color: bgColor, borderRadius: corners)
            : null,
        color: size != null ? null : bgColor,
        child: Center(
          child: AppIcon(Icons.music_note, color: fgColor, size: iconSize),
        ),
      );
    }

    Widget fadeInFileImage(Widget child, int? frame, bool wasSync) {
      if (wasSync) return child;
      final Widget backdrop;
      if (isDownloaded && item.coverUrl != null) {
        backdrop = CachedCoverImage(
          imageUrl: item.coverUrl!,
          width: size,
          height: size,
          memCacheWidth: cacheSize,
          placeholder: (context, url) =>
              buildPlaceholder(recoverDocument: false),
          errorWidget: (context, url, error) => buildPlaceholder(),
        );
      } else {
        backdrop = buildPlaceholder(
          isLocal: !isDownloaded,
          recoverDocument: false,
        );
      }
      final animated = _LocalCoverFade(
        loaded: frame != null,
        backdrop: backdrop,
        child: child,
      );
      if (size == null) return animated;
      return SizedBox(width: size, height: size, child: animated);
    }

    if (isDownloaded) {
      final embeddedCoverPath = _resolveDownloadedEmbeddedCoverPath(
        item.filePath,
      );
      if (embeddedCoverPath != null) {
        return ClipRRect(
          borderRadius: corners,
          child: Image.file(
            File(embeddedCoverPath),
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: cacheSize,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
                fadeInFileImage(child, frame, wasSynchronouslyLoaded),
            errorBuilder: (context, error, stackTrace) => item.coverUrl != null
                ? CachedCoverImage(
                    imageUrl: item.coverUrl!,
                    width: size,
                    height: size,
                    memCacheWidth: cacheSize,
                    placeholder: (context, url) => buildPlaceholder(),
                    errorWidget: (context, url, error) => buildPlaceholder(),
                  )
                : buildPlaceholder(),
          ),
        );
      }
    }

    if (item.coverUrl != null) {
      return CachedCoverImage(
        imageUrl: item.coverUrl!,
        width: size,
        height: size,
        memCacheWidth: cacheSize,
        borderRadius: corners,
        placeholder: (context, url) => buildPlaceholder(),
        errorWidget: (context, url, error) => buildPlaceholder(),
      );
    }

    if (item.localCoverPath != null && item.localCoverPath!.isNotEmpty) {
      return ClipRRect(
        borderRadius: corners,
        child: Image.file(
          File(item.localCoverPath!),
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: cacheSize,
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
              fadeInFileImage(child, frame, wasSynchronouslyLoaded),
          errorBuilder: (context, error, stackTrace) =>
              buildPlaceholder(isLocal: true),
        ),
      );
    }

    if (size != null) {
      return buildPlaceholder();
    }
    return ClipRRect(borderRadius: corners, child: buildPlaceholder());
  }

  /// A tap on a library song outside selection mode: opens its metadata, or
  /// the bare file when the song has no history or library record.
  VoidCallback _libraryItemOpenAction(
    UnifiedLibraryItem item, {
    required List<DownloadHistoryItem> downloadedNavigationItems,
    required int? downloadedNavigationIndex,
    required List<LocalLibraryItem> localNavigationItems,
    required int? localNavigationIndex,
  }) {
    if (item.source == LibraryItemSource.downloaded) {
      return () => _navigateToHistoryMetadataScreen(
        item.historyItem!,
        navigationItems: downloadedNavigationItems,
        navigationIndex: downloadedNavigationIndex,
      );
    }
    if (item.localItem != null) {
      return () => _navigateToLocalMetadataScreen(
        item.localItem!,
        navigationItems: localNavigationItems,
        navigationIndex: localNavigationIndex,
      );
    }
    return () => _openFile(
      item.filePath,
      title: item.trackName,
      artist: item.artistName,
      album: item.albumName,
      coverUrl: item.coverUrl ?? item.localCoverPath ?? '',
    );
  }

  /// A desktop click on a library song runs [open], what a tap does on a
  /// phone; modifier clicks select.
  void _desktopLibraryItemClick(
    UnifiedLibraryItem item,
    List<UnifiedLibraryItem> libraryItems,
    VoidCallback open,
  ) {
    handleDesktopRowClick(
      item.id,
      select: (kind) => _applyDesktopClick(item.id, kind, [
        for (final song in libraryItems) song.id,
      ]),
      activate: open,
    );
  }

  /// Only the striped layout lets the user hide individual columns.
  void _showSongColumnsMenu(
    BuildContext context,
    Offset position,
    Set<String>? hidden,
    VoidCallback fitAll,
    VoidCallback reset,
  ) {
    final columns = [
      for (final column in _stripedSongColumns)
        if (column != TrackTableColumn.title)
          (column: column, label: trackTableColumnLabel(context, column)),
    ]..sort((a, b) => a.label.compareTo(b.label));
    showContextMenu(
      context,
      position: position,
      groups: [
        if (hidden != null)
          [
            for (final (:column, :label) in columns)
              ContextMenuAction(
                icon: Icons.view_column_outlined,
                label: label,
                checked: !hidden.contains(column.name),
                onSelected: () => setDesktopSongsColumnHidden(
                  column.name,
                  !hidden.contains(column.name),
                ),
              ),
          ],
        [
          ContextMenuAction(
            icon: Icons.swap_horiz,
            label: context.l10n.desktopTableAutoFitAllColumns,
            onSelected: fitAll,
          ),
          ContextMenuAction(
            icon: Icons.restore,
            label: context.l10n.desktopTableResetColumnWidths,
            onSelected: reset,
          ),
        ],
      ],
    );
  }

  /// The desktop Songs table, after the [leadCount] active downloads. Songs
  /// load in pages already sorted, so the header sorts through the Library
  /// sort modes.
  Widget _buildLibrarySongTable(
    BuildContext context, {
    required String filterMode,
    required List<UnifiedLibraryItem> items,
    required int leadCount,
    required Widget Function(int index) leadBuilder,
    required VoidCallback Function(UnifiedLibraryItem item) openAction,
  }) {
    final table = _librarySongTableRows(
      filterMode,
      items,
      Theme.of(context).colorScheme,
      openAction,
    );
    final byId = table.byId;
    // The striped table spans the pane, as a native table does.
    final striped = _songsTableLayout(context, filterMode);
    final inset = EdgeInsets.symmetric(
      horizontal: striped ? 0 : wideListInset(context),
    );
    return SliverMainAxisGroup(
      slivers: [
        if (leadCount > 0)
          SliverPadding(
            padding: inset,
            sliver: SliverList.builder(
              itemCount: leadCount,
              itemBuilder: (context, index) => leadBuilder(index),
            ),
          ),
        SliverPadding(
          padding: inset,
          sliver: ValueListenableBuilder<Set<String>>(
            valueListenable: desktopSongsHiddenColumns,
            builder: (context, hidden, _) => SliverTrackTable(
              rows: table.rows,
              uniformRowHeight: true,
              libraryLayout: striped,
              // In line with the pills and tools above it.
              materialMargin: 16,
              // The striped table shows quality last, as nothing else on the
              // page does.
              columns: striped
                  ? [
                      for (final column in _stripedSongColumns)
                        if (!hidden.contains(column.name)) column,
                    ]
                  : const [
                      TrackTableColumn.title,
                      TrackTableColumn.artist,
                      TrackTableColumn.album,
                      TrackTableColumn.quality,
                      TrackTableColumn.duration,
                    ],
              selectedIds: _selectedIds,
              onSelect: _applyDesktopClick,
              // A click does what a tap does on a phone, by the song tap
              // setting; the striped table plays on a double click or Enter.
              onActivate: (id) {
                final item = byId[id];
                if (item == null) return;
                void play() => _LibraryPlaybackButton.run(
                  ref,
                  _libraryPlaybackKey(item),
                  () => _playLibraryItem(item, items),
                );
                if (striped) return play();
                songRowTap(ref, openDetails: openAction(item), play: play)();
              },
              songDrag: (id) => SongDrag.libraryRow(
                id,
                songs: byId,
                selectedIds: _selectedIds,
              ),
              onContextMenu: (id, position) {
                final item = byId[id];
                if (item == null) return;
                _showLibraryItemMenu(
                  context,
                  item,
                  items,
                  position,
                  onOpenDetails: openAction(item),
                );
              },
              columnWidths: striped
                  ? desktopSongsWidths
                  : desktopSongsListWidths,
              onHeaderContextMenu: (position, fitAll, reset) =>
                  _showSongColumnsMenu(
                    context,
                    position,
                    striped ? hidden : null,
                    fitAll,
                    reset,
                  ),
              sort: _songTableSorts[_sortMode],
              onSort: (next) {
                final mode = next == null
                    ? 'latest'
                    : _songTableSorts.entries
                          .firstWhere((e) => e.value == next)
                          .key;
                _setSortMode(mode);
              },
            ),
          ),
        ),
      ],
    );
  }

  /// The Songs table rows for [items], kept while the songs, the quality
  /// label mode and [colorScheme] stay the same. A new list, such as one
  /// with another page loaded, reuses the rows of the songs it keeps.
  _LibrarySongTableRows _librarySongTableRows(
    String filterMode,
    List<UnifiedLibraryItem> items,
    ColorScheme colorScheme,
    VoidCallback Function(UnifiedLibraryItem item) openAction,
  ) {
    final qualityMode = _libraryQualityLabelMode;
    final cached = _songTableByMode[filterMode];
    final reusable =
        cached != null &&
        cached.qualityMode == qualityMode &&
        cached.colorScheme == colorScheme;
    if (reusable && identical(cached.items, items)) {
      return cached..openAction = openAction;
    }
    final previous = reusable ? cached.rowByItem : null;
    final rows = <TrackTableRow>[];
    final rowByItem = Map<UnifiedLibraryItem, TrackTableRow>.identity();
    final byId = <String, UnifiedLibraryItem>{};
    for (final item in items) {
      final row =
          previous?[item] ??
          TrackTableRow(
            id: item.id,
            title: item.trackName,
            artist: item.artistName,
            album: item.albumName,
            quality: item.qualityForMode(qualityMode),
            duration: switch (item.historyItem?.duration ??
                item.localItem?.duration) {
              final seconds? when seconds > 0 => Duration(seconds: seconds),
              _ => null,
            },
            leading: _buildUnifiedCoverImage(item, colorScheme, 32),
            titleTrailing: Builder(
              builder: (context) => RowActionReveal(
                child: SongRowButton(
                  playButton: _LibraryPlaybackButton(
                    playbackKey: _libraryPlaybackKey(item),
                    playTooltip: context.l10n.a11yPlayTrackByArtist(
                      item.trackName,
                      item.artistName,
                    ),
                    // Cached rows must use the current page and sort order.
                    onPlay: () => _playLibraryItem(
                      item,
                      _songTableByMode[filterMode]?.items ?? items,
                    ),
                    inline: true,
                  ),
                  onOpenDetails: () =>
                      (_songTableByMode[filterMode]?.openAction ?? openAction)(
                        item,
                      )(),
                ),
              ),
            ),
            playback: mediaItemPlaybackUiProvider(_libraryPlaybackKey(item)),
            genre: item.historyItem?.genre ?? item.localItem?.genre,
            favorite: libraryCollectionsProvider.select(
              (state) => state.containsLovedKey(item.collectionKey),
            ),
            onToggleFavorite: () => ref
                .read(libraryCollectionsProvider.notifier)
                .toggleLoved(item.toTrack()),
            explicit:
                item.localItem?.explicit ?? item.historyItem?.explicit ?? false,
          );
      rows.add(row);
      rowByItem[item] = row;
      byId[item.id] = item;
    }
    return _songTableByMode[filterMode] = _LibrarySongTableRows(
      items: items,
      qualityMode: qualityMode,
      colorScheme: colorScheme,
      rows: rows,
      rowByItem: rowByItem,
      byId: byId,
      openAction: openAction,
    );
  }

  Widget _librarySongSubtitle(
    BuildContext context,
    UnifiedLibraryItem item,
    ColorScheme colorScheme, {
    PinnedRowMeasurements? measure,
  }) {
    final isDownloaded = item.source == LibraryItemSource.downloaded;
    final quality = item.qualityForMode(_libraryQualityLabelMode);
    final sourceLabel = isDownloaded
        ? context.l10n.librarySourceDownloaded
        : context.l10n.librarySourceLocal;
    // The label text tells the sources apart; rows keep one neutral role.
    final sourceColor = colorScheme.surfaceContainerHighest;
    final sourceTextColor = colorScheme.onSurfaceVariant;

    // The text reads the row's supporting colour, which follows the fill of
    // the current track; the badges keep their own surfaces.
    return Builder(
      builder: (context) {
        final textColor = DefaultTextStyle.of(context).style.color;
        final status = offlineAvailabilityLabel(context, item);
        // The time gives its room to where a server's song is kept.
        final dateStr = libraryRowDate(
          context,
          item.addedAt,
          time: status == null,
        );
        if (_touchLibrary(context)) {
          // A wide tablet's row shows the quality in its own column.
          final qualityShown = _songRowColumns(context) < 3;
          return _plainLibrarySongSubtitle(
            context,
            item,
            textColor: textColor,
            details: [
              if (qualityShown && quality != null && quality.isNotEmpty)
                quality,
              ?status,
            ].join(' · '),
            measure: measure,
          );
        }
        // Artist lookups use the user's search provider, independent of the
        // history service the audio was downloaded from.
        Widget artist() => ClickableArtistName(
          artistName: item.artistName,
          coverUrl: item.coverUrl,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: textColor),
        );
        Widget details() => Row(
          children: [
            Container(
              padding: context.tokens.badgePadding,
              decoration: BoxDecoration(
                color: sourceColor,
                borderRadius: context.tokens.borderRadiusBadge,
              ),
              child: Text(
                sourceLabel,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: sourceTextColor,
                  fontSize: context.tokens.badgeFontSize,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                dateStr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.labelSmall?.copyWith(color: textColor),
              ),
            ),
            if (quality != null && quality.isNotEmpty) ...[
              const SizedBox(width: 8),
              _buildLibraryQualityBadge(
                context,
                colorScheme,
                quality,
                listStyle: true,
              ),
            ],
            if (status != null) ...[
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                child: Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ],
          ],
        );
        // Skipped songs have the same text width and theme within a jump.
        // Each distinct credit and set of labels still gets real text layout.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            measure?.reuse(item.artistName, artist) ?? artist(),
            const SizedBox(height: 2),
            measure?.reuse((sourceLabel, dateStr, quality, status), details) ??
                details(),
          ],
        );
      },
    );
  }

  /// The one supporting line of a Material phone's song row: the artist,
  /// then [details] (quality, status) as plain text after a middle dot. The
  /// month headers already carry the date.
  Widget _plainLibrarySongSubtitle(
    BuildContext context,
    UnifiedLibraryItem item, {
    required Color? textColor,
    required String details,
    PinnedRowMeasurements? measure,
  }) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: textColor);
    Widget line() => LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Flexible(
            child: ClickableArtistName(
              artistName: item.artistName,
              coverUrl: item.coverUrl,
              style: style,
            ),
          ),
          if (details.isNotEmpty)
            // The artist keeps at least half the line.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
              child: Text(
                ' · $details',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
        ],
      ),
    );
    return measure?.reuse((item.artistName, details), line) ?? line();
  }

  Widget _buildUnifiedLibraryItem(
    BuildContext context,
    UnifiedLibraryItem item,
    ColorScheme colorScheme, {
    required List<DownloadHistoryItem> downloadedNavigationItems,
    required int? downloadedNavigationIndex,
    required List<LocalLibraryItem> localNavigationItems,
    required int? localNavigationIndex,
    required List<UnifiedLibraryItem> libraryItems,
    // Null where the playlist drag around the song takes the long press.
    required VoidCallback? onLongPress,
  }) {
    final fileExistsListenable = _fileExistsCache.listenable(
      item.filePath,
      forRow: true,
    );
    final isSelected = _selectedIds.contains(item.id);
    final open = _libraryItemOpenAction(
      item,
      downloadedNavigationItems: downloadedNavigationItems,
      downloadedNavigationIndex: downloadedNavigationIndex,
      localNavigationItems: localNavigationItems,
      localNavigationIndex: localNavigationIndex,
    );
    final playbackKey = _libraryPlaybackKey(item);
    // A Material phone's or tablet's box is dense, with the round-two cover.
    final phone = _touchLibrary(context);
    final columns = _songRowColumns(context);
    final leading = Hero(
      tag: 'cover_lib_${item.id}',
      transitionOnUserGestures: heroFollowsBackSwipe(context),
      child: phone
          ? _buildUnifiedCoverImage(
              item,
              colorScheme,
              materialRowCoverSize,
              materialRowCoverRadius,
            )
          : _buildUnifiedCoverImage(
              item,
              colorScheme,
              context.tokens.coverList,
            ),
    );
    final subtitle = _librarySongSubtitle(context, item, colorScheme);
    void play() => _playLibraryItem(item, libraryItems);
    // A song whose file is missing has no play action and keeps opening.
    final tap = songRowTap(
      ref,
      openDetails: open,
      play: () => fileExistsListenable.value
          ? _LibraryPlaybackButton.run(ref, playbackKey, play)
          : open(),
    );
    final trailing = ValueListenableBuilder<bool>(
      valueListenable: fileExistsListenable,
      builder: (context, fileExists, child) {
        if (fileExists) {
          return SongRowButton(
            playButton: _LibraryPlaybackButton(
              playbackKey: playbackKey,
              playTooltip: context.l10n.a11yPlayTrackByArtist(
                item.trackName,
                item.artistName,
              ),
              onPlay: play,
            ),
            onOpenDetails: open,
          );
        }
        final missing = AppIcon(
          Icons.error_outline,
          color: colorScheme.error,
          size: 20,
        );
        return Tooltip(
          message: context.l10n.queueDownloadedFileMissing,
          // In line with the play controls of the other rows.
          child: phone
              ? SizedBox.square(
                  dimension: context.tokens.minTouchTarget,
                  child: Center(child: missing),
                )
              : missing,
        );
      },
    );
    Widget card({
      bool current = false,
      bool playing = false,
      QueueSwipeActions? swipe,
    }) => TrackCard(
      dense: phone,
      leadingRadius: phone
          ? BorderRadius.circular(materialRowCoverRadius)
          : null,
      isSelectionMode: _isSelectionMode,
      isSelected: isSelected,
      isCurrent: current,
      isPlaying: playing,
      leadingArtwork: true,
      onTap: isDesktopPlatform
          ? () => _desktopLibraryItemClick(item, libraryItems, tap)
          : _isSelectionMode
          ? () => _toggleSelection(item.id)
          : tap,
      onContextMenu: (position) => _showLibraryItemMenu(
        context,
        item,
        libraryItems,
        position,
        onOpenDetails: open,
      ),
      onLongPress: onLongPress,
      leading: leading,
      title: item.trackName,
      subtitle: subtitle,
      columns: columns > 0 ? _songRowColumnCells(context, item, columns) : null,
      trailing: trailing,
      queueSwipe: swipe,
    );

    return Semantics(
      label: context.l10n.a11yTrackByArtist(item.trackName, item.artistName),
      selected: isSelected,
      // Rows follow their own file, so a track change rebuilds only the rows
      // involved, and queueSwipe subscribes on this leaf Consumer's ref.
      child: Consumer(
        builder: (context, ref, _) {
          final playback = ref.watch(mediaItemPlaybackUiProvider(playbackKey));
          return card(
            current: playback.isCurrent,
            playing: playback.isPlaying,
            swipe: libraryItemQueueSwipe(ref, item),
          );
        },
      ),
    );
  }

  Widget _buildUnifiedGridItem(
    BuildContext context,
    UnifiedLibraryItem item,
    ColorScheme colorScheme, {
    required List<DownloadHistoryItem> downloadedNavigationItems,
    required int? downloadedNavigationIndex,
    required List<LocalLibraryItem> localNavigationItems,
    required int? localNavigationIndex,
    required List<UnifiedLibraryItem> libraryItems,
    // Null where the playlist drag around the song takes the long press.
    required VoidCallback? onLongPress,
  }) {
    final fileExistsListenable = _fileExistsCache.listenable(
      item.filePath,
      forRow: true,
    );
    final isSelected = _selectedIds.contains(item.id);
    final isDownloaded = item.source == LibraryItemSource.downloaded;
    final quality = item.qualityForMode(_libraryQualityLabelMode);

    final open = _libraryItemOpenAction(
      item,
      downloadedNavigationItems: downloadedNavigationItems,
      downloadedNavigationIndex: downloadedNavigationIndex,
      localNavigationItems: localNavigationItems,
      localNavigationIndex: localNavigationIndex,
    );
    final playbackKey = _libraryPlaybackKey(item);
    void play() => _playLibraryItem(item, libraryItems);
    // A song whose file is missing has no play action and keeps opening.
    final tap = songRowTap(
      ref,
      openDetails: open,
      play: () => fileExistsListenable.value
          ? _LibraryPlaybackButton.run(ref, playbackKey, play)
          : open(),
    );

    return RowActionHost(
      pinned: _isSelectionMode && isSelected,
      child: TrackGridCard(
        isSelected: _isSelectionMode && isSelected,
        semanticLabel: context.l10n.a11yTrackByArtist(
          item.trackName,
          item.artistName,
        ),
        onTap: isDesktopPlatform
            ? () => _desktopLibraryItemClick(item, libraryItems, tap)
            : _isSelectionMode
            ? () => _toggleSelection(item.id)
            : tap,
        onContextMenu: (position) => _showLibraryItemMenu(
          context,
          item,
          libraryItems,
          position,
          onOpenDetails: open,
        ),
        onLongPress: onLongPress,
        cover: Hero(
          tag: 'cover_lib_${item.id}',
          transitionOnUserGestures: heroFollowsBackSwipe(context),
          child: _buildUnifiedCoverImage(item, colorScheme),
        ),
        overlays: [
          if (!_isSelectionMode)
            PositionedDirectional(
              end: 4,
              top: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                // The glyph tells the sources apart; the badge stays neutral.
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: context.tokens.borderRadiusBadge,
                ),
                child: AppIcon(
                  isDownloaded ? Icons.download_done : Icons.folder,
                  size: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (quality != null && quality.isNotEmpty)
            PositionedDirectional(
              start: 4,
              end: _isSelectionMode ? 4 : 28,
              top: 4,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _buildLibraryQualityBadge(context, colorScheme, quality),
              ),
            ),
          // A desktop click selects, so the play button stays during selection.
          if (!_isSelectionMode || isDesktopPlatform)
            PositionedDirectional(
              end: 4,
              bottom: 4,
              child: ValueListenableBuilder<bool>(
                valueListenable: fileExistsListenable,
                builder: (context, fileExists, child) {
                  if (fileExists) {
                    final button = SongRowButton(
                      playButton: _LibraryPlaybackButton(
                        playbackKey: playbackKey,
                        playTooltip: context.l10n.a11yPlayTrackByArtist(
                          item.trackName,
                          item.artistName,
                        ),
                        onPlay: play,
                        grid: true,
                      ),
                      onOpenDetails: open,
                      size: SongRowButtonSize.grid,
                    );
                    if (!RowActionHost.enabled(context)) return button;
                    // On a computer it shows under the pointer, as the album
                    // grid's does, and stays for the current song.
                    return Consumer(
                      builder: (context, ref, child) => RowActionReveal(
                        pinned: ref.watch(
                          mediaItemPlaybackUiProvider(
                            playbackKey,
                          ).select((playback) => playback.isCurrent),
                        ),
                        child: child!,
                      ),
                      child: button,
                    );
                  }
                  return Tooltip(
                    message: context.l10n.queueDownloadedFileMissing,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer,
                        shape: BoxShape.circle,
                      ),
                      child: AppIcon(
                        Icons.error_outline,
                        color: colorScheme.error,
                        size: 14,
                      ),
                    ),
                  );
                },
              ),
            ),
          if (_isSelectionMode)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: isSelected
                      ? colorScheme.primary.withValues(alpha: 0.3)
                      : Colors.transparent,
                  borderRadius: context.tokens.borderRadiusThumb,
                ),
              ),
            ),
          if (_isSelectionMode || materialRefreshedLayout(context))
            PositionedDirectional(
              end: 4,
              top: 4,
              child: SelectionCheckSwap(
                shown: _isSelectionMode,
                size: 24,
                check: AnimatedSelectionCheckbox(
                  selected: isSelected,
                  colorScheme: colorScheme,
                  size: 24,
                  unselectedColor: colorScheme.surface,
                ),
              ),
            ),
        ],
        title: item.trackName,
        // Not the history service: see the list row above.
        subtitle: ClickableArtistName(
          artistName: item.artistName,
          coverUrl: item.coverUrl,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// A running download's dark scrim over its cover, fading in and out on the
/// download switcher's fade; nothing paints while it is gone.
class _DownloadCoverScrim extends StatelessWidget {
  const _DownloadCoverScrim({required this.shown, required this.radius});

  final bool shown;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final fade = DownloadStateSwitcher.fadeOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shown ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : fade.duration,
      // Flipped, so it leaves as the switcher's reversed control does.
      curve: shown ? fade.curve : fade.leaving.flipped,
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
      ),
      builder: (context, value, child) => value <= 0
          ? const SizedBox.shrink()
          : Opacity(opacity: value.clamp(0.0, 1.0), child: child),
    );
  }
}

/// Only the ring follows every frame. The number inside it (below it on
/// the grid) changes when the rounded percentage advances.
class _DownloadCoverProgress extends StatelessWidget {
  const _DownloadCoverProgress({
    required this.size,
    required this.determinate,
    this.grid = false,
  });

  final double size;
  final bool determinate;
  final bool grid;

  @override
  Widget build(BuildContext context) {
    final indicator = SizedBox.square(
      dimension: size,
      child: AppProgressIndicator.circular(
        valueListenable: determinate ? SmoothedProgressScope.of(context) : null,
        strokeWidth: 3,
        color: Colors.white,
        trackColor: Colors.white.withValues(alpha: 0.25),
      ),
    );
    if (!determinate) return indicator;
    final label = ValueListenableBuilder<int>(
      valueListenable: SmoothedProgressScope.percentOf(context),
      builder: (context, percent, _) => Text(
        grid ? '$percent%' : '$percent',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: grid ? 14 : 11,
        ),
      ),
    );
    if (grid) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [indicator, const SizedBox(height: 6), label],
      );
    }
    return Stack(alignment: Alignment.center, children: [indicator, label]);
  }
}

class _LibraryPlaybackButton extends ConsumerWidget {
  const _LibraryPlaybackButton({
    required this.playbackKey,
    required this.playTooltip,
    required this.onPlay,
    this.grid = false,
    this.inline = false,
  });

  final PlaybackRowKey playbackKey;
  final String playTooltip;
  final VoidCallback onPlay;
  final bool grid;
  final bool inline;

  /// What the button does for [playback]: nothing while its song loads,
  /// pause or resume for the current song, and [onPlay] for any other.
  static VoidCallback? action(
    WidgetRef ref,
    MediaPlaybackUi playback,
    VoidCallback onPlay,
  ) => playback.isLoading
      ? null
      : () {
          if (playback.isCurrent) {
            ref
                .read(musicPlayerControllerProvider)
                .togglePlayPause(playback.isPlaying);
          } else {
            onPlay();
          }
        };

  /// Runs [action] for the song's playback state at the time of the call, as
  /// a row tap that does what the button does.
  static void run(
    WidgetRef ref,
    PlaybackRowKey playbackKey,
    VoidCallback onPlay,
  ) => action(
    ref,
    ref.read(mediaItemPlaybackUiProvider(playbackKey)),
    onPlay,
  )?.call();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(mediaItemPlaybackUiProvider(playbackKey));
    final icon = playback.isPlaying ? Icons.pause : Icons.play_arrow;
    final tooltip = playback.isPlaying ? context.l10n.actionPause : playTooltip;
    final onPressed = action(ref, playback, onPlay);

    if (grid) {
      return TrackGridPlayButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: icon,
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    if (inline) {
      return AppIconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        iconSize: 24,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(
          width: context.tokens.minTouchTarget,
          height: context.tokens.minTouchTarget,
        ),
        icon: playback.isLoading
            ? AppLoadingIndicator(
                size: 18,
                strokeWidth: 2,
                color: colorScheme.primary,
              )
            : Icon(
                playback.isPlaying
                    ? Icons.pause_circle_filled_rounded
                    : playback.isCurrent
                    ? Icons.play_circle_fill_rounded
                    : Icons.play_circle_outline_rounded,
                color: playback.isCurrent
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
      );
    }

    // Material draws a filled tonal icon button: a solid role pair rather
    // than a faded primary container.
    final material = !context.isMornye;
    final glyph = Icon(
      icon,
      color: material ? colorScheme.onSecondaryContainer : colorScheme.primary,
    );
    return AppIconButton(
      onPressed: onPressed,
      icon: material
          ? GlyphSwap(value: playback.isPlaying, child: symbolIconWidget(glyph))
          : glyph,
      tooltip: tooltip,
      style: IconButton.styleFrom(
        minimumSize: Size.square(context.tokens.minTouchTarget),
        backgroundColor: material
            ? colorScheme.secondaryContainer
            : colorScheme.primaryContainer,
      ),
    );
  }
}

/// The desktop Songs table rows of one song list, with the inputs they were
/// built from.
class _LibrarySongTableRows {
  _LibrarySongTableRows({
    required this.items,
    required this.qualityMode,
    required this.colorScheme,
    required this.rows,
    required this.rowByItem,
    required this.byId,
    required this.openAction,
  });

  final List<UnifiedLibraryItem> items;
  final String qualityMode;
  final ColorScheme colorScheme;
  final List<TrackTableRow> rows;
  final Map<UnifiedLibraryItem, TrackTableRow> rowByItem;
  final Map<String, UnifiedLibraryItem> byId;

  /// Opens a song's details with the latest build's navigation lists, for
  /// the details buttons of rows kept from an earlier build.
  VoidCallback Function(UnifiedLibraryItem item) openAction;
}

/// Fades a decoded local cover in over [backdrop], then drops the backdrop
/// and the stack, so a settled row paints the cover alone.
class _LocalCoverFade extends StatefulWidget {
  const _LocalCoverFade({
    required this.loaded,
    required this.backdrop,
    required this.child,
  });

  final bool loaded;
  final Widget backdrop;
  final Widget child;

  @override
  State<_LocalCoverFade> createState() => _LocalCoverFadeState();
}

class _LocalCoverFadeState extends State<_LocalCoverFade> {
  final GlobalKey _childKey = GlobalKey();
  late bool _settled = widget.loaded;

  @override
  void didUpdateWidget(_LocalCoverFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.loaded) {
      _settled = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyedChild = KeyedSubtree(key: _childKey, child: widget.child);
    if (widget.loaded &&
        (_settled ||
            MediaQuery.disableAnimationsOf(context) ||
            Scrollable.recommendDeferredLoadingForContext(context))) {
      _settled = true;
      return keyedChild;
    }
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 180), Curves.easeOutCubic),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.backdrop,
        AnimatedOpacity(
          opacity: widget.loaded ? 1.0 : 0.0,
          duration: motion.duration,
          curve: motion.curve,
          onEnd: () {
            if (mounted && widget.loaded && !_settled) {
              setState(() => _settled = true);
            }
          },
          child: keyedChild,
        ),
      ],
    );
  }
}
