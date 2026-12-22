import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/editorial_notes.dart' show editorialNotesLine;
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_row_grid.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart'
    show DesktopCoverHover;
import 'package:mornye/widgets/desktop/reveal_action.dart';
import 'package:mornye/widgets/download_state_switcher.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_details.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show mediaRowCoverRadius, mediaRowCoverSize, mediaRowStyle;
import 'package:mornye/widgets/track_card.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;

/// How a row takes part in a list's selection of episodes.
class PodcastEpisodeSelection {
  const PodcastEpisodeSelection({
    required this.active,
    required this.selected,
    required this.onStart,
    required this.onTap,
    required this.onHold,
    required this.onModifierClick,
  });

  /// The list is selecting: a tap runs [onTap], a long press [onHold].
  final bool active;
  final bool selected;

  /// Select in the row's menu: starts selecting with this row.
  final VoidCallback onStart;
  final VoidCallback onTap;
  final VoidCallback onHold;

  /// A Cmd/Ctrl or Shift click on a computer while not selecting.
  final ValueChanged<DesktopClick> onModifierClick;
}

/// One episode in any list: artwork, title, date and length (or time
/// left), the new, played and progress marks, and one download control.
/// A tap plays it with [queue] (the list on screen) as the queue; a long
/// press or a secondary click opens its menu. With [selection], the row
/// can be selected as well.
class PodcastEpisodeRow extends ConsumerWidget {
  const PodcastEpisodeRow({
    super.key,
    required this.view,
    required this.queue,
    required this.index,
    this.showShowTitle = false,
    this.canDownload = true,
    this.isNew,
    this.selection,
  });

  final PodcastEpisodeView view;
  final List<PodcastEpisodeView> queue;
  final int index;

  /// Names the show, for lists that mix shows.
  final bool showShowTitle;

  /// False for a show not followed yet: its downloads wait for a follow.
  final bool canDownload;

  /// Overrides [PodcastEpisodeView.isNew], so a show page keeps the marks
  /// it opened with after it clears them.
  final bool? isNew;

  final PodcastEpisodeSelection? selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCurrent = ref.watch(
      currentMediaItemProvider.select((item) => item.value?.id == view.id),
    );
    final isPlaying = isCurrent && ref.watch(playbackPlayingProvider);
    final selection = this.selection;
    final selecting = selection?.active ?? false;
    // The episode playing pauses or goes on, as a station row does.
    void play() => ignorePodcastFuture(
      isCurrent
          ? ref.read(musicPlayerControllerProvider).togglePlayPause(isPlaying)
          : ref.read(podcastEpisodePlayerProvider).play(queue, index),
    );
    void tap() {
      if (selection == null) return play();
      if (selecting) return selection.onTap();
      // A computer plays on a click and selects on a modifier click.
      if (!isDesktopPlatform) return play();
      handleDesktopRowClick(
        view.id,
        select: selection.onModifierClick,
        activate: play,
      );
    }

    if (context.isMornye && isDesktopPlatform) {
      return Builder(
        builder: (rowContext) => _desktopRow(
          rowContext,
          ref,
          isCurrent: isCurrent,
          isPlaying: isPlaying,
          selected: selecting && selection!.selected,
          onTap: tap,
          onLongPress: selecting
              ? selection!.onHold
              : () => showPodcastEpisodeMenu(
                  rowContext,
                  ref,
                  view,
                  position: contextMenuOriginOf(rowContext) ?? Offset.zero,
                  canDownload: canDownload,
                  onSelect: selection?.onStart,
                ),
          onMenu: (position) => showPodcastEpisodeMenu(
            rowContext,
            ref,
            view,
            position: position,
            canDownload: canDownload,
            onSelect: selecting ? null : selection?.onStart,
          ),
        ),
      );
    }
    final artwork = PodcastArtwork(
      url: view.episode.imageUrl ?? view.show.imageUrl,
      size: mediaRowCoverSize(context),
      borderRadius: mediaRowCoverRadius(context),
    );
    return Builder(
      builder: (rowContext) => TrackCard(
        style: mediaRowStyle(context),
        isCurrent: isCurrent,
        isPlaying: isPlaying,
        isSelectionMode: selecting,
        isSelected: selecting && selection!.selected,
        leadingArtwork: true,
        leadingRadius: mediaRowCoverRadius(context),
        // A Material computer's pointer finds Play over the cover, as on
        // the song rows.
        leading: materialWideLayout(context) && isDesktopPlatform && !selecting
            ? Stack(
                children: [
                  artwork,
                  DesktopCoverHover(
                    borderRadius: mediaRowCoverRadius(context),
                    playTooltip: context.l10n.tooltipPlay,
                    onPlay: isCurrent ? null : play,
                  ),
                ],
              )
            : artwork,
        title: view.episode.title,
        subtitle: PodcastEpisodeSubtitle(
          view: view,
          isNew: isNew ?? view.isNew,
          showShowTitle: showShowTitle,
        ),
        trailing: PodcastDownloadControl(view: view, canDownload: canDownload),
        queueSwipe: mediaQueueSwipe(ref, () async => [_playable(view)]),
        onTap: tap,
        onLongPress: selecting
            ? selection!.onHold
            : () => showPodcastEpisodeMenu(
                rowContext,
                ref,
                view,
                position: contextMenuOriginOf(rowContext) ?? Offset.zero,
                canDownload: canDownload,
                onSelect: selection?.onStart,
              ),
        onContextMenu: (position) => showPodcastEpisodeMenu(
          rowContext,
          ref,
          view,
          position: position,
          canDownload: canDownload,
          onSelect: selecting ? null : selection?.onStart,
        ),
      ),
    );
  }

  /// The row of a Mornye computer: a song table's cousin with a mark for
  /// the current or a new episode, the length or time left at the end and
  /// the download glyph before More.
  Widget _desktopRow(
    BuildContext context,
    WidgetRef ref, {
    required bool isCurrent,
    required bool isPlaying,
    required bool selected,
    required VoidCallback onTap,
    required VoidCallback onLongPress,
    required ValueChanged<Offset> onMenu,
  }) {
    final l10n = context.l10n;
    final progress = view.progress;
    final length = view.episode.duration;
    final fresh = isNew ?? view.isNew;
    final segment = context
        .dependOnInheritedWidgetOfExactType<TrackCardSegment>();
    final content = selected ? Colors.white : null;
    final date = view.episode.published;
    final details = [
      if (showShowTitle) view.show.title,
      if (date != null) podcastDateLabel(context, date),
    ].join(' · ');
    return DesktopMediaRow(
      title: view.episode.title,
      semanticLabel: [
        view.episode.title,
        if (fresh) l10n.podcastNew,
        if (view.isPlayed) l10n.podcastPlayed,
      ].join(', '),
      selected: selected,
      rule: !(segment?.last ?? false),
      mark: isCurrent
          ? DesktopMediaSpeaker(playing: isPlaying, color: content)
          : fresh
          ? DesktopMediaDot(label: l10n.podcastNew)
          : null,
      cover: showShowTitle
          ? PodcastArtwork(
              url: view.episode.imageUrl ?? view.show.imageUrl,
              size: DesktopMediaRowLayout.cover,
              borderRadius: BorderRadius.zero,
            )
          : null,
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (view.isPlayed) ...[
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 3),
                  child: AppIcon.adaptive(
                    Icons.check_circle,
                    size: 11,
                    color: content ?? Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
              TextSpan(text: l10n.podcastPlayed),
              if (details.isNotEmpty) const TextSpan(text: ' · '),
            ],
            TextSpan(text: details),
          ],
        ),
      ),
      figure: view.isInProgress && progress != null
          ? progress.duration > Duration.zero
                ? DesktopMediaProgress(
                    fraction: progress.fraction,
                    label: l10n.podcastTimeLeft(
                      podcastLengthLabel(context, progress.remaining),
                    ),
                  )
                : null
          : length != null && length > Duration.zero
          ? Text(podcastLengthLabel(context, length))
          : null,
      actions: (hovered) => [
        PodcastDesktopDownloadGlyph(
          view: view,
          canDownload: canDownload,
          revealed: hovered,
          color: content,
        ),
      ],
      onTap: onTap,
      onLongPress: onLongPress,
      onMenu: onMenu,
    );
  }
}

PlayableMedia _playable(PodcastEpisodeView view) => episodePlayable(
  view.episode,
  view.show,
  downloadedPath: view.downloadedPath,
);

/// The row's second line: new mark, show, date, length or time left, the
/// played mark, and a thin progress line while started.
class PodcastEpisodeSubtitle extends StatelessWidget {
  const PodcastEpisodeSubtitle({
    super.key,
    required this.view,
    required this.isNew,
    this.showShowTitle = false,
  });

  final PodcastEpisodeView view;
  final bool isNew;
  final bool showShowTitle;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final progress = view.progress;
    final started = view.isInProgress;
    final length = view.episode.duration;
    final parts = <String>[
      if (showShowTitle) view.show.title,
      if (view.episode.published case final date?)
        podcastDateLabel(context, date),
      if (started && progress != null && progress.duration > Duration.zero)
        l10n.podcastTimeLeft(podcastLengthLabel(context, progress.remaining))
      else if (length != null && length > Duration.zero)
        podcastLengthLabel(context, length),
    ];
    final line = Text.rich(
      TextSpan(
        children: [
          if (isNew) ...[
            TextSpan(
              text: l10n.podcastNew,
              style: TextStyle(
                color: colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (parts.isNotEmpty || view.isPlayed) const TextSpan(text: ' · '),
          ],
          if (view.isPlayed) ...[
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 4),
                child: AppIcon.adaptive(Icons.check_circle, size: 14),
              ),
            ),
            TextSpan(text: l10n.podcastPlayed),
            if (parts.isNotEmpty) const TextSpan(text: ' · '),
          ],
          TextSpan(text: parts.join(' · ')),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (!started || progress == null) return line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        line,
        const SizedBox(height: 6),
        _ProgressLine(fraction: progress.fraction),
      ],
    );
  }
}

/// How far a started episode was heard, as a thin line.
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      value: '${(fraction * 100).round()}%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 3,
          width: double.infinity,
          child: ColoredBox(
            color: colorScheme.onSurface.withValues(alpha: 0.12),
            child: FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: fraction.clamp(0.02, 1.0),
              child: ColoredBox(color: colorScheme.primary),
            ),
          ),
        ),
      ),
    );
  }
}

/// An episode as a cell of a [DesktopRowGrid], for Mornye on a computer, as
/// the reference app's episode grid: the show over the episode's title and
/// two lines of its notes, and the progress and time left while started. A
/// tap plays it with [queue]; More and a right press open its menu.
class PodcastEpisodeGridCell extends ConsumerWidget {
  const PodcastEpisodeGridCell({
    super.key,
    required this.view,
    required this.queue,
    required this.index,
  });

  final PodcastEpisodeView view;
  final List<PodcastEpisodeView> queue;
  final int index;

  static final _notes = <String, String>{};

  /// The notes as one line, kept so a rebuild does not parse them again.
  static String _notesLine(PodcastEpisode episode) {
    if (_notes.length > 300) _notes.clear();
    return _notes[episode.id] ??= editorialNotesLine(episode.description);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final isCurrent = ref.watch(
      currentMediaItemProvider.select((item) => item.value?.id == view.id),
    );
    final isPlaying = isCurrent && ref.watch(playbackPlayingProvider);
    final progress = view.isInProgress ? view.progress : null;
    final length = view.episode.duration;
    final notes = _notesLine(view.episode);
    // Without notes, the date and length say what the episode is.
    final details = notes.isNotEmpty
        ? notes
        : [
            if (view.episode.published case final date?)
              podcastDateLabel(context, date),
            if (length != null && length > Duration.zero)
              podcastLengthLabel(context, length),
          ].join(' · ');
    final family = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    final colors = Theme.of(context).colorScheme;
    return DesktopRowGridCell(
      art: PodcastArtwork(
        url: view.episode.imageUrl ?? view.show.imageUrl,
        size: DesktopRowGrid.art,
        borderRadius: BorderRadius.circular(6),
      ),
      caption: view.show.title,
      title: view.episode.title,
      details: details,
      explicit: view.episode.explicit,
      below: progress == null || progress.duration <= Duration.zero
          ? null
          : Row(
              children: [
                Expanded(child: _ProgressLine(fraction: progress.fraction)),
                const SizedBox(width: 8),
                Text(
                  l10n.podcastTimeLeft(
                    podcastLengthLabel(context, progress.remaining),
                  ),
                  style: TextStyle(
                    fontFamily: family,
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
      current: isCurrent,
      playing: isPlaying,
      onTap: () => ignorePodcastFuture(
        isCurrent
            ? ref.read(musicPlayerControllerProvider).togglePlayPause(isPlaying)
            : ref.read(podcastEpisodePlayerProvider).play(queue, index),
      ),
      onMenu: (position) =>
          showPodcastEpisodeMenu(context, ref, view, position: position),
    );
  }
}

/// Where the download of an episode stands, as one control: download, a
/// ring with cancel, downloaded, or failed with try again.
class PodcastDownloadControl extends ConsumerWidget {
  const PodcastDownloadControl({
    super.key,
    required this.view,
    this.canDownload = true,
  });

  final PodcastEpisodeView view;
  final bool canDownload;

  // Each state's button gives under the finger, as the row's play does,
  // and a new state comes in as on the download queue's rows.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final control = _control(context, ref);
    if (!materialRefreshedLayout(context)) return control;
    final phase = canDownload
        ? ref.watch(podcastDownloadStateProvider(view.id)).phase
        : null;
    final shown = switch (phase) {
      null => 'off',
      PodcastDownloadPhase.none when view.isDownloaded => 'done',
      PodcastDownloadPhase.queued || PodcastDownloadPhase.running => 'active',
      final phase => phase.name,
    };
    return PhonePressGive(
      enabled: canDownload,
      child: DownloadStateSwitcher(state: shown, child: control),
    );
  }

  Widget _control(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    if (!canDownload) {
      return IconButton(
        tooltip: l10n.podcastDownloadNeedsFollow,
        onPressed: null,
        icon: AppIcon.adaptive(Icons.download_outlined),
      );
    }
    final state = ref.watch(podcastDownloadStateProvider(view.id));
    final actions = ref.read(podcastActionsProvider);
    final downloaded =
        state.phase == PodcastDownloadPhase.done ||
        (state.phase == PodcastDownloadPhase.none && view.isDownloaded);
    if (downloaded) {
      return IconButton(
        tooltip: l10n.podcastDownloaded,
        onPressed: () => confirmRemovePodcastDownload(context, ref, view),
        icon: AppIcon.adaptive(
          Icons.download_done_rounded,
          color: colorScheme.primary,
        ),
      );
    }
    switch (state.phase) {
      case PodcastDownloadPhase.queued || PodcastDownloadPhase.running:
        final running = state.phase == PodcastDownloadPhase.running;
        final fraction = running ? state.fraction : null;
        final tooltip = state.waitingForWifi
            ? l10n.podcastDownloadWaitingWifi
            : running && fraction != null
            ? l10n.podcastDownloadProgress((fraction * 100).round())
            : running
            ? l10n.podcastDownloadCancel
            : l10n.podcastDownloadQueued;
        return IconButton(
          tooltip: tooltip,
          onPressed: () => ignorePodcastFuture(actions.cancel(view.id)),
          icon: SizedBox.square(
            dimension: 26,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: AppProgressIndicator.circular(
                    value: fraction,
                    strokeWidth: 2.5,
                    wavy: false,
                    color: colorScheme.primary,
                  ),
                ),
                AppIcon.adaptive(Icons.close, size: 14),
              ],
            ),
          ),
        );
      case PodcastDownloadPhase.failed:
        return IconButton(
          tooltip:
              '${l10n.podcastDownloadFailed}. '
              '${podcastDownloadErrorText(context, state.failure)} '
              '${l10n.podcastTryAgain}',
          onPressed: () => ignorePodcastFuture(actions.download(view.episode)),
          icon: AppIcon.adaptive(Icons.error_outline, color: colorScheme.error),
        );
      case PodcastDownloadPhase.none || PodcastDownloadPhase.done:
        return IconButton(
          tooltip: l10n.podcastDownloadEpisode,
          onPressed: () => ignorePodcastFuture(actions.download(view.episode)),
          icon: AppIcon.adaptive(Icons.download_outlined),
        );
    }
  }
}

/// The download slot of a Mornye desktop episode row: a gray glyph for a
/// saved file, a small ring while it downloads, a red mark after a failure,
/// and Download only while [revealed]. A blank slot keeps rows aligned.
class PodcastDesktopDownloadGlyph extends ConsumerWidget {
  const PodcastDesktopDownloadGlyph({
    super.key,
    required this.view,
    required this.canDownload,
    required this.revealed,
    this.color,
  });

  final PodcastEpisodeView view;
  final bool canDownload;
  final bool revealed;

  /// White on a selected row.
  final Color? color;

  static const _blank = SizedBox.square(dimension: DesktopMediaRowLayout.glyph);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canDownload) return _blank;
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final state = ref.watch(podcastDownloadStateProvider(view.id));
    final actions = ref.read(podcastActionsProvider);
    Widget glyph(
      IconData icon,
      String tooltip,
      VoidCallback onPressed, {
      Color? tint,
    }) => Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: DesktopGlyphButton(
        icon: icon,
        label: tooltip,
        size: DesktopMediaRowLayout.glyph,
        glyphSize: 16,
        color: color ?? tint,
        onPressed: onPressed,
      ),
    );
    final downloaded =
        state.phase == PodcastDownloadPhase.done ||
        (state.phase == PodcastDownloadPhase.none && view.isDownloaded);
    if (downloaded) {
      // A filled arrow, so it does not read as the played check.
      return glyph(
        CupertinoIcons.arrow_down_circle_fill,
        l10n.podcastDownloaded,
        () => confirmRemovePodcastDownload(context, ref, view),
      );
    }
    switch (state.phase) {
      case PodcastDownloadPhase.queued || PodcastDownloadPhase.running:
        final running = state.phase == PodcastDownloadPhase.running;
        final fraction = running ? state.fraction : null;
        final tooltip = state.waitingForWifi
            ? l10n.podcastDownloadWaitingWifi
            : running && fraction != null
            ? l10n.podcastDownloadProgress((fraction * 100).round())
            : running
            ? l10n.podcastDownloadCancel
            : l10n.podcastDownloadQueued;
        final ring = SizedBox.square(
          dimension: 15,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: fraction == null
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: color ?? scheme.onSurfaceVariant,
                            width: 1.5,
                          ),
                        ),
                      )
                    : CircularProgressIndicator(
                        value: fraction,
                        strokeWidth: 1.75,
                        color: color ?? scheme.primary,
                        backgroundColor: (color ?? scheme.onSurface).withValues(
                          alpha: 0.15,
                        ),
                      ),
              ),
              SizedBox.square(
                dimension: 5,
                child: ColoredBox(color: color ?? scheme.onSurfaceVariant),
              ),
            ],
          ),
        );
        return Tooltip(
          message: tooltip,
          excludeFromSemantics: true,
          child: Semantics(
            button: true,
            label: tooltip,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => ignorePodcastFuture(actions.cancel(view.id)),
              child: SizedBox.square(
                dimension: DesktopMediaRowLayout.glyph,
                child: Center(child: ring),
              ),
            ),
          ),
        );
      case PodcastDownloadPhase.failed:
        return glyph(
          Icons.error_outline,
          '${l10n.podcastDownloadFailed}. '
          '${podcastDownloadErrorText(context, state.failure)} '
          '${l10n.podcastTryAgain}',
          () => ignorePodcastFuture(actions.download(view.episode)),
          tint: scheme.error,
        );
      case PodcastDownloadPhase.none || PodcastDownloadPhase.done:
        if (!revealed) return _blank;
        return glyph(
          Icons.download_outlined,
          l10n.podcastDownloadEpisode,
          () => ignorePodcastFuture(actions.download(view.episode)),
        );
    }
  }
}

/// Asks before deleting the downloaded file of [view].
Future<void> confirmRemovePodcastDownload(
  BuildContext context,
  WidgetRef ref,
  PodcastEpisodeView view,
) async {
  final l10n = context.l10n;
  final confirmed = await showAppConfirmDialog(
    context,
    title: l10n.podcastRemoveDownload,
    message: l10n.podcastRemoveDownloadMessage(view.episode.title),
    confirmLabel: l10n.dialogRemove,
    destructive: true,
  );
  if (!confirmed) return;
  await ref.read(podcastActionsProvider).removeDownload(view.episode);
}

/// The menu of one episode at [position]: queue, played, download, share
/// and details, and Select where the list has [onSelect].
Future<void> showPodcastEpisodeMenu(
  BuildContext context,
  WidgetRef ref,
  PodcastEpisodeView view, {
  required Offset position,
  bool canDownload = true,
  VoidCallback? onSelect,
}) async {
  final l10n = context.l10n;
  final actions = ref.read(podcastActionsProvider);
  final controller = ref.read(musicPlayerControllerProvider);
  final playerUi = ref.read(playerUiEnabledProvider);
  final state = canDownload
      ? ref.read(podcastDownloadStateProvider(view.id))
      : PodcastDownloadState.none;
  final downloaded =
      state.phase == PodcastDownloadPhase.done ||
      (state.phase == PodcastDownloadPhase.none && view.isDownloaded);
  final savedPath = !downloaded
      ? null
      : state.phase == PodcastDownloadPhase.done
      ? state.path
      : view.downloadedPath;
  final active = state.isActive;
  final link = view.episode.link ?? view.episode.audioUrl;
  void queue({required bool playNext}) {
    final playable = _playable(view);
    unawaited(
      (playNext
              ? controller.playNext(playable)
              : controller.addToQueue(playable))
          .then((_) {
            if (context.mounted) {
              showPodcastMessage(
                context,
                playNext
                    ? l10n.snackbarPlayingNext
                    : l10n.snackbarAddedToQueueGeneric,
              );
            }
          }),
    );
  }

  await showContextMenu(
    context,
    position: position,
    origin: contextMenuOriginOf(context),
    title: view.episode.title,
    subtitle: view.show.title,
    groups: [
      if (playerUi)
        [
          ContextMenuAction(
            icon: Icons.playlist_play,
            label: l10n.trackPlayNext,
            onSelected: () => queue(playNext: true),
          ),
          ContextMenuAction(
            icon: Icons.queue_music,
            label: l10n.trackAddToQueue,
            onSelected: () => queue(playNext: false),
          ),
        ],
      [
        ContextMenuAction(
          icon: view.isPlayed ? Icons.remove_done : Icons.done_all,
          label: view.isPlayed
              ? l10n.podcastMarkUnplayed
              : l10n.podcastMarkPlayed,
          onSelected: () => ignorePodcastFuture(
            actions.markPlayed(view.episode, !view.isPlayed),
          ),
        ),
        if (!canDownload)
          ContextMenuAction(
            icon: Icons.download_outlined,
            label: l10n.podcastDownloadNeedsFollow,
            onSelected: null,
          )
        else if (downloaded) ...[
          ?revealMenuAction(context, savedPath),
          ContextMenuAction(
            icon: Icons.delete_outline,
            label: l10n.podcastRemoveDownload,
            destructive: true,
            onSelected: () => ignorePodcastFuture(
              confirmRemovePodcastDownload(context, ref, view),
            ),
          ),
        ] else if (active)
          ContextMenuAction(
            icon: Icons.close,
            label: l10n.podcastDownloadCancel,
            onSelected: () => ignorePodcastFuture(actions.cancel(view.id)),
          )
        else
          ContextMenuAction(
            icon: Icons.download_outlined,
            label: l10n.podcastDownloadEpisode,
            onSelected: () =>
                ignorePodcastFuture(actions.download(view.episode)),
          ),
      ],
      [
        if (onSelect != null)
          ContextMenuAction(
            icon: Icons.check_circle_outline,
            label: l10n.podcastSelectEpisode,
            onSelected: onSelect,
          ),
        ContextMenuAction(
          icon: Icons.ios_share,
          label: l10n.podcastShareEpisode,
          onSelected: () => ignorePodcastFuture(
            SharePlus.instance
                .share(ShareParams(text: '${view.episode.title}\n$link'))
                .then((_) {}),
          ),
        ),
        ContextMenuAction(
          icon: Icons.info_outline,
          label: l10n.podcastEpisodeDetails,
          onSelected: () => showPodcastEpisodeDetails(context, view),
        ),
      ],
    ],
  );
}
