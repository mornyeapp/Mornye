import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/saf_display_path.dart';
import 'package:mornye/utils/string_utils.dart';

void main() {
  group('SAF document locations', () {
    test('schedules scans only for folders containing a downloaded document', () {
      const folder = 'content://files/tree/primary%3AMusic';
      final download = Uri.parse(
        'content://files/tree/primary%3AMusic%2FDisc/document/primary%3AMusic%2FDisc%2Fsong.flac',
      );
      expect(safTreeContainsDocument(folder, download), isTrue);
      expect(
        safTreeContainsDocument('content://files/tree/primary%3AMus', download),
        isFalse,
      );
      expect(
        safTreeContainsDocument(
          'content://other/tree/primary%3AMusic',
          download,
        ),
        isFalse,
      );
      expect(
        safTreeContainsDocument(
          'content://files/tree/42',
          Uri.parse('content://files/tree/42/document/917'),
        ),
        isTrue,
      );
      expect(safTreeContainsDocument(folder, Uri.parse(folder)), isFalse);
    });
    test('keeps Unicode and reserved filename characters decoded once', () {
      final uri = Uri(
        scheme: 'content',
        host: 'com.android.externalstorage.documents',
        pathSegments: const [
          'tree',
          'primary:Music',
          'document',
          'primary:Music/Like a Prayer (From “Deadpool & Wolverine”).alac',
        ],
      ).toString();

      final location = resolveSafDocumentLocation(uri);

      expect(location, isNotNull);
      expect(
        location!.treeUri,
        'content://com.android.externalstorage.documents/tree/primary%3AMusic',
      );
      expect(location.relativeDir, isEmpty);
      expect(
        location.fileName,
        'Like a Prayer (From “Deadpool & Wolverine”).alac',
      );
    });

    test('preserves Unicode folders, emoji, and a literal percent sign', () {
      final uri = Uri(
        scheme: 'content',
        host: 'com.android.externalstorage.documents',
        pathSegments: const [
          'tree',
          'primary:Music/Beyoncé',
          'document',
          'primary:Music/Beyoncé/日本語/100% & 🎵.flac',
        ],
      ).toString();

      final location = resolveSafDocumentLocation(uri);

      expect(location, isNotNull);
      expect(
        location!.treeUri,
        'content://com.android.externalstorage.documents/tree/'
        'primary%3AMusic%2FBeyonc%C3%A9',
      );
      expect(location.relativeDir, '日本語');
      expect(location.fileName, '100% & 🎵.flac');
    });

    test('rejects a document URI without writable tree context', () {
      expect(
        resolveSafDocumentLocation(
          'content://com.android.providers.media.documents/'
          'document/audio%3A12345',
        ),
        isNull,
      );
    });
  });

  group('SAF display paths', () {
    test('normalizes an external-storage document URI', () {
      const uri =
          'content://com.android.externalstorage.documents/'
          'document/primary%3AMusic%2FMornye%2FSong.flac';

      expect(
        formatSafUriForDisplay(uri),
        '/storage/emulated/0/Music/Mornye/Song.flac',
      );
    });

    test('rebuilds a friendly path for an opaque SAF document ID', () {
      expect(
        buildSafFileDisplayPath(
          pathOrUri:
              'content://com.android.providers.media.documents/'
              'document/audio%3A1000192991',
          treeUri:
              'content://com.android.externalstorage.documents/'
              'tree/primary%3AMusic%2FMornye',
          treeDisplayPath: '/storage/emulated/0/Music/Mornye',
          relativeDir: 'Falling In Reverse/Popular Monster',
          fileName: '01 - Popular Monster.flac',
        ),
        '/storage/emulated/0/Music/Mornye/'
        'Falling In Reverse/Popular Monster/01 - Popular Monster.flac',
      );
    });

    test('does not present a MediaStore ID as an SD-card path', () {
      const uri =
          'content://com.android.providers.media.documents/'
          'document/audio%3A12345';
      expect(formatSafUriForDisplay(uri), uri);
    });

    test('keeps ordinary filesystem paths unchanged', () {
      const path = '/storage/emulated/0/Music/Song.flac';
      expect(formatSafUriForDisplay(path), path);
      expect(buildSafFileDisplayPath(pathOrUri: path), path);
    });

    test('names a phone folder by its folders alone', () {
      for (final (path, words) in const [
        ('/storage/emulated/0/Music/Albums', 'Music › Albums'),
        ('/storage/emulated/0', ''),
        ('/storage/1A2B-3C4D/Music', 'SD Card › Music'),
        ('SD Card/Music', 'SD Card › Music'),
        ('/storage/emulated/01x', '/storage/emulated/01x'),
        ('/home/listener/Music', '/home/listener/Music'),
        (r'C:\Music\Albums', r'C:\Music\Albums'),
      ]) {
        expect(readableFolderPath(path), words, reason: path);
      }
    });
  });

  test('an audio label puts a space before its unit', () {
    expect(spacedAudioUnits('MP3 320kbps'), 'MP3 320 kbps');
    expect(spacedAudioUnits('24-bit/44.1kHz'), '24-bit/44.1 kHz');
    expect(spacedAudioUnits('FLAC 900 kbps'), 'FLAC 900 kbps');
    expect(spacedAudioUnits('Hi-Res'), 'Hi-Res');
  });
}
