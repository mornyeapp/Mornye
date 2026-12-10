import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/features/link_download_completion.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/features/link_download_jobs.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

/// The actions of a finished job's page that this feature adds: "Save
/// offline" when the job downloaded songs.
List<Widget> linkSaveJobOfflineActions(
  BuildContext context,
  String serverId,
  LinkDownloadJob job,
  List<LinkDesktopDownload> tracks,
) => job.finished && job.completed > 0
    ? [
        LinkSaveJobOfflineButton(
          key: const ValueKey('server-download-save-offline'),
          serverId: serverId,
          job: job,
          tracks: tracks,
        ),
      ]
    : const [];

/// "Save offline": copies the songs [job] downloaded on host [serverId] to
/// this phone ([linkSaveDownloadJobOffline]) and says how it went.
class LinkSaveJobOfflineButton extends ConsumerStatefulWidget {
  const LinkSaveJobOfflineButton({
    super.key,
    required this.serverId,
    required this.job,
    this.tracks = const [],
  });

  final String serverId;
  final LinkDownloadJob job;

  /// The job's tracks when the page has them; read from the host otherwise.
  final List<LinkDesktopDownload> tracks;

  @override
  ConsumerState<LinkSaveJobOfflineButton> createState() =>
      _LinkSaveJobOfflineButtonState();
}

class _LinkSaveJobOfflineButtonState
    extends ConsumerState<LinkSaveJobOfflineButton> {
  var _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    final client = ref.read(linkDownloadClientProvider(widget.serverId));
    final result = await linkSaveDownloadJobOffline(
      ref,
      widget.job,
      serverId: widget.serverId,
      tracks: widget.tracks,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    showAppSnackBar(
      context,
      content: Text(
        linkDownloadJobSaveMessage(
          context.l10n,
          result,
          client == null ? 'Mornye' : linkDesktopName(client),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AppActionButton(
    onPressed: _busy ? null : _save,
    icon: const Icon(Icons.download_for_offline_outlined),
    label: Text(context.l10n.offlineSave),
    tonal: true,
  );
}
