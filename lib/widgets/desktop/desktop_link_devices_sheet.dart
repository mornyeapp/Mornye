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
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/link/link_actions.dart';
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
    LinkPhoneNoticeKind.away => l10n.linkPhoneAway(name),
    LinkPhoneNoticeKind.songsMissing => l10n.linkPhoneSongsMissing(
      name,
      linkTitleList(notice.titles),
    ),
    LinkPhoneNoticeKind.noneFound => l10n.linkHandoffNotFound(name),
  };
}

/// Play here for a chosen phone: this computer plays what waited for it, or
/// its last song. Says so when this computer has none of it.
Future<void> linkDesktopPlayHere(BuildContext context, WidgetRef ref) async {
  final host = ref.read(linkDesktopHostProvider.notifier);
  final name = ref.read(linkDesktopHostProvider).name;
  final l10n = context.l10n;
  if (await host.playHereInstead() || !context.mounted) return;
  showAppSnackBar(context, content: Text(l10n.linkHandoffNotFound(name)));
}

/// Shows what a followed or chosen phone refused, and a chosen phone losing
/// its connection, while the desktop shell is mounted.
class DesktopLinkPhoneNotices extends ConsumerWidget {
  const DesktopLinkPhoneNotices({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void show(LinkPhoneNotice notice) {
      if (!context.mounted) return;
      final l10n = context.l10n;
      final away = notice.kind == LinkPhoneNoticeKind.away;
      showAppSnackBar(
        context,
        content: Text(linkPhoneNoticeText(l10n, notice)),
        duration: Duration(seconds: away ? 6 : 3),
        action: away
            ? SnackBarAction(
                label: l10n.linkDesktopPlayHere,
                onPressed: () => unawaited(linkDesktopPlayHere(context, ref)),
              )
            : null,
      );
    }

    ref.listen(linkPhoneNoticesProvider, (_, notice) {
      if (notice != null) show(notice);
    });
    ref.listen(
      linkDesktopHostProvider.select((state) => state.chosenPhoneAway),
      (was, away) {
        final chosen = ref.read(linkDesktopHostProvider).chosenPhone;
        if (away && was == false && chosen != null) {
          final host = ref.read(linkDesktopHostProvider.notifier);
          show(
            LinkPhoneNotice(LinkPhoneNoticeKind.away, host.deviceName(chosen)),
          );
        }
      },
    );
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
/// phone ends it there. While a phone plays, choosing a silent one moves
/// that playback to it, or says in its row why it cannot take it.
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

    // The host falls back to the id for a device without a name.
    String nameOf(String deviceId) {
      final name = host.deviceName(deviceId);
      return name == deviceId ? l10n.linkDeviceUnnamed : name;
    }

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
    void run(Future<void> Function(BuildContext root) action) {
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.pop(context);
      unawaited(action(root));
    }

    final together = state.togetherPhone;
    final chosen = state.chosenPhone;
    // A chosen phone is checked also before it takes this computer's song.
    final selected = chosen ?? state.followedPhone;
    final onComputer = selected == null && together == null;
    // While another phone plays, choosing a silent one moves that playback
    // there; the sheet stays open, the row waiting, until it started.
    final source = host.movableSource();
    final moving = state.movingTo;
    bool movesTo(_PhoneRow phone) =>
        source != null &&
        phone.connected &&
        phone.deviceId != source &&
        state.phoneStates[phone.deviceId]?.playing != true;
    String? whyNot(_PhoneRow phone) =>
        movesTo(phone) ? host.whyNotHere(phone.deviceId) : null;
    Future<void> move(String deviceId) async {
      final root = Navigator.of(context, rootNavigator: true).context;
      final name = nameOf(deviceId);
      String? message;
      try {
        final skipped = await host.movePlayback(deviceId);
        if (skipped > 0) message = l10n.linkDeviceMoveSkipped(skipped, name);
      } on Object catch (error) {
        message =
            linkDeviceMoveErrorText(
              l10n,
              error,
              name,
              source: source == null ? null : nameOf(source),
            ) ??
            l10n.linkDeviceMoveFailed(name);
      }
      if (context.mounted) Navigator.pop(context);
      if (message != null && root.mounted) {
        showAppSnackBar(root, content: Text(message));
      }
    }

    final VoidCallback? computerTap = moving != null
        ? null
        : together != null
        ? () => choose(() => host.endTogether(keepHere: true))
        : onComputer
        ? null
        : state.chosenPhoneAway
        ? () => run((root) => linkDesktopPlayHere(root, ref))
        : () => choose(host.continueOnComputer);
    // Both hold the queue while they play together: the computer just
    // stops. Another phone waits for that. A chosen phone that is away
    // stays listed, by its paired id, until it is back or Play here.
    final phones = <_PhoneRow>[
      for (final client in state.clients)
        (
          deviceId: client.deviceId,
          name: nameOf(client.deviceId),
          connected: true,
        ),
      if (state.chosenPhoneAway)
        (deviceId: chosen!, name: nameOf(chosen), connected: false),
    ];
    VoidCallback? phoneTap(_PhoneRow phone) => moving != null
        ? null
        : together != null
        ? together == phone.deviceId
              ? () => choose(() => host.endTogether(keepHere: false))
              : null
        : !phone.connected || !state.mayPlayOn(phone.deviceId)
        ? null
        : movesTo(phone)
        ? whyNot(phone) == null
              ? () => unawaited(move(phone.deviceId))
              : null
        : chosen == phone.deviceId ||
              (state.followedPhone == phone.deviceId &&
                  !state.phoneControlsQueue(phone.deviceId))
        ? null
        : () => choose(() => host.choosePhone(phone.deviceId));
    // Lit while it can be chosen, or while playback moves to it.
    bool phoneLit(_PhoneRow phone) =>
        moving == null ? whyNot(phone) == null : moving == phone.deviceId;
    String phoneSubtitle(_PhoneRow phone) => moving == phone.deviceId
        ? l10n.linkDeviceMoveWaiting
        : !state.mayPlayOn(phone.deviceId)
        ? l10n.linkDesktopPhoneMayNotPlay
        : whyNot(phone) == LinkDeviceWhy.update
        ? l10n.linkDeviceWhyUpdate
        : whyNot(phone) == LinkDeviceWhy.notAllowed
        ? l10n.linkDeviceWhyNotAllowed
        // Says what a click does: it is not the choice of a phone.
        : movesTo(phone)
        ? l10n.linkDeviceTakesOver(nameOf(source!))
        : chosen != phone.deviceId
        ? l10n.linkConnectionConnected
        : !phone.connected
        ? state.pickWaiting
              ? l10n.linkDesktopPhoneAwayWaiting
              : l10n.linkConnectionDisconnected
        : state.pickWaiting
        ? l10n.linkDesktopPhoneNoAnswerWaiting
        : l10n.linkDesktopPhoneChosen;
    // Try again sends what waits to that phone only; Play here plays here.
    Widget? phoneActions(_PhoneRow phone) =>
        chosen != phone.deviceId || (phone.connected && !state.pickWaiting)
        ? null
        : DesktopPushButtonScope(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (state.pickWaiting)
                    ExpressiveButton(
                      key: const ValueKey('link-device-try-again'),
                      tonal: true,
                      onPressed: () {
                        // The sheet is gone by the time the phone answers.
                        final notices = ref.read(
                          linkPhoneNoticesProvider.notifier,
                        );
                        final name = nameOf(phone.deviceId);
                        run((_) async {
                          final result = await host.retryPick();
                          if (result == null) return;
                          final notice = linkPickNotice(result, name);
                          if (notice != null) notices.show(notice);
                        });
                      },
                      child: Text(l10n.linkDesktopTryAgain),
                    ),
                  ExpressiveButton(
                    key: const ValueKey('link-device-play-here'),
                    tonal: true,
                    onPressed: () =>
                        run((root) => linkDesktopPlayHere(root, ref)),
                    child: Text(l10n.linkDesktopPlayHere),
                  ),
                ],
              ),
            ),
          );
    final computerSubtitle = chosen == null
        ? state.name
        : l10n.linkDesktopContinueHere;
    Widget? phoneTrailing(_PhoneRow phone, Widget check) =>
        moving == phone.deviceId
        ? linkDeviceMovingIndicator(context)
        : selected == phone.deviceId
        ? check
        : null;
    if (context.isMornye && isDesktopPlatform) {
      return _DesktopDevicesList(
        scrollController: scrollController,
        computerSubtitle: computerSubtitle,
        phones: phones,
        onComputer: onComputer,
        computerLit: moving == null,
        followedPhone: selected,
        phoneSubtitle: phoneSubtitle,
        phoneTrailing: phoneTrailing,
        phoneLit: phoneLit,
        phoneActions: phoneActions,
        togetherName: together == null ? null : nameOf(together),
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
              SettingsDimmed(
                enabled: moving == null,
                child: SettingsItem(
                  key: const ValueKey('link-device-computer'),
                  icon: Icons.computer,
                  title: l10n.linkDesktopSectionComputer,
                  subtitle: computerSubtitle,
                  selected: onComputer,
                  // A row that acts draws no page chevron.
                  trailing: onComputer ? check : const SizedBox.shrink(),
                  onTap: computerTap,
                  showDivider: phones.isNotEmpty,
                ),
              ),
              for (final (i, phone) in phones.indexed)
                SettingsDimmed(
                  enabled: phoneLit(phone),
                  child: SettingsItem(
                    key: ValueKey('link-device-phone-${phone.deviceId}'),
                    icon: Icons.phone_android,
                    title: phone.name,
                    subtitle: phoneSubtitle(phone),
                    footer: phoneActions(phone),
                    selected: selected == phone.deviceId,
                    trailing:
                        phoneTrailing(phone, check) ?? const SizedBox.shrink(),
                    onTap: phoneTap(phone),
                    showDivider: i < phones.length - 1,
                  ),
                ),
            ],
          ),
          LinkDesktopPlayTogether(
            name: together == null ? null : nameOf(together),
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

/// A phone in the Devices choices: a connected one, or the chosen one away.
typedef _PhoneRow = ({String deviceId, String name, bool connected});

/// The Devices sheet for Mornye on a computer: plain rows with hairlines
/// and an accent checkmark on the device that plays, no cards.
class _DesktopDevicesList extends StatelessWidget {
  const _DesktopDevicesList({
    required this.scrollController,
    required this.computerSubtitle,
    required this.phones,
    required this.onComputer,
    required this.computerLit,
    required this.followedPhone,
    required this.phoneSubtitle,
    required this.phoneTrailing,
    required this.phoneLit,
    required this.phoneActions,
    required this.togetherName,
    required this.activeJobs,
    required this.transfers,
    required this.onComputerTap,
    required this.onPhoneTap,
    required this.onFileChanges,
    required this.onTransfers,
  });

  final ScrollController? scrollController;
  final String computerSubtitle;
  final List<_PhoneRow> phones;
  final bool onComputer;
  final bool computerLit;
  final String? followedPhone;
  final String Function(_PhoneRow phone) phoneSubtitle;
  final Widget? Function(_PhoneRow phone, Widget check) phoneTrailing;
  final bool Function(_PhoneRow phone) phoneLit;
  final Widget? Function(_PhoneRow phone) phoneActions;
  final String? togetherName;
  final int activeJobs;
  final List<LinkTransfer> transfers;
  final VoidCallback? onComputerTap;
  final VoidCallback? Function(_PhoneRow phone) onPhoneTap;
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
          SettingsDimmed(
            enabled: computerLit,
            child: DesktopPlainRow(
              key: const ValueKey('link-device-computer'),
              icon: CupertinoIcons.desktopcomputer,
              title: l10n.linkDesktopSectionComputer,
              subtitle: computerSubtitle,
              selected: onComputer,
              trailing: onComputer ? check : null,
              onTap: onComputerTap,
              rule: phones.isNotEmpty,
            ),
          ),
          for (final (i, phone) in phones.indexed)
            SettingsDimmed(
              enabled: phoneLit(phone),
              child: DesktopPlainRow(
                key: ValueKey('link-device-phone-${phone.deviceId}'),
                icon: CupertinoIcons.device_phone_portrait,
                title: phone.name,
                subtitle: phoneSubtitle(phone),
                footer: phoneActions(phone),
                selected: followedPhone == phone.deviceId,
                trailing: phoneTrailing(phone, check),
                onTap: onPhoneTap(phone),
                rule: i < phones.length - 1,
              ),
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
