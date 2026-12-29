import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkPairedSongs');

/// What came to the Library from a paired device so far.
@immutable
class LinkPairedSongs {
  const LinkPairedSongs({
    this.count = 0,
    this.reading = true,
    this.covers = const [],
  });

  final int count;

  /// More may come.
  final bool reading;

  /// Covers of different albums, as cover sources.
  final List<String> covers;
}

/// The songs of the paired device behind a connection id, while the Library
/// reads them.
final linkPairedSongsProvider = StreamProvider.autoDispose
    .family<LinkPairedSongs, String>((ref, connectionId) {
      const wanted = 6;
      final songs = StreamController<LinkPairedSongs>();
      ref.onDispose(songs.close);
      final path = NetworkStorageService.source(connectionId, '');
      var last = const LinkPairedSongs();
      var running = false;
      var again = false;
      var started = false;

      Future<void> read() async {
        if (running) {
          again = true;
          return;
        }
        running = true;
        try {
          final database = LibraryDatabase.instance;
          final source = await database.getSourceByPath(path);
          if (!ref.mounted || source == null) return;
          final stored = await database.getSourceCount(source.id);
          if (!ref.mounted) return;
          final scan = ref.read(localLibraryProvider);
          final scanning =
              scan.isScanning && scan.scanningSourceId == source.id;
          started |= scanning;
          final covers = last.covers.length < wanted && stored > last.count
              ? await database.getSourceCovers(source.id, wanted)
              : last.covers;
          if (!ref.mounted) return;
          last = LinkPairedSongs(
            count: math.max(stored, scanning ? scan.scannedFiles : 0),
            reading: scanning || !started && stored == 0,
            // The ones that are shown stay where they are.
            covers: [
              ...last.covers,
              for (final cover in covers)
                if (!last.covers.contains(cover)) cover,
            ].take(wanted).toList(),
          );
          songs.add(last);
        } on Object catch (error) {
          _log.w('Could not read the songs of the paired device: $error');
        } finally {
          running = false;
          if (again && ref.mounted) {
            again = false;
            unawaited(read());
          }
        }
      }

      ref.listen(
        localLibraryProvider.select(
          (state) => (
            state.loadedIndexVersion,
            state.isScanning,
            state.scanningSourceId,
            state.scannedFiles,
          ),
        ),
        (_, _) => read(),
        fireImmediately: true,
      );
      return songs.stream;
    });
