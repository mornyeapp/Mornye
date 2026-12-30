import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/opened_audio_cache.dart';

void main() {
  test('old copies of opened songs go unless something names them', () async {
    final cache = await Directory.systemTemp.createTemp('opened-audio-');
    addTearDown(() => cache.delete(recursive: true));
    for (final name in ['old', 'queued', 'new']) {
      await File(
        '${cache.path}/open_audio/$name/Song.flac',
      ).create(recursive: true);
    }
    for (final name in ['old', 'queued']) {
      await Process.run('touch', [
        '-t',
        '202601010000',
        '${cache.path}/open_audio/$name',
      ]);
    }
    final deleted = await deleteOldOpenedAudio(
      cache: cache,
      inUse: (folder) async => folder == 'queued',
    );
    expect(deleted, 1);
    final left = Directory('${cache.path}/open_audio').listSync();
    expect(
      {for (final entry in left) entry.uri.pathSegments.reversed.elementAt(1)},
      {'queued', 'new'},
    );
  });

  test('no folder of opened songs is no error', () async {
    final cache = await Directory.systemTemp.createTemp('opened-audio-');
    addTearDown(() => cache.delete(recursive: true));
    expect(await deleteOldOpenedAudio(cache: cache), 0);
  });
}
