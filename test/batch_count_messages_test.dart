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
}
