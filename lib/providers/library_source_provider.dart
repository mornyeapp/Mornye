import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';

/// The part of the Library its lists show, a [LibrarySource] value. Songs,
/// Albums, Artists and the Library's search read this one choice, so it
/// stays as a person moves between them. It lasts until the app closes.
final librarySourceProvider = NotifierProvider<LibrarySourceNotifier, String?>(
  LibrarySourceNotifier.new,
);

class LibrarySourceNotifier extends Notifier<String?> {
  String? _chosen;

  @override
  String? build() {
    final folder = LibrarySource.folderId(_chosen);
    // Only a chosen folder reads the folder list, which stays unloaded
    // while scanning is off.
    if (folder == null) return _chosen;
    final scanning = ref.watch(
      settingsProvider.select((settings) => settings.localLibraryEnabled),
    );
    final listed =
        scanning &&
        ref.watch(
          localLibraryProvider.select(
            (library) => library.sources.any(
              (source) => source.id == folder && source.enabled,
            ),
          ),
        );
    // A folder that was removed or turned off has nothing to show.
    return listed ? _chosen : null;
  }

  void choose(String? source) {
    if (source == _chosen) return;
    _chosen = source;
    ref.invalidateSelf();
  }
}
