import 'package:ffmpeg_kit_flutter_new_audio/abstract_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'native session lookups preserve spaces, literal quotes and empty values',
    () {
      const arguments = ['-i', 'My Music/John\'s "Song".flac', '-metadata', ''];
      final session = <String, Object>{
        'sessionId': 1,
        'command': arguments.join(' '),
        'arguments': List<Object?>.of(arguments),
      };

      for (final lookup in [
        AbstractSession.createFFmpegSessionFromMap,
        AbstractSession.createFFprobeSessionFromMap,
        AbstractSession.createMediaInformationSessionFromMap,
      ]) {
        expect(lookup(session).getArguments(), arguments);
      }
    },
  );

  test('older native sessions can still be read from a quoted command', () {
    final session = AbstractSession.createFFmpegSessionFromMap({
      'sessionId': 2,
      'command': '-i "My Music/song.flac"',
    });
    expect(session.getArguments(), ['-i', 'My Music/song.flac']);
  });
}
