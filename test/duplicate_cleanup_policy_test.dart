import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/utils/duplicate_cleanup_policy.dart';

IsrcDuplicateEntry _entry(String id, {String? path}) {
  return IsrcDuplicateEntry(
    id: id,
    source: 'local',
    trackName: 'Track $id',
    artistName: 'Artist',
    filePath: path ?? '/music/$id.flac',
  );
}

void main() {
  test(
    'cleanup retains a shared SAF file and deletes a separate format',
    () async {
      const song = '/storage/emulated/0/Music/Song';
      final retained = _entry(
        'retained',
        path:
            'content://com.android.externalstorage.documents/'
            'document/primary%3AMusic%2FSong.flac',
      );
      final alias = _entry('alias', path: '$song.flac');
      final opus = _entry('opus', path: '$song.opus');
      final deleted = <String>[];
      final removedFiles = <String>[];
      final removedRows = <String>[];
      final result = await deleteReviewedDuplicateCopies(
        plan: buildKeepBestAllDuplicatePlan([
          IsrcDuplicateGroup(isrc: 'SONG', entries: [retained, alias, opus]),
        ]),
        verifyPair: (_, _, _) async => true,
        deleteFile: (path, verify) async {
          deleted.add(path);
          return verify();
        },
        removePhysicalFile: (path) async => removedFiles.add(path),
        removeIndexEntry: (entry) async => removedRows.add(entry.id),
      );
      expect(result, (deleted: 2, skipped: 0));
      expect(deleted, [opus.filePath]);
      expect(removedFiles, [opus.filePath]);
      expect(removedRows, [alias.id]);
    },
  );

  test(
    'deleting the first copy clears both indexes and retains the chosen copy',
    () async {
      final best = _entry('best');
      final retained = _entry('retained');
      final files = {best.filePath, retained.filePath};
      final history = {best.filePath};
      final library = {...files};
      final result = await deleteReviewedDuplicateCopies(
        plan: buildDeleteCopyPlan(
          IsrcDuplicateGroup(isrc: 'SONG', entries: [best, retained]),
          best,
        ),
        verifyPair: (_, survivor, _) async => files.contains(survivor.filePath),
        deleteFile: (path, verify) async =>
            await verify() && files.remove(path),
        removePhysicalFile: (path) async {
          history.remove(path);
          library.remove(path);
        },
        removeIndexEntry: (_) async => fail('This is a separate physical file'),
      );
      expect(result, (deleted: 1, skipped: 0));
      expect(files, {retained.filePath});
      expect(history, isEmpty);
      expect(library, {retained.filePath});
    },
  );

  test(
    'retained aliases are not deleted and failed deletes keep their indexes',
    () async {
      final copy = _entry('same');
      final retained = IsrcDuplicateEntry(
        id: 'other-index',
        source: 'downloaded',
        trackName: 'Track',
        artistName: 'Artist',
        filePath: 'file://${copy.filePath}',
      );
      final removedRows = <String>[];
      final failed = _entry('failed');
      final deletionAttempts = <String>[];
      final result = await deleteReviewedDuplicateCopies(
        plan: buildKeepBestAllDuplicatePlan([
          IsrcDuplicateGroup(isrc: 'SONG', entries: [retained, copy, failed]),
        ]),
        verifyPair: (_, _, _) async => true,
        deleteFile: (path, verify) async {
          if (!await verify()) return false;
          deletionAttempts.add(path);
          return false;
        },
        removePhysicalFile: (_) async => fail('Neither file was deleted'),
        removeIndexEntry: (entry) async => removedRows.add(entry.id),
      );
      expect(result, (deleted: 1, skipped: 0));
      expect(removedRows, [copy.id]);
      expect(deletionAttempts, [failed.filePath]);
    },
  );

  test(
    'a valid survivor in another group cannot authorize a deletion',
    () async {
      final missing = _entry('moved');
      final good = _entry('only-playable');
      final kept = _entry('intact');
      final extra = _entry('extra');
      final files = {good.filePath, kept.filePath, extra.filePath};
      final removed = <String>[];
      final result = await deleteReviewedDuplicateCopies(
        plan: buildKeepBestAllDuplicatePlan([
          IsrcDuplicateGroup(isrc: 'A', entries: [missing, good]),
          IsrcDuplicateGroup(isrc: 'B', entries: [kept, extra]),
        ]),
        verifyPair: (_, survivor, _) async => files.contains(survivor.filePath),
        deleteFile: (path, verify) async =>
            await verify() && files.remove(path),
        removePhysicalFile: (path) async => removed.add(path),
        removeIndexEntry: (_) async => fail('unrelated paths'),
      );
      expect(result, (deleted: 1, skipped: 1));
      expect(files, {good.filePath, kept.filePath});
      expect(removed, [extra.filePath]);
    },
  );

  test(
    'rechecks the survivor for each copy and stops if the sheet closes',
    () async {
      for (final close in [false, true]) {
        final entries = [_entry('best'), _entry('first'), _entry('last')];
        final removed = <String>[];
        var checks = 0;
        final result = await deleteReviewedDuplicateCopies(
          plan: buildKeepBestAllDuplicatePlan([
            IsrcDuplicateGroup(isrc: 'A', entries: entries),
          ]),
          verifyPair: (_, _, _) async => ++checks == 1,
          cancelled: () => close && checks > 0,
          deleteFile: (path, verify) async => verify(),
          removePhysicalFile: (path) async => removed.add(path),
          removeIndexEntry: (_) async => fail('unrelated paths'),
        );
        expect(result.deleted, close ? 0 : 1);
        expect(removed, [if (!close) entries[1].filePath]);
        expect(checks, close ? 1 : 2);
      }
    },
  );

  test('keep-best-all retains one entry and deletes the rest per group', () {
    final firstBest = _entry('first-best');
    final firstLower = _entry('first-lower');
    final firstLowest = _entry('first-lowest');
    final secondBest = _entry('second-best');
    final secondLower = _entry('second-lower');

    final plan = buildKeepBestAllDuplicatePlan([
      IsrcDuplicateGroup(
        isrc: 'FIRST',
        entries: [firstBest, firstLower, firstLowest],
      ),
      IsrcDuplicateGroup(isrc: 'SECOND', entries: [secondBest, secondLower]),
    ]);

    expect(plan.groupCount, 2);
    expect(plan.retainedEntries, [firstBest, secondBest]);
    expect(plan.entriesToDelete, [firstLower, firstLowest, secondLower]);
  });

  test('keep-best-all ignores groups that no longer contain duplicates', () {
    final onlyCopy = _entry('only-copy');

    final plan = buildKeepBestAllDuplicatePlan([
      IsrcDuplicateGroup(isrc: 'ONLY', entries: [onlyCopy]),
      const IsrcDuplicateGroup(isrc: 'EMPTY', entries: []),
    ]);

    expect(plan.groupCount, 0);
    expect(plan.retainedEntries, isEmpty);
    expect(plan.entriesToDelete, isEmpty);
  });
}
