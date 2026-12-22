import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/features/link_desktop_remote.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/together/link_together_controller.dart';
import 'package:mornye/services/remote_playback.dart' show RemotePlayback;
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressable;
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/link_library_actions.dart';
import 'package:mornye/widgets/link/link_play_together.dart';
import 'package:mornye/widgets/link/link_transfer_tile.dart'
    show linkTransferPercent;
import 'package:mornye/widgets/motion/step_swap.dart';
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
    final client = ref.watch(linkPhoneClientProvider);
    if (client == null) {
      return const SizedBox.shrink();
    }
    final remote = ref.watch(activeRemotePlaybackProvider);
    final color =
        this.color ??
        (remote != null && !context.isMornye
            ? Theme.of(context).colorScheme.primary
            : null);
    final onPhone = remote == null || client.server.isPhone;
    final icon = AppIcon(switch ((onPhone, context.isMornye)) {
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
/// the paired desktop or both together, then lists the desktop's downloads.
/// The choice that plays is checked and does nothing when tapped again; the
/// player screens show and drive whichever device owns the queue. Choosing
/// one device while both play together ends it there.
class LinkDevicesSheet extends ConsumerWidget {
  const LinkDevicesSheet({super.key, this.scrollController});

  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(linkPhoneClientProvider);
    if (client == null) {
      return const SizedBox.shrink();
    }
    final remote = ref.watch(linkDesktopRemoteProvider);
    final onDesktop = ref.watch(linkPlaysOnDesktopProvider);
    final phoneHasTrack = ref.watch(
      localMediaItemProvider.select((state) => state.value != null),
    );
    final desktopHasTrack = remote.player?.track != null;
    final l10n = context.l10n;
    final name = linkDesktopName(client);
    final connected = remote.connection == LinkConnectionState.connected;
    final together = ref.watch(linkPlayTogetherProvider);
    final connectDevices = ref.watch(linkConnectDevicesProvider);
    LinkConnectDevice? activeConnectDevice() {
      for (final device in connectDevices.devices) {
        if (device.id == connectDevices.activeId) return device;
      }
      return null;
    }

    final check = AppIcon(
      Icons.check,
      color: Theme.of(context).colorScheme.primary,
    );

    void choose(void Function(BuildContext root) action) {
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.pop(context);
      action(root);
    }

    void playHere(BuildContext root) {
      // Takes over what the desktop plays; with nothing to take over, the
      // phone's own queue comes back.
      if (connected && desktopHasTrack) {
        unawaited(linkContinueOnPhone(root, ref));
      } else {
        ref.read(linkPlaysOnDesktopProvider.notifier).set(false);
      }
    }

    void playOnDesktop(BuildContext root) {
      // What plays here moves there. A paused phone leaves the desktop's
      // own song in place unless the desktop has none.
      final phonePlaying = ref.read(playbackPlayingProvider);
      if (phonePlaying || (phoneHasTrack && !desktopHasTrack)) {
        unawaited(linkPlayOnDesktop(root, ref));
      } else {
        ref.read(linkPlaysOnDesktopProvider.notifier).set(true);
      }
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
    // A refreshed Material sheet marks the device with the shared choice
    // check, which eases across as the choice moves.
    final refreshed = materialRefreshedLayout(context);
    SettingsItem deviceRow({
      required Key key,
      required IconData icon,
      required String title,
      String? subtitle,
      required bool chosen,
      required VoidCallback? onTap,
    }) => refreshed
        ? SettingsItem.choice(
            key: key,
            icon: icon,
            title: title,
            subtitle: subtitle,
            selected: chosen,
            onTap: onTap,
          )
        : SettingsItem(
            key: key,
            icon: icon,
            title: title,
            subtitle: subtitle,
            trailing: chosen ? check : const SizedBox.shrink(),
            selected: chosen,
            onTap: onTap,
          );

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
              // Until the host lists its devices (or when it could not), the
              // phone and the paired computer stay choosable as before.
              if (connectDevices.enabled &&
                  connectDevices.devices.isNotEmpty) ...[
                for (final device in connectDevices.devices)
                  SettingsDimmed(
                    // While a move waits, only its row stays lit.
                    enabled:
                        device.canPlay &&
                        (connectDevices.transferringTo ?? device.id) ==
                            device.id,
                    child: _connectDeviceItem(
                      context,
                      device,
                      state: connectDevices,
                      together: together.active,
                      check: check,
                      hostName: name,
                      onChoose: () => unawaited(
                        _chooseConnectDevice(
                          context,
                          ref,
                          device,
                          activeConnectDevice(),
                        ),
                      ),
                    ),
                  ),
              ] else ...[
                deviceRow(
                  key: const ValueKey('link-device-phone'),
                  icon: Icons.phone_android,
                  title: l10n.linkThisPhone,
                  chosen: phoneChosen,
                  onTap: together.active
                      ? endTogether(onPhone: true)
                      : onDesktop
                      ? () => choose(playHere)
                      : null,
                ),
                deviceRow(
                  key: const ValueKey('link-device-desktop'),
                  icon: client.server.isPhone
                      ? Icons.phone_android
                      : Icons.computer,
                  title: name,
                  subtitle: switch (remote.connection) {
                    LinkConnectionState.connected =>
                      l10n.linkConnectionConnected,
                    LinkConnectionState.connecting =>
                      l10n.linkConnectionConnecting,
                    LinkConnectionState.disconnected =>
                      l10n.linkConnectionDisconnected,
                  },
                  chosen: desktopChosen,
                  onTap: !connected || desktopChosen
                      ? null
                      : together.active
                      ? endTogether(onPhone: false)
                      : () => choose(playOnDesktop),
                ),
              ],
              // While a move waits, Play together waits too.
              SettingsDimmed(
                enabled: !connectDevices.transferring,
                child: linkPlayTogetherItem(
                  context,
                  together: together,
                  name: name,
                  check: check,
                  onTap:
                      connected &&
                          !connectDevices.transferring &&
                          (phoneHasTrack || desktopHasTrack)
                      ? () => unawaited(linkStartPlayTogether(context, ref))
                      : null,
                  // Offline or moving, the device rows above say why.
                  reason: connected && !connectDevices.transferring
                      ? l10n.linkPlayTogetherNothingPlaying
                      : null,
                ),
              ),
            ],
          ),
          const LinkPlayTogetherTiming(),
          // A phone host runs no file changes for other phones.
          if (client.server.supports(LinkHostFeatures.libraryJobs))
            SettingsGroup(
              children: [
                SettingsItem(
                  icon: Icons.history,
                  title: l10n.linkFileJobs,
                  subtitle: l10n.linkFileJobsSubtitle(name),
                  onTap: () => choose(showLinkLibraryJobs),
                ),
              ],
            ),
          if (remote.downloads.isNotEmpty) ...[
            SettingsSectionHeader(title: l10n.linkDesktopDownloads(name)),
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

/// Why [device] cannot play, in a few words; [host] names the host.
String _connectDeviceWhy(
  AppLocalizations l10n,
  LinkConnectDevice device,
  String host,
) => switch (device.why) {
  LinkDeviceWhy.update => l10n.linkDeviceWhyUpdate,
  LinkDeviceWhy.notAllowed => l10n.linkDeviceWhyNotAllowed,
  LinkDeviceWhy.offHere => l10n.linkDeviceWhyOffHere(host),
  LinkDeviceWhy.together => l10n.linkDeviceWhyTogether,
  _ => l10n.linkDeviceCannotPlay,
};

/// One device a `connect.devices` host lists: its kind under the name (the
/// Mornye style shows no row icons), why it cannot play, or that playback
/// moving to it waits for it to start.
SettingsItem _connectDeviceItem(
  BuildContext context,
  LinkConnectDevice device, {
  required LinkConnectDevicesState state,
  required bool together,
  required Widget check,
  required String hostName,
  required VoidCallback onChoose,
}) {
  final l10n = context.l10n;
  final selected = !together && state.selectedId == device.id;
  final moving = state.transferringTo == device.id;
  final kind = device.self || device.name.isEmpty
      ? null
      : _connectDeviceKind(l10n, device.kind);
  final onTap = !device.canPlay || state.transferring || selected
      ? null
      : onChoose;
  if (materialRefreshedLayout(context)) {
    // The shared choice check, and the busy row's spinner while playback
    // moves to this device.
    return SettingsItem.choice(
      key: ValueKey('link-connect-device-${device.id}'),
      icon: _connectDeviceIcon(device.kind),
      title: _connectDeviceName(l10n, device),
      subtitle: moving
          ? l10n.linkDeviceMoveWaiting
          : device.canPlay
          ? kind
          : _connectDeviceWhy(l10n, device, hostName),
      selected: selected,
      busy: moving,
      onTap: onTap,
    );
  }
  return SettingsItem(
    key: ValueKey('link-connect-device-${device.id}'),
    icon: _connectDeviceIcon(device.kind),
    title: _connectDeviceName(l10n, device),
    subtitle: moving
        ? l10n.linkDeviceMoveWaiting
        : device.canPlay
        ? kind
        : _connectDeviceWhy(l10n, device, hostName),
    trailing: moving
        ? linkDeviceMovingIndicator(context)
        : selected
        ? check
        : const SizedBox.shrink(),
    selected: selected,
    onTap: onTap,
  );
}

/// Moves playback to [device]. The sheet of [context] stays open with that
/// row waiting until the move ends, then closes and the outcome shows.
/// Play on the host itself, which may first send a song, closes it at once.
Future<void> _chooseConnectDevice(
  BuildContext context,
  WidgetRef ref,
  LinkConnectDevice device,
  LinkConnectDevice? active,
) async {
  final root = Navigator.of(context, rootNavigator: true).context;
  final l10n = context.l10n;
  final devices = ref.read(linkConnectDevicesProvider.notifier);
  final routed = ref.read(linkConnectDevicesProvider).targetId;
  final playback = ref.read(linkPlaysOnDesktopProvider.notifier);
  final name = _connectDeviceName(l10n, device);
  void close() {
    if (context.mounted) Navigator.pop(context);
  }

  final together = ref.read(linkPlayTogetherProvider);
  if (together.active) {
    await ref
        .read(linkPlayTogetherProvider.notifier)
        .stop(onPhone: device.self);
    // Both already hold the queue: the other device just stops.
    if (device.self || device.id == active?.id) {
      close();
      return;
    }
  }
  if (!context.mounted) return;
  // Nothing plays elsewhere: what the phone holds moves there, with the
  // songs only the phone has. `transfer` would find nothing to move.
  final fromHere = !device.self && (active == null || active.self);
  if (fromHere && (routed == null || device.id == routed)) {
    close();
    await linkPlayOnDesktop(root, ref, target: device.id);
    return;
  }
  String? message;
  try {
    if (device.self &&
        active != null &&
        active.kind == 'phone' &&
        !active.self &&
        active.id != routed) {
      // Another phone plays: the host moves it here in its two steps.
      final skipped = await devices.transferTo(device.id);
      playback.set(false);
      if (skipped > 0) message = l10n.linkDeviceMoveSkipped(skipped, name);
    } else if (device.self) {
      // Take over the device that plays, which need not be the host's
      // default routing target.
      final from = active == null || active.self ? null : active.id;
      await devices.moving(
        device.id,
        () => linkContinueOnPhone(root, ref, target: from),
      );
    } else if (fromHere) {
      await devices.moving(
        device.id,
        () => linkPlayOnDesktop(root, ref, target: device.id),
      );
    } else {
      final skipped = await devices.transferTo(device.id);
      // This phone shows the host's player only where that one plays.
      playback.set(device.id == routed);
      if (skipped > 0) message = l10n.linkDeviceMoveSkipped(skipped, name);
    }
  } on Object catch (error) {
    message =
        linkDeviceMoveErrorText(
          l10n,
          error,
          name,
          source: active == null ? null : _connectDeviceName(l10n, active),
        ) ??
        l10n.linkDeviceMoveFailed(name);
  }
  close();
  if (message != null && root.mounted) {
    showAppSnackBar(root, content: Text(message));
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
    final remote = ref.watch(activeRemotePlaybackProvider);
    final label = remote != null
        ? _button(context, remote)
        : idle ?? const SizedBox.shrink();
    // Material fades the label in and out in place; elsewhere it swaps.
    if (!materialRefreshedLayout(context)) return label;
    return StepSwap(
      value: remote != null,
      step: 0,
      alignment: Alignment.center,
      child: label,
    );
  }

  Widget _button(BuildContext context, RemotePlayback remote) {
    final color = this.color ?? Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;
    final mornye = context.isMornye;
    // Music names the playback route in small footnote type under the
    // player's actions.
    final label = LinkPlayingOnText(
      held: remote,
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
    // It gives under a press, as the player's buttons around it do.
    return PhonePressable(
      builder: (context, onPress) => InkWell(
        key: const ValueKey('link-playing-on'),
        customBorder: const StadiumBorder(),
        onTap: () => showLinkDevicesSheet(context),
        onHighlightChanged: onPress,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: height ?? context.tokens.minTouchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(widthFactor: 1, child: label),
          ),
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
    this.held,
  });

  final Color color;

  /// The text style, drawn in [color].
  final TextStyle? style;
  final double glyphSize;

  /// The desktop named when this text was built, still named while the
  /// text fades out after the phone takes playback back.
  final RemotePlayback? held;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(activeRemotePlaybackProvider) ?? held;
    if (remote == null) return const SizedBox.shrink();
    final transfer = ref.watch(activeRemoteTransferProvider).value;
    // A host that lists several devices names the one that plays.
    final playingOn = ref.watch(linkActiveConnectDeviceNameProvider);
    final l10n = context.l10n;
    // The computer follows a phone; a phone, the computer or another phone.
    final onPhone =
        isDesktopPlatform ||
        (ref.watch(linkPhoneClientProvider)?.server.isPhone ?? false);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (transfer == null)
          AppIcon(
            switch ((onPhone, context.isMornye)) {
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
        ? ' ${l10n.linkTransfersPercent(linkTransferPercent(progress, active: true))}'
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
