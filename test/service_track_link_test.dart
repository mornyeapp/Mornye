import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/extension.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/utils/service_track_link.dart';

// Service names here are the app's fixed link formats, not extension ids.
Track _track(String id, {String? source, String? deezerId}) => Track(
  id: id,
  name: 'Example track',
  artistName: 'Example artist',
  albumName: 'Example album',
  duration: 180,
  source: source,
  deezerId: deezerId,
);

void main() {
  test('a prefixed id links to its own service', () {
    expect(
      serviceTrackLinkFor(_track('deezer:3135556'))?.webUrl,
      'https://www.deezer.com/track/3135556',
    );
    expect(
      serviceTrackLinkFor(_track('tidal:77640617'))?.webUrl,
      'https://listen.tidal.com/track/77640617',
    );
    expect(
      serviceTrackLinkFor(_track('qobuz:12345678'))?.webUrl,
      'https://play.qobuz.com/track/12345678',
    );
    final spotify = serviceTrackLinkFor(
      _track('spotify:track:4uLU6hMCjMI75M1A2tKUQC'),
    );
    expect(spotify?.serviceName, 'Spotify');
    expect(
      spotify?.webUrl,
      'https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC',
    );
  });

  test('a bare id needs a source that names the service', () {
    expect(
      serviceTrackLinkFor(_track('3135556', source: 'deezer'))?.webUrl,
      'https://www.deezer.com/track/3135556',
    );
    expect(serviceTrackLinkFor(_track('3135556')), isNull);
    expect(
      serviceTrackLinkFor(_track('3135556', source: 'example-extension')),
      isNull,
    );
  });

  test('search and album tracks keep their supplied page across storage', () {
    const url = 'https://music.example.org/tracks/song-1?region=gb';
    final song = Track.fromBackendMap({
      'id': 'song-1',
      'external_urls': url,
      'preview_url': 'https://media.example.org/preview',
    }, source: 'example-extension');
    final albumSong = song.copyWith(albumId: 'album-1');
    for (final track in [song, albumSong, Track.fromJson(albumSong.toJson())]) {
      expect(serviceTrackLinkFor(track)?.webUrl, url);
    }
    expect(serviceTrackLinkFor(song.copyWith(id: 'song-2')), isNull);
    expect(serviceTrackLinkFor(song.copyWith(itemType: 'album')), isNull);
    expect(
      serviceTrackLinkFor(song.copyWith(source: 'another-source')),
      isNull,
    );
  });

  test('track pages take precedence over album and preview links', () {
    const page = 'https://music.example.org/gb/song/example/101';
    final song = Track.fromBackendMap({
      'id': '101',
      'external_urls': '',
      'external_links': {
        'catalog_album': 'https://music.example.org/gb/album/example/100',
        'track_preview': 'https://media.example.org/preview',
        'catalog_track': page,
      },
    }, source: 'example-extension');
    expect(serviceTrackLinkFor(song)?.webUrl, page);
    expect(serviceTrackLinkFor(song)?.appUri.toString(), page);
  });

  test('saved songs use only the matching enabled catalog template', () {
    const template = 'https://music.example.org/us/song/{id}';
    String? page(String id, String url, {bool enabled = true}) {
      final extension = Extension.fromJson({
        'id': 'example-extension',
        'enabled': enabled,
        'capabilities': {
          'shareUrlTemplates': {'track': url},
        },
      });
      return serviceTrackLinkFor(
        _track(id, source: 'example-extension'),
        extensions: [extension],
      )?.webUrl;
    }

    expect(
      page('example-extension:101', template),
      'https://music.example.org/us/song/101',
    );
    expect(
      page('101?extra', template),
      'https://music.example.org/us/song/101%3Fextra',
    );
    expect(page('101', template, enabled: false), isNull);
    expect(page('other:101', template), isNull);
    expect(page('/music/song.flac', template), isNull);
    expect(page('101', 'https://{id}.example.org/track'), isNull);
    expect(page('101', 'https://example.org/album'), isNull);
    expect(page('101', 'file:///{id}'), isNull);
  });

  test('only public track page fields are eligible for copying', () {
    for (final value in [
      null,
      'file:///music/song',
      'javascript:invalid',
      'https:///tracks/song',
      'https://user:pass@example.org/tracks/song',
      'https://example.org/tracks/one\nsecond line',
      {'url': 'https://example.org/tracks/song'},
    ]) {
      final song = Track.fromBackendMap({
        'id': 'song',
        'external_urls': value,
        'preview_url': 'https://media.example.org/preview',
      }, source: 'example-extension');
      expect(serviceTrackLinkFor(song), isNull);
    }
  });

  test('a known Deezer id is the fallback for unknown ids', () {
    final link = serviceTrackLinkFor(
      _track('example-track', source: 'example-extension', deezerId: '42'),
    );
    expect(link?.webUrl, 'https://www.deezer.com/track/42');
    expect(link?.serviceName, 'Deezer');
  });

  test('local and malformed ids have no link', () {
    expect(serviceTrackLinkFor(_track('/music/song.flac')), isNull);
    expect(serviceTrackLinkFor(_track('content://media/12')), isNull);
    expect(serviceTrackLinkFor(_track('')), isNull);
    expect(
      serviceTrackLinkFor(_track('example-track', deezerId: 'abc')),
      isNull,
    );
  });

  test('service URLs keep the id the metadata screen showed', () {
    expect(
      displayServiceTrackId(
        'https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC',
      ),
      '4uLU6hMCjMI75M1A2tKUQC',
    );
    expect(
      serviceForTrackId(
        'https://listen.tidal.com/track/1',
        fallbackService: '',
      ),
      'tidal',
    );
    expect(serviceForTrackId('abc', fallbackService: 'local'), 'local');
  });
}
