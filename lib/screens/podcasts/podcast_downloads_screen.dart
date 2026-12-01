import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/file_access.dart' show fileStat;
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_row.dart';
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
      final database = ref.watch(podcastDatabaseProvider);
      final downloads = ref.watch(podcastDownloadsProvider);
      final shows = {for (final show in await database.shows()) show.id: show};
      final entries = <PodcastDownloadEntry>[];
      for (final record in await database.downloads()) {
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
    final total = ref.watch(podcastDownloadsSizeProvider).value;
    final list = entries.value;
    final active = [
      for (final entry in list ?? const <PodcastDownloadEntry>[])
        if (entry.downloading) entry,
    ];
    final saved = [
      for (final entry in list ?? const <PodcastDownloadEntry>[])
        if (!entry.downloading) entry,
    ];
    final inset = podcastPageInset(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.podcastDownloads),
          if (total != null && total > 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(inset, 0, inset, 0),
                child: Text(
                  l10n.podcastDownloadsTotal(formatBytes(total)),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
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
              child: EmptyState(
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
              _run(active),
            ],
            if (saved.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: PodcastSectionTitle(
                  title: l10n.podcastDownloaded,
                  inset: inset,
                ),
              ),
              _run(saved),
            ],
          ],
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  Widget _run(List<PodcastDownloadEntry> entries) => Builder(
    builder: (context) => SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) => TrackCardSegment.at(
          key: ValueKey(entries[index].view.id),
          index: index,
          count: entries.length,
          child: _DownloadRow(
            entry: entries[index],
            queue: [for (final entry in entries) entry.view],
            index: index,
          ),
        ),
      ),
    ),
  );
}

class _DownloadRow extends ConsumerWidget {
  const _DownloadRow({
    required this.entry,
    required this.queue,
    required this.index,
  });

  final PodcastDownloadEntry entry;
  final List<PodcastEpisodeView> queue;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final view = entry.view;
    final state = ref.watch(podcastDownloadStateProvider(view.id));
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
    return TrackCard(
      style: collectionTrackCardStyle(context),
      leadingArtwork: true,
      leading: PodcastArtwork(
        url: view.episode.imageUrl ?? view.show.imageUrl,
        size: context.tokens.coverList,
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
      onTap: entry.downloading
          ? null
          : () => ignorePodcastFuture(
              ref.read(podcastEpisodePlayerProvider).play(queue, index),
            ),
    );
  }
}
