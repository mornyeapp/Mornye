import 'dart:collection';

import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/services/sqlite_helpers.dart' show libraryArtistLabelSql;
import 'package:mornye/utils/library_artist_name.dart';

/// Shared by the Artists list and Library search. SQLite counts identical
/// pairs of credits first, so we only split their names once per group.
class LibraryArtistCounts {
  LibraryArtistCounts({this.grouping = LibraryArtistGrouping.all})
    : _capacity = null,
      _score = null;

  LibraryArtistCounts.ranked(int capacity, int? Function(String) score)
    : grouping = LibraryArtistGrouping.all,
      _capacity = capacity,
      _score = score;

  final LibraryArtistGrouping grouping;

  /// [albums] also reads what an artist's album count and newest song need.
  static String columns(
    String alias, {
    required bool local,
    bool albums = false,
  }) =>
      '''
    $alias.${local ? 'album_artist_norm' : 'sort_album_artist'} AS artist_key,
    ${libraryArtistLabelSql(alias)} AS artist_name,
    $alias.artist_name AS track_artist,
    ${local ? 'NULL' : '$alias.cover_url'} AS cover_url,
    ${local ? '$alias.cover_path' : 'NULL'} AS cover_path,
    ${albums ? '$alias.album_key, $alias.sort_added,' : ''}
    $alias.file_path AS sample_file_path
  ''';

  static String groupedSql(
    String rows, {
    bool albumOnly = false,
    bool albums = false,
  }) =>
      '''
    SELECT artist_key, MIN(artist_name) AS artist_name,
      ${albumOnly ? 'NULL' : 'track_artist'} AS track_artist,
      MAX(NULLIF(cover_url, '')) AS cover_url,
      MAX(NULLIF(cover_path, '')) AS cover_path,
      MAX(sample_file_path) AS sample_file_path,
      ${albums ? _albumColumns(albumOnly) : ''}
      COUNT(*) AS track_count
    FROM ($rows)
    WHERE artist_key != ''
    GROUP BY artist_key${albumOnly ? '' : ', track_artist'}
  ''';

  /// An album belongs to one album artist, so [albumOnly] groups can be
  /// counted; a track artist shares albums with others and needs their keys.
  /// Android before 14 has no JSON functions, so the keys are joined with
  /// commas. They only tell albums apart, so theirs may be replaced.
  static String _albumColumns(bool albumOnly) {
    // Songs without an album title are in no album.
    const key = "CASE WHEN album_key NOT LIKE '|%' THEN album_key END";
    return '''
      MAX(COALESCE(sort_added, 0)) AS sort_added,
      ${albumOnly ? 'COUNT(DISTINCT $key) AS album_count' : "GROUP_CONCAT(DISTINCT REPLACE($key, ',', char(31))) AS album_keys"},
    ''';
  }

  final _artists = <String, Map<String, Object?>>{};
  final _albumKeys = <String, Set<String>>{};
  final int? _capacity;
  final int? Function(String)? _score;
  final _ranked = SplayTreeSet<(int, String)>((a, b) {
    final order = a.$1.compareTo(b.$1);
    return order == 0 ? a.$2.compareTo(b.$2) : order;
  });

  // Rank depends only on the name. Once outside the requested prefix, an
  // artist can never move back into it by matching more songs.
  bool _include(String key) {
    final capacity = _capacity;
    if (capacity == null) return true;
    final score = _score!(key);
    if (score == null) return false;
    _ranked.add((score, key));
    if (_ranked.length > capacity) {
      final last = _ranked.last;
      _ranked.remove(last);
      if (last.$2 == key) return false;
      _artists.remove(last.$2);
    }
    return true;
  }

  void add(Map<String, Object?> row) {
    final credits = libraryArtistCredits(
      row['artist_name'] as String?,
      row['track_artist'] as String?,
      grouping: grouping,
    );
    final keys = row.containsKey('album_keys')
        ? (row['album_keys'] as String?)?.split(',') ?? const <String>[]
        : null;
    for (final MapEntry(:key, value: name) in credits.entries) {
      if (keys != null) (_albumKeys[key] ??= {}).addAll(keys);
      final artist = _artists[key];
      if (artist == null) {
        if (!_include(key)) continue;
        _artists[key] = {
          'artist_key': key,
          'artist_name': name,
          'track_count': row['track_count'],
          'album_count': row['album_count'],
          'sort_added': row['sort_added'],
          'cover_url': row['cover_url'],
          'cover_path': row['cover_path'],
          'sample_file_path': row['sample_file_path'],
        };
        continue;
      }
      artist['track_count'] =
          (artist['track_count'] as int) + (row['track_count'] as int);
      if (row['album_count'] case final int albums) {
        artist['album_count'] = (artist['album_count'] as int) + albums;
      }
      if (row['sort_added'] case final int added
          when added > (artist['sort_added'] as int)) {
        artist['sort_added'] = added;
      }
      if (name.compareTo(artist['artist_name'] as String) < 0) {
        artist['artist_name'] = name;
      }
      for (final column in const [
        'cover_url',
        'cover_path',
        'sample_file_path',
      ]) {
        final value = row[column] as String?;
        final current = artist[column] as String?;
        if (value != null &&
            (current == null || value.compareTo(current) > 0)) {
          artist[column] = value;
        }
      }
    }
  }

  Iterable<Map<String, Object?>> sorted() {
    final keys = _capacity == null
        ? (_artists.keys.toList()..sort())
        : _ranked.map((entry) => entry.$2);
    return keys.map(
      (key) => Map<String, Object?>.unmodifiable({
        ..._artists[key]!,
        'album_count': ?_albumKeys[key]?.length,
      }),
    );
  }
}
