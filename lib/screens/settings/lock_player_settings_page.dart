import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/providers/lock_player_wiring.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/screens/settings/outside_settings_page.dart'
    show outsideStyleLabels;
import 'package:mornye/services/lock_player_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/player_look/look_names.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

/// The player over the lock screen of an Android phone or tablet, and the
/// page a computer shows while nobody uses it.
class LockPlayerSettingsPage extends ConsumerStatefulWidget {
  const LockPlayerSettingsPage({super.key});

  @override
  ConsumerState<LockPlayerSettingsPage> createState() =>
      _LockPlayerSettingsPageState();
}

class _LockPlayerSettingsPageState extends ConsumerState<LockPlayerSettingsPage>
    with WidgetsBindingObserver {
  LockPlayerPermission? _permission;

  @override
  void initState() {
    super.initState();
    if (isDesktopPlatform) return;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android's page, where the permission may have changed.
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<LockPlayerPermission> _check() async {
    final permission = await LockPlayerService.instance.permission();
    if (mounted && permission != _permission) {
      setState(() => _permission = permission);
    }
    return permission;
  }

  void _set(LockPlayerLook look) =>
      ref.read(settingsProvider.notifier).setLockPlayer(look);

  Future<void> _turn(bool on) async {
    if (on && !isDesktopPlatform && !(await _check()).allowed) {
      if (!mounted) return;
      final l10n = context.l10n;
      final goes = await showAppConfirmDialog(
        context,
        title: l10n.lockPlayerAllowTitle,
        message: l10n.lockPlayerAllowMessage,
        confirmLabel: l10n.setupOpenSettings,
      );
      if (!goes) return;
      unawaited(LockPlayerService.instance.askPermission());
    }
    if (!mounted) return;
    _set(ref.read(settingsProvider).lockPlayer.copyWith(enabled: on));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final look = ref.watch(settingsProvider.select((s) => s.lockPlayer));
    final computer = isDesktopPlatform;
    final permission = _permission;
    final mornye = ref.watch(lockPlayerIsMornyeProvider);
    // The page in the Mornye style has only the app's own three.
    final three = context.isMornye || mornye;
    // One put together before the app's style changed.
    final own = ref.watch(ownLockLookProvider);

    return SettingsPageFrame(
      title: computer ? l10n.lockPlayerIdleTitle : l10n.lockPlayerTitle,
      slivers: [
        if (!computer)
          SliverToBoxAdapter(
            child: SettingsRevealSlot(
              child: look.enabled && permission != null && !permission.allowed
                  ? SettingsInfoCard(
                      key: const ValueKey('lock-player-not-allowed'),
                      icon: Icons.security_outlined,
                      tone: SettingsInfoTone.warning,
                      title: l10n.lockPlayerNotAllowed,
                      message: l10n.lockPlayerNotAllowedMessage,
                      action: ExpressiveButton(
                        tonal: true,
                        onPressed: () => unawaited(
                          LockPlayerService.instance.askPermission(),
                        ),
                        child: Text(l10n.setupOpenSettings),
                      ),
                    )
                  : null,
            ),
          ),
        SliverToBoxAdapter(
          child: SettingsGroup(
            children: [
              SettingsSwitchItem(
                icon: computer
                    ? Icons.computer
                    : Icons.screen_lock_portrait_outlined,
                title: computer ? l10n.lockPlayerIdleShow : l10n.lockPlayerShow,
                subtitle: computer
                    ? l10n.lockPlayerIdleShowSubtitle
                    : l10n.lockPlayerShowSubtitle,
                value: look.enabled,
                onChanged: (on) => unawaited(_turn(on)),
              ),
              if (three)
                SettingsSegmentedRow(
                  icon: Icons.palette_outlined,
                  title: l10n.lockPlayerLook,
                  labels: {
                    LockPlayerStyle.clock.name: l10n.lockPlayerLookClock,
                    LockPlayerStyle.cover.name: l10n.lockPlayerLookCover,
                    LockPlayerStyle.lyrics.name: l10n.trackLyrics,
                    if (own != null) own.id: l10n.lookName(own),
                  },
                  selected: own?.id ?? look.style.name,
                  onChanged: (id) {
                    if (!mornye) {
                      return ref.read(lockLooksProvider.notifier).choose(id);
                    }
                    _set(look.copyWith(style: LockPlayerStyle.parse(id)));
                  },
                  showDivider: true,
                )
              else
                SettingsItem(
                  key: const ValueKey('lock-player-looks'),
                  icon: Icons.palette_outlined,
                  title: l10n.lockPlayerLook,
                  subtitle: l10n.lookName(ref.watch(lockLookProvider)),
                  onTap: () => openPlayerLooks(context, kind: LookKind.lock),
                ),
              SettingsSegmentedRow(
                icon: Icons.style_outlined,
                title: l10n.lockPlayerDesign,
                labels: outsideStyleLabels(l10n),
                selected: look.design.name,
                onChanged: (id) =>
                    _set(look.copyWith(design: OutsideStyle.parse(id))),
                showDivider: true,
              ),
              if (computer)
                SettingsSegmentedRow(
                  icon: Icons.timer_outlined,
                  title: l10n.lockPlayerIdleAfter,
                  labels: {
                    for (final minutes in LockPlayerLook.idleChoices)
                      '$minutes': l10n.podcastMinutes(minutes),
                  },
                  selected: '${look.idleMinutes}',
                  onChanged: (id) =>
                      _set(look.copyWith(idleMinutes: int.parse(id))),
                  showDivider: true,
                ),
              SettingsSwitchItem(
                icon: Icons.motion_photos_on_outlined,
                title: l10n.lockPlayerMovingCovers,
                subtitle: l10n.lockPlayerMovingCoversSubtitle,
                value: look.movingCovers,
                onChanged: (on) => _set(look.copyWith(movingCovers: on)),
                showDivider: !computer,
              ),
              if (!computer) ...[
                SettingsSwitchItem(
                  icon: Icons.pause_circle_outline,
                  title: l10n.lockPlayerWhilePaused,
                  value: look.whilePaused,
                  onChanged: (on) => _set(look.copyWith(whilePaused: on)),
                ),
                SettingsSwitchItem(
                  icon: Icons.swap_horiz,
                  title: l10n.lockPlayerSwipe,
                  value: look.swipeSkips,
                  onChanged: (on) => _set(look.copyWith(swipeSkips: on)),
                  showDivider: false,
                ),
              ],
            ],
          ),
        ),
        // Some makers add a permission of their own that no app can read.
        if (look.enabled && (permission?.maker ?? false))
          ...settingsSectionSlivers(
            title: l10n.lockPlayerMaker,
            children: [
              SettingsItem(
                key: const ValueKey('lock-player-maker'),
                icon: Icons.phone_android,
                title: l10n.lockPlayerMakerAllow,
                subtitle: l10n.lockPlayerMakerAllowSubtitle,
                onTap: () =>
                    unawaited(LockPlayerService.instance.openAppInfo()),
                showDivider: false,
              ),
            ],
          ),
      ],
    );
  }
}
