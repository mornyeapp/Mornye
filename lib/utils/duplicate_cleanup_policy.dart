import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/duplicate_audio_verification.dart';
import 'package:mornye/utils/path_match_keys.dart';

/// Never substitute a different survivor after the user reviews the paths.
/// A playable copy in another ISRC group cannot authorize this deletion.
Future<({int deleted, int skipped})> deleteReviewedDuplicateCopies({
  required DuplicateCleanupPlan plan,
  required Future<bool> Function(String path, Future<bool> Function() verify)
  deleteFile,
  required Future<void> Function(String path) removePhysicalFile,
  required Future<void> Function(IsrcDuplicateEntry entry) removeIndexEntry,
  DuplicatePairCheck verifyPair = verifyDuplicatePair,
  bool Function()? cancelled,
  void Function(int current, int total)? onProgress,
}) async {
  var deleted = 0;
  var skipped = 0;
  var current = 0;
  final retainedKeys = {
    for (final entry in plan.retainedEntries)
      ...buildPhysicalPathMatchKeys(entry.filePath),
  };
  for (final group in plan.groups) {
    if (cancelled?.call() == true) break;
    onProgress?.call(++current, plan.groupCount);
    for (final entry in group.entriesToDelete) {
      if (cancelled?.call() == true) break;
      final path = DownloadedEmbeddedCoverResolver.cleanFilePath(
        entry.filePath,
      );
      if (buildPhysicalPathMatchKeys(path).any(retainedKeys.contains)) {
        await removeIndexEntry(entry);
      } else {
        var verified = false;
        final removed = await deleteFile(path, () async {
          for (final survivor in group.retainedEntries) {
            if (cancelled?.call() == true) return false;
            if (await verifyPair(group.isrc, survivor, entry)) {
              verified = cancelled?.call() != true;
              return verified;
            }
          }
          skipped++;
          return false;
        });
        if (!verified || !removed) continue;
        await removePhysicalFile(entry.filePath);
      }
      deleted++;
    }
  }
  return (deleted: deleted, skipped: skipped);
}

class DuplicateCleanupGroup {
  final String isrc;
  final List<IsrcDuplicateEntry> retainedEntries;
  final List<IsrcDuplicateEntry> entriesToDelete;

  const DuplicateCleanupGroup._({
    required this.isrc,
    required this.retainedEntries,
    required this.entriesToDelete,
  });
}

class DuplicateCleanupPlan {
  final List<DuplicateCleanupGroup> groups;

  DuplicateCleanupPlan._(Iterable<DuplicateCleanupGroup> groups)
    : groups = List.unmodifiable(groups);

  int get groupCount => groups.length;
  Iterable<IsrcDuplicateEntry> get retainedEntries =>
      groups.expand((group) => group.retainedEntries);
  Iterable<IsrcDuplicateEntry> get entriesToDelete =>
      groups.expand((group) => group.entriesToDelete);
}

/// The query orders candidates by quality. This is a proposal only.
DuplicateCleanupPlan buildKeepBestAllDuplicatePlan(
  List<IsrcDuplicateGroup> groups,
) => DuplicateCleanupPlan._([
  for (final group in groups)
    if (group.entries.length > 1)
      DuplicateCleanupGroup._(
        isrc: group.isrc,
        retainedEntries: [group.entries.first],
        entriesToDelete: group.entries.sublist(1),
      ),
]);

DuplicateCleanupPlan buildDeleteCopyPlan(
  IsrcDuplicateGroup group,
  IsrcDuplicateEntry entry,
) => DuplicateCleanupPlan._([
  if (group.entries.length > 1 && group.entries.contains(entry))
    DuplicateCleanupGroup._(
      isrc: group.isrc,
      retainedEntries: group.entries.where((item) => item != entry).toList(),
      entriesToDelete: [entry],
    ),
]);
