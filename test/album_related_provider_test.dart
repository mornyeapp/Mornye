import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/providers/album_related_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart' show ArtistAlbum;

import 'support/fixed_settings.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

Map<String, dynamic> _album(String id, String name, String date) => {
  'id': id,
  'name': name,
  'release_date': date,
  'album_type': 'album',
  'cover_url': 'https://example.com/$id.jpg',
};

ArtistAlbum _artistAlbum(String id, {String? name, String date = '2020'}) =>
    ArtistAlbum(
      id: id,
      name: name ?? 'Album $id',
      releaseDate: date,
      totalTracks: 10,
      albumType: 'album',
      artists: 'Example Artist',
    );

LibraryBrowseEntry _entry(
  String name, {
  String artist = 'Example Artist',
  String source = 'downloaded',
}) => LibraryBrowseEntry(
  source: source,
  key: '$source:$artist:$name',
  name: name,
  artist: artist,
  samplePath: '/music/$name.flac',
  trackCount: 8,
);

UserPlaylistCollection _playlist(
  String id,
  Set<String> keys, {
  DateTime? updatedAt,
}) => UserPlaylistCollection(
  id: id,
  name: 'Playlist $id',
  createdAt: DateTime(2026),
  updatedAt: updatedAt ?? DateTime(2026),
  tracks: const [],
  tracksLoaded: false,
  trackKeys: keys,
);

void main() {
  group('catalog artist albums', () {
    test('parses the artist answer as the artist page does', () {
      final albums = parseProviderArtistAlbums({
        'albums': [
          {
            'id': 'a1',
            'title': 'Titled',
            'images': 'https://example.com/a1.jpg',
            'type': 'single',
            'total_tracks': '3',
          },
          {'id': '', 'name': 'No id'},
          'not a map',
        ],
      }, providerId: 'example-provider');
      expect(albums, hasLength(1));
      expect(albums.single.name, 'Titled');
      expect(albums.single.albumType, 'single');
      expect(albums.single.totalTracks, 3);
      expect(albums.single.coverUrl, 'https://example.com/a1.jpg');
      expect(albums.single.providerId, 'example-provider');
    });

    test('leaves out the album shown, newest first, at most twelve', () {
      final albums = otherArtistAlbums(
        [
          _artistAlbum('current', name: 'Shown'),
          _artistAlbum('other-edition', name: 'shown '),
          for (var i = 0; i < 20; i++)
            _artistAlbum('a$i', date: '${2000 + i}-01-01'),
        ],
        albumId: 'example-provider:current',
        albumName: 'Shown',
      );
      expect(albums, hasLength(albumRelatedShelfLimit));
      expect(albums.map((album) => album.id), isNot(contains('current')));
      expect(albums.map((album) => album.id), isNot(contains('other-edition')));
      expect(albums.first.id, 'a19');
      expect(albums.last.id, 'a8');
    });

    test(
      'reads the artist once and keeps a failure without retrying',
      () async {
        var calls = 0;
        final container = ProviderContainer(
          overrides: [
            providerArtistLoaderProvider.overrideWithValue((
              providerId,
              artistId,
            ) async {
              calls++;
              expect(providerId, 'example-provider');
              expect(artistId, 'artist-1');
              throw StateError('offline');
            }),
          ],
        );
        addTearDown(container.dispose);
        const request = CatalogArtistAlbumsRequest(
          providerId: 'example-provider',
          artistId: 'artist-1',
          albumId: 'album-1',
          albumName: 'Shown',
        );
        final subscription = container.listen(
          catalogArtistAlbumsProvider(request),
          (_, _) {},
        );
        addTearDown(subscription.close);
        await expectLater(
          container.read(catalogArtistAlbumsProvider(request).future),
          throwsStateError,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(calls, 1);
      },
    );

    test('loads the other albums', () async {
      final container = ProviderContainer(
        overrides: [
          providerArtistLoaderProvider.overrideWithValue(
            (_, _) async => {
              'albums': [
                _album('album-1', 'Shown', '2024'),
                _album('album-2', 'Earlier', '2019'),
                _album('album-3', 'Latest', '2025'),
              ],
            },
          ),
        ],
      );
      addTearDown(container.dispose);
      final albums = await container.read(
        catalogArtistAlbumsProvider(
          const CatalogArtistAlbumsRequest(
            providerId: 'example-provider',
            artistId: 'artist-1',
            albumId: 'album-1',
            albumName: 'Shown',
          ),
        ).future,
      );
      expect(albums.map((album) => album.name), ['Latest', 'Earlier']);
    });
  });

  group('Library albums', () {
    test('More by leaves out the album and keeps one copy of each', () {
      final albums = otherLibraryAlbums(
        [
          _entry('Shown'),
          _entry('Shown', source: 'local'),
          _entry('Second'),
          _entry('Second', source: 'local'),
          _entry('Third'),
        ],
        albumName: 'Shown',
        artist: 'Example Artist',
      );
      expect(albums.map((album) => album.name), ['Second', 'Third']);
    });

    test('the genre shelf leaves out the artist and caps the count', () {
      final albums = otherLibraryAlbums(
        [
          _entry('Own'),
          for (var i = 0; i < 20; i++) _entry('Album $i', artist: 'Other $i'),
        ],
        albumName: 'Shown',
        artist: 'example artist',
        skipArtist: true,
      );
      expect(albums, hasLength(albumRelatedShelfLimit));
      expect(albums.map((album) => album.name), isNot(contains('Own')));
    });

    test('reads the release year of an album row', () {
      LibraryBrowseEntry row(Object? release) => LibraryBrowseEntry.fromRow({
        'queue_source': 'downloaded',
        'album_key': 'key',
        'album_name': 'Album',
        'artist_name': 'Example Artist',
        'sort_release': release,
      }, isArtist: false);
      expect(row(2021).year, 2021);
      expect(row('2019-04-01').year, 2019);
      expect(row(0).year, isNull);
      expect(row('').year, isNull);
      expect(row(null).year, isNull);
    });

    test('most common genre', () {
      expect(mostCommonGenre(['Rock', null, ' ', 'Jazz', 'Rock']), 'Rock');
      expect(mostCommonGenre([null, '']), isNull);
    });

    test('genre albums ask for every tag listing the genre', () async {
      List<String>? asked;
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryGenreTagsProvider.overrideWith(
            (ref) async => {
              'rock': ['rock', 'rock; pop'],
              'pop': ['pop', 'rock; pop'],
            },
          ),
          libraryGenreAlbumsLoaderProvider.overrideWithValue((
            tags, {
            required includeLocal,
          }) async {
            asked = tags;
            return [_entry('Own'), _entry('Neighbour', artist: 'Other Artist')];
          }),
        ],
      );
      addTearDown(container.dispose);
      final albums = await container.read(
        libraryGenreAlbumsProvider(
          const LibraryGenreAlbumsRequest(
            genre: 'Rock',
            albumName: 'Shown',
            artist: 'Example Artist',
          ),
        ).future,
      );
      expect(asked, unorderedEquals(['rock', 'rock; pop']));
      expect(albums.map((album) => album.name), ['Neighbour']);
    });

    test('a genre no song lists gives no albums and no read', () async {
      var reads = 0;
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryGenreTagsProvider.overrideWith((ref) async => {}),
          libraryGenreAlbumsLoaderProvider.overrideWithValue((
            tags, {
            required includeLocal,
          }) async {
            reads++;
            return [_entry('Neighbour', artist: 'Other Artist')];
          }),
        ],
      );
      addTearDown(container.dispose);
      final albums = await container.read(
        libraryGenreAlbumsProvider(
          const LibraryGenreAlbumsRequest(
            genre: 'Ambient',
            albumName: 'Shown',
            artist: 'Example Artist',
          ),
        ).future,
      );
      expect(albums, isEmpty);
      expect(reads, 0);
    });
  });

  test('playlists holding the most of the album come first', () {
    final playlists = playlistsWithTracks(
      [
        _playlist('none', {'example-provider:x'}),
        _playlist('one', {'local:1'}, updatedAt: DateTime(2026, 5)),
        _playlist('two', {'local:1', 'local:2'}),
        _playlist('one-older', {'local:2'}, updatedAt: DateTime(2026, 1)),
      ],
      {'local:1', 'local:2'},
    );
    expect(playlists.map((playlist) => playlist.id), [
      'two',
      'one',
      'one-older',
    ]);
    expect(
      playlistsWithTracks([
        _playlist('one', {'local:1'}),
      ], const {}),
      isEmpty,
    );
  });
}
