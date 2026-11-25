import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/widgets/song_share_sheet.dart';

Track _track(int number, {String artist = 'Ana'}) => Track(
  id: 'track-$number',
  name: 'Song $number',
  artistName: artist,
  albumName: 'Album',
  duration: 200,
);

String _more(int count) => 'and $count more';

void main() {
  test('a playlist is shared as its name and its numbered songs', () {
    expect(
      playlistShareText(' Road Trip ', [
        _track(1),
        _track(2, artist: ''),
      ], more: _more),
      'Road Trip\n\n1. Song 1 - Ana\n2. Song 2',
    );
  });

  test('songs past the limit are counted on one last line', () {
    final text = playlistShareText('Long', [
      for (var i = 1; i <= playlistShareSongLimit + 3; i++) _track(i),
    ], more: _more);
    final lines = text.split('\n');
    expect(lines.length, playlistShareSongLimit + 3);
    expect(
      lines[lines.length - 2],
      '$playlistShareSongLimit. Song $playlistShareSongLimit - Ana',
    );
    expect(lines.last, 'and 3 more');
  });
}
