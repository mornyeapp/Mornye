import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/utils/string_utils.dart';

void main() {
  test('composeUnicode joins a letter with its loose accent', () {
    expect(composeUnicode('Mañana'), 'Mañana');
    expect(composeUnicode('Café'), 'Café');
  });

  test('composeUnicode leaves composed and plain text untouched', () {
    expect(composeUnicode('Mañana'), 'Mañana');
    expect(composeUnicode('Plain text 123'), 'Plain text 123');
    expect(composeUnicode(''), '');
  });

  test('library items compose decomposed track and album names', () {
    final item = LocalLibraryItem.fromJson({
      'id': 'local-1',
      'trackName': 'Mañana',
      'artistName': 'Artist',
      'albumName': 'Canción',
      'filePath': '/music/track.flac',
      'scannedAt': '2026-01-01T00:00:00.000Z',
    });

    expect(item.trackName, 'Mañana');
    expect(item.albumName, 'Canción');
  });

  test('download history items compose decomposed track and album names', () {
    final item = DownloadHistoryItem.fromJson({
      'id': 'history-1',
      'trackName': 'Mañana',
      'artistName': 'Artist',
      'albumName': 'Canción',
      'filePath': '/music/track.flac',
      'service': 'test',
      'downloadedAt': '2026-01-01T00:00:00.000Z',
    });

    expect(item.trackName, 'Mañana');
    expect(item.albumName, 'Canción');
  });
}
