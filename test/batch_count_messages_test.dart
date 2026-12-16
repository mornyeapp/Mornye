import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';

void main() {
  test('batch messages for one song say "track"', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(
      l10n.queueFlacQueuedWithSkipped(1, 2),
      'Added 1 track to queue, skipped 2',
    );
    expect(
      l10n.queueFlacQueuedWithSkipped(3, 1),
      'Added 3 tracks to queue, skipped 1',
    );
    expect(
      l10n.replayGainBatchConfirmMessage(1),
      'Analyze loudness and write ReplayGain tags to 1 track?',
    );
    expect(l10n.replayGainRemoveConfirmMessage(4), contains('from 4 tracks?'));
  });

  test('counts of one use the singular word', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(l10n.cacheSizeWithFiles('2.0 KB', 1), '2.0 KB in 1 file');
    expect(l10n.cacheSizeWithFiles('2.0 KB', 3), '2.0 KB in 3 files');
    expect(l10n.cacheEntries(1), '1 entry');
    expect(l10n.cacheEntries(0), '0 entries');
    expect(l10n.discographyDownloadAllSubtitle(1, 1), '1 track from 1 release');
    expect(l10n.discographyAlbumsOnlySubtitle(12, 1), '12 tracks from 1 album');
    expect(
      l10n.discographySinglesOnlySubtitle(4, 4),
      '4 tracks from 4 singles',
    );
    expect(l10n.cueSplitTrackCount(1), '1 track');
    expect(l10n.cueSplitSuccess(1), 'Split into 1 track successfully');
    expect(l10n.snackbarAddedTracksToLoved(1), 'Added 1 track to Loved');
    expect(
      l10n.snackbarRemovedTracksFromLoved(2),
      'Removed 2 tracks from Loved',
    );
    expect(l10n.notifLibraryScanCompleteBody(1), '1 track indexed');
  });
}
