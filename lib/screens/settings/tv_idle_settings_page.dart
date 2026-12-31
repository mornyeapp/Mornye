import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/tv_idle_provider.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';

/// When a television that plays music shows only the time and the song.
class TvIdleSettingsPage extends ConsumerWidget {
  const TvIdleSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final chosen = ref.watch(tvIdleMinutesProvider);
    return SettingsPageFrame(
      title: l10n.lockPlayerIdleTitle,
      slivers: settingsSectionSlivers(
        title: l10n.lockPlayerIdleAfter,
        children: [
          for (final minutes in [
            ...TvIdleMinutes.choices.skip(1),
            TvIdleMinutes.choices.first,
          ])
            SettingsItem.choice(
              icon: minutes == 0
                  ? Icons.timer_off_outlined
                  : Icons.timer_outlined,
              title: minutes == 0
                  ? l10n.audioInfoOff
                  : l10n.podcastMinutes(minutes),
              selected: minutes == chosen,
              onTap: () => unawaited(
                ref.read(tvIdleMinutesProvider.notifier).choose(minutes),
              ),
            ),
        ],
      ),
    );
  }
}
