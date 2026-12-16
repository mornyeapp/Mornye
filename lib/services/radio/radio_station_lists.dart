import 'package:mornye/services/radio/radio_station.dart';

/// The custom stations in a station list file, M3U / M3U8 or PLS, in file
/// order. Only http and https entries are read; a stream listed twice is
/// kept once.
List<RadioStation> parseStationList(String text) {
  final body = text.startsWith('﻿') ? text.substring(1) : text;
  final looksPls = RegExp(
    r'^\s*(\[playlist\]|file\d+\s*=)',
    caseSensitive: false,
    multiLine: true,
  ).hasMatch(body);
  return looksPls ? parsePlsStations(body) : parseM3uStations(body);
}

/// Stations from M3U text: each link line, named by the `#EXTINF` line
/// before it.
List<RadioStation> parseM3uStations(String text) {
  final entries = <(String, String?)>[];
  String? pendingName;
  for (final raw in text.split(RegExp(r'\r\n|\r|\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      if (line.toUpperCase().startsWith('#EXTINF:')) {
        pendingName = _extinfTitle(line.substring('#EXTINF:'.length));
      }
      continue;
    }
    entries.add((line, pendingName));
    pendingName = null;
  }
  return _stations(entries);
}

/// Stations from PLS text: `FileN=` links named by `TitleN=`, in index
/// order.
List<RadioStation> parsePlsStations(String text) {
  final files = <int, String>{};
  final titles = <int, String>{};
  final pattern = RegExp(r'^(file|title)(\d+)\s*=(.*)$', caseSensitive: false);
  for (final raw in text.split(RegExp(r'\r\n|\r|\n'))) {
    final match = pattern.firstMatch(raw.trim());
    if (match == null) continue;
    final index = int.parse(match.group(2)!);
    final value = match.group(3)!.trim();
    if (match.group(1)!.toLowerCase() == 'file') {
      files[index] = value;
    } else {
      titles[index] = value;
    }
  }
  final indexes = files.keys.toList()..sort();
  return _stations([
    for (final index in indexes) (files[index]!, titles[index]),
  ]);
}

/// [stations] as M3U text, one `#EXTINF` name and one link each.
String buildStationsM3u(Iterable<RadioStation> stations) {
  final out = StringBuffer('#EXTM3U\n');
  for (final station in stations) {
    final name = RadioStation.tidyName(station.name);
    out
      ..write('#EXTINF:-1,')
      ..write(name)
      ..write('\n')
      ..write(station.streamUrl.trim())
      ..write('\n');
  }
  return out.toString();
}

List<RadioStation> _stations(List<(String, String?)> entries) {
  final stations = <RadioStation>[];
  final seen = <String>{};
  for (final (link, name) in entries) {
    if (RadioStation.streamUri(link) == null) continue;
    final station = RadioStation.custom(link, name: name);
    if (seen.add(station.id)) stations.add(station);
  }
  return stations;
}

/// The title after the first comma outside quotes in the part of an
/// `#EXTINF:` line after the colon.
String? _extinfTitle(String info) {
  var quoted = false;
  for (var i = 0; i < info.length; i++) {
    final char = info[i];
    if (char == '"') {
      quoted = !quoted;
    } else if (char == ',' && !quoted) {
      final title = RadioStation.tidyName(info.substring(i + 1));
      return title.isEmpty ? null : title;
    }
  }
  return null;
}
