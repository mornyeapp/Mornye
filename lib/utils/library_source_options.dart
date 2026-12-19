import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/widgets/network_offline_actions.dart'
    show offlineDeviceFilterLabel;

/// One choice of the Library's source picker.
class LibrarySourceOption {
  const LibrarySourceOption(
    this.value,
    this.label, {
    this.folder = false,
    this.available = true,
  });

  /// A [LibrarySource] value; null shows every source.
  final String? value;
  final String label;

  /// One Library folder, listed after the choices every Library has.
  final bool folder;

  /// False for a folder that cannot be reached now. Its songs are out of
  /// the Library until it returns, so it cannot be chosen.
  final bool available;
}

/// The sources a person can show the Library by: everything, what is on
/// the device, what the app downloaded, what was scanned, and each Library
/// folder once there is more than one to tell apart.
List<LibrarySourceOption> librarySourceOptions(
  BuildContext context, {
  required List<LocalLibrarySource> folders,
  required bool includeLocal,
}) {
  final l10n = context.l10n;
  final listed = [
    if (includeLocal)
      for (final folder in folders)
        if (folder.enabled) folder,
  ];
  return [
    LibrarySourceOption(null, l10n.librarySourceAll),
    LibrarySourceOption(
      LibrarySource.onDevice,
      offlineDeviceFilterLabel(context),
    ),
    LibrarySourceOption(LibrarySource.downloaded, l10n.libraryFilterDownloaded),
    LibrarySourceOption(LibrarySource.local, l10n.libraryFilterLocal),
    if (listed.length > 1)
      for (final folder in listed)
        LibrarySourceOption(
          LibrarySource.folder(folder.id),
          folder.displayName,
          folder: true,
          available: folder.available,
        ),
  ];
}

/// [librarySourceOptions] for the Library as it is set up now, kept up to
/// date. The folder list is read only while scanning is on, so it stays
/// unloaded otherwise.
List<LibrarySourceOption> watchLibrarySourceOptions(
  BuildContext context,
  WidgetRef ref,
) {
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  return librarySourceOptions(
    context,
    folders: includeLocal
        ? ref.watch(localLibraryProvider.select((s) => s.sources))
        : const [],
    includeLocal: includeLocal,
  );
}

/// [watchLibrarySourceOptions] read once, for a sheet or a menu.
List<LibrarySourceOption> readLibrarySourceOptions(
  BuildContext context,
  WidgetRef ref,
) {
  final includeLocal = ref.read(settingsProvider).localLibraryEnabled;
  return librarySourceOptions(
    context,
    folders: includeLocal ? ref.read(localLibraryProvider).sources : const [],
    includeLocal: includeLocal,
  );
}

/// What [source] is called, or null when it is not among [options].
String? librarySourceLabel(List<LibrarySourceOption> options, String? source) {
  for (final option in options) {
    if (option.value == source) return option.label;
  }
  return null;
}

/// A folder's name as a chip or a pop-up row shows it, saying so when the
/// folder cannot be reached.
String librarySourceOptionText(
  AppLocalizations l10n,
  LibrarySourceOption option,
) => option.available
    ? option.label
    : l10n.librarySourceUnavailable(option.label);
