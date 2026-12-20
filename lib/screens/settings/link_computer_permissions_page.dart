import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/link/link_permission_texts.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The row on the phone's Mornye Link page that opens what [server], a
/// paired computer, may do on this phone.
class LinkComputerPermissionsItem extends ConsumerWidget {
  const LinkComputerPermissionsItem({super.key, required this.server});

  final LinkServerRecord server;

  static ValueKey<String> rowKey(String serverId) =>
      ValueKey('link-computer-permissions-$serverId');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final limited = ref.watch(
      linkComputerPermissionsProvider.select(
        (computers) =>
            computers.limited(server.serverId, phoneHost: server.isPhone),
      ),
    );
    return SettingsItem(
      key: rowKey(server.serverId),
      icon: Icons.verified_user_outlined,
      title: l10n.linkComputerPermissionsTitle(server.name),
      subtitle: limited
          ? l10n.linkPermissionsLimited
          : l10n.linkComputerPermissionsSubtitle,
      onTap: () => Navigator.of(context).push(
        slidePageRoute<void>(
          page: MornyeSettingsTheme(
            child: LinkComputerPermissionsPage(server: server),
          ),
        ),
      ),
    );
  }
}

/// What a paired computer may do on this phone, by heading. [relay]: it
/// lists its devices, so other phones may reach this one through it.
List<(String, List<LinkPermission>)> linkComputerPermissionGroups(
  AppLocalizations l10n, {
  bool relay = false,
}) => [
  (
    l10n.linkPermissionsSectionPlayback,
    [LinkPermission.player, if (relay) LinkPermission.relay],
  ),
  (
    l10n.linkComputerPermissionsSectionSongs,
    const [
      LinkPermission.catalog,
      LinkPermission.stream,
      LinkPermission.files,
      LinkPermission.transfers,
    ],
  ),
  (
    l10n.linkPermissionsSectionSync,
    const [LinkPermission.collections, LinkPermission.settings],
  ),
];

String _title(AppLocalizations l10n, LinkPermission permission) =>
    switch (permission) {
      LinkPermission.player => l10n.linkComputerPermissionPlayerTitle,
      LinkPermission.catalog => l10n.linkComputerPermissionCatalogTitle,
      LinkPermission.stream => l10n.linkComputerPermissionStreamTitle,
      LinkPermission.transfers => l10n.linkComputerPermissionTransfersTitle,
      LinkPermission.collections => l10n.linkPermissionCollectionsTitle,
      LinkPermission.settings => l10n.linkPermissionSettingsTitle,
      LinkPermission.files => l10n.linkComputerPermissionFilesTitle,
      LinkPermission.relay => l10n.linkComputerPermissionRelayTitle,
    };

String _allows(
  AppLocalizations l10n,
  LinkPermission permission,
  String name,
) => switch (permission) {
  LinkPermission.player => l10n.linkComputerPermissionPlayerSubtitle(name),
  LinkPermission.relay => l10n.linkComputerPermissionRelaySubtitle(name),
  LinkPermission.catalog => l10n.linkComputerPermissionCatalogSubtitle(name),
  LinkPermission.stream => l10n.linkComputerPermissionStreamSubtitle(name),
  LinkPermission.transfers => l10n.linkComputerPermissionTransfersSubtitle(
    name,
  ),
  LinkPermission.collections => l10n.linkComputerPermissionCollectionsSubtitle(
    name,
  ),
  LinkPermission.settings => l10n.linkComputerPermissionSettingsSubtitle(name),
  LinkPermission.files => l10n.linkComputerPermissionFilesSubtitle(name),
};

/// What a paired computer may do on this phone: switches grouped by what
/// they do, each saying what it allows. A change applies to the computer's
/// live session at once.
class LinkComputerPermissionsPage extends ConsumerWidget {
  const LinkComputerPermissionsPage({super.key, required this.server});

  final LinkServerRecord server;

  static ValueKey<String> switchKey(LinkPermission permission) =>
      ValueKey('link-computer-permission-${permission.wire}');

  static const unreadableKey = ValueKey('link-computer-permissions-unreadable');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final computers = ref.watch(linkComputerPermissionsProvider);
    // A choice whose requirement is off shows off: it does nothing yet.
    final granted = linkComputerEffective(
      computers.chosenFor(server.serverId, phoneHost: server.isPhone),
    );
    // Only a host that said it lists devices lets phones reach each other.
    final relay =
        server.features?.contains(LinkHostFeatures.connectDevices) ?? false;
    final unreadable =
        computers.loaded && computers.unreadableFor(server.serverId);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: l10n.linkComputerPermissionsTitle(server.name),
          ),
          SliverToBoxAdapter(
            child: SettingsInfoCard(
              key: unreadable ? unreadableKey : null,
              icon: unreadable
                  ? Icons.warning_amber_outlined
                  : Icons.info_outline,
              message: [
                if (unreadable)
                  l10n.linkComputerPermissionsUnreadable(server.name),
                l10n.linkComputerPermissionsIntro(server.name),
              ].join('\n'),
            ),
          ),
          for (final (title, permissions) in linkComputerPermissionGroups(
            l10n,
            relay: relay,
          ))
            ...settingsSectionSlivers(
              title: title,
              children: [
                for (final permission in permissions)
                  _switch(
                    context,
                    ref,
                    permission,
                    granted: granted,
                    loaded: computers.loaded,
                    showDivider: permission != permissions.last,
                  ),
              ],
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  Widget _switch(
    BuildContext context,
    WidgetRef ref,
    LinkPermission permission, {
    required Set<LinkPermission> granted,
    required bool loaded,
    required bool showDivider,
  }) {
    final l10n = context.l10n;
    LinkPermission? missing;
    for (final required in linkComputerRequires(permission)) {
      if (!granted.contains(required)) missing = required;
    }
    final allows = _allows(l10n, permission, server.name);
    final usable = loaded && missing == null;
    return SettingsSwitchItem(
      key: switchKey(permission),
      icon: linkPermissionIcon(permission),
      title: _title(l10n, permission),
      subtitle: missing == null
          ? allows
          : '$allows\n${l10n.linkPermissionNeeds(_title(l10n, missing))}',
      value: granted.contains(permission),
      enabled: usable,
      onChanged: usable
          ? (allowed) => unawaited(_set(context, ref, permission, allowed))
          : null,
      showDivider: showDivider,
    );
  }

  /// The switch goes back when the change was not saved.
  Future<void> _set(
    BuildContext context,
    WidgetRef ref,
    LinkPermission permission,
    bool allowed,
  ) async {
    try {
      await ref
          .read(linkComputerPermissionsProvider.notifier)
          .setOne(
            server.serverId,
            permission,
            allowed: allowed,
            phoneHost: server.isPhone,
          );
    } on Object {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(
            context.l10n.linkComputerPermissionsNotSaved(server.name),
          ),
        );
      }
    }
  }
}
