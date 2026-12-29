import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/podcasts/podcast_list_screens.dart'
    show PodcastEmptyNote;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart' show fileStat;
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_download_row.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_row.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show
        mediaRowCoverRadius,
        mediaRowCoverSize,
        mediaRowStyle,
        radioHeadingInset;
import 'package:mornye/widgets/track_card.dart';

/// One saved or saving episode download and the bytes its file takes.
@immutable
class PodcastDownloadEntry {
  const PodcastDownloadEntry({
    required this.view,
    required this.downloading,
    this.bytes,
  });

  final PodcastEpisodeView view;

  /// Queued, running or failed, as opposed to saved.
  final bool downloading;
  final int? bytes;
}

/// Every episode download the store keeps, newest episode first.
final podcastDownloadEntriesProvider =
    FutureProvider.autoDispose<List<PodcastDownloadEntry>>((ref) async {
      ref.watch(podcastDownloadsRevisionProvider);
      ref.watch(podcastStoreRevisionProvider);
      ref.watch(podcastProgressRevisionProvider);
      final database = ref.watch(podcastDatabaseProvider);
      final downloads = ref.watch(podcastDownloadsProvider);
      final shows = {for (final show in await database.shows()) show.id: show};
      final records = await database.downloads();
      final progress = await ref
          .read(podcastProgressStoreProvider)
          .forCollections([
            for (final record in records) record.episode.showId,
          ]);
      final entries = <PodcastDownloadEntry>[];
      for (final record in records) {
        final show = shows[record.episode.showId];
        if (show == null) continue;
        final state = downloads.current(record.id);
        final path = state.phase == PodcastDownloadPhase.done
            ? state.path
            : state.phase == PodcastDownloadPhase.none &&
                  record.downloadState == 'done'
            ? record.downloadedPath
            : null;
        final stat = path == null ? null : await fileStat(path);
        final bytes = stat == null ? null : stat.size ?? 0;
        entries.add(
          PodcastDownloadEntry(
            view: PodcastEpisodeView(
              episode: record.episode,
              show: show,
              progress: progress[show.id]?[record.id],
              downloadedPath: bytes == null ? null : path,
            ),
            downloading: path == null,
            bytes: bytes,
          ),
        );
      }
      return List.unmodifiable(entries);
    });

/// Downloaded and downloading episodes, with sizes, cancel and remove, and
/// the space they take together.
class PodcastDownloadsScreen extends ConsumerWidget {
  const PodcastDownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final entries = ref.watch(podcastDownloadEntriesProvider);
    final list = entries.value;
    // The rows know their sizes, so the total never comes after them.
    final total =
        ref.watch(podcastDownloadsSizeProvider).value ??
        (list ?? const <PodcastDownloadEntry>[]).fold<int>(
          0,
          (sum, entry) => sum + (entry.bytes ?? 0),
        );
    final sized = list != null && total > 0;
    final active = [
      for (final entry in list ?? const <PodcastDownloadEntry>[])
        if (entry.downloading) entry,
    ];
    final saved = [
      for (final entry in list ?? const <PodcastDownloadEntry>[])
        if (!entry.downloading) entry,
    ];
    final desktopList = context.isMornye && isDesktopPlatform;
    // A computer lines the headings up with the Downloads page's rows.
    final inset = desktopList
        ? desktopMediaListInset(context, detail: false)
        // The refreshed look keeps the total under the large title's 24.
        : materialRefreshedLayout(context)
        ? radioHeadingInset(context)
        : podcastPageInset(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.podcastDownloads),
          ...fadeLoadedState(
            context,
            loading: list == null,
            key: const ValueKey('podcast-downloads-state'),
            [
              if (sized)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(inset, 0, inset, 0),
                    child: Text(
                      l10n.podcastDownloadsTotal(formatBytes(total)),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: desktopList ? 12 : null,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              if (list == null)
                const SliverToBoxAdapter(
                  child: TrackListSkeleton(itemCount: 6, underHeader: false),
                )
              else if (list.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: PodcastEmptyNote(
                    icon: Icons.download_outlined,
                    title: l10n.podcastDownloadsEmptyTitle,
                    message: l10n.podcastDownloadsEmptyMessage,
                  ),
                )
              else ...[
                if (active.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: PodcastSectionTitle(
                      title: l10n.podcastDownloading,
                      inset: inset,
                    ),
                  ),
                  _run(ref, active),
                ],
                if (saved.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: PodcastSectionTitle(
                      title: l10n.podcastDownloaded,
                      inset: inset,
                    ),
                  ),
                  _run(ref, saved),
                ],
              ],
            ],
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  Widget _run(WidgetRef ref, List<PodcastDownloadEntry> entries) {
    // All saved rows play the same queue. Scrolling alone never needs it.
    late final queue = [for (final entry in entries) entry.view];
    void play(int index) => ignorePodcastFuture(
      ref.read(podcastEpisodePlayerProvider).play(queue, index),
    );
    return Builder(
      builder: (context) => SliverPadding(
        // The desktop row keeps its own gutter.
        padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
        sliver: SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, index) => TrackCardSegment.at(
            key: ValueKey(entries[index].view.id),
            index: index,
            count: entries.length,
            child: _DownloadRow(
              entry: entries[index],
              onPlay: entries[index].downloading ? null : () => play(index),
            ),
          ),
        ),
      ),
    );
  }
}

class _DownloadRow extends ConsumerWidget {
  const _DownloadRow({required this.entry, required this.onPlay});

  final PodcastDownloadEntry entry;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final view = entry.view;
    final state = ref.watch(podcastDownloadStateProvider(view.id));
    final isCurrent = ref.watch(
      currentMediaItemProvider.select((item) => item.value?.id == view.id),
    );
    final isPlaying = isCurrent && ref.watch(playbackPlayingProvider);
    // The episode playing pauses or goes on, as an episode row does.
    final onTap = isCurrent
        ? () => ignorePodcastFuture(
            ref.read(musicPlayerControllerProvider).togglePlayPause(isPlaying),
          )
        : onPlay;
    final playing = isCurrent ? isPlaying : null;
    final bytes = entry.bytes;
    final String detail;
    if (!entry.downloading) {
      detail = bytes == null ? '' : formatBytes(bytes);
    } else if (state.phase == PodcastDownloadPhase.failed) {
      detail = podcastDownloadErrorText(context, state.failure);
    } else if (state.waitingForWifi) {
      detail = l10n.podcastDownloadWaitingWifi;
    } else if (state.phase == PodcastDownloadPhase.running) {
      final total = state.total;
      detail = total == null
          ? formatBytes(state.received)
          : '${formatBytes(state.received)} / ${formatBytes(total)}';
    } else {
      detail = l10n.podcastDownloadQueued;
    }
    if (context.isMornye && isDesktopPlatform) {
      return _desktop(context, ref, state, detail, playing, onTap);
    }
    return TrackCard(
      style: mediaRowStyle(context),
      isCurrent: isCurrent,
      isPlaying: isPlaying,
      leadingArtwork: true,
      leadingRadius: mediaRowCoverRadius(context),
      leading: PodcastArtwork(
        url: view.episode.imageUrl ?? view.show.imageUrl,
        size: mediaRowCoverSize(context),
        borderRadius: mediaRowCoverRadius(context),
      ),
      title: view.episode.title,
      subtitle: Text(
        [view.show.title, if (detail.isNotEmpty) detail].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: entry.downloading
          ? PodcastDownloadControl(view: view)
          : IconButton(
              tooltip: l10n.podcastRemoveDownload,
              onPressed: () => confirmRemovePodcastDownload(context, ref, view),
              icon: AppIcon.adaptive(Icons.delete_outline),
            ),
      onTap: onTap,
    );
  }

  /// The Mornye desktop row, as the Downloads page's: the show under the
  /// title, a status column with a thin bar while it saves, one gray glyph
  /// and More. [playing] is null unless this episode is the current one.
  Widget _desktop(
    BuildContext context,
    WidgetRef ref,
    PodcastDownloadState state,
    String detail,
    bool? playing,
    VoidCallback? onTap,
  ) {
    final l10n = context.l10n;
    final view = entry.view;
    final scheme = Theme.of(context).colorScheme;
    final actions = ref.read(podcastActionsProvider);
    final gray = TextStyle(
      fontSize: 11,
      height: 14 / 11,
      color: scheme.onSurfaceVariant,
    );
    final failed = state.phase == PodcastDownloadPhase.failed;
    final fraction = state.phase == PodcastDownloadPhase.running
        ? state.fraction
        : null;
    final line = Text(
      detail,
      maxLines: failed ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: failed ? gray.copyWith(color: scheme.error) : gray,
    );
    return DesktopDownloadRow(
      cover: PodcastArtwork(
        url: view.episode.imageUrl ?? view.show.imageUrl,
        size: DesktopDownloadLayout.cover,
        borderRadius: BorderRadius.zero,
      ),
      title: view.episode.title,
      mark: playing == null ? null : DesktopMediaSpeaker(playing: playing),
      subtitle: Text(
        view.show.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      status: detail.isEmpty
          ? null
          : fraction == null
          ? line
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DesktopDownloadBar(value: fraction),
                const SizedBox(height: 5),
                line,
              ],
            ),
      actions: [
        if (!entry.downloading)
          DesktopDownloadGlyphButton(
            icon: CupertinoIcons.trash,
            size: 16,
            tooltip: l10n.podcastRemoveDownload,
            onPressed: () => confirmRemovePodcastDownload(context, ref, view),
          )
        else if (failed)
          DesktopDownloadGlyphButton(
            icon: CupertinoIcons.arrow_clockwise,
            size: 16,
            tooltip: l10n.podcastTryAgain,
            onPressed: () =>
                ignorePodcastFuture(actions.download(view.episode)),
          )
        else
          DesktopDownloadGlyphButton(
            icon: CupertinoIcons.xmark_circle_fill,
            tooltip: l10n.podcastDownloadCancel,
            onPressed: () => ignorePodcastFuture(actions.cancel(view.id)),
          ),
      ],
      moreTooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onMenu: (position) =>
          showPodcastEpisodeMenu(context, ref, view, position: position),
      onLongPress: () => showPodcastEpisodeMenu(
        context,
        ref,
        view,
        position: contextMenuOriginOf(context) ?? Offset.zero,
      ),
      onTap: onTap,
    );
  }
}
