import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_phone_playback.dart';
import 'package:mornye/services/link/link_library_jobs.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_link_library_jobs_view.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/link/link_play_together.dart';
import 'package:mornye/widgets/link/link_transfers_view.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The message a [LinkPhoneNotice] shows.
String linkPhoneNoticeText(AppLocalizations l10n, LinkPhoneNotice notice) {
  final name = notice.deviceName;
  return switch (notice.kind) {
    LinkPhoneNoticeKind.queueChanged => l10n.linkPhoneQueueChanged(name),
    LinkPhoneNoticeKind.noAnswer => l10n.linkPhoneNoAnswer(name),
    LinkPhoneNoticeKind.refused => l10n.linkPhoneRefused(name),
  };
}

/// Shows what a followed or chosen phone refused, while the desktop shell
/// is mounted.
class DesktopLinkPhoneNotices extends ConsumerWidget {
  const DesktopLinkPhoneNotices({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(linkPhoneNoticesProvider, (_, notice) {
      if (notice == null || !context.mounted) return;
      showAppSnackBar(
        context,
        content: Text(linkPhoneNoticeText(context.l10n, notice)),
      );
    });
    return child;
  }
}

Future<void> showDesktopLinkDevicesSheet(BuildContext context) =>
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.linkDevicesTitle,
      builder: (context, scroll) =>
          DesktopLinkDevicesSheet(scrollController: scroll),
    );

/// Desktop counterpart of the phone's Devices sheet. The main player drives
/// the selected device, so this sheet needs no separate transport controls.
/// While this computer plays together with a phone, a checked Play together
/// row says so and no device is checked; choosing this computer or that
/// phone ends it there.
class DesktopLinkDevicesSheet extends ConsumerWidget {
  const DesktopLinkDevicesSheet({super.key, this.scrollController});

  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(linkDesktopHostProvider);
    final host = ref.read(linkDesktopHostProvider.notifier);
    final transfers = ref.watch(linkTransfersProvider);
    final l10n = context.l10n;
    final check = AppIcon(
      Icons.check,
      color: Theme.of(context).colorScheme.primary,
    );

    void choose(Future<bool> Function() action) {
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.pop(context);
      unawaited(() async {
        try {
          if (await action()) return;
        } on Object {
          // The selected player stays in place when delivery fails.
        }
        if (root.mounted) {
          showAppSnackBar(root, content: Text(l10n.linkDesktopNotDelivered));
        }
      }());
    }

    void open(Future<void> Function(BuildContext) show) {
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.pop(context);
      unawaited(show(root));
    }

    final activeJobs = state.libraryJobs
        .where(
          (entry) =>
              entry.job.active &&
              entry.job.action != LinkLibraryAction.readMetadata &&
              entry.job.action != LinkLibraryAction.reEnrichPreview,
        )
        .length;
    final together = state.togetherPhone;
    final onComputer = state.followedPhone == null && together == null;
    final VoidCallback? computerTap = together != null
        ? () => choose(() => host.endTogether(keepHere: true))
        : onComputer
        ? null
        : () => choose(host.continueOnComputer);
    // Both hold the queue while they play together: the computer just
    // stops. Another phone waits for that.
    VoidCallback? phoneTap(LinkClientInfo client) => together != null
        ? together == client.deviceId
              ? () => choose(() => host.endTogether(keepHere: false))
              : null
        : state.followedPhone == client.deviceId
        ? null
        : () => choose(() async {
            if (state.followedPhone == null && host.hasCurrentTrack()) {
              return host.continueOnPhone(client.deviceId);
            }
            return host.followPhone(client.deviceId);
          });
    if (context.isMornye && isDesktopPlatform) {
      return _DesktopDevicesList(
        scrollController: scrollController,
        computerName: state.name,
        clients: state.clients,
        onComputer: onComputer,
        followedPhone: state.followedPhone,
        togetherName: together == null ? null : host.deviceName(together),
        activeJobs: activeJobs,
        transfers: transfers,
        onComputerTap: computerTap,
        onPhoneTap: phoneTap,
        onFileChanges: () => open(showDesktopLinkLibraryJobs),
        onTransfers: () => open(showLinkTransfers),
      );
    }
    return SingleChildScrollView(
      key: const ValueKey('desktop-link-devices-sheet'),
      controller: scrollController,
      padding: EdgeInsets.only(bottom: context.tokens.gapMd),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(
            children: [
              SettingsItem(
                key: const ValueKey('link-device-computer'),
                icon: Icons.computer,
                title: l10n.linkDesktopSectionComputer,
                subtitle: state.name,
                selected: onComputer,
                trailing: onComputer ? check : null,
                onTap: computerTap,
                showDivider: state.clients.isNotEmpty,
              ),
              for (final (i, client) in state.clients.indexed)
                SettingsItem(
                  key: ValueKey('link-device-phone-${client.deviceId}'),
                  icon: Icons.phone_android,
                  title: client.name,
                  subtitle: l10n.linkConnectionConnected,
                  selected: state.followedPhone == client.deviceId,
                  trailing: state.followedPhone == client.deviceId
                      ? check
                      : null,
                  onTap: phoneTap(client),
                  showDivider: i < state.clients.length - 1,
                ),
            ],
          ),
          LinkDesktopPlayTogether(
            name: together == null ? null : host.deviceName(together),
          ),
          SettingsGroup(
            children: [
              SettingsItem(
                key: const ValueKey('link-file-changes-entry'),
                icon: Icons.history,
                title: l10n.linkFileJobs,
                subtitle: l10n.linkDesktopFileJobsSubtitle,
                trailing: activeJobs == 0 ? null : Text('$activeJobs'),
                onTap: () => open(showDesktopLinkLibraryJobs),
                showDivider: transfers.isNotEmpty,
              ),
              if (transfers.isNotEmpty)
                SettingsItem(
                  key: const ValueKey('link-transfers-entry'),
                  icon: Icons.swap_horiz_rounded,
                  title: l10n.linkTransfersTitle,
                  subtitle: linkTransfersSummary(l10n, transfers),
                  onTap: () => open(showLinkTransfers),
                  showDivider: false,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The Devices sheet for Mornye on a computer: plain rows with hairlines
/// and an accent checkmark on the device that plays, no cards.
class _DesktopDevicesList extends StatelessWidget {
  const _DesktopDevicesList({
    required this.scrollController,
    required this.computerName,
    required this.clients,
    required this.onComputer,
    required this.followedPhone,
    required this.togetherName,
    required this.activeJobs,
    required this.transfers,
    required this.onComputerTap,
    required this.onPhoneTap,
    required this.onFileChanges,
    required this.onTransfers,
  });

  final ScrollController? scrollController;
  final String computerName;
  final List<LinkClientInfo> clients;
  final bool onComputer;
  final String? followedPhone;
  final String? togetherName;
  final int activeJobs;
  final List<LinkTransfer> transfers;
  final VoidCallback? onComputerTap;
  final VoidCallback? Function(LinkClientInfo client) onPhoneTap;
  final VoidCallback onFileChanges;
  final VoidCallback onTransfers;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final check = Icon(
      CupertinoIcons.checkmark_alt,
      size: 16,
      color: scheme.primary,
    );
    final chevron = Icon(
      CupertinoIcons.chevron_forward,
      size: 12,
      color: scheme.onSurfaceVariant,
    );
    return SingleChildScrollView(
      key: const ValueKey('desktop-link-devices-sheet'),
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DesktopPlainRow(
            key: const ValueKey('link-device-computer'),
            icon: CupertinoIcons.desktopcomputer,
            title: l10n.linkDesktopSectionComputer,
            subtitle: computerName,
            selected: onComputer,
            trailing: onComputer ? check : null,
            onTap: onComputerTap,
            rule: clients.isNotEmpty,
          ),
          for (final (i, client) in clients.indexed)
            DesktopPlainRow(
              key: ValueKey('link-device-phone-${client.deviceId}'),
              icon: CupertinoIcons.device_phone_portrait,
              title: client.name,
              subtitle: l10n.linkConnectionConnected,
              selected: followedPhone == client.deviceId,
              trailing: followedPhone == client.deviceId ? check : null,
              onTap: onPhoneTap(client),
              rule: i < clients.length - 1,
            ),
          LinkDesktopPlayTogether(name: togetherName),
          const DesktopPlainDivider(),
          DesktopPlainRow(
            key: const ValueKey('link-file-changes-entry'),
            icon: CupertinoIcons.clock,
            title: l10n.linkFileJobs,
            subtitle: l10n.linkDesktopFileJobsSubtitle,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (activeJobs > 0)
                  Text(
                    '$activeJobs',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                chevron,
              ],
            ),
            onTap: onFileChanges,
            rule: transfers.isNotEmpty,
          ),
          if (transfers.isNotEmpty)
            DesktopPlainRow(
              key: const ValueKey('link-transfers-entry'),
              icon: CupertinoIcons.arrow_right_arrow_left,
              title: l10n.linkTransfersTitle,
              subtitle: linkTransfersSummary(l10n, transfers),
              trailing: chevron,
              onTap: onTransfers,
              rule: false,
            ),
        ],
      ),
    );
  }
}
