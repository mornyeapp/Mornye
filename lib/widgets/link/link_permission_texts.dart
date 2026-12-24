import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/link_permissions.dart';

/// The plain words for [error] when [name]'s owner has not allowed this
/// device what it asked, or null for any other failure. A missing ability
/// of an older version is not a refusal and keeps its own message.
String? linkRefusedText(AppLocalizations l10n, String name, Object error) {
  if (error is! LinkRefused) return null;
  return switch (error.known) {
    LinkPermission.player => l10n.linkRefusedPlayer(name),
    LinkPermission.catalog => l10n.linkRefusedCatalog(name),
    LinkPermission.stream => l10n.linkRefusedStream(name),
    LinkPermission.transfers => l10n.linkRefusedTransfers(name),
    LinkPermission.collections => l10n.linkRefusedCollections(name),
    LinkPermission.settings => l10n.linkRefusedSettings(name),
    LinkPermission.files => l10n.linkRefusedFiles(name),
    // A host never refuses for it: only phones choose it.
    LinkPermission.relay || null => l10n.linkRefusedOther(name),
  };
}

/// The plain words for [refused], this device's own setting refusing what
/// [name] was sending for it.
String linkRefusedHereText(
  AppLocalizations l10n,
  String name,
  LinkRefused refused,
) => switch (refused.known) {
  LinkPermission.transfers => l10n.linkRefusedHereTransfers(name),
  _ => l10n.linkRefusedHereOther(name),
};

/// The switch title of [permission]. A Subsonic [app] key's player is only
/// its saved play queue.
String linkPermissionTitle(
  AppLocalizations l10n,
  LinkPermission permission, {
  bool app = false,
}) => switch (permission) {
  LinkPermission.player when app => l10n.linkPermissionPlayQueueTitle,
  LinkPermission.player => l10n.linkPermissionPlayerTitle,
  LinkPermission.catalog => l10n.linkPermissionCatalogTitle,
  LinkPermission.stream => l10n.linkPermissionStreamTitle,
  LinkPermission.transfers => l10n.linkPermissionTransfersTitle,
  LinkPermission.collections => l10n.linkPermissionCollectionsTitle,
  LinkPermission.settings => l10n.linkPermissionSettingsTitle,
  LinkPermission.files => l10n.linkPermissionFilesTitle,
  LinkPermission.relay => l10n.linkComputerPermissionRelayTitle,
};

/// The one line under [permission]'s switch: what it allows. [phone] words
/// it for a phone shared with other phones, which takes no links.
String linkPermissionSubtitle(
  AppLocalizations l10n,
  LinkPermission permission, {
  bool app = false,
  bool phone = false,
}) => switch (permission) {
  LinkPermission.player when app => l10n.linkPermissionPlayQueueSubtitle,
  LinkPermission.player => l10n.linkPermissionPlayerSubtitle,
  // A computer shows a phone's songs while it may copy them, which needs
  // both.
  LinkPermission.catalog when app || phone =>
    l10n.linkPermissionCatalogSubtitle,
  LinkPermission.catalog => l10n.linkPermissionCatalogDeviceSubtitle,
  LinkPermission.stream when app || phone => l10n.linkPermissionStreamSubtitle,
  LinkPermission.stream => l10n.linkPermissionStreamDeviceSubtitle,
  LinkPermission.transfers when phone =>
    l10n.linkPermissionTransfersPhoneSubtitle,
  LinkPermission.transfers => l10n.linkPermissionTransfersSubtitle,
  LinkPermission.collections when app =>
    l10n.linkPermissionCollectionsAppSubtitle,
  LinkPermission.collections => l10n.linkPermissionCollectionsSubtitle,
  LinkPermission.settings => l10n.linkPermissionSettingsSubtitle,
  LinkPermission.files => l10n.linkPermissionFilesSubtitle,
  LinkPermission.relay => l10n.linkPermissionRelaySubtitle,
};

IconData linkPermissionIcon(LinkPermission permission) => switch (permission) {
  LinkPermission.player => Icons.play_circle_outline,
  LinkPermission.catalog => Icons.library_music_outlined,
  LinkPermission.stream => Icons.headphones_outlined,
  LinkPermission.transfers => Icons.swap_horiz,
  LinkPermission.collections => Icons.queue_music,
  LinkPermission.settings => Icons.tune,
  LinkPermission.files => Icons.edit_outlined,
  LinkPermission.relay => Icons.phonelink,
};
