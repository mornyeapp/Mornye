import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';

PlayableMedia _song(
  int? track, {
  int? disc,
  String album = 'Album',
  String artist = 'Artist',
  String? albumArtist,
  MediaKind kind = MediaKind.song,
}) => PlayableMedia(
  id: '$album-$disc-$track',
  source: '/$album-$disc-$track.flac',
  title: 'Song $track',
  artist: artist,
  album: album,
  albumArtist: albumArtist,
  trackNumber: track,
  discNumber: disc,
  kind: kind,
);

void main() {
  test('the next track of the same disc continues the album', () {
    expect(continuesAlbum(_song(3), _song(4)), isTrue);
    expect(continuesAlbum(_song(3, disc: 2), _song(4, disc: 2)), isTrue);
    // An untagged disc counts as the first.
    expect(continuesAlbum(_song(3), _song(4, disc: 1)), isTrue);
  });

  test('a skipped, repeated or earlier track does not', () {
    expect(continuesAlbum(_song(3), _song(5)), isFalse);
    expect(continuesAlbum(_song(3), _song(3)), isFalse);
    expect(continuesAlbum(_song(4), _song(3)), isFalse);
  });

  test('the first track of the next disc continues the album', () {
    expect(continuesAlbum(_song(12, disc: 1), _song(1, disc: 2)), isTrue);
    expect(continuesAlbum(_song(12), _song(1, disc: 2)), isTrue);
    expect(continuesAlbum(_song(12, disc: 1), _song(2, disc: 2)), isFalse);
    expect(continuesAlbum(_song(12, disc: 1), _song(1, disc: 3)), isFalse);
    expect(continuesAlbum(_song(1, disc: 2), _song(2, disc: 1)), isFalse);
  });

  test('a missing track number or album name never continues one', () {
    expect(continuesAlbum(_song(null), _song(1)), isFalse);
    expect(continuesAlbum(_song(1), _song(null)), isFalse);
    expect(continuesAlbum(_song(0), _song(1)), isFalse);
    expect(continuesAlbum(_song(1, album: ''), _song(2, album: '')), isFalse);
  });

  test('albums match as the Library groups them', () {
    expect(continuesAlbum(_song(1), _song(2, album: 'Other')), isFalse);
    // Case and surrounding spaces do not matter.
    expect(continuesAlbum(_song(1), _song(2, album: ' album ')), isTrue);
    expect(continuesAlbum(_song(1), _song(2, artist: 'Someone')), isFalse);
    // A compilation is one album by its album artist.
    expect(
      continuesAlbum(
        _song(1, artist: 'A', albumArtist: 'Various'),
        _song(2, artist: 'B', albumArtist: 'Various'),
      ),
      isTrue,
    );
    expect(
      continuesAlbum(
        _song(1, albumArtist: 'Various'),
        _song(2, albumArtist: 'Other'),
      ),
      isFalse,
    );
  });

  test('only songs continue an album', () {
    expect(continuesAlbum(_song(1), _song(2, kind: MediaKind.book)), isFalse);
  });

  test('album order survives the saved queue and comes from the Library', () {
    final saved = PlayableMedia.fromJson(
      _song(4, disc: 2, albumArtist: 'Various').toJson(),
    )!;
    expect(saved.albumArtist, 'Various');
    expect(saved.trackNumber, 4);
    expect(saved.discNumber, 2);
    expect(_song(null).toJson().containsKey('trackNumber'), isFalse);

    final local = playableFromLocal(
      LocalLibraryItem(
        id: 'local',
        trackName: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        albumArtist: 'Band',
        filePath: '/song.flac',
        scannedAt: DateTime(2026),
        trackNumber: 7,
        discNumber: 1,
      ),
    );
    expect(local.albumArtist, 'Band');
    expect(local.trackNumber, 7);
    expect(local.discNumber, 1);
  });
}
