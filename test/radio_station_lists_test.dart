import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/radio/radio_station.dart';
import 'package:mornye/services/radio/radio_station_lists.dart';

void main() {
  test('M3U lines are named by the EXTINF line before them', () {
    final stations = parseStationList(
      '﻿#EXTM3U\r\n'
      '#EXTINF:-1 group-title="News, Talk" logo="x",Morning  News\r\n'
      'https://news.example.com/live\r\n'
      '\r\n'
      '#EXTINF:-1,\n'
      'http://plain.example.com:8000/\n'
      '/music/local-file.mp3\n'
      '#EXTINF:-1,Skipped File\n'
      'rtsp://other.example.com/x\n'
      '#EXTINF:-1,Repeat\n'
      'https://news.example.com/live\n'
      '#EXTINF:-1,Last\n'
      'https://last.example.com/x\n',
    );

    expect(stations.map((station) => station.name), [
      'Morning News',
      'plain.example.com',
      'Last',
    ]);
    expect(stations.first.streamUrl, 'https://news.example.com/live');
    expect(stations.every((station) => station.isCustom), isTrue);
    expect(
      stations.first.id,
      RadioStation.customIdFor('https://news.example.com/live'),
    );
  });

  test('PLS entries follow their index and title', () {
    final stations = parseStationList(
      '[playlist]\n'
      'NumberOfEntries=3\n'
      'File2=https://two.example.com/\n'
      'Title2=Second\n'
      'file1 = http://one.example.com/stream\n'
      'Title1=First\n'
      'File3=ftp://three.example.com/\n'
      'Version=2\n',
    );

    expect(stations.map((station) => station.name), ['First', 'Second']);
    expect(stations.first.streamUrl, 'http://one.example.com/stream');
  });

  test('a PLS body without a header is still read as PLS', () {
    final stations = parseStationList('File1=https://one.example.com/\n');

    expect(stations.single.name, 'one.example.com');
  });

  test('favorites export as M3U that reads back to the same stations', () {
    final stations = [
      RadioStation.custom('https://one.example.com/a', name: 'One,  Two'),
      const RadioStation(
        id: 'radio:abc',
        name: 'Directory\nStation',
        streamUrl: 'http://two.example.com/b',
        directoryId: 'abc',
      ),
    ];

    final text = buildStationsM3u(stations);

    expect(
      text,
      '#EXTM3U\n'
      '#EXTINF:-1,One, Two\n'
      'https://one.example.com/a\n'
      '#EXTINF:-1,Directory Station\n'
      'http://two.example.com/b\n',
    );
    final back = parseStationList(text);
    expect(back.map((station) => station.name), [
      'One, Two',
      'Directory Station',
    ]);
    expect(back.map((station) => station.streamUrl), [
      'https://one.example.com/a',
      'http://two.example.com/b',
    ]);
  });
}
