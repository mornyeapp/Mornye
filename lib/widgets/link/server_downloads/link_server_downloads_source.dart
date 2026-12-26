import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/features/link_download_jobs.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';

export 'package:mornye/services/link/features/link_download_jobs.dart'
    show LinkDownloadJob, linkGroupDownloads;

// The Server downloads section reads the download host and its jobs only
// through this file, so its widgets and tests depend on these few
// providers rather than on the Link session behind them.

/// What the section shows of one download host.
class LinkServerDownloads {
  const LinkServerDownloads({
    this.connection = LinkConnectionState.disconnected,
    this.supportsJobs = false,
    this.jobs = const [],
    this.loading = false,
  });

  final LinkConnectionState connection;

  /// The host announced `downloads.jobs`: real progress and job actions.
  /// Without it [jobs] are the flat queue grouped by request, with no actions.
  final bool supportsJobs;

  /// The jobs not hidden on this device, newest first.
  final List<LinkDownloadJob> jobs;

  /// The first snapshot has not arrived yet.
  final bool loading;
}

/// What the section can ask of a download host.
abstract interface class LinkServerDownloadActions {
  Future<void> pause(String jobId);
  Future<void> resume(String jobId);
  Future<void> cancel(String jobId);
  Future<void> retry(String jobId);

  /// Hides [jobIds] in this app only ("Remove completed").
  Future<void> hide(Iterable<String> jobIds);

  /// The tracks of [jobId] with their outcome, from the flat queue.
  Future<List<LinkDesktopDownload>> tracksOf(String jobId);
}

/// The paired computers that download, in pairing order.
final linkServerDownloadHostsProvider = Provider<List<LinkServerRecord>>(
  (ref) => linkDownloadHosts(ref.watch(linkClientControllerProvider).servers),
);

/// The host that downloads, null without one.
final linkServerDownloadHostProvider = Provider<String?>(
  (ref) => ref.watch(linkDownloadHostIdProvider),
);

/// Makes [serverId] the host that downloads, as Settings does.
void linkChooseServerDownloadHost(WidgetRef ref, String serverId) =>
    ref.read(linkDownloadHostChoiceProvider.notifier).set(serverId);

/// The download state of host [serverId].
final linkServerDownloadsProvider = Provider.autoDispose
    .family<LinkServerDownloads, String>((ref, serverId) {
      final state = ref.watch(linkDownloadJobsProvider(serverId));
      return LinkServerDownloads(
        connection: state.connection,
        supportsJobs: state.controls,
        jobs: state.visible,
        loading: state.loading,
      );
    });

/// The actions on host [serverId].
final linkServerDownloadActionsProvider = Provider.autoDispose
    .family<LinkServerDownloadActions, String>(
      (ref, serverId) => _JobActions(ref, serverId),
    );

class _JobActions implements LinkServerDownloadActions {
  _JobActions(this._ref, this._serverId);

  final Ref _ref;
  final String _serverId;

  LinkDownloadJobs get _jobs =>
      _ref.read(linkDownloadJobsProvider(_serverId).notifier);

  @override
  Future<void> pause(String jobId) => _jobs.pause(jobId);

  @override
  Future<void> resume(String jobId) => _jobs.resume(jobId);

  @override
  Future<void> cancel(String jobId) => _jobs.cancel(jobId);

  @override
  Future<void> retry(String jobId) => _jobs.retry(jobId);

  @override
  Future<void> hide(Iterable<String> jobIds) async {
    final jobs = _jobs;
    for (final id in jobIds) {
      await jobs.hide(id);
    }
  }

  @override
  Future<List<LinkDesktopDownload>> tracksOf(String jobId) async {
    final client = _ref.read(linkDownloadClientProvider(_serverId));
    if (client == null) return const [];
    final items = linkParseDownloads(await client.get(LinkOps.downloads));
    return [
      for (final item in items)
        if (item.id.startsWith('$jobId:') || item.id == jobId) item,
    ];
  }
}
