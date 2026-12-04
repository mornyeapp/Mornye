import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/library_sort.dart';
import 'package:mornye/models/settings.dart';

void main() {
  test('every single mode saved today loads unchanged', () {
    for (final mode in librarySortModes) {
      expect(librarySortModeFromJson(mode), mode);
      expect(parseLibrarySortModes(mode), [mode]);
    }
  });

  test('unknown or missing values fall back to latest', () {
    for (final value in [null, 3, '', ',', 'nope', ' , nope ,']) {
      expect(librarySortModeFromJson(value), 'latest');
    }
  });

  test('combined modes keep the order they were picked in', () {
    expect(
      librarySortModeFromJson('artist-asc,album-asc,track-number'),
      'artist-asc,album-asc,track-number',
    );
    expect(parseLibrarySortModes('album-desc,a-z'), ['album-desc', 'a-z']);
    expect(librarySortModeFromJson(libraryTrackNumberSortMode), 'track-number');
  });

  test('unknown names and spaces are cleaned up', () {
    expect(
      librarySortModeFromJson(' artist-asc , nope ,album-desc'),
      'artist-asc,album-desc',
    );
  });

  test('a field is used once, the first pick wins', () {
    expect(
      librarySortModeFromJson('a-z,z-a,artist-desc,artist-asc'),
      'a-z,artist-desc',
    );
    // Year and release date read the same column.
    expect(librarySortModeFromJson('year-asc,release-newest'), 'year-asc');
    expect(librarySortModeFromJson('latest,oldest'), 'latest');
  });

  test('every field can combine, eight in all', () {
    const all = [
      'latest',
      'size-desc',
      'a-z',
      'artist-asc',
      'album-asc',
      'year-asc',
      'genre-asc',
      'track-number',
    ];
    expect(parseLibrarySortModes(all.join(',')), all);
    expect(
      parseLibrarySortModes('${all.join(',')},oldest,z-a,release-oldest'),
      all,
    );
  });

  test('join and first mode', () {
    expect(
      joinLibrarySortModes(['artist-asc', 'album-asc']),
      'artist-asc,album-asc',
    );
    expect(joinLibrarySortModes(const []), 'latest');
    expect(firstLibrarySortMode('album-desc,a-z'), 'album-desc');
    expect(firstLibrarySortMode('oldest'), 'oldest');
    expect(firstLibrarySortMode(null), 'latest');
  });

  test('a tap adds, removes or replaces in place', () {
    expect(toggleLibrarySortMode([], 'artist-asc'), ['artist-asc']);
    expect(toggleLibrarySortMode(['artist-asc'], 'album-asc'), [
      'artist-asc',
      'album-asc',
    ]);
    // A second tap takes the pick back and the rest close ranks.
    expect(
      toggleLibrarySortMode(['artist-asc', 'album-asc', 'a-z'], 'album-asc'),
      ['artist-asc', 'a-z'],
    );
    // The other direction of a picked field takes its place.
    expect(toggleLibrarySortMode(['artist-asc', 'album-asc'], 'artist-desc'), [
      'artist-desc',
      'album-asc',
    ]);
    expect(toggleLibrarySortMode(['a-z'], 'nope'), ['a-z']);
  });
}
