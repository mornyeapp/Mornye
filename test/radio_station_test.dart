import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/radio/radio_station.dart';

void main() {
  test('a country of the directory reads as people write it', () {
    const names = {
      'The United States Of America': 'United States',
      'The United Kingdom Of Great Britain And Northern Ireland':
          'United Kingdom',
      ' The  Russian Federation ': 'Russia',
      'The Netherlands': 'Netherlands',
      'Isle Of Man': 'Isle of Man',
      'Saint Vincent And The Grenadines': 'Saint Vincent and the Grenadines',
      'Indonesia': 'Indonesia',
      'Netherlands': 'Netherlands',
      '': '',
    };
    expect({
      for (final name in names.keys) name: RadioStation.tidyCountry(name),
    }, names);
  });

  const directoryStation = RadioStation(
    id: 'radio:0f1e2d3c',
    name: 'Example FM',
    streamUrl: 'https://stream.example.com/live',
    homepage: 'https://example.com',
    artUrl: 'https://example.com/icon.png',
    country: 'Exampleland',
    countryCode: 'EX',
    language: 'english',
    tags: ['news', 'talk'],
    codec: 'AAC',
    bitrate: 96,
    hls: true,
    directoryId: '0f1e2d3c',
    votes: 3,
    clicks: 9,
  );

  test('a station plays as a radio item of its own collection', () {
    final media = directoryStation.toPlayable();

    expect(media.kind, MediaKind.radio);
    expect(media.id, 'radio:0f1e2d3c');
    expect(media.collectionId, 'radio:0f1e2d3c');
    expect(media.source, 'https://stream.example.com/live');
    expect(media.title, 'Example FM');
    expect(media.artist, isEmpty);
    expect(media.artUri, 'https://example.com/icon.png');
    expect(media.format, 'AAC');
    expect(media.bitrate, 96);
    expect(media.toMediaItem().isLive, isTrue);
  });

  test('a plain http icon and unknown details are left out', () {
    final media = const RadioStation(
      id: 'radio:custom:0123456789abcdef',
      name: 'Plain',
      streamUrl: 'http://stream.example.com/',
      artUrl: 'http://example.com/icon.png',
    ).toPlayable();

    expect(media.artUri, isNull);
    expect(media.format, isNull);
    expect(media.bitrate, isNull);
  });

  test('a custom station takes its id from the link and its host as name', () {
    final station = RadioStation.custom(' https://radio.example.com:8000/s ');

    expect(
      station.id,
      RadioStation.customIdFor('https://radio.example.com:8000/s'),
    );
    expect(station.id, matches(RegExp(r'^radio:custom:[0-9a-f]{16}$')));
    expect(station.name, 'radio.example.com');
    expect(station.streamUrl, 'https://radio.example.com:8000/s');
    expect(station.isCustom, isTrue);
    expect(
      RadioStation.custom(
        'https://radio.example.com:8000/s',
        name: '  Mine ',
      ).name,
      'Mine',
    );
    expect(
      () => RadioStation.custom('ftp://example.com/x'),
      throwsFormatException,
    );
    expect(() => RadioStation.custom('not a link'), throwsFormatException);
  });

  test('JSON keeps every field and equality goes by id', () {
    final copy = RadioStation.fromJson(directoryStation.toJson())!;

    expect(copy.toJson(), directoryStation.toJson());
    expect(copy.tags, ['news', 'talk']);
    expect(copy.hls, isTrue);
    expect(copy.directoryId, '0f1e2d3c');
    expect(copy, directoryStation);
    expect(directoryStation.copyWith(name: 'Other'), directoryStation);
    expect(RadioStation.fromJson({'id': 'radio:x', 'name': 'x'}), isNull);
    // A station saved before countries were shortened.
    expect(
      RadioStation.fromJson({
        'id': 'radio:x',
        'name': 'x',
        'streamUrl': 'https://example.com/live',
        'country': 'The United States Of America',
      })?.country,
      'United States',
    );
    expect(
      RadioStation.fromJson({
        'id': 'song:1',
        'name': 'x',
        'streamUrl': 'https://example.com',
      }),
      isNull,
    );
    expect(RadioStation.fromJson('text'), isNull);
  });
}
