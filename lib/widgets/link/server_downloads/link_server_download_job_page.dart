import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/link/server_downloads/link_save_job_offline_action.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_source.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_view.dart'
    show linkDownloadJobStatus;
import 'package:mornye/widgets/settings_group.dart';

/// The tracks of one server download job with their outcome.
final linkServerDownloadJobTracksProvider = FutureProvider.autoDispose
    .family<List<LinkDesktopDownload>, ({String serverId, String jobId})>(
      (ref, key) => ref
          .read(linkServerDownloadActionsProvider(key.serverId))
          .tracksOf(key.jobId),
    );

/// Builds extra actions for a finished job's page, such as "Save offline":
/// the [job] of host [serverId] and its [tracks] (empty until they load).
typedef LinkServerDownloadJobActionsBuilder =
    List<Widget> Function(
      BuildContext context,
      String serverId,
      LinkDownloadJob job,
      List<LinkDesktopDownload> tracks,
    );

/// The extra actions every finished job's page shows: "Save offline"
/// ([linkSaveJobOfflineActions]). Tests override it.
final linkServerDownloadJobExtraActionsProvider =
    Provider<LinkServerDownloadJobActionsBuilder?>(
      (ref) => linkSaveJobOfflineActions,
    );

/// A job's tracks, each with what became of it and whether the Library
/// already has it.
class LinkServerDownloadJobPage extends ConsumerWidget {
  const LinkServerDownloadJobPage({
    super.key,
    required this.serverId,
    required this.job,
    this.extraActions,
  });

  final String serverId;
  final LinkDownloadJob job;

  /// Actions under the summary once the job finished; defaults to
  /// [linkServerDownloadJobExtraActionsProvider].
  final LinkServerDownloadJobActionsBuilder? extraActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final key = (serverId: serverId, jobId: job.id);
    final tracks = ref.watch(linkServerDownloadJobTracksProvider(key));
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () =>
            ref.refresh(linkServerDownloadJobTracksProvider(key).future),
        child: CustomScrollView(
          slivers: [
            SliverAppBar(pinned: true, title: Text(job.title)),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Text(
                  [
                    l10n.serverDownloadsProgress(job.done, job.total),
                    linkDownloadJobStatus(l10n, job),
                  ].join(' · '),
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            ),
            if (job.finished)
              if ((extraActions ??
                      ref.watch(linkServerDownloadJobExtraActionsProvider))
                  case final builder?)
                SliverToBoxAdapter(
                  child: Padding(
                    key: const ValueKey('server-download-job-extra-actions'),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: builder(
                        context,
                        serverId,
                        job,
                        tracks.value ?? const [],
                      ),
                    ),
                  ),
                ),
            switch (tracks) {
              AsyncData(value: final tracks) when tracks.isNotEmpty =>
                SliverToBoxAdapter(
                  child: SettingsGroup(
                    children: [
                      for (final (i, track) in tracks.indexed)
                        _TrackRow(
                          key: ValueKey('server-download-track-${track.id}'),
                          track: track,
                          showDivider: i < tracks.length - 1,
                        ),
                    ],
                  ),
                ),
              AsyncData() || AsyncError() => SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      tracks.hasError
                          ? l10n.linkRequestFailed(job.title)
                          : l10n.serverDownloadsNoTracks,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              _ => const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: AppProgressIndicator.circular()),
                ),
              ),
            },
          ],
        ),
      ),
    );
  }
}

class _TrackRow extends ConsumerWidget {
  const _TrackRow({super.key, required this.track, required this.showDivider});

  final LinkDesktopDownload track;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final inLibrary = ref.watch(
      localLibraryProvider.select(
        (state) => state.existsInLibrary(
          trackName: track.title,
          artistName: track.artist,
        ),
      ),
    );
    final skipped = track.status == 'skipped' || track.status == 'exists';
    final outcome = track.failed
        ? l10n.linkDownloadStatusFailed
        : skipped
        ? l10n.serverDownloadsTrackSkipped
        : track.finished
        ? l10n.linkDownloadStatusDone
        : track.status == 'downloading'
        ? l10n.linkDownloadStatusDownloading
        : l10n.linkDownloadStatusQueued;
    return SettingsItem(
      title: track.title,
      titleTrailing: inLibrary
          ? const Padding(
              padding: EdgeInsets.only(left: 6),
              child: InLibraryBadge(),
            )
          : null,
      subtitle: [
        if (track.artist.isNotEmpty) track.artist,
        outcome,
      ].join(' · '),
      trailing: track.failed
          ? AppIcon.adaptive(Icons.error_outline, color: colors.error)
          : track.finished
          ? AppIcon.adaptive(Icons.check_circle_outline, color: colors.primary)
          : const SizedBox.shrink(),
      showDivider: showDivider,
    );
  }
}
