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
    null => l10n.linkRefusedOther(name),
  };
}
