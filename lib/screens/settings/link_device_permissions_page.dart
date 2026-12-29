import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/link/link_permission_texts.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Opens what [device] may do on this host. [phone] words the page for a
/// phone shared with other phones.
Future<void> showLinkDevicePermissions(
  BuildContext context,
  LinkPairedDevice device, {
  bool phone = false,
}) => Navigator.of(context).push(
  slidePageRoute<void>(
    page: MornyeSettingsTheme(
      child: LinkDevicePermissionsPage(deviceId: device.deviceId, phone: phone),
    ),
  ),
);

/// The permissions [device]'s page shows, by heading. A Subsonic app key
/// reaches only the Subsonic API; a phone host changes no files.
List<(String, List<LinkPermission>)> linkDevicePermissionGroups(
  AppLocalizations l10n,
  LinkPairedDevice device, {
  bool phone = false,
}) => device.isSubsonicApp
    ? [
        (
          l10n.linkPermissionsSectionLibrary,
          const [
            LinkPermission.catalog,
            LinkPermission.stream,
            LinkPermission.collections,
            LinkPermission.player,
          ],
        ),
      ]
    : [
        (l10n.linkPermissionsSectionPlayback, const [LinkPermission.player]),
        (
          l10n.linkPermissionsSectionLibrary,
          const [
            LinkPermission.catalog,
            LinkPermission.stream,
            LinkPermission.transfers,
          ],
        ),
        (
          l10n.linkPermissionsSectionSync,
          const [LinkPermission.collections, LinkPermission.settings],
        ),
        if (!phone)
          (l10n.linkPermissionsSectionFiles, const [LinkPermission.files]),
      ];

/// Whether a permission [device]'s page shows is off.
bool linkDeviceLimited(
  AppLocalizations l10n,
  LinkPairedDevice device, {
  bool phone = false,
}) => linkDevicePermissionGroups(
  l10n,
  device,
  phone: phone,
).any((group) => group.$2.any((permission) => !device.allows(permission)));

/// Asks before removing [device]; true once it is removed. [name] is how the
/// page around it calls the device.
Future<bool> linkHostRevoke(
  BuildContext context,
  WidgetRef ref,
  LinkPairedDevice device, {
  bool phone = false,
  String? name,
}) async {
  final l10n = context.l10n;
  name ??= device.name.isEmpty ? l10n.linkDeviceUnnamed : device.name;
  final confirmed = await showAppConfirmDialog(
    context,
    title: l10n.linkDesktopRevokeTitle(name),
    message: phone
        ? l10n.linkPhoneHostRevokeMessage
        : l10n.linkDesktopRevokeMessage,
    confirmLabel: l10n.linkDesktopRevoke,
    destructive: true,
    errorConfirm: true,
  );
  if (!confirmed) return false;
  try {
    await ref.read(linkDesktopHostProvider.notifier).revoke(device.deviceId);
    if (context.mounted) _toast(context, l10n.linkDesktopRevoked(name));
    return true;
  } on Object catch (error) {
    if (context.mounted) _toastError(context, error);
    return false;
  }
}

void _toast(BuildContext context, String message) =>
    showAppSnackBar(context, content: Text(message));

void _toastError(BuildContext context, Object error) =>
    _toast(context, context.l10n.snackbarError(context.friendlyError(error)));

/// What [device] may do as switches under their headings, and Remove.
List<Widget> linkDevicePermissionSlivers(
  BuildContext context,
  LinkPairedDevice device, {
  bool phone = false,
  required VoidCallback onRemove,
}) {
  final l10n = context.l10n;
  final error = Theme.of(context).colorScheme.error;
  return [
    for (final (title, permissions) in linkDevicePermissionGroups(
      l10n,
      device,
      phone: phone,
    ))
      ...settingsSectionSlivers(
        title: title,
        children: [
          for (final permission in permissions)
            _PermissionSwitch(
              device: device,
              permission: permission,
              phone: phone,
              showDivider: permission != permissions.last,
            ),
        ],
      ),
    const SliverToBoxAdapter(child: SizedBox(height: 16)),
    SliverToBoxAdapter(
      child: SettingsGroup(
        children: [
          SettingsItem(
            key: LinkDevicePermissionsPage.removeKey,
            icon: Icons.delete_outline,
            iconColor: error,
            title: l10n.linkDesktopRevoke,
            titleColor: error,
            // An action, not a way to another page: no chevron.
            trailing: const SizedBox.shrink(),
            onTap: onRemove,
            showDivider: false,
          ),
        ],
      ),
    ),
  ];
}

/// A paired device's page on its host: its permissions as switches grouped
/// by what they do, each saying what it allows, and Remove. A change
/// applies to the device's live session at once.
class LinkDevicePermissionsPage extends ConsumerWidget {
  const LinkDevicePermissionsPage({
    super.key,
    required this.deviceId,
    this.phone = false,
  });

  final String deviceId;

  /// Words the page for a phone shared with other phones.
  final bool phone;

  static ValueKey<String> switchKey(LinkPermission permission) =>
      ValueKey('link-permission-${permission.wire}');

  static const removeKey = ValueKey('link-permissions-remove');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final devices = ref.watch(linkDesktopHostProvider.select((s) => s.devices));
    LinkPairedDevice? device;
    for (final paired in devices) {
      if (paired.deviceId == deviceId) device = paired;
    }
    final name = device == null
        ? ''
        : device.name.isEmpty
        ? context.l10n.linkDeviceUnnamed
        : device.name;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: name),
          // Removed meanwhile: the page has nothing left to show.
          if (device != null) ...[
            SliverToBoxAdapter(
              child: SettingsInfoCard(
                icon: device.isSubsonicApp
                    ? Icons.vpn_key_outlined
                    : Icons.info_outline,
                message: [
                  l10n.linkPermissionsIntro(name),
                  if (device.isSubsonicApp) l10n.linkPermissionsSubsonicOnly,
                ].join('\n'),
              ),
            ),
            ...linkDevicePermissionSlivers(
              context,
              device,
              phone: phone,
              onRemove: () => unawaited(_remove(context, ref, device!)),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    LinkPairedDevice device,
  ) async {
    final removed = await linkHostRevoke(context, ref, device, phone: phone);
    if (removed && context.mounted) Navigator.of(context).maybePop();
  }
}

/// One permission's switch. Off and dimmed while what it needs is off,
/// with a note naming the switch to turn on first.
class _PermissionSwitch extends ConsumerWidget {
  const _PermissionSwitch({
    required this.device,
    required this.permission,
    required this.phone,
    required this.showDivider,
  });

  final LinkPairedDevice device;
  final LinkPermission permission;
  final bool phone;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final app = device.isSubsonicApp;
    final chosen = device.chosen ?? LinkPermission.all;
    // A choice whose requirement is off shows off: it does nothing yet.
    final granted = linkEffectivePermissions(chosen);
    // The nearest requirement that is off; it names the switch to turn on.
    LinkPermission? missing;
    for (final required in permission.requires) {
      if (!granted.contains(required)) missing = required;
    }
    final allows = linkPermissionSubtitle(
      l10n,
      permission,
      app: app,
      phone: phone,
    );
    return SettingsSwitchItem(
      key: LinkDevicePermissionsPage.switchKey(permission),
      icon: linkPermissionIcon(permission),
      title: linkPermissionTitle(l10n, permission, app: app),
      subtitle: missing == null
          ? allows
          : '$allows\n'
                '${l10n.linkPermissionNeeds(linkPermissionTitle(l10n, missing, app: app))}',
      value: granted.contains(permission),
      enabled: missing == null,
      onChanged: missing == null
          ? (allowed) => unawaited(_set(context, ref, allowed))
          : null,
      showDivider: showDivider,
    );
  }

  /// The switch follows the host's answer, not the tap.
  Future<void> _set(BuildContext context, WidgetRef ref, bool allowed) async {
    try {
      await ref
          .read(linkDesktopHostProvider.notifier)
          .changePermission(device.deviceId, permission, allowed: allowed);
    } on Object catch (error) {
      if (context.mounted) _toastError(context, error);
    }
  }
}
