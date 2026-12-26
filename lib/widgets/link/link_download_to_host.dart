import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/link/link_actions.dart'
    show linkDesktopName, linkReportDownloadFailure;
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_view.dart'
    show openServerDownloadsSection;
import 'package:mornye/widgets/selection_action_button.dart';

/// The most tracks one `POST downloads` carries; the host refuses more.
const linkDownloadTracksPerRequest = 500;

/// [client] when it can run downloads for this phone, else null.
LinkClientApi? _downloading(LinkClientApi? client) =>
    client != null && linkHostsDownloads(client.server) ? client : null;

/// The host that runs this phone's downloads, which may not be the one
/// that plays, or null while no paired host downloads. Call it in a build:
/// it watches the pairing.
LinkClientApi? watchLinkDownloadHost(WidgetRef ref) =>
    _downloading(ref.watch(linkDownloadHostProvider));

/// [watchLinkDownloadHost] for a callback.
LinkClientApi? readLinkDownloadHost(WidgetRef ref) =>
    _downloading(ref.read(linkDownloadHostProvider));

/// [tracks] in requests of at most [linkDownloadTracksPerRequest].
List<List<Track>> linkDownloadTrackBatches(List<Track> tracks) => [
  for (
    var start = 0;
    start < tracks.length;
    start += linkDownloadTracksPerRequest
  )
    tracks.sublist(
      start,
      (start + linkDownloadTracksPerRequest).clamp(0, tracks.length),
    ),
];

/// "Download on (host)" for [tracks]: queues them on the host that runs the
/// downloads, [linkDownloadTracksPerRequest] at a time, and reports how
/// many it queued. [service] and [quality], when given, apply to this
/// download only; the host falls back to its own when it lacks [service].
Future<void> linkDownloadTracksToHost(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks, {
  String? service,
  String? quality,
  String? playlistName,
}) async {
  final client = readLinkDownloadHost(ref);
  if (client == null || tracks.isEmpty) return;
  await linkSendTracksToHost(
    Navigator.of(context, rootNavigator: true).context,
    client,
    tracks,
    service: service,
    quality: quality,
    playlistName: playlistName,
  );
}

/// [readLinkDownloadHost] from a [container], for a callback that may
/// outlive the widget that started it (a closed context menu, say).
LinkClientApi? readLinkDownloadHostIn(ProviderContainer container) =>
    _downloading(container.read(linkDownloadHostProvider));

/// [linkDownloadTracksToHost] once [client] is known; [root] is a context
/// that outlives sheets and menus, the root navigator's.
Future<void> linkSendTracksToHost(
  BuildContext root,
  LinkClientApi client,
  List<Track> tracks, {
  String? service,
  String? quality,
  String? playlistName,
}) async {
  if (tracks.isEmpty) return;
  var queued = 0;
  try {
    for (final batch in linkDownloadTrackBatches(tracks)) {
      queued += await linkQueueDesktopDownloads(
        client,
        linkDownloadTracksBody(
          batch,
          service: service,
          quality: quality,
          playlistName: playlistName,
        ),
      );
    }
  } on Object catch (error) {
    // Batches already sent stay queued: say so before the failure.
    if (queued > 0 && root.mounted) _showQueued(root, client, queued);
    if (root.mounted) linkReportDownloadFailure(root, client, error);
    return;
  }
  if (root.mounted) _showQueued(root, client, queued);
}

/// "Download on (host)" for a catalog [url] the host resolves itself, such
/// as an artist's page.
Future<void> linkDownloadUrlToHost(
  BuildContext context,
  WidgetRef ref,
  String url,
) async {
  final client = readLinkDownloadHost(ref);
  if (client == null) return;
  final root = Navigator.of(context, rootNavigator: true).context;
  try {
    final queued = await linkQueueDesktopDownloads(
      client,
      linkDownloadUrlBody(url),
    );
    if (root.mounted) _showQueued(root, client, queued);
  } on Object catch (error) {
    if (root.mounted) linkReportDownloadFailure(root, client, error);
  }
}

/// How many tracks [client] queued, with a View action that opens the
/// Server segment of Downloads.
void _showQueued(BuildContext context, LinkClientApi client, int queued) {
  showAppSnackBar(
    context,
    content: Text(
      context.l10n.linkDownloadQueuedOnDesktop(queued, linkDesktopName(client)),
    ),
    action: SnackBarAction(
      label: context.l10n.linkTransferPhoneView,
      onPressed: () {
        if (context.mounted) openServerDownloadsSection(context);
      },
    ),
  );
}

/// The selection bar action that queues the chosen [tracks] on the host
/// that runs downloads, or null while there is none. [onDone] ends the
/// selection once they are sent. Call it in a build.
SelectionActionButton? linkDownloadToHostSelectionAction(
  BuildContext context,
  WidgetRef ref, {
  required List<Track> Function() tracks,
  required int count,
  required ColorScheme colorScheme,
  VoidCallback? onDone,
  String? service,
}) {
  final client = watchLinkDownloadHost(ref);
  if (client == null) return null;
  return SelectionActionButton(
    key: const ValueKey('link-download-to-host-selection'),
    id: SelectionActionId.linkDownload,
    icon: Icons.dns_outlined,
    label:
        '${context.l10n.linkDownloadOnDesktop(linkDesktopName(client))}'
        ' ($count)',
    colorScheme: colorScheme,
    onPressed: count == 0
        ? null
        : () {
            final chosen = tracks();
            final root = Navigator.of(context, rootNavigator: true).context;
            onDone?.call();
            unawaited(
              linkDownloadTracksToHost(root, ref, chosen, service: service),
            );
          },
  );
}

/// Asks where "Download all" goes: this device ([onThisDevice]) or the host
/// that runs downloads ([onHost]).
Future<void> showLinkDownloadDestinationSheet(
  BuildContext context, {
  required LinkClientApi host,
  required VoidCallback onThisDevice,
  required VoidCallback onHost,
}) => showAppBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  title: context.l10n.linkDownloadDestinationTitle,
  builder: (sheetContext) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppSheetOptions(
        children: [
          AppSheetOption(
            leading: const AppIcon.adaptive(Icons.smartphone),
            title: Text(sheetContext.l10n.linkDownloadDestinationThisDevice),
            onTap: () {
              Navigator.pop(sheetContext);
              onThisDevice();
            },
          ),
          AppSheetOption(
            leading: const AppIcon.adaptive(Icons.dns_outlined),
            title: Text(linkDesktopName(host)),
            onTap: () {
              Navigator.pop(sheetContext);
              onHost();
            },
          ),
        ],
      ),
      const SizedBox(height: 8),
    ],
  ),
);
