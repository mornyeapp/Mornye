import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/saf_display_path.dart';

final _log = AppLogger('MissingSongFiles');

typedef MissingSongFileCheck = Future<Set<String>> Function(List<String> paths);

/// Which of some songs' files are certainly gone. Network songs, and files on
/// a card, drive or folder that is not there right now, do not count.
final missingSongFileCheckProvider = Provider<MissingSongFileCheck>(
  (ref) => (paths) async {
    final states = await fileExistenceByPath([
      for (final path in paths)
        if (path.isNotEmpty && !path.startsWith('network://')) path,
    ]);
    final gone = {
      for (final entry in states.entries)
        if (entry.value == false) entry.key,
    };
    if (!gone.any(isContentUri)) return gone;
    // A document says "not found" for an ejected card too, so its folder has
    // to answer first.
    final roots = [
      for (final source in ref.read(localLibraryProvider).sources) source.path,
      ref.read(settingsProvider).downloadTreeUri,
    ].where(isContentUri).toSet();
    final readable = <String, bool>{};
    for (final path in gone.where(isContentUri).toList()) {
      final uri = Uri.tryParse(path);
      final root = uri == null
          ? null
          : roots
                .where((root) => safTreeContainsDocument(root, uri))
                .firstOrNull;
      final sure =
          root != null &&
          (readable[root] ??=
              await PlatformBridge.probeSafTreeReadAccess(root) == true);
      if (!sure) gone.remove(path);
    }
    return gone;
  },
);

/// The paths found gone among those a selection asked about. It lives as long
/// as the selection, so the next one asks the storage again.
final missingSongFilesProvider =
    NotifierProvider.autoDispose<MissingSongFiles, Set<String>>(
      MissingSongFiles.new,
    );

class MissingSongFiles extends Notifier<Set<String>> {
  static const _batch = 256;

  final _asked = <String>{};
  final _waiting = <String>[];
  bool _running = false;

  @override
  Set<String> build() => const {};

  /// Asks about the [paths] not asked about yet. Safe to call from a build.
  void look(Iterable<String> paths) {
    _waiting.addAll(paths.where(_asked.add));
    if (_running || _waiting.isEmpty) return;
    _running = true;
    Future.microtask(_run);
  }

  Future<void> _run() async {
    try {
      while (ref.mounted && _waiting.isNotEmpty) {
        final batch = _waiting.take(_batch).toList();
        _waiting.removeRange(0, batch.length);
        final gone = await ref.read(missingSongFileCheckProvider)(batch);
        if (ref.mounted && gone.isNotEmpty) state = {...state, ...gone};
      }
    } catch (error) {
      _log.w('Could not check the files of a selection: $error');
    } finally {
      _running = false;
    }
  }
}
