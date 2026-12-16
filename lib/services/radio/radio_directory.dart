import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/services/radio/radio_station.dart';
import 'package:mornye/utils/ttl_cache.dart';

/// Why a directory call failed, for the screen to word.
enum RadioDirectoryFailure { offline, timeout, server, badAnswer }

class RadioDirectoryException implements Exception {
  const RadioDirectoryException(this.failure, [this.detail]);

  final RadioDirectoryFailure failure;
  final String? detail;

  @override
  String toString() =>
      'RadioDirectoryException(${failure.name}'
      '${detail == null ? '' : ': $detail'})';
}

/// A country the directory knows, with how many stations it lists there.
@immutable
class RadioCountry {
  const RadioCountry({
    required this.name,
    required this.code,
    required this.stationCount,
  });

  final String name;

  /// Upper-case ISO 3166-1 code.
  final String code;
  final int stationCount;

  @override
  bool operator ==(Object other) =>
      other is RadioCountry && other.code == code && other.name == name;

  @override
  int get hashCode => Object.hash(code, name);
}

/// A tag the directory knows, with how many stations carry it.
@immutable
class RadioTag {
  const RadioTag({required this.name, required this.stationCount});

  final String name;
  final int stationCount;

  @override
  bool operator ==(Object other) => other is RadioTag && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// How a station list is sorted.
enum RadioStationOrder {
  clicks('clickcount'),
  votes('votes'),
  name('name'),
  bitrate('bitrate');

  const RadioStationOrder(this.parameter);
  final String parameter;
}

/// A directory search: every filter is optional. Usable as a provider
/// family key.
@immutable
class RadioStationQuery {
  const RadioStationQuery({
    this.name = '',
    this.countryCode = '',
    this.tag = '',
    this.language = '',
    this.codec = '',
    this.bitrateMin = 0,
    this.order = RadioStationOrder.clicks,
    this.limit = 50,
    this.offset = 0,
  });

  final String name;
  final String countryCode;

  /// Matched exactly, as the tag list names it.
  final String tag;
  final String language;
  final String codec;
  final int bitrateMin;
  final RadioStationOrder order;
  final int limit;
  final int offset;

  RadioStationQuery copyWith({int? offset}) => RadioStationQuery(
    name: name,
    countryCode: countryCode,
    tag: tag,
    language: language,
    codec: codec,
    bitrateMin: bitrateMin,
    order: order,
    limit: limit,
    offset: offset ?? this.offset,
  );

  Map<String, String> toParameters() {
    final name = this.name.trim();
    final countryCode = this.countryCode.trim().toUpperCase();
    final tag = this.tag.trim();
    final language = this.language.trim();
    final codec = this.codec.trim();
    return {
      if (name.isNotEmpty) 'name': name,
      if (countryCode.isNotEmpty) 'countrycode': countryCode,
      if (tag.isNotEmpty) ...{'tag': tag, 'tagExact': 'true'},
      if (language.isNotEmpty) 'language': language,
      if (codec.isNotEmpty) 'codec': codec,
      if (bitrateMin > 0) 'bitrateMin': '$bitrateMin',
      'order': order.parameter,
      // The directory sorts ascending unless asked; names read A to Z.
      'reverse': order == RadioStationOrder.name ? 'false' : 'true',
      'limit': '$limit',
      'offset': '$offset',
      'hidebroken': 'true',
    };
  }

  @override
  bool operator ==(Object other) =>
      other is RadioStationQuery &&
      other.name == name &&
      other.countryCode == countryCode &&
      other.tag == tag &&
      other.language == language &&
      other.codec == codec &&
      other.bitrateMin == bitrateMin &&
      other.order == order &&
      other.limit == limit &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(
    name,
    countryCode,
    tag,
    language,
    codec,
    bitrateMin,
    order,
    limit,
    offset,
  );
}

/// Client of the open station directory, a community-run pool of mirror
/// servers. It picks one mirror at random, keeps it, and moves to another
/// when a call to it fails.
class RadioDirectory {
  RadioDirectory({
    http.Client? client,
    math.Random? random,
    this.timeout = const Duration(seconds: 10),
    Duration cacheTtl = const Duration(minutes: 10),
    @visibleForTesting String poolHost = _poolHost,
  }) : _client = client ?? http.Client(),
       _random = random ?? math.Random(),
       _pool = poolHost,
       _cache = TtlCache<Object>(cacheTtl, maxEntries: 64);

  // Entry point of the directory pool: it answers the API itself and lists
  // the mirror servers. Every directory host comes from this constant.
  static const _poolHost = 'all.api.radio-browser.info';

  /// Calls to one mirror after another before a call gives up.
  static const maxAttempts = 3;

  final http.Client _client;
  final math.Random _random;
  final String _pool;
  final Duration timeout;
  final TtlCache<Object> _cache;

  List<String>? _mirrors;
  Future<List<String>>? _discovery;
  String? _mirror;
  final Set<String> _failed = {};

  static const _headers = {
    'User-Agent': '${AppInfo.appName}/${AppInfo.version}',
    'Accept': 'application/json',
  };

  /// The mirror calls go to at the moment, or null before the first call.
  @visibleForTesting
  String? get currentMirror => _mirror;

  /// Stations matching [query].
  Future<List<RadioStation>> search(RadioStationQuery query) =>
      _stations('/json/stations/search', query.toParameters());

  /// The most played stations worldwide.
  Future<List<RadioStation>> topByClicks({int limit = 50}) =>
      _stations('/json/stations/topclick/$limit', const {'hidebroken': 'true'});

  /// The most voted stations worldwide.
  Future<List<RadioStation>> topByVotes({int limit = 50}) =>
      _stations('/json/stations/topvote/$limit', const {'hidebroken': 'true'});

  /// The most played stations in [countryCode].
  Future<List<RadioStation>> topInCountry(
    String countryCode, {
    RadioStationOrder order = RadioStationOrder.clicks,
    int limit = 50,
    int offset = 0,
  }) => search(
    RadioStationQuery(
      countryCode: countryCode,
      order: order,
      limit: limit,
      offset: offset,
    ),
  );

  /// Stations carrying [tag], most played first.
  Future<List<RadioStation>> byTag(
    String tag, {
    String countryCode = '',
    int limit = 50,
    int offset = 0,
  }) => search(
    RadioStationQuery(
      tag: tag,
      countryCode: countryCode,
      limit: limit,
      offset: offset,
    ),
  );

  /// Every country with stations, largest first.
  Future<List<RadioCountry>> countries() async {
    const path = '/json/countries';
    const parameters = {
      'order': 'stationcount',
      'reverse': 'true',
      'hidebroken': 'true',
    };
    final key = _cacheKey(path, parameters);
    final cached = _cache.get(key);
    if (cached is List<RadioCountry>) return cached;
    final answer = await _getJson(path, parameters);
    final countries = <RadioCountry>[];
    final seen = <String>{};
    for (final entry in _list(answer)) {
      final code = _text(entry['iso_3166_1']).toUpperCase();
      final name = RadioStation.tidyName(_text(entry['name']));
      if (code.length != 2 || name.isEmpty || !seen.add(code)) continue;
      countries.add(
        RadioCountry(
          name: name,
          code: code,
          stationCount: _int(entry['stationcount']),
        ),
      );
    }
    final result = List<RadioCountry>.unmodifiable(countries);
    _cache.set(key, result);
    return result;
  }

  /// The [limit] tags carried by the most stations.
  Future<List<RadioTag>> tags({int limit = 100}) async {
    const path = '/json/tags';
    final parameters = {
      'order': 'stationcount',
      'reverse': 'true',
      'limit': '$limit',
      'hidebroken': 'true',
    };
    final key = _cacheKey(path, parameters);
    final cached = _cache.get(key);
    if (cached is List<RadioTag>) return cached;
    final answer = await _getJson(path, parameters);
    final tags = <RadioTag>[];
    final seen = <String>{};
    for (final entry in _list(answer)) {
      final name = RadioStation.tidyName(_text(entry['name'])).toLowerCase();
      if (name.isEmpty || !seen.add(name)) continue;
      tags.add(RadioTag(name: name, stationCount: _int(entry['stationcount'])));
    }
    final result = List<RadioTag>.unmodifiable(tags);
    _cache.set(key, result);
    return result;
  }

  /// The current entries of directory stations by uuid, never cached, to
  /// refresh saved stations whose stream moved. Unknown uuids are missing
  /// from the answer.
  Future<List<RadioStation>> byUuids(Iterable<String> uuids) async {
    final wanted = {
      for (final uuid in uuids)
        if (uuid.trim().isNotEmpty) uuid.trim(),
    };
    if (wanted.isEmpty) return const [];
    final stations = <RadioStation>[];
    // Keeps each address well under common URL length limits.
    final all = wanted.toList();
    for (var start = 0; start < all.length; start += 50) {
      final chunk = all.sublist(start, math.min(start + 50, all.length));
      final answer = await _getJson('/json/stations/byuuid', {
        'uuids': chunk.join(','),
      });
      stations.addAll(parseStations(answer, dedupe: false));
    }
    return stations;
  }

  /// Tells the directory a listener started the station [uuid]; it asks
  /// clients to send this once per start, which feeds its popularity.
  Future<void> reportClick(String uuid) async {
    final id = uuid.trim();
    if (id.isEmpty) return;
    await _getJson('/json/url/${Uri.encodeComponent(id)}', const {});
  }

  void close() => _client.close();

  Future<List<RadioStation>> _stations(
    String path,
    Map<String, String> parameters,
  ) async {
    final key = _cacheKey(path, parameters);
    final cached = _cache.get(key);
    if (cached is List<RadioStation>) return cached;
    final stations = parseStations(await _getJson(path, parameters));
    _cache.set(key, stations);
    return stations;
  }

  static String _cacheKey(String path, Map<String, String> parameters) =>
      Uri(path: path, queryParameters: parameters).toString();

  Future<Object?> _getJson(String path, Map<String, String> parameters) async {
    final tried = <String>{};
    RadioDirectoryException? last;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final host = await _pickMirror(tried);
      if (host == null) break;
      tried.add(host);
      try {
        final answer = await _fetch(
          Uri.https(host, path, parameters.isEmpty ? null : parameters),
        );
        _mirror = host;
        return answer;
      } on RadioDirectoryException catch (error) {
        last = error;
        _failed.add(host);
        if (_mirror == host) _mirror = null;
      }
    }
    throw last ?? const RadioDirectoryException(RadioDirectoryFailure.offline);
  }

  /// The remembered mirror, else a random one not yet [tried] or failed,
  /// else the pool host itself.
  Future<String?> _pickMirror(Set<String> tried) async {
    final current = _mirror;
    if (current != null && !tried.contains(current)) return current;
    var mirrors = _mirrors;
    if (mirrors == null) {
      // Concurrent first calls share one discovery; an empty answer is
      // asked again on a later call.
      final discovery = _discovery ??= _discoverMirrors();
      mirrors = await discovery;
      if (identical(_discovery, discovery)) _discovery = null;
      if (mirrors.isNotEmpty) _mirrors = mirrors;
    }
    var open = [
      for (final mirror in mirrors)
        if (!tried.contains(mirror) && !_failed.contains(mirror)) mirror,
    ];
    if (open.isEmpty) {
      // Every mirror failed once: give the untried ones another chance.
      _failed.removeWhere((mirror) => !tried.contains(mirror));
      open = [
        for (final mirror in mirrors)
          if (!tried.contains(mirror)) mirror,
      ];
    }
    if (open.isNotEmpty) return open[_random.nextInt(open.length)];
    return tried.contains(_pool) ? null : _pool;
  }

  /// The mirror names the pool lists, limited to hosts under the pool's
  /// own domain. Empty when the list cannot be read.
  Future<List<String>> _discoverMirrors() async {
    final Object? answer;
    try {
      answer = await _fetch(Uri.https(_pool, '/json/servers'));
    } on RadioDirectoryException {
      return const [];
    }
    final parent = _pool.substring(_pool.indexOf('.'));
    final names = <String>{};
    for (final entry in _list(answer)) {
      final name = _text(entry['name']).trim().toLowerCase();
      if (name.endsWith(parent) &&
          name.length > parent.length &&
          RegExp(r'^[a-z0-9.-]+$').hasMatch(name)) {
        names.add(name);
      }
    }
    return List.unmodifiable(names);
  }

  Future<Object?> _fetch(Uri uri) async {
    final http.Response response;
    try {
      response = await _client.get(uri, headers: _headers).timeout(timeout);
    } on TimeoutException {
      throw RadioDirectoryException(RadioDirectoryFailure.timeout, uri.host);
    } on SocketException catch (error) {
      throw RadioDirectoryException(
        RadioDirectoryFailure.offline,
        error.message,
      );
    } on http.ClientException catch (error) {
      throw RadioDirectoryException(
        RadioDirectoryFailure.offline,
        error.message,
      );
    } on HandshakeException catch (error) {
      throw RadioDirectoryException(
        RadioDirectoryFailure.server,
        error.message,
      );
    }
    if (response.statusCode != 200) {
      throw RadioDirectoryException(
        RadioDirectoryFailure.server,
        'HTTP ${response.statusCode}',
      );
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    } on FormatException catch (error) {
      throw RadioDirectoryException(
        RadioDirectoryFailure.badAnswer,
        error.message,
      );
    }
  }

  /// Stations from a directory answer: entries without a name or an http
  /// stream are dropped, and with [dedupe] only the first of the entries
  /// sharing one stream is kept. Throws [RadioDirectoryException] with
  /// [RadioDirectoryFailure.badAnswer] when [answer] is not a list.
  @visibleForTesting
  static List<RadioStation> parseStations(
    Object? answer, {
    bool dedupe = true,
  }) {
    final stations = <RadioStation>[];
    final streams = <String>{};
    final ids = <String>{};
    for (final entry in _list(answer)) {
      final station = _stationFrom(entry);
      if (station == null || !ids.add(station.id)) continue;
      if (dedupe && !streams.add(_streamKey(station.streamUrl))) continue;
      stations.add(station);
    }
    return List.unmodifiable(stations);
  }

  static RadioStation? _stationFrom(Map<Object?, Object?> entry) {
    final uuid = _text(entry['stationuuid']).trim();
    final name = RadioStation.tidyName(_text(entry['name']));
    final resolved = _text(entry['url_resolved']).trim();
    final stream = resolved.isNotEmpty ? resolved : _text(entry['url']).trim();
    if (uuid.isEmpty ||
        name.isEmpty ||
        RadioStation.streamUri(stream) == null) {
      return null;
    }
    final codec = _text(entry['codec']).trim();
    return RadioStation(
      id: RadioStation.directoryIdFor(uuid),
      name: name,
      streamUrl: stream,
      homepage: _text(entry['homepage']).trim(),
      artUrl: _text(entry['favicon']).trim(),
      country: RadioStation.tidyName(_text(entry['country'])),
      countryCode: _text(entry['countrycode']).trim().toUpperCase(),
      language: _tidyList(_text(entry['language'])).join(','),
      tags: _tidyList(_text(entry['tags']), lowerCase: true),
      codec: codec.toUpperCase() == 'UNKNOWN' ? '' : codec,
      bitrate: math.max(0, _int(entry['bitrate'])),
      hls: _int(entry['hls']) == 1 || entry['hls'] == true,
      directoryId: uuid,
      votes: math.max(0, _int(entry['votes'])),
      clicks: math.max(0, _int(entry['clickcount'])),
    );
  }

  /// [raw] split at commas, each part tidied, empty and repeated parts
  /// dropped.
  static List<String> _tidyList(String raw, {bool lowerCase = false}) {
    final parts = <String>[];
    final seen = <String>{};
    for (final part in raw.split(',')) {
      var value = RadioStation.tidyName(part);
      if (lowerCase) value = value.toLowerCase();
      if (value.isEmpty || !seen.add(value.toLowerCase())) continue;
      parts.add(value);
    }
    return List.unmodifiable(parts);
  }

  /// One key for spellings of the same stream: scheme and host in lower
  /// case, no trailing slash.
  static String _streamKey(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    var key = uri.toString();
    while (key.endsWith('/')) {
      key = key.substring(0, key.length - 1);
    }
    return key;
  }

  static Iterable<Map<Object?, Object?>> _list(Object? answer) {
    if (answer is! List) {
      throw const RadioDirectoryException(
        RadioDirectoryFailure.badAnswer,
        'Expected a list',
      );
    }
    return answer.whereType<Map<Object?, Object?>>();
  }

  static String _text(Object? value) => value is String ? value : '';

  static int _int(Object? value) => switch (value) {
    final num number => number.toInt(),
    final String text => int.tryParse(text.trim()) ?? 0,
    _ => 0,
  };
}
