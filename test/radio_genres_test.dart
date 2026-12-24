import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/radio/radio_genres.dart';
import 'package:mornye/services/radio/radio_station.dart';

RadioStation _station(int index, List<String> tags, {String? host}) =>
    RadioStation(
      id: RadioStation.directoryIdFor('uuid-$index'),
      name: 'Station $index',
      streamUrl: 'https://stream$index.example.com/live',
      homepage: 'https://${host ?? 'www$index.example.com'}/',
      country: 'Brazil',
      countryCode: 'BR',
      region: 'Bahia State',
      language: 'portuguese',
      tags: tags,
    );

void main() {
  test('a country leads with what its own stations play', () {
    final genres = radioGenresOf([
      for (var i = 0; i < 5; i++) _station(i, ['samba', 'pop']),
      for (var i = 5; i < 9; i++) _station(i, ['samba']),
    ], limit: 5);
    expect(genres, ['samba', 'pop', 'rock', 'news', 'talk']);
  });

  test('one owner tagging all its streams makes no genre', () {
    final genres = radioGenresOf([
      for (var i = 0; i < 6; i++)
        _station(i, ['harbour town'], host: 'www.example.com'),
    ]);
    expect(genres, isNot(contains('harbour town')));
  });

  test('places, languages and empty words are left out', () {
    final genres = radioGenresOf([
      for (var i = 0; i < 4; i++)
        _station(i, ['brazil', 'br', 'bahia', 'portuguese music', 'music']),
    ], limit: 40);
    expect(genres, radioGenreTags);
  });

  test('a genre keeps the spelling most stations use, once', () {
    final genres = radioGenresOf([
      for (var i = 0; i < 3; i++) _station(i, ['1980s']),
      _station(3, ['80s']),
    ], limit: 40);
    expect(genres.first, '1980s');
    expect(genres, isNot(contains('80s')));
  });

  test('without stations the common genres stay', () {
    expect(radioGenresOf(const [], limit: 3), ['pop', 'rock', 'news']);
  });
}
