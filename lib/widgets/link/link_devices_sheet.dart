import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_desktop_remote.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/together/link_together_controller.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/link_library_actions.dart';
import 'package:mornye/widgets/link/link_play_together.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Opens the Devices sheet: where the music plays, this phone or the paired
/// desktop, and the desktop's downloads.
Future<void> showLinkDevicesSheet(BuildContext context) =>
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.linkDevicesTitle,
      builder: (context, controller) =>
          LinkDevicesSheet(scrollController: controller),
    );

/// The Devices entry of the player, drawn as the device that plays: this
/// phone, or the desktop playing in its place. Empty while no desktop is
/// paired.
class LinkDevicesButton extends ConsumerWidget {
  const LinkDevicesButton({super.key, this.color, this.expressive = false});

  /// The icon color; while the desktop plays, Material draws `primary`
  /// unless this is set.
  final Color? color;

  /// Draws an [ExpressiveIconButton], as in the Material player footer.
  final bool expressive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasPairedDevices = ref
        .watch(linkClientControllerProvider)
        .servers
        .isNotEmpty;
    final client = ref.watch(linkPhoneClientProvider);
    if (!hasPairedDevices && client == null) {
      return const SizedBox.shrink();
    }
    final remote = ref.watch(activeRemotePlaybackProvider);
    final color =
        this.color ??
        (remote != null && !context.isMornye
            ? Theme.of(context).colorScheme.primary
            : null);
    final icon = AppIcon(switch ((remote == null, context.isMornye)) {
      (true, true) => CupertinoIcons.device_phone_portrait,
      (true, false) => Icons.phone_android,
      (false, true) => CupertinoIcons.desktopcomputer,
      (false, false) => Icons.computer,
    });
    final playingOn = ref.watch(linkActiveConnectDeviceNameProvider);
    final tooltip = remote == null
        ? context.l10n.linkDevicesTitle
        : context.l10n.linkPlayingOn(playingOn ?? remote.name);
    if (expressive) {
      return ExpressiveIconButton(
        key: const ValueKey('link-devices-button'),
        icon: icon,
        tooltip: tooltip,
        foregroundColor: color,
        onPressed: () => showLinkDevicesSheet(context),
      );
    }
    return AppIconButton(
      key: const ValueKey('link-devices-button'),
      icon: icon,
      tooltip: tooltip,
      color: color,
      onPressed: () => showLinkDevicesSheet(context),
    );
  }
}

/// The body of the Devices sheet: picks where the music plays, this phone,
/// any paired computer, or both together, then lists the selected computer's
/// downloads.
/// The choice that plays is checked and does nothing when tapped again; the
/// player screens show and drive whichever device owns the queue. Choosing
/// one device while both play together ends it there.
class LinkDevicesSheet extends ConsumerWidget {
  const LinkDevicesSheet({super.key, this.scrollController});

  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final linkState = ref.watch(linkClientControllerProvider);
    final client = ref.watch(linkPhoneClientProvider);
    final servers = linkState.servers.isNotEmpty
        ? linkState.servers
        : [if (client != null) client.server];
    if (servers.isEmpty) return const SizedBox.shrink();
    final remote = ref.watch(linkDesktopRemoteProvider);
    final onDesktop = ref.watch(linkPlaysOnDesktopProvider);
    final selectedServerId =
        linkState.activeServerId ?? client?.server.serverId;
    final phoneHasTrack = ref.watch(
      localMediaItemProvider.select((state) => state.value != null),
    );
    final desktopHasTrack = remote.player?.track != null;
    final l10n = context.l10n;
    final connected = remote.connection == LinkConnectionState.connected;
    final together = ref.watch(linkPlayTogetherProvider);
    // Every paired host lists its own devices: one list of everything the
    // music can play on, as nothing is picked by hand beforehand.
    final hostDevices = {
      for (final server in servers)
        server.serverId: ref.watch(linkConnectDevicesProvider(server.serverId)),
    };
    LinkConnectDevicesState devicesOf(String? serverId) =>
        hostDevices[serverId] ?? const LinkConnectDevicesState();
    bool listsDevices(String? serverId) {
      final devices = devicesOf(serverId);
      return devices.enabled && devices.devices.isNotEmpty;
    }

    LinkConnectDevice? activeConnectDevice(String? serverId) {
      final devices = devicesOf(serverId);
      for (final device in devices.devices) {
        if (device.id == devices.activeId) return device;
      }
      return null;
    }

    // The selected host's entry for this phone, so taking over targets the
    // device that plays rather than the host's default output.
    final phoneDevice = listsDevices(selectedServerId)
        ? devicesOf(
            selectedServerId,
          ).devices.where((device) => device.self).firstOrNull
        : null;

    final check = AppIcon(
      Icons.check,
      color: Theme.of(context).colorScheme.primary,
    );
    LinkConnectionState connectionOf(LinkServerRecord server) =>
        linkState.servers.isEmpty
        ? remote.connection
        : linkState.connectionFor(server.serverId);
    String nameOf(LinkServerRecord server) {
      final serverClient =
          ref.watch(linkClientForServerProvider(server.serverId)) ??
          (client?.server.serverId == server.serverId ? client : null);
      if (serverClient != null) return linkDesktopName(serverClient);
      return linkServerName(server);
    }

    void choose(void Function(BuildContext root) action) {
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.pop(context);
      action(root);
    }

    void playHere(BuildContext root) {
      // Takes over what the desktop plays; with nothing to take over, the
      // phone's own queue comes back.
      if (connected && desktopHasTrack) {
        final active = activeConnectDevice(selectedServerId);
        unawaited(
          linkContinueOnPhone(
            root,
            ref,
            target: active == null || active.self ? null : active.id,
          ),
        );
      } else {
        ref.read(linkPlaysOnDesktopProvider.notifier).set(false);
      }
    }

    void playOnDesktop(BuildContext root, String serverId) {
      final handoff = ref.read(playbackPlayingProvider);
      unawaited(linkSelectDesktop(root, ref, serverId, handoff: handoff));
    }

    // Both already hold the queue: the other device just stops.
    VoidCallback endTogether({required bool onPhone}) =>
        () => choose(
          (_) => unawaited(
            ref.read(linkPlayTogetherProvider.notifier).stop(onPhone: onPhone),
          ),
        );
    final phoneChosen = !onDesktop && !together.active;
    final desktopChosen = onDesktop && !together.active;

    /// Moves the music to [device] of [server], from wherever it plays now:
    /// within the host that plays it is a transfer, otherwise a handoff.
    void chooseDevice(LinkServerRecord server, LinkConnectDevice device) =>
        choose((root) async {
          if (together.active) {
            await ref
                .read(linkPlayTogetherProvider.notifier)
                .stop(onPhone: false);
            if (!root.mounted) return;
          }
          // The current host decides itself, as it knows what it plays.
          if (server.serverId == selectedServerId) {
            await _chooseConnectDevice(
              root,
              ref,
              server.serverId,
              device,
              activeConnectDevice(server.serverId),
            );
            return;
          }
          await linkSelectDesktop(
            root,
            ref,
            server.serverId,
            handoff: ref.read(playbackPlayingProvider),
            target: device.id,
          );
        });
    final multipleHosts = servers.length > 1;
    // Hosts whose own devices are listed: another host's entry for one of
    // them is the same computer again.
    final listing = {
      for (final server in servers)
        if (listsDevices(server.serverId) &&
            connectionOf(server) == LinkConnectionState.connected)
          server.serverId,
    };

    SettingsItem desktopRow(int i, LinkServerRecord server) {
      final chosen = desktopChosen && selectedServerId == server.serverId;
      final connection = connectionOf(server);
      return SettingsItem(
        key: ValueKey('link-device-desktop-${server.serverId}'),
        icon: server.isPhone ? Icons.phone_android : Icons.computer,
        title: nameOf(server),
        subtitle: switch (connection) {
          LinkConnectionState.connected => l10n.linkConnectionConnected,
          LinkConnectionState.connecting => l10n.linkConnectionConnecting,
          LinkConnectionState.disconnected => l10n.linkConnectionDisconnected,
        },
        trailing: chosen ? check : const SizedBox.shrink(),
        selected: chosen,
        onTap: connection != LinkConnectionState.connected || chosen
            ? null
            : together.active
            ? selectedServerId == server.serverId
                  ? endTogether(onPhone: false)
                  : null
            : () => choose((root) => playOnDesktop(root, server.serverId)),
        showDivider: i < servers.length - 1 || client != null,
      );
    }

    // A column, not a list view, so the sheet fits its few rows instead of
    // opening tall and mostly empty.
    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(
            children: [
              // This phone first, then every paired host: its own devices
              // when it lists them, else the host itself. Until a host lists
              // its devices (or when it could not), its row stays choosable.
              if (phoneDevice != null)
                _connectDeviceItem(
                  context,
                  phoneDevice,
                  state: devicesOf(selectedServerId),
                  selected:
                      !together.active &&
                      devicesOf(selectedServerId).activeId == phoneDevice.id,
                  check: check,
                  onChoose: together.active
                      ? endTogether(onPhone: true)
                      : () => choose(
                          (root) => unawaited(
                            _chooseConnectDevice(
                              root,
                              ref,
                              selectedServerId!,
                              phoneDevice,
                              activeConnectDevice(selectedServerId),
                            ),
                          ),
                        ),
                )
              else
                SettingsItem(
                  key: const ValueKey('link-device-phone'),
                  icon: Icons.phone_android,
                  title: l10n.linkThisPhone,
                  trailing: phoneChosen ? check : const SizedBox.shrink(),
                  selected: phoneChosen,
                  onTap: together.active
                      ? endTogether(onPhone: true)
                      : onDesktop
                      ? () => choose(playHere)
                      : null,
                ),
              for (final (i, server) in servers.indexed)
                if (listsDevices(server.serverId) &&
                    connectionOf(server) == LinkConnectionState.connected)
                  for (final device in devicesOf(server.serverId).devices.where(
                    (device) =>
                        !device.self &&
                        !linkConnectDeviceListedElsewhere(device, listing),
                  ))
                    SettingsDimmed(
                      enabled: device.canPlay,
                      child: _connectDeviceItem(
                        context,
                        device,
                        state: devicesOf(server.serverId),
                        // Only the current host's word counts: another host
                        // may play on its own, but the phone controls this one.
                        selected:
                            !together.active &&
                            server.serverId == selectedServerId &&
                            devicesOf(server.serverId).activeId == device.id,
                        // Several hosts: say whose device it is.
                        host: multipleHosts ? nameOf(server) : null,
                        keyPrefix: multipleHosts ? '${server.serverId}/' : '',
                        check: check,
                        onChoose: () => chooseDevice(server, device),
                      ),
                    )
                else
                  desktopRow(i, server),
              if (client case final desktopClient?)
                linkPlayTogetherItem(
                  context,
                  together: together,
                  name: linkDesktopName(desktopClient),
                  check: check,
                  onTap: connected && (phoneHasTrack || desktopHasTrack)
                      ? () => unawaited(linkStartPlayTogether(context, ref))
                      : null,
                  // Offline, the device row above already says why.
                  reason: connected
                      ? l10n.linkPlayTogetherNothingPlaying
                      : null,
                ),
            ],
          ),
          if (client case final desktopClient?) ...[
            const LinkPlayTogetherTiming(),
            // A phone host runs no file changes for other phones.
            if (desktopClient.server.supports(LinkHostFeatures.libraryJobs))
              SettingsGroup(
                children: [
                  SettingsItem(
                    icon: Icons.history,
                    title: l10n.linkFileJobs,
                    subtitle: l10n.linkFileJobsSubtitle(
                      linkDesktopName(desktopClient),
                    ),
                    onTap: () => choose(showLinkLibraryJobs),
                  ),
                ],
              ),
            if (remote.downloads.isNotEmpty) ...[
              SettingsSectionHeader(
                title: l10n.linkDesktopDownloads(
                  linkDesktopName(desktopClient),
                ),
              ),
              SettingsGroup(
                children: [
                  for (var i = 0; i < remote.downloads.length; i++)
                    LinkDesktopDownloadRow(
                      key: ValueKey('link-download-${remote.downloads[i].id}'),
                      download: remote.downloads[i],
                      showDivider: i < remote.downloads.length - 1,
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

IconData _connectDeviceIcon(String kind) => switch (kind) {
  'phone' => Icons.phone_android,
  'cast' => Icons.cast,
  'server' => Icons.speaker,
  'window' || 'browser' || 'mornye' => Icons.computer,
  _ => Icons.devices_other,
};

String? _connectDeviceKind(AppLocalizations l10n, String kind) =>
    switch (kind) {
      'phone' => l10n.linkDeviceKindPhone,
      'cast' => l10n.linkDeviceKindCast,
      'server' => l10n.linkDeviceKindSpeaker,
      'browser' => l10n.linkDeviceKindBrowser,
      'window' || 'mornye' => l10n.linkDeviceKindComputer,
      _ => null,
    };

String _connectDeviceName(AppLocalizations l10n, LinkConnectDevice device) {
  if (device.self) return l10n.linkThisPhone;
  if (device.name.isNotEmpty) return device.name;
  return _connectDeviceKind(l10n, device.kind) ?? l10n.linkDeviceUnnamed;
}

/// One device a `connect.devices` host lists: its kind under the name (the
/// Mornye style shows no row icons), or why it cannot play.
SettingsItem _connectDeviceItem(
  BuildContext context,
  LinkConnectDevice device, {
  required LinkConnectDevicesState state,
  required bool selected,
  required Widget check,
  required VoidCallback onChoose,
  String? host,
  String keyPrefix = '',
}) {
  final l10n = context.l10n;
  final kind = device.self || device.name.isEmpty
      ? null
      : _connectDeviceKind(l10n, device.kind);
  final detail = [?kind, ?host].join(' · ');
  return SettingsItem(
    key: ValueKey('link-connect-device-$keyPrefix${device.id}'),
    icon: _connectDeviceIcon(device.kind),
    title: _connectDeviceName(l10n, device),
    subtitle: device.canPlay
        ? (detail.isEmpty ? null : detail)
        : l10n.linkDeviceCannotPlay,
    trailing: state.transferringTo == device.id
        ? const SizedBox.square(
            dimension: 20,
            child: AppProgressIndicator.circular(strokeWidth: 2, wavy: false),
          )
        : selected
        ? check
        : const SizedBox.shrink(),
    selected: selected,
    onTap: !device.canPlay || state.transferring || selected ? null : onChoose,
  );
}

Future<void> _transferToConnectDevice(
  BuildContext context,
  WidgetRef ref,
  String serverId,
  LinkConnectDevice device,
) async {
  try {
    await ref
        .read(linkConnectDevicesProvider(serverId).notifier)
        .transferTo(device.id);
  } on Object {
    if (!context.mounted) return;
    final l10n = context.l10n;
    showAppSnackBar(
      context,
      content: Text(
        l10n.linkDeviceMoveFailed(_connectDeviceName(l10n, device)),
      ),
    );
  }
}

Future<void> _chooseConnectDevice(
  BuildContext context,
  WidgetRef ref,
  String serverId,
  LinkConnectDevice device,
  LinkConnectDevice? active,
) async {
  final together = ref.read(linkPlayTogetherProvider);
  if (together.active) {
    await ref
        .read(linkPlayTogetherProvider.notifier)
        .stop(onPhone: device.self);
  }
  if (!context.mounted) return;
  if (device.self) {
    // Take over the device that plays, which need not be the host's default
    // routing target.
    await linkContinueOnPhone(
      context,
      ref,
      target: active == null || active.self ? null : active.id,
    );
  } else if (active == null || active.self) {
    // Nothing plays elsewhere: what the phone holds moves there, with the
    // songs only the phone has. `transfer` would find nothing to move.
    await linkPlayOnDesktop(context, ref, target: device.id);
  } else {
    await _transferToConnectDevice(context, ref, serverId, device);
  }
}

/// "Playing on (desktop)" in the player while the paired desktop plays in
/// the phone's place; tapping it opens the Devices sheet. Empty otherwise.
class LinkPlayingOnLabel extends ConsumerWidget {
  const LinkPlayingOnLabel({super.key, this.color, this.height, this.idle});

  /// The label's color; Material defaults to `primary`.
  final Color? color;

  /// The tap height where a row reserves less than a touch target; the touch
  /// target by default.
  final double? height;

  /// Shown instead while this phone plays.
  final Widget? idle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(activeRemotePlaybackProvider) == null) {
      return idle ?? const SizedBox.shrink();
    }
    final color = this.color ?? Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;
    final mornye = context.isMornye;
    // Music names the playback route in small footnote type under the
    // player's actions.
    final label = LinkPlayingOnText(
      color: color,
      style: mornye
          ? textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)
          : textTheme.labelLarge,
      glyphSize: mornye ? 13 : 16,
    );
    if (mornye) {
      return CupertinoButton(
        key: const ValueKey('link-playing-on'),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: Size.square(height ?? context.tokens.minTouchTarget),
        onPressed: () => showLinkDevicesSheet(context),
        child: label,
      );
    }
    return InkWell(
      key: const ValueKey('link-playing-on'),
      customBorder: const StadiumBorder(),
      onTap: () => showLinkDevicesSheet(context),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: height ?? context.tokens.minTouchTarget,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Center(widthFactor: 1, child: label),
        ),
      ),
    );
  }
}

/// "Playing on (desktop)" with a computer glyph, or "Sending this song to
/// (desktop)..." with its progress while a song only the phone has travels
/// there. Empty while this phone plays.
class LinkPlayingOnText extends ConsumerWidget {
  const LinkPlayingOnText({
    super.key,
    required this.color,
    this.style,
    this.glyphSize = 16,
  });

  final Color color;

  /// The text style, drawn in [color].
  final TextStyle? style;
  final double glyphSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(activeRemotePlaybackProvider);
    if (remote == null) return const SizedBox.shrink();
    final transfer = ref.watch(activeRemoteTransferProvider).value;
    // A host that lists several devices names the one that plays.
    final playingOn = ref.watch(linkActiveConnectDeviceNameProvider);
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (transfer == null)
          AppIcon(
            // The computer follows a phone; a phone, the computer.
            switch ((isDesktopPlatform, context.isMornye)) {
              (true, true) => CupertinoIcons.device_phone_portrait,
              (true, false) => Icons.phone_android,
              (false, true) => CupertinoIcons.desktopcomputer,
              (false, false) => Icons.computer,
            },
            size: glyphSize,
            color: color,
          )
        else
          SizedBox.square(
            dimension: glyphSize,
            child: AppProgressIndicator.circular(
              key: const ValueKey('link-sending-progress'),
              value: transfer.fraction,
              color: color,
              strokeWidth: 2,
              wavy: false,
            ),
          ),
        SizedBox(width: glyphSize * 0.375),
        Flexible(
          child: Text(
            transfer == null
                ? l10n.linkPlayingOn(playingOn ?? remote.name)
                : l10n.linkHandoffSending(remote.name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style?.copyWith(color: color) ?? TextStyle(color: color),
          ),
        ),
      ],
    );
  }
}

/// One download in the desktop's queue, with its status and progress.
class LinkDesktopDownloadRow extends StatelessWidget {
  const LinkDesktopDownloadRow({
    super.key,
    required this.download,
    this.showDivider = true,
  });

  final LinkDesktopDownload download;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final status = download.failed
        ? l10n.linkDownloadStatusFailed
        : download.finished
        ? l10n.linkDownloadStatusDone
        : download.status == 'downloading' || (download.progress ?? 0) > 0
        ? l10n.linkDownloadStatusDownloading
        : l10n.linkDownloadStatusQueued;
    final progress = download.progress;
    final running = !download.failed && !download.finished;
    final percent = running && progress != null
        ? ' ${(progress * 100).round()}%'
        : '';
    return SettingsItem(
      title: download.title,
      subtitle: [
        if (download.artist.isNotEmpty) download.artist,
        '$status$percent',
      ].join(' · '),
      footer: running && progress != null
          ? AppProgressIndicator.linear(
              value: progress,
              trackColor: colorScheme.surfaceContainerHighest,
            )
          : null,
      trailing: download.failed
          ? AppIcon.adaptive(Icons.error_outline, color: colorScheme.error)
          : download.finished
          ? AppIcon.adaptive(
              Icons.check_circle_outline,
              color: colorScheme.primary,
            )
          : null,
      showDivider: showDivider,
    );
  }
}
