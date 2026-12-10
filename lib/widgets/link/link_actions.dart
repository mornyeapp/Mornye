import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/features/link_library_lookup.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_phone_sender.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/download_state_switcher.dart';
import 'package:mornye/widgets/link/link_permission_texts.dart';
import 'package:mornye/widgets/link/link_transfers_view.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

export 'package:mornye/services/link/features/link_phone_client.dart'
    show linkDesktopName, linkPhoneClientProvider, linkServerName;
export 'package:mornye/services/link/features/link_download_host.dart'
    show linkDownloadHostProvider;

final _log = AppLogger('LinkActions');

/// Up to three [titles], then how many more there are.
String linkTitleList(Iterable<String> titles) {
  final all = titles.where((title) => title.trim().isNotEmpty).toList();
  final shown = all.take(3).join(', ');
  return all.length > 3 ? '$shown +${all.length - 3}' : shown;
}

void _notify(BuildContext context, String message) {
  if (!context.mounted) return;
  showAppSnackBar(context, content: Text(message));
}

void _failed(
  BuildContext context,
  LinkClientApi client,
  Object error, {
  String? name,
}) {
  _log.w('Link request failed: $error');
  if (!context.mounted) return;
  final l10n = context.l10n;
  final host = linkDesktopName(client);
  _notify(
    context,
    linkDeviceMoveErrorText(l10n, error, name ?? host) ??
        linkRefusedText(l10n, host, error) ??
        l10n.linkRequestFailed(host),
  );
}

/// The plain words for a refused move of playback to or from [name], or
/// null when [error] is not one of the host's device refusals.
String? linkDeviceMoveErrorText(
  AppLocalizations l10n,
  Object error,
  String name, {
  String? source,
}) {
  if (error is! LinkException) return null;
  return switch (error.code) {
    LinkDeviceErrors.noAnswer => l10n.linkDeviceMoveNoAnswer(name),
    LinkDeviceErrors.refused => l10n.linkDeviceMoveRefused(name),
    // [source] is the device that plays; the host's words name it too.
    LinkDeviceErrors.sourceRefused => l10n.linkDeviceMoveSourceRefused(
      source ?? name,
    ),
    LinkDeviceErrors.locked => l10n.linkDeviceMoveLocked(name),
    LinkDeviceErrors.away => l10n.linkDeviceMoveAway(name),
    LinkDeviceErrors.noneFound => l10n.linkHandoffNotFound(name),
    LinkDeviceErrors.busy => l10n.linkDeviceMoveBusy,
    LinkDeviceErrors.nothing => l10n.linkDeviceMoveNothing,
    LinkDeviceErrors.cannotPlay ||
    LinkDeviceErrors.failed => l10n.linkDeviceMoveFailed(name),
    _ => null,
  };
}

/// The busy mark of the Devices row that playback moves to.
Widget linkDeviceMovingIndicator(BuildContext context) => context.isMornye
    ? const AppLoadingIndicator(size: 20)
    : const SizedBox.square(
        dimension: 20,
        child: AppProgressIndicator.circular(strokeWidth: 2, wavy: false),
      );

/// The name the connected host lists [target] under, else the host's own.
String linkTargetName(
  ProviderContainer ref,
  LinkClientApi client,
  String? target,
) {
  if (target != null) {
    for (final device
        in ref
            .read(linkConnectDevicesProvider(client.server.serverId))
            .devices) {
      if (device.id == target && device.name.isNotEmpty) return device.name;
    }
  }
  return linkDesktopName(client);
}

/// The snackbar text for a failed `POST downloads` to [client]: the host's
/// own reason when it answered, "Could not reach" only when it did not.
String linkDownloadFailureText(
  BuildContext context,
  LinkClientApi client,
  Object error,
) {
  final l10n = context.l10n;
  final name = linkDesktopName(client);
  final refused = linkRefusedText(l10n, name, error);
  if (refused != null) return refused;
  return switch (linkDownloadFailure(error)) {
    LinkDownloadFailure.unreachable => l10n.linkRequestFailed(name),
    LinkDownloadFailure.turnedOff => l10n.linkDownloadTurnedOff(name),
    LinkDownloadFailure.noQueue => l10n.linkDownloadNoQueue(name),
    LinkDownloadFailure.linkUnresolved => l10n.linkDownloadLinkUnresolved(name),
    LinkDownloadFailure.refused => l10n.linkDownloadRefused(
      name,
      error is LinkException && error.message.isNotEmpty
          ? error.message
          : (error is LinkException ? error.code : '$error'),
    ),
  };
}

/// Reports a failed `POST downloads` to [client]; see
/// [linkDownloadFailureText].
void linkReportDownloadFailure(
  BuildContext context,
  LinkClientApi client,
  Object error,
) {
  _log.w('Download on ${linkDesktopName(client)} failed: $error');
  if (!context.mounted) return;
  _notify(context, linkDownloadFailureText(context, client, error));
}

/// "Play on (desktop)": moves this phone's queue to the desktop, which then
/// plays in the phone's place. With [target], another device the host
/// lists plays it; this phone shows the host's player only when that is
/// where requests without a target go.
Future<void> linkPlayOnDesktop(
  BuildContext context,
  ProviderContainer ref, {
  String? target,
}) async {
  final handoff = ref.read(linkHandoffProvider);
  if (handoff == null) return;
  final playback = ref.read(linkPlaysOnDesktopProvider.notifier);
  final name = linkTargetName(ref, handoff.client, target);
  final routed = ref
      .read(linkConnectDevicesProvider(handoff.client.server.serverId))
      .targetId;
  final showsHost = target == null || routed == null || target == routed;
  var sending = false;
  try {
    final result = await handoff.playOnDesktop(
      target: target,
      onSending: (_, _) {
        if (sending || !context.mounted) return;
        sending = true;
        _notify(context, context.l10n.linkHandoffSending(name));
      },
    );
    if (result != null &&
        result.started &&
        showsHost &&
        identical(ref.read(linkPhoneClientProvider), handoff.client)) {
      playback.set(true);
    }
    if (!context.mounted) return;
    if (sending) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final l10n = context.l10n;
    if (result == null) {
      _notify(context, l10n.linkHandoffNothingPlaying);
    } else if (!result.started) {
      _notify(context, l10n.linkHandoffNotFound(name));
    } else if (result.missing.isNotEmpty) {
      _notify(
        context,
        l10n.linkHandoffMissing(
          name,
          linkTitleList(result.missingTracks.map((ref) => ref.title)),
        ),
      );
    } else {
      _notify(context, l10n.linkHandoffStarted(name));
    }
  } on Object catch (error) {
    if (context.mounted) _failed(context, handoff.client, error, name: name);
  }
}

/// "Continue on this phone": takes over what the desktop plays.
Future<void> linkContinueOnPhone(
  BuildContext context,
  ProviderContainer ref, {
  String? target,
}) async {
  final handoff = ref.read(linkHandoffProvider);
  if (handoff == null) return;
  final playback = ref.read(linkPlaysOnDesktopProvider.notifier);
  final name = linkTargetName(ref, handoff.client, target);
  try {
    final result = await handoff.continueOnPhone(target: target);
    if (result.started &&
        identical(ref.read(linkPhoneClientProvider), handoff.client)) {
      playback.set(false);
    }
    if (!context.mounted) return;
    final l10n = context.l10n;
    if (!result.started) {
      _notify(context, l10n.linkContinueNotFound);
    } else if (result.skipped.isNotEmpty) {
      _notify(
        context,
        l10n.linkContinueSkipped(
          linkTitleList(result.skipped.map((ref) => ref.title)),
        ),
      );
    }
  } on Object catch (error) {
    if (context.mounted) _failed(context, handoff.client, error, name: name);
  }
}

/// Moves the music to a paired computer, handing off the phone queue when it
/// is playing or the destination is empty. A playing desktop's queue goes
/// through the phone when switching computers. With [target], one of the
/// devices that computer lists plays instead of its default output.
Future<void> linkSelectDesktop(
  BuildContext context,
  ProviderContainer ref,
  String serverId, {
  required bool handoff,
  String? target,
}) async {
  final activeClient = ref.read(linkPhoneClientProvider);
  final client =
      ref.read(linkClientForServerProvider(serverId)) ??
      (activeClient?.server.serverId == serverId ? activeClient : null);
  if (client == null ||
      client.connectionState != LinkConnectionState.connected) {
    return;
  }
  bool stillSelected() =>
      identical(ref.read(linkPhoneClientProvider), client) &&
      client.connectionState == LinkConnectionState.connected;
  final controller = ref.read(linkClientControllerProvider.notifier);
  var shouldHandoff = handoff;
  try {
    if (ref.read(linkPlaysOnDesktopProvider) &&
        ref.read(linkClientControllerProvider).activeServerId != serverId) {
      final source = ref.read(linkActiveConnectDevicesProvider);
      final playing = source.devices
          .where((device) => !device.self && device.id == source.activeId)
          .firstOrNull;
      await linkContinueOnPhone(context, ref, target: playing?.id);
      if (!context.mounted ||
          !identical(ref.read(linkPhoneClientProvider), activeClient)) {
        return;
      }
      if (ref.read(linkPlaysOnDesktopProvider)) return;
      shouldHandoff = true;
    }
    if (client.connectionState != LinkConnectionState.connected) return;
    await controller.setActive(serverId);
    if (!context.mounted || !stillSelected()) return;
    if (!shouldHandoff && ref.read(localMediaItemProvider).value != null) {
      LinkPlayerState? destination;
      try {
        destination = LinkPlayerState.fromJson(await client.get(LinkOps.state));
      } on Object {
        destination = null;
      }
      shouldHandoff = destination != null && destination.track == null;
    }
  } on Object catch (error) {
    if (context.mounted) _failed(context, client, error);
    return;
  }
  // The user can select or forget a different computer during the state read.
  if (!context.mounted || !stillSelected()) return;
  if (shouldHandoff) {
    await linkPlayOnDesktop(context, ref, target: target);
    return;
  }
  // The computer already plays: what it plays moves to the chosen device.
  final devices = ref.read(linkConnectDevicesProvider(serverId));
  if (target != null && devices.enabled && devices.activeId != target) {
    if (devices.transferring) return;
    final name = linkTargetName(ref, client, target);
    try {
      final skipped = await ref
          .read(linkConnectDevicesProvider(serverId).notifier)
          .transferTo(target);
      if (!stillSelected()) return;
      if (skipped > 0 && context.mounted) {
        _notify(context, context.l10n.linkDeviceMoveSkipped(skipped, name));
      }
    } on Object catch (error) {
      if (context.mounted) _failed(context, client, error, name: name);
      return;
    }
  }
  ref
      .read(linkPlaysOnDesktopProvider.notifier)
      .set(
        target == null ||
            devices.targetId == null ||
            target == devices.targetId,
      );
}

/// Sends a `POST downloads` [body] to the host that runs the phone's
/// downloads ([linkDownloadHostProvider]), which need not be the one that
/// plays, and reports how many tracks it queued. [onReply] runs once the
/// host answers, before the report.
Future<void> linkDownloadOnDesktop(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> body, {
  VoidCallback? onReply,
}) async {
  final client = ref.read(linkDownloadHostProvider);
  if (client == null) {
    onReply?.call();
    return;
  }
  try {
    final queued = await linkQueueDesktopDownloads(client, body);
    onReply?.call();
    if (!context.mounted) return;
    _notify(
      context,
      context.l10n.linkDownloadQueuedOnDesktop(queued, linkDesktopName(client)),
    );
  } on Object catch (error) {
    onReply?.call();
    if (context.mounted) linkReportDownloadFailure(context, client, error);
  }
}

/// "Download on (desktop)" for [tracks] from search results or a link.
Future<void> linkDownloadTracksOnDesktop(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks, {
  String? service,
  String? playlistName,
}) {
  if (tracks.isEmpty) return Future.value();
  return linkDownloadOnDesktop(
    context,
    ref,
    linkDownloadTracksBody(
      tracks,
      service: service,
      playlistName: playlistName,
    ),
  );
}

/// "Open on (desktop)" for a shared link. [onReply] runs once the desktop
/// answers, before the report.
Future<void> linkOpenUrlOnDesktop(
  BuildContext context,
  WidgetRef ref,
  String url, {
  VoidCallback? onReply,
}) async {
  final client = ref.read(linkPhoneClientProvider);
  if (client == null) {
    onReply?.call();
    return;
  }
  try {
    await linkOpenOnDesktop(client, url);
    onReply?.call();
    if (context.mounted) {
      _notify(
        context,
        context.l10n.linkOpenedOnDesktop(linkDesktopName(client)),
      );
    }
  } on Object catch (error) {
    onReply?.call();
    if (context.mounted) _failed(context, client, error);
  }
}

/// The hosts a shared link can go to: the one that plays opens it, the one
/// that runs downloads ([linkDownloadHostProvider]) downloads it.
({LinkClientApi? open, LinkClientApi? download}) _sharedUrlHosts(
  WidgetRef ref,
) {
  final active = ref.read(linkPhoneClientProvider);
  return (
    open: active != null && active.server.supports(LinkHostFeatures.open)
        ? active
        : null,
    download: ref.read(linkDownloadHostProvider),
  );
}

/// The name for "Send to (name)" on a link shared to the app, or null when
/// no paired host takes one.
String? linkSharedUrlHostName(WidgetRef ref) {
  final hosts = _sharedUrlHosts(ref);
  final client = hosts.open ?? hosts.download;
  return client == null ? null : linkDesktopName(client);
}

/// The choices for a link shared to the app while a desktop is paired:
/// open it in the desktop app that plays, or let the host that runs
/// downloads download it.
Future<void> showLinkSharedUrlSheet(
  BuildContext context,
  WidgetRef ref,
  String url,
) async {
  final hosts = _sharedUrlHosts(ref);
  final open = hosts.open;
  final download = hosts.download;
  final client = open ?? download;
  if (client == null) return;
  final name = linkDesktopName(client);
  final root = Navigator.of(context, rootNavigator: true).context;
  await showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    title: context.l10n.linkSendToDesktop(name),
    subtitle: url,
    builder: (sheetContext) => _LinkSharedUrlOptions(
      openName: open == null ? null : name,
      downloadName: download == null ? null : linkDesktopName(download),
      onOpen: (onReply) =>
          linkOpenUrlOnDesktop(root, ref, url, onReply: onReply),
      onDownload: (onReply) => linkDownloadOnDesktop(
        root,
        ref,
        linkDownloadUrlBody(url),
        onReply: onReply,
      ),
    ),
  );
}

/// The shared link's choices. In the refreshed Material look the chosen
/// row spins until the desktop answers, then the sheet closes.
class _LinkSharedUrlOptions extends StatefulWidget {
  const _LinkSharedUrlOptions({
    required this.openName,
    required this.downloadName,
    required this.onOpen,
    required this.onDownload,
  });

  /// The host that opens the link, or null when none does.
  final String? openName;

  /// The host that downloads it, or null when none does.
  final String? downloadName;
  final Future<void> Function(VoidCallback onReply) onOpen;
  final Future<void> Function(VoidCallback onReply) onDownload;

  @override
  State<_LinkSharedUrlOptions> createState() => _LinkSharedUrlOptionsState();
}

class _LinkSharedUrlOptionsState extends State<_LinkSharedUrlOptions> {
  /// The chosen option's title while the desktop has not answered.
  String? _busy;

  void _choose(String title, Future<void> Function(VoidCallback onReply) work) {
    if (!materialRefreshedLayout(context)) {
      Navigator.pop(context);
      unawaited(work(() {}));
      return;
    }
    setState(() => _busy = title);
    unawaited(
      work(() {
        // The sheet may have been swiped away while the desktop answered.
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
          Navigator.pop(context);
        }
      }),
    );
  }

  AppSheetOption _option(
    IconData icon,
    String title,
    Future<void> Function(VoidCallback onReply) work,
  ) => AppSheetOption(
    // The icon turns into the spinner, so a long title keeps its lines.
    leading: materialRefreshedLayout(context)
        ? DownloadStateSwitcher(
            state: _busy == title,
            child: _busy == title
                ? const AppLoadingIndicator(size: 24)
                : AppIcon.adaptive(icon),
          )
        : AppIcon.adaptive(icon),
    title: Text(title),
    onTap: _busy == null ? () => _choose(title, work) : null,
  );

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppSheetOptions(
        children: [
          if (widget.openName case final name?)
            _option(
              Icons.open_in_new,
              context.l10n.linkOpenOnDesktop(name),
              widget.onOpen,
            ),
          if (widget.downloadName case final name?)
            _option(
              Icons.download,
              context.l10n.linkDownloadOnDesktop(name),
              widget.onDownload,
            ),
        ],
      ),
      const SizedBox(height: 8),
    ],
  );
}

/// Shows that a transfer started, named by [message], with a View action
/// that opens the Transfers list.
void _showTransfer(BuildContext context, String message) {
  if (!context.mounted) return;
  final navigator = Navigator.of(context, rootNavigator: true).context;
  showAppSnackBar(
    context,
    content: Text(message),
    action: SnackBarAction(
      label: context.l10n.linkTransferPhoneView,
      onPressed: () {
        if (navigator.mounted) unawaited(showLinkTransfers(navigator));
      },
    ),
  );
}

/// Whether the paired desktop's session is connected, which the transfer
/// actions need. Rebuilds the widget when it connects or drops.
bool _watchConnected(WidgetRef ref) =>
    ref.watch(linkPhoneClientProvider) != null &&
    ref.watch(linkConnectionStateProvider).value ==
        LinkConnectionState.connected;

/// [_watchConnected] for menus built once, outside a widget's build.
bool linkTransfersAvailable(WidgetRef ref) =>
    ref.read(linkPhoneClientProvider)?.connectionState ==
    LinkConnectionState.connected;

/// "Save to this phone": queues a transfer that copies the original files
/// of desktop [songs] into the download folder, and says it started.
void linkSaveSongsToPhone(
  BuildContext context,
  WidgetRef ref,
  List<LinkOfflineSong> songs,
) {
  if (songs.isEmpty) return;
  final transfer = ref.read(linkPhoneReceiverProvider).save(songs);
  if (transfer == null || !context.mounted) return;
  _showTransfer(context, linkTransferTitle(context.l10n, transfer));
}

/// "Send to (desktop)": offers this phone's own songs among [items] to the
/// paired desktop, which copies them into its download folder, and says it
/// started.
Future<void> linkSendSongsToDesktop(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items,
) async {
  final client = ref.read(linkPhoneClientProvider);
  if (client == null) return;
  final sender = ref.read(linkPhoneSenderProvider);
  final root = Navigator.of(context, rootNavigator: true).context;
  final name = linkDesktopName(client);
  try {
    final songs = await linkPhoneSongsOf(items);
    if (!root.mounted) return;
    if (songs.songs.isEmpty) {
      _notify(root, root.l10n.linkSendNothing(name));
      return;
    }
    final started = await sender.send(client, songs);
    if (!root.mounted || started.isEmpty) return;
    final count = started.fold(0, (sum, next) => sum + next.entries.length);
    final title = count == 1 ? started.single.entries.single.title : '';
    _showTransfer(root, root.l10n.linkSendSending(count, title, name));
  } on Object catch (error) {
    if (root.mounted) _failed(root, client, error);
  }
}

/// Says when the paired desktop starts sending songs to this phone, with
/// the View action. Watched at the app root on phones; the snackbar shows
/// over whatever page is open.
final linkTransferOfferNoticesProvider = Provider<void>((ref) {
  final subscription = ref.watch(linkPhoneReceiverProvider).offers.listen((
    transfer,
  ) {
    final context = AppNavigationService.rootNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final count = transfer.entries.length;
    _showTransfer(
      context,
      context.l10n.linkTransferPhoneOffered(
        count,
        count == 1 ? transfer.entries.single.title : '',
        transfer.peerName,
      ),
    );
  });
  ref.onDispose(subscription.cancel);
});

/// The app bar action of an album or playlist that queues its [tracks] on
/// the host that runs the phone's downloads, disabled without tracks. Null
/// while no paired host downloads. Call it in a build: it watches the
/// pairing.
ContextMenuAction? linkDownloadOnDesktopAction(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks, {
  String? service,
  String? playlistName,
}) {
  final client = ref.watch(linkDownloadHostProvider);
  if (client == null) return null;
  return ContextMenuAction(
    icon: Icons.computer,
    label: context.l10n.linkDownloadOnDesktop(linkDesktopName(client)),
    onSelected: tracks.isEmpty
        ? null
        : () => linkDownloadTracksOnDesktop(
            context,
            ref,
            tracks,
            service: service,
            playlistName: playlistName,
          ),
  );
}

/// This phone's own songs among [items], which it can send to the desktop.
List<UnifiedLibraryItem> linkPhoneSongItemsOf(
  Iterable<UnifiedLibraryItem> items,
) => [
  for (final item in items)
    if (isLinkPhoneSongItem(item)) item,
];

/// The icon of sending a song to the paired device: a computer, or a phone
/// with an arrow when the host is another phone, which keeps it apart from
/// "Save to this phone" beside it.
IconData linkSendToHostIcon(LinkClientApi client) =>
    client.server.isPhone ? Icons.send_to_mobile : Icons.computer;

/// Offer to send the phone's songs or save the desktop's songs. Watch the
/// connection during build, but resolve the album only while connected.
List<ContextMenuAction> linkTransferActions(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> Function() albumItems,
) {
  final client = ref.watch(linkPhoneClientProvider);
  if (client == null || !_watchConnected(ref)) return const [];
  final items = albumItems();
  final phoneSongs = linkPhoneSongItemsOf(items);
  final desktopSongs = linkOfflineSongs([
    for (final item in items) ?item.localItem,
  ], client.server);
  return [
    if (phoneSongs.isNotEmpty)
      ContextMenuAction(
        icon: linkSendToHostIcon(client),
        label: context.l10n.linkSendToDesktop(linkDesktopName(client)),
        onSelected: () => linkSendSongsToDesktop(context, ref, phoneSongs),
      ),
    if (desktopSongs.isNotEmpty)
      ContextMenuAction(
        icon: Icons.phone_android,
        label: context.l10n.linkSaveToPhone,
        onSelected: () => linkSaveSongsToPhone(context, ref, desktopSongs),
      ),
  ];
}

/// The More menu action of a Library playlist: a sheet that sends this
/// phone's own songs among [tracks] to the paired desktop or saves the
/// desktop's to this phone, while that desktop is connected. The songs are
/// looked up when one is chosen. Null otherwise.
ContextMenuAction? linkTrackTransferAction(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) {
  final client = ref.read(linkPhoneClientProvider);
  if (client == null || tracks.isEmpty || !linkTransfersAvailable(ref)) {
    return null;
  }
  return ContextMenuAction(
    icon: Icons.devices,
    label: context.l10n.linkTransferPhoneWith(linkDesktopName(client)),
    onSelected: () =>
        unawaited(_showTrackTransferSheet(context, ref, client, tracks)),
  );
}

Future<void> _showTrackTransferSheet(
  BuildContext context,
  WidgetRef ref,
  LinkClientApi client,
  List<Track> tracks,
) async {
  final name = linkDesktopName(client);
  final root = Navigator.of(context, rootNavigator: true).context;
  Future<List<UnifiedLibraryItem>> items() => linkLibraryItemsFor(
    tracks,
    includeLocal: ref.read(settingsProvider).localLibraryEnabled,
  );
  await showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    title: context.l10n.linkTransferPhoneWith(name),
    builder: (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetOptions(
          children: [
            AppSheetOption(
              leading: AppIcon.adaptive(linkSendToHostIcon(client)),
              title: Text(sheetContext.l10n.linkSendToDesktop(name)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final found = await items();
                if (root.mounted) {
                  await linkSendSongsToDesktop(root, ref, found);
                }
              },
            ),
            AppSheetOption(
              leading: const AppIcon.adaptive(Icons.phone_android),
              title: Text(sheetContext.l10n.linkSaveToPhone),
              onTap: () async {
                Navigator.pop(sheetContext);
                final found = await items();
                if (!root.mounted) return;
                final songs = linkOfflineSongs([
                  for (final item in found) ?item.localItem,
                ], client.server);
                if (songs.isEmpty) {
                  _notify(root, root.l10n.linkTransferPhoneNothing(name));
                } else {
                  linkSaveSongsToPhone(root, ref, songs);
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    ),
  );
}

/// The Library selection toolbar's Mornye Link actions for the selected
/// [items]: "Send to (desktop)" for this phone's own songs and "Save to
/// this phone" for the paired desktop's, while that desktop is connected.
/// [onClose] ends the selection once one starts.
List<Widget> linkTransferSelectionActions(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items, {
  required VoidCallback onClose,
}) {
  final client = ref.watch(linkPhoneClientProvider);
  if (client == null || !_watchConnected(ref)) return const [];
  final colors = Theme.of(context).colorScheme;
  final phoneSongs = linkPhoneSongItemsOf(items);
  final desktopSongs = linkOfflineSongs([
    for (final item in items) ?item.localItem,
  ], client.server);
  return [
    if (phoneSongs.isNotEmpty)
      SelectionActionButton(
        id: SelectionActionId.linkSend,
        icon: linkSendToHostIcon(client),
        label: context.l10n.linkSendToDesktop(linkDesktopName(client)),
        colorScheme: colors,
        onPressed: () {
          final root = Navigator.of(context, rootNavigator: true).context;
          unawaited(linkSendSongsToDesktop(root, ref, phoneSongs));
          onClose();
        },
      ),
    if (desktopSongs.isNotEmpty)
      SelectionActionButton(
        id: SelectionActionId.linkSave,
        icon: Icons.phone_android,
        label: context.l10n.linkSaveToPhone,
        colorScheme: colors,
        onPressed: () {
          final root = Navigator.of(context, rootNavigator: true).context;
          linkSaveSongsToPhone(root, ref, desktopSongs);
          onClose();
        },
      ),
  ];
}

/// The paired desktop's songs among [items], or none.
List<LinkOfflineSong> linkDesktopSongsOf(
  WidgetRef ref,
  Iterable<LocalLibraryItem> items,
) {
  final server = ref.read(linkPhoneClientProvider)?.server;
  return server == null ? const [] : linkOfflineSongs(items, server);
}

/// The Library song that plays on this phone as [mediaId] from [source],
/// for the player's menu: the paired desktop's song to save here, or this
/// phone's own to send there. Both empty unless that desktop is connected
/// and this phone plays.
Future<({List<LinkOfflineSong> desktop, List<UnifiedLibraryItem> phone})>
linkTransferSongsOfPlaying(
  WidgetRef ref, {
  required String mediaId,
  required String source,
}) async {
  const none = (desktop: <LinkOfflineSong>[], phone: <UnifiedLibraryItem>[]);
  final server = ref.read(linkPhoneClientProvider)?.server;
  if (server == null ||
      !linkTransfersAvailable(ref) ||
      ref.read(activeRemotePlaybackProvider) != null) {
    return none;
  }
  // Library songs play by their row id, downloads are found by file.
  final downloads = ref.read(downloadHistoryProvider.notifier);
  final local = await ref.read(localLibraryProvider.notifier).getById(mediaId);
  final download = local != null || source.isEmpty
      ? null
      : await downloads.getByFilePathAsync(source);
  if (local != null) {
    return (
      desktop: linkOfflineSongs([local], server),
      phone: linkPhoneSongItemsOf([UnifiedLibraryItem.fromLocalLibrary(local)]),
    );
  }
  if (download == null) return none;
  return (
    desktop: const <LinkOfflineSong>[],
    phone: linkPhoneSongItemsOf([
      UnifiedLibraryItem.fromDownloadHistory(download),
    ]),
  );
}

/// Reports a request to the paired desktop that failed.
void linkReportFailure(
  BuildContext context,
  LinkClientApi client,
  Object error,
) => _failed(context, client, error);
