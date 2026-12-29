import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_route.dart';
import 'package:mornye/screens/settings/desk/desk_device_rows.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/link/desk/desk_devices.dart';
import 'package:mornye/widgets/link/link_transfers_view.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

/// The options beside the picture of this computer and its phones.
class DeskDevicesOptions extends ConsumerStatefulWidget {
  const DeskDevicesOptions({super.key});

  @override
  ConsumerState<DeskDevicesOptions> createState() => _DeskDevicesOptionsState();
}

class _DeskDevicesOptionsState extends ConsumerState<DeskDevicesOptions> {
  final _plus = GlobalKey();

  /// How phones last reached this computer, which stays to be read once
  /// sharing is off.
  LinkHostServer? _server;
  int? _songs;

  void _pair() {
    final box = _plus.currentContext?.findRenderObject();
    unawaited(
      openDeskPairing(
        context,
        ref,
        from: box is RenderBox && box.hasSize
            ? (
                center: box.localToGlobal(box.size.center(Offset.zero)),
                radius: 10,
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final host = ref.watch(linkDesktopHostProvider);
    final notifier = ref.read(linkDesktopHostProvider.notifier);
    final phones = deskPhones(host, l10n);
    final apps = [
      for (final device in host.devices)
        if (device.isSubsonicApp) device,
    ];
    if (host.server != null) ref.watch(linkHostAddressesProvider);
    final server = _server = host.server ?? _server;
    final songs = _songs = host.catalogSongs ?? _songs;
    final off = host.server == null;
    final failed = host.phase == LinkHostPhase.failed;

    // Rows that need sharing to be on keep their place without it.
    Widget needsSharing(String label, Widget row) => SettingsRowLabel(
      key: ValueKey(label),
      label: label,
      child: DeskQuiet(quiet: off, child: row),
    );
    Widget named(String label, Widget row) =>
        SettingsRowLabel(key: ValueKey(label), label: label, child: row);

    return SettingsLeadSlot(
      width: deskRowLead,
      child: SettingsPageFrame(
        title: l10n.linkDesktopSettingsTitle,
        slivers: [
          SliverToBoxAdapter(
            child: SettingsMovingGroup(
              connected: true,
              children: [
                SettingsSwitchItem(
                  key: const ValueKey('link-enable'),
                  icon: Icons.phone_android,
                  title: l10n.linkDesktopEnableTitle,
                  titleTrailing: const BetaBadge(),
                  subtitle: !host.enabled
                      ? l10n.linkDesktopEnableSubtitle
                      : failed
                      ? l10n.linkDesktopCouldNotStart
                      : linkHostStatus(context, host),
                  value: host.enabled,
                  onChanged: (enabled) =>
                      unawaited(notifier.setEnabled(enabled)),
                  showDivider: false,
                ),
                if (failed)
                  DeskNoteRow(
                    key: const ValueKey('link-error'),
                    icon: Icons.error_outline,
                    text: l10n.errorMessage(host.error),
                    error: true,
                    action: _RetryButton(
                      onPressed: () => unawaited(notifier.retry()),
                    ),
                  )
                else if (host.enabled && phones.isEmpty)
                  DeskNoteRow(
                    key: const ValueKey('link-firewall-hint'),
                    icon: Icons.security_outlined,
                    text: l10n.linkDesktopFirewallHint,
                  ),
              ],
            ),
          ),
          ...settingsSectionSlivers(
            title: l10n.linkDesktopSectionPhones,
            connected: true,
            children: [
              needsSharing(
                l10n.linkDesktopPairPhone,
                SettingsItem(
                  key: const ValueKey('link-pair'),
                  leading: AppIcon(
                    Icons.add,
                    key: _plus,
                    size: 24,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  title: l10n.linkDesktopPairPhone,
                  subtitle: l10n.linkDesktopPairPhoneSubtitle,
                  showChevron: false,
                  onTap: off ? null : _pair,
                  showDivider: false,
                ),
              ),
              if (phones.isEmpty)
                named(l10n.linkDesktopNoDevices, const _NoPhones())
              else ...[
                for (final phone in phones)
                  SettingsRowLabel(
                    key: ValueKey(phone.id),
                    label: phone.name,
                    child: DeskDeviceRow.phone(phone),
                  ),
                named(
                  l10n.linkTransfersTitle,
                  const LinkTransfersSettingsItem(),
                ),
              ],
            ],
          ),
          ...settingsSectionSlivers(
            title: l10n.linkDesktopSectionComputer,
            connected: true,
            children: [
              SettingsRowLabel(
                key: const ValueKey('link-name'),
                label: l10n.linkDesktopDeviceName,
                child: const DeskNameRow(),
              ),
              if (server != null) ...[
                needsSharing(
                  l10n.linkDesktopAddress,
                  DeskCopyRow(
                    key: const ValueKey('link-address'),
                    icon: Icons.lan_outlined,
                    label: l10n.linkDesktopAddress,
                    value: server.urls.join('\n'),
                    copies: off ? null : server.urls.firstOrNull,
                  ),
                ),
                needsSharing(
                  l10n.linkDesktopSecurityCode,
                  DeskCopyRow(
                    key: const ValueKey('link-security-code'),
                    icon: Icons.security_outlined,
                    label: l10n.linkDesktopSecurityCode,
                    note: l10n.linkDesktopSecurityCodeHint,
                    end: linkGroupedCode(server.shortFingerprint),
                    copies: off
                        ? null
                        : linkGroupedCode(server.shortFingerprint),
                  ),
                ),
              ],
              if (songs != null)
                SettingsRowLabel(
                  key: const ValueKey('link-songs'),
                  label: l10n.linkDesktopCatalogSongs(songs),
                  child: DeskQuiet(
                    quiet: off,
                    child: SettingsItem(
                      icon: Icons.library_music_outlined,
                      title: l10n.linkDesktopCatalogSongs(songs),
                      showDivider: false,
                    ),
                  ),
                ),
            ],
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
          SliverToBoxAdapter(
            child: SettingsMovingGroup(
              connected: true,
              children: [
                SettingsSwitchItem(
                  key: const ValueKey('link-trust-network'),
                  icon: Icons.wifi_lock,
                  title: l10n.linkDesktopTrustNetworkTitle,
                  subtitle: l10n.linkDesktopTrustNetworkShort,
                  value: host.trustNetwork,
                  onChanged: (trust) =>
                      unawaited(notifier.setTrustNetwork(trust)),
                ),
                SettingsSwitchItem(
                  key: const ValueKey('link-hide-disconnected'),
                  icon: Icons.visibility_off,
                  title: l10n.linkHideDisconnectedTitle,
                  subtitle: l10n.linkHideDisconnectedSubtitle,
                  value: ref.watch(
                    settingsProvider.select((s) => s.linkHideDisconnectedSongs),
                  ),
                  onChanged: ref
                      .read(settingsProvider.notifier)
                      .setLinkHideDisconnectedSongs,
                  showDivider: false,
                ),
              ],
            ),
          ),
          ...settingsSectionSlivers(
            title: l10n.linkDesktopSectionOtherApps,
            connected: true,
            children: [
              needsSharing(
                l10n.linkDesktopAddSubsonicApp,
                SettingsItem(
                  key: const ValueKey('link-add-app'),
                  icon: Icons.vpn_key_outlined,
                  title: l10n.linkDesktopAddSubsonicApp,
                  subtitle: l10n.linkDesktopAddSubsonicAppSubtitle,
                  showChevron: false,
                  onTap: off
                      ? null
                      : () => unawaited(linkHostAddApp(context, ref)),
                  showDivider: false,
                ),
              ),
              for (final app in apps)
                SettingsRowLabel(
                  key: ValueKey(app.deviceId),
                  label: deskDeviceName(app.name, l10n),
                  child: DeskDeviceRow.app(app),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Stands where the first phone will.
class _NoPhones extends StatelessWidget {
  const _NoPhones();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        16 + deskRowLead + 12,
        18,
        16,
        18,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: Text(
          context.l10n.linkDesktopNoDevices,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _RetryButton extends StatelessWidget {
  const _RetryButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onErrorContainer;
    return FilledButton(
      key: const ValueKey('link-retry'),
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: ink.withValues(alpha: .12),
        foregroundColor: ink,
        elevation: 0,
        minimumSize: const Size(64, 36),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: const StadiumBorder(),
      ),
      child: Text(context.l10n.dialogRetry),
    );
  }
}
