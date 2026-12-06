import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/desktop/playing_song_file_actions.dart';
import 'package:path/path.dart' as p;

MediaItem _item(String source, {String? kind}) => MediaItem(
  id: 'id:$source',
  title: 'Song',
  extras: {'source': source, 'kind': ?kind},
);

void main() {
  group('playingSongFile', () {
    late Directory folder;
    late String file;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('playing_song_file');
      file = p.join(folder.path, 'song.flac');
      File(file).writeAsBytesSync([0]);
      addTearDown(() => folder.deleteSync(recursive: true));
    });

    test('names the plain file a song plays from', () {
      expect(playingSongFile(_item(file)), file);
    });

    test('drops the marker a history entry puts before its path', () {
      expect(playingSongFile(_item('EXISTS:$file')), file);
    });

    test('has no file once it is gone', () {
      File(file).deleteSync();

      expect(playingSongFile(_item(file)), isNull);
    });

    test('has no file for a network, document or web source', () {
      expect(playingSongFile(_item('network://server/song.flac')), isNull);
      expect(playingSongFile(_item('content://tree/song.flac')), isNull);
      expect(playingSongFile(_item('https://example.com/song.mp3')), isNull);
    });

    test('has no file for a CUE track, which is part of a file', () {
      expect(playingSongFile(_item('$file#track02')), isNull);
    });

    test('has no file for a station, an episode or a book', () {
      for (final kind in const ['radio', 'episode', 'book']) {
        expect(playingSongFile(_item(file, kind: kind)), isNull, reason: kind);
      }
    });
  });

  group('deleteSongFile', () {
    test('leaves the song, deletes the file, then forgets it', () async {
      final steps = <String>[];

      final deleted = await deleteSongFile(
        '/music/song.flac',
        leave: () async => steps.add('leave'),
        delete: (path) async {
          steps.add('delete $path');
          return true;
        },
        forget: (path) async => steps.add('forget $path'),
      );

      expect(deleted, isTrue);
      expect(steps, [
        'leave',
        'delete /music/song.flac',
        'forget /music/song.flac',
      ]);
    });

    test('keeps the Library entries when the file stays', () async {
      final steps = <String>[];

      final deleted = await deleteSongFile(
        '/music/song.flac',
        leave: () async => steps.add('leave'),
        delete: (path) async {
          steps.add('delete $path');
          return false;
        },
        forget: (path) async => steps.add('forget $path'),
      );

      expect(deleted, isFalse);
      expect(steps, ['leave', 'delete /music/song.flac']);
    });
  });
}
