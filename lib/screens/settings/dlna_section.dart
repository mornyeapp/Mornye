import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/dlna_provider.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

class DlnaSection extends ConsumerWidget {
  const DlnaSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sharing = ref.watch(dlnaProvider);
    final controller = ref.read(dlnaProvider.notifier);
    final active = sharing.phase == DlnaPhase.sharing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(title: l10n.dlnaSection),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              icon: Icons.live_tv_outlined,
              title: l10n.dlnaTitle,
              subtitle: switch (sharing.phase) {
                DlnaPhase.starting => l10n.queueDownloadStarting,
                DlnaPhase.sharing =>
                  'Mornye · ${l10n.tracksCount(sharing.count)}',
                DlnaPhase.off => l10n.dlnaPrivacy,
                DlnaPhase.stopping => l10n.libraryFindArtworkStopping,
              },
              value: active,
              onChanged: switch (sharing.phase) {
                DlnaPhase.off => (_) => unawaited(controller.start(l10n)),
                DlnaPhase.sharing => (_) => unawaited(controller.stop()),
                _ => null,
              },
              showDivider: false,
            ),
          ],
        ),
        SettingsRevealSlot(
          child: active
              ? SettingsInfoCard(
                  icon: Icons.info_outline,
                  message: sharing.count == 0
                      ? l10n.dlnaEmpty
                      : l10n.dlnaActive,
                )
              : null,
        ),
        SettingsRevealSlot(
          child: switch (sharing.error) {
            final message? => SettingsInfoCard(
              tone: SettingsInfoTone.error,
              icon: Icons.error_outline,
              message: message,
            ),
            null => null,
          },
        ),
      ],
    );
  }
}
