part of 'network_storage_service.dart';

class SubsonicException implements Exception {
  const SubsonicException(this.code);
  final int code;

  @override
  String toString() => 'Subsonic server error $code';
}

String _subsonicId(String id) =>
    base64Url.encode(utf8.encode(id)).replaceAll('=', '');

String _decodeSubsonicId(String encoded) {
  if (encoded.isEmpty ||
      encoded.length > 8192 ||
      !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(encoded)) {
    throw const FormatException('Invalid Subsonic identifier');
  }
  return utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
}

/// The base64 SHA-256 of the file at [path]; run off the UI isolate.
Future<String> _sha256OfPath(String path) async =>
    base64.encode((await sha256.bind(File(path).openRead()).first).bytes);

/// The message of a Subsonic request that got no whole answer, such as a
/// download whose body broke off.
const subsonicRequestFailed = 'Subsonic request failed';

/// The library path of the Subsonic song [id]: `subsonic/song/<id>.<format>`.
String subsonicSongPath(String id, String format) =>
    'subsonic/song/${_subsonicId(id)}.$format';

/// The library path of the Subsonic cover art [id]:
/// `subsonic/cover/<id>.image`.
String subsonicCoverPath(String id) =>
    'subsonic/cover/${_subsonicId(id)}.image';

/// The Subsonic song id behind a [subsonicSongPath], or null for any other
/// path.
String? subsonicSongIdFromPath(String path) {
  final segments = path.split('/');
  if (segments.length != 3 ||
      segments.first != 'subsonic' ||
      segments[1] != 'song') {
    return null;
  }
  try {
    return _decodeSubsonicId(segments.last.split('.').first);
  } on FormatException {
    return null;
  }
}

Uri _subsonicTarget(
  NetworkConnection connection,
  String method,
  Map<String, String> arguments,
) {
  final root = connection.root;
  final path = root.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (path.lastOrNull != 'rest') path.add('rest');
  path.add('$method.view');
  final parameters = <String, String>{
    'v': '1.16.1',
    'c': 'Mornye',
    'f': 'json',
    ...arguments,
  };
  switch (connection.subsonicAuth) {
    case SubsonicAuth.apiKey:
      if (connection.apiKey.isEmpty) throw const SubsonicException(40);
      parameters['apiKey'] = connection.apiKey;
    case SubsonicAuth.saltedToken:
      final salt = NetworkStorageService.newId();
      parameters.addAll({
        'u': connection.username,
        's': salt,
        't': md5.convert(utf8.encode('${connection.password}$salt')).toString(),
      });
    case SubsonicAuth.password:
      parameters.addAll({
        'u': connection.username,
        'p':
            'enc:${utf8.encode(connection.password).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}',
      });
  }
  return Uri(
    scheme: root.scheme,
    host: root.host,
    port: root.hasPort ? root.port : null,
    pathSegments: ['', ...path],
    queryParameters: parameters,
  );
}

/// The URL of the song or cover at [path]; a song streams at [kbps] at
/// most (subsonicStreamArguments), 0 for the file as stored.
Uri _subsonicMediaTarget(
  NetworkConnection connection,
  String path, {
  int kbps = 0,
}) {
  final segments = networkPath(path).split('/');
  if (segments.length != 3 || segments.first != 'subsonic') {
    throw const FormatException('Invalid Subsonic media path');
  }
  final parts = segments.last.split('.');
  final id = _decodeSubsonicId(parts.first);
  return switch (segments[1]) {
    'song' => _subsonicTarget(connection, 'stream', {
      'id': id,
      ...subsonicStreamArguments(
        kbps: kbps,
        suffix: parts.length > 1 ? parts.last : '',
      ),
    }),
    'cover' => _subsonicTarget(connection, 'getCoverArt', {'id': id}),
    _ => throw const FormatException('Invalid Subsonic media path'),
  };
}

Map<String, dynamic> _subsonicMap(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const HttpException('Invalid Subsonic response');
  }
  return value;
}

Map<String, dynamic> _decodeSubsonicResponse(Uint8List bytes) => _subsonicMap(
  _subsonicMap(jsonDecode(utf8.decode(bytes)))['subsonic-response'],
);

List<Map<String, dynamic>> _subsonicList(Object? value) {
  if (value == null) return [];
  if (value is! List) throw const HttpException('Invalid Subsonic response');
  return value.map(_subsonicMap).toList();
}

String _subsonicText(Map<String, dynamic> value, String key) =>
    value[key] is String ? value[key] as String : '';

class SubsonicSong {
  SubsonicSong(Map<String, dynamic> data) : data = Map.unmodifiable(data) {
    if (id.isEmpty || id.length > 4096 || data['isDir'] == true) {
      throw const HttpException('Invalid Subsonic song');
    }
  }

  final Map<String, dynamic> data;
  String get id => _subsonicText(data, 'id');
  String get title => _subsonicText(data, 'title');
  String get artist => _subsonicText(data, 'displayArtist').isNotEmpty
      ? _subsonicText(data, 'displayArtist')
      : _subsonicText(data, 'artist');
  String get album => _subsonicText(data, 'album');
  String get coverId => _subsonicText(data, 'coverArt');
  String get format {
    final suffix = _subsonicText(data, 'suffix').toLowerCase();
    if (RegExp(r'^[a-z0-9]{1,10}$').hasMatch(suffix)) return suffix;
    return switch (_subsonicText(data, 'contentType').toLowerCase()) {
      'audio/flac' || 'audio/x-flac' => 'flac',
      'audio/mp4' || 'audio/x-m4a' => 'm4a',
      'audio/ogg' || 'application/ogg' => 'ogg',
      'audio/opus' => 'opus',
      'audio/wav' || 'audio/x-wav' => 'wav',
      _ => 'mp3',
    };
  }

  String get path => subsonicSongPath(id, format);
  String? get coverPath => coverId.isEmpty ? null : subsonicCoverPath(coverId);
  NetworkEntry get entry => NetworkEntry(
    path,
    '$title.$format',
    song: this,
    size: (data['size'] as num?)?.toInt(),
  );

  late final Map<String, dynamic> metadata = Map.unmodifiable(_metadata());

  Map<String, dynamic> _metadata() {
    final replayGain = data['replayGain'] is Map
        ? _subsonicMap(data['replayGain'])
        : const <String, dynamic>{};
    final isrc = data['isrc'];
    return {
      'title': title,
      'artist': artist,
      'album': album,
      'album_artist': _subsonicText(data, 'displayAlbumArtist'),
      'audio_codec': format,
      'format': format,
      'genre': _subsonicText(data, 'genre'),
      'explicit': data['explicitStatus'] == 'explicit',
      if (isrc is List && isrc.isNotEmpty) 'isrc': isrc.first.toString(),
      if (isrc is String) 'isrc': isrc,
      if (data['year'] != null) 'date': data['year'].toString(),
      for (final field in const {
        'duration': 'duration',
        'track': 'track_number',
        'discNumber': 'disc_number',
        'bitRate': 'bitrate',
        'samplingRate': 'sample_rate',
        'bitDepth': 'bit_depth',
        'bpm': 'bpm',
      }.entries)
        if (data[field.key] is num)
          field.value: (data[field.key] as num).toInt(),
      if (data['moods'] is List) 'mood': (data['moods'] as List).join('; '),
      for (final field in const {
        'trackGain': 'replaygain_track_gain',
        'albumGain': 'replaygain_album_gain',
      }.entries)
        if (replayGain[field.key] is num)
          field.value: '${replayGain[field.key]} dB',
      for (final field in const {
        'trackPeak': 'replaygain_track_peak',
        'albumPeak': 'replaygain_album_peak',
      }.entries)
        if (replayGain[field.key] is num)
          field.value: replayGain[field.key].toString(),
    };
  }
}

extension SubsonicStorage on NetworkStorageService {
  SubsonicClient openSubsonic(NetworkConnection connection) {
    connection.validate();
    if (connection.protocol != NetworkProtocol.subsonic) {
      throw const FormatException('Expected a Subsonic connection');
    }
    return SubsonicClient._(this, connection, _client(connection));
  }

  Future<List<NetworkEntry>> searchSubsonic(
    NetworkConnection connection,
    String query,
  ) async {
    final client = openSubsonic(connection);
    try {
      return await client.search(query);
    } finally {
      client.close();
    }
  }
}

class SubsonicClient {
  SubsonicClient._(this._storage, this.connection, this._http);
  final NetworkStorageService _storage;
  final NetworkConnection connection;
  final HttpClient _http;
  bool _closed = false;
  bool? _songLyricsV2;
  Future<bool?>? _songLyricsV2Check;

  void close() {
    _closed = true;
    _http.close(force: true);
  }

  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, String> arguments = const {},
  ]) => _protectTransport(() => _requestJson(method, arguments));

  Future<T> _protectTransport<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on HttpException catch (error) {
      // HttpClient exceptions can carry the credential-bearing request URI.
      throw HttpException(
        RegExp(
              r'^(Server returned \d{3}|Subsonic media unavailable)$',
            ).hasMatch(error.message)
            ? error.message
            : subsonicRequestFailed,
      );
    }
  }

  Future<Map<String, dynamic>> _requestJson(
    String method, [
    Map<String, String> arguments = const {},
  ]) async {
    if (_closed) throw StateError('Subsonic request cancelled');
    final response = await _storage._request(
      _http,
      connection,
      'GET',
      _subsonicTarget(connection, method, arguments),
    );
    if (response.statusCode != 200) {
      await _storage._discardResponse(response);
      throw HttpException('Server returned ${response.statusCode}');
    }
    final bytes = BytesBuilder();
    await for (final chunk in response.timeout(NetworkStorageService.timeout)) {
      if (_closed) throw StateError('Subsonic request cancelled');
      if (bytes.length + chunk.length > 8 * 1024 * 1024) {
        throw const HttpException('Subsonic response is too large');
      }
      bytes.add(chunk);
    }
    final Map<String, dynamic> result;
    try {
      result = bytes.length > 64 * 1024
          ? await compute(_decodeSubsonicResponse, bytes.takeBytes())
          : _decodeSubsonicResponse(bytes.takeBytes());
    } on FormatException {
      throw const HttpException('Invalid Subsonic response');
    }
    if (result['status'] == 'failed') {
      final code = _subsonicMap(result['error'])['code'];
      throw SubsonicException(code is num ? code.toInt() : 0);
    }
    if (result['status'] != 'ok') {
      throw const HttpException('Invalid Subsonic response');
    }
    return result;
  }

  NetworkEntry _artist(Map<String, dynamic> value) => NetworkEntry(
    'subsonic/artist/${_subsonicId(_subsonicText(value, 'id'))}/',
    _subsonicText(value, 'name'),
    directory: true,
  );
  NetworkEntry _album(Map<String, dynamic> value) => NetworkEntry(
    'subsonic/album/${_subsonicId(_subsonicText(value, 'id'))}/',
    _subsonicText(value, 'name').isNotEmpty
        ? _subsonicText(value, 'name')
        : _subsonicText(value, 'title'),
    directory: true,
  );

  Future<List<NetworkEntry>> list(String path) async {
    networkPath(path);
    if (path.isEmpty) {
      await request('ping');
      return const [
        NetworkEntry('subsonic/artists/', 'Artists', directory: true),
        NetworkEntry('subsonic/albums/', 'Albums', directory: true),
      ];
    }
    if (path == 'subsonic/artists/') {
      final artists = _subsonicMap((await request('getArtists'))['artists']);
      return NetworkStorageService._sorted([
        for (final index in _subsonicList(artists['index']))
          for (final artist in _subsonicList(index['artist'])) _artist(artist),
      ]);
    }
    final segments = path.split('/');
    if (path == 'subsonic/albums/' ||
        (segments.length == 4 &&
            segments.first == 'subsonic' &&
            segments[1] == 'albums' &&
            segments.last.isEmpty)) {
      final offset = path == 'subsonic/albums/' ? 0 : int.tryParse(segments[2]);
      if (offset == null || offset < 0 || offset > 1000000) {
        throw const FormatException('Invalid album page');
      }
      final albums = await _albums(offset);
      return [
        ...albums.map(_album),
        if (albums.length == 200)
          NetworkEntry(
            'subsonic/albums/${offset + 200}/',
            'More albums',
            directory: true,
          ),
      ];
    }
    if (segments.length != 4 ||
        segments.first != 'subsonic' ||
        segments.last.isNotEmpty) {
      throw const FormatException('Invalid Subsonic folder');
    }
    final id = _decodeSubsonicId(segments[2]);
    if (segments[1] == 'artist') {
      final artist = _subsonicMap(
        (await request('getArtist', {'id': id}))['artist'],
      );
      return _subsonicList(artist['album']).map(_album).toList();
    }
    if (segments[1] == 'album') {
      return (await _songs(id)).map((song) => song.entry).toList();
    }
    throw const FormatException('Invalid Subsonic folder');
  }

  Future<List<Map<String, dynamic>>> _albums(int offset) async =>
      _albumPage(await _albumList(offset));

  Future<Map<String, dynamic>> _albumList(int offset) => request(
    'getAlbumList2',
    {'type': 'alphabeticalByName', 'size': '200', 'offset': '$offset'},
  );

  static List<Map<String, dynamic>> _albumPage(Map<String, dynamic> response) =>
      _subsonicList(_subsonicMap(response['albumList2'])['album']);

  Future<List<SubsonicSong>> _songs(String albumId) async => _subsonicList(
    _subsonicMap((await request('getAlbum', {'id': albumId}))['album'])['song'],
  ).where((song) => song['isVideo'] != true).map(SubsonicSong.new).toList();

  Future<List<NetworkEntry>> search(String query) async {
    final result = _subsonicMap(
      (await request('search3', {
        'query': query.trim(),
        'artistCount': '30',
        'albumCount': '50',
        'songCount': '200',
      }))['searchResult3'],
    );
    return [
      ..._subsonicList(result['artist']).map(_artist),
      ..._subsonicList(result['album']).map(_album),
      ..._subsonicList(result['song'])
          .where((song) => song['isVideo'] != true)
          .map((song) => SubsonicSong(song).entry),
    ];
  }

  Future<SubsonicSong> song(String path) async {
    _subsonicMediaTarget(connection, path);
    if (!path.startsWith('subsonic/song/')) {
      throw const FormatException('Expected a Subsonic song');
    }
    final id = _decodeSubsonicId(path.split('/').last.split('.').first);
    return SubsonicSong(
      _subsonicMap((await request('getSong', {'id': id}))['song']),
    );
  }

  /// The lyrics of [song] from the OpenSubsonic songLyrics extension, as
  /// LRC or plain text; empty when the server has none. A Mornye desktop
  /// also sends the stored text (`mornyeRaw`), which keeps word timing.
  /// Throws when the server lacks the extension.
  Future<String> lyrics(SubsonicSong song) async {
    final enhanced = await _supportsSongLyricsV2();
    final result = await request('getLyricsBySongId', {
      'id': song.id,
      if (enhanced) 'enhanced': 'true',
    });
    final entries = _subsonicList(
      _subsonicMap(result['lyricsList'])['structuredLyrics'],
    );
    for (final entry in entries) {
      if (entry['mornyeRaw'] case final String raw when raw.trim().isNotEmpty) {
        return raw;
      }
    }
    final main = entries.where((entry) => (entry['kind'] ?? 'main') == 'main');
    final entry =
        main.where((entry) => entry['synced'] == true).firstOrNull ??
        main.firstOrNull;
    if (entry == null) return '';
    final lines = _subsonicList(entry['line']);
    if (entry['synced'] != true) {
      return lines.map((line) => _subsonicText(line, 'value')).join('\n');
    }
    // A positive offset shows the lines sooner.
    final offset = (entry['offset'] as num?)?.toInt() ?? 0;
    final cueLines = enhanced
        ? _subsonicList(entry['cueLine'])
        : const <Map<String, dynamic>>[];
    // Several cueLines may share a line index (one per agent or layer). The
    // single-voice view keeps the one that holds the whole line, else the
    // first one without an agent, else the first.
    final cuesByIndex = <int, Map<String, dynamic>>{};
    int rank(Map<String, dynamic> cueLine, int index) {
      final line = index < lines.length ? lines[index] : null;
      if (line != null && cueLine['value'] == _subsonicText(line, 'value')) {
        return 2;
      }
      return cueLine['agentId'] == null ? 1 : 0;
    }

    for (final cueLine in cueLines) {
      if (cueLine['index'] case final num rawIndex) {
        final index = rawIndex.toInt();
        final kept = cuesByIndex[index];
        if (kept == null || rank(cueLine, index) > rank(kept, index)) {
          cuesByIndex[index] = cueLine;
        }
      }
    }
    return [
      for (var index = 0; index < lines.length; index++)
        if (_syncedLyricsLine(
              lines[index],
              cuesByIndex[index],
              offset: offset,
              nextStart: index + 1 < lines.length
                  ? _lyricsLineStart(lines[index + 1], cuesByIndex[index + 1])
                  : null,
            )
            case final String lyricLine)
          lyricLine,
    ].join('\n');
  }

  /// Whether the server lists songLyrics version 2. Only a definite answer
  /// is kept; a failed check counts as "no" for this call and is retried by
  /// the next one, so a transient network error never disables it for good.
  Future<bool> _supportsSongLyricsV2() async {
    if (_songLyricsV2 case final known?) return known;
    final check = _songLyricsV2Check ??= _checkSongLyricsV2();
    try {
      final known = await check;
      if (known != null) _songLyricsV2 = known;
      return known ?? false;
    } finally {
      if (identical(_songLyricsV2Check, check)) _songLyricsV2Check = null;
    }
  }

  /// True or false when the server answered; null when the check failed.
  Future<bool?> _checkSongLyricsV2() async {
    try {
      final response = await request('getOpenSubsonicExtensions');
      final extensions = _subsonicList(response['openSubsonicExtensions']);
      return extensions.any((extension) {
        if (extension['name'] != 'songLyrics') return false;
        final versions = extension['versions'];
        return versions is List && versions.any((version) => version == 2);
      });
    } on SubsonicException {
      // The server answered: it has no OpenSubsonic extensions endpoint.
      return false;
    } on HttpException catch (error) {
      // A 4xx other than a timeout or rate limit is the server's answer too;
      // asking again before every lyrics request would only slow them down.
      final status = RegExp(
        r'^Server returned (\d{3})$',
      ).firstMatch(error.message)?.group(1);
      final code = status == null ? null : int.parse(status);
      if (code != null &&
          code >= 400 &&
          code < 500 &&
          code != 408 &&
          code != 429) {
        return false;
      }
      return null;
    } on Object {
      return null;
    }
  }

  static String? _syncedLyricsLine(
    Map<String, dynamic> line,
    Map<String, dynamic>? cueLine, {
    required int offset,
    required int? nextStart,
  }) {
    final start = line['start'] is num
        ? (line['start'] as num).toInt()
        : cueLine?['start'] is num
        ? (cueLine!['start'] as num).toInt()
        : null;
    if (start == null) return null;
    final lineValue = _subsonicText(line, 'value');
    final cueValue = cueLine?['value'];
    // Cue offsets count bytes of the cueLine's own text. A cueLine that holds
    // only one voice of the line would hide the others, so the whole line is
    // shown without word timing instead.
    final cues =
        cueValue is String && (lineValue.isEmpty || cueValue == lineValue)
        ? cueLine
        : null;
    final value = cues == null ? lineValue : cueValue as String;
    final lineEnd = line['end'];
    final body = cues == null
        ? null
        : _enhancedCueText(
            cues,
            value,
            offset: offset,
            nextStart: lineEnd is num ? lineEnd.toInt() : nextStart,
          );
    return '[${_lrcTime(start - offset)}]${body ?? value}';
  }

  static String? _enhancedCueText(
    Map<String, dynamic> cueLine,
    String value, {
    required int offset,
    required int? nextStart,
  }) {
    final rawCues = cueLine['cue'];
    if (rawCues is! List || rawCues.isEmpty) return null;
    final bytes = utf8.encode(value);
    var previousByteEnd = 0;
    var previousUnitEnd = 0;
    final out = StringBuffer();
    try {
      for (final rawCue in rawCues) {
        if (rawCue is! Map) return null;
        final cue = Map<String, dynamic>.from(rawCue);
        final start = cue['start'];
        final byteStart = cue['byteStart'];
        final byteEnd = cue['byteEnd'];
        if (start is! num || byteStart is! num || byteEnd is! num) return null;
        final firstByte = byteStart.toInt();
        final afterLastByte = byteEnd.toInt() + 1;
        if (firstByte < previousByteEnd ||
            firstByte < 0 ||
            afterLastByte <= firstByte ||
            afterLastByte > bytes.length) {
          return null;
        }
        final firstUnit = _utf16Offset(bytes, firstByte);
        final afterLastUnit = _utf16Offset(bytes, afterLastByte);
        if (firstUnit == null || afterLastUnit == null) return null;
        out
          ..write(value.substring(previousUnitEnd, firstUnit))
          ..write('<${_enhancedLrcTime(start.toInt() - offset)}>')
          ..write(value.substring(firstUnit, afterLastUnit));
        previousByteEnd = afterLastByte;
        previousUnitEnd = afterLastUnit;
      }
      out.write(value.substring(previousUnitEnd));
      final end = cueLine['end'];
      final endMs = end is num ? end.toInt() : nextStart;
      if (endMs != null) out.write('<${_enhancedLrcTime(endMs - offset)}>');
      return out.toString();
    } on FormatException {
      return null;
    } on RangeError {
      return null;
    }
  }

  static int? _lyricsLineStart(
    Map<String, dynamic> line,
    Map<String, dynamic>? cueLine,
  ) {
    final start = line['start'] ?? cueLine?['start'];
    return start is num ? start.toInt() : null;
  }

  /// Converts a UTF-8 byte boundary to a Dart UTF-16 code-unit index. A
  /// malformed offset that splits a code point is rejected.
  static int? _utf16Offset(List<int> bytes, int byteOffset) {
    if (byteOffset < 0 || byteOffset > bytes.length) return null;
    try {
      return utf8.decode(bytes.take(byteOffset).toList()).length;
    } on FormatException {
      return null;
    }
  }

  static String _lrcTime(int milliseconds) {
    final time = milliseconds < 0 ? 0 : milliseconds;
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time ~/ 60000)}:${two(time ~/ 1000 % 60)}.${two(time % 1000 ~/ 10)}';
  }

  static String _enhancedLrcTime(int milliseconds) {
    final time = milliseconds < 0 ? 0 : milliseconds;
    String two(int value) => value.toString().padLeft(2, '0');
    String three(int value) => value.toString().padLeft(3, '0');
    return '${two(time ~/ 60000)}:${two(time ~/ 1000 % 60)}.${three(time % 1000)}';
  }

  /// Every song of the server once. A Mornye desktop (`type: "mornye"`)
  /// pages them through an empty `search3` query, which answers the same
  /// song objects as `getAlbum`; other servers are walked album by album.
  Stream<SubsonicSong> catalog({
    required Future<void> Function() checkpoint,
  }) async* {
    await checkpoint();
    final first = await _albumList(0);
    _catalogNewestFirst = first['type'] == 'mornye';
    yield* _catalogNewestFirst
        ? _searchCatalog(checkpoint)
        : _albumCatalog(first, checkpoint);
  }

  /// Whether [catalog] lists songs newest first: a Mornye desktop pages them
  /// in its export order, its Library's latest sort. Known by the first song.
  bool get catalogNewestFirst => _catalogNewestFirst;
  bool _catalogNewestFirst = false;

  Stream<SubsonicSong> _albumCatalog(
    Map<String, dynamic> first,
    Future<void> Function() checkpoint,
  ) async* {
    final albums = <String>{};
    final songs = <String>{};
    for (var offset = 0; offset <= 1000000; offset += 200) {
      if (offset > 0) await checkpoint();
      final page = offset == 0 ? _albumPage(first) : await _albums(offset);
      await checkpoint();
      final pendingIds = <String>[];
      for (final album in page) {
        final id = _subsonicText(album, 'id');
        if (id.isEmpty) throw const HttpException('Invalid Subsonic album');
        if (!albums.add(id)) continue;
        pendingIds.add(id);
      }
      const concurrency = 4;
      final inFlight =
          <
            Future<
              ({List<SubsonicSong>? songs, Object? error, StackTrace? stack})
            >
          >[];
      Future<({List<SubsonicSong>? songs, Object? error, StackTrace? stack})>
      fetchAlbum(String id) async {
        try {
          return (songs: await _songs(id), error: null, stack: null);
        } catch (error, stack) {
          return (songs: null, error: error, stack: stack);
        }
      }

      var nextIndex = 0;
      while (nextIndex < pendingIds.length && inFlight.length < concurrency) {
        inFlight.add(fetchAlbum(pendingIds[nextIndex++]));
      }
      while (inFlight.isNotEmpty) {
        await checkpoint();
        final next = inFlight.removeAt(0);
        if (nextIndex < pendingIds.length) {
          inFlight.add(fetchAlbum(pendingIds[nextIndex++]));
        }
        final result = await next;
        if (result.error != null) {
          Error.throwWithStackTrace(result.error!, result.stack!);
        }
        for (final song in result.songs!) {
          await checkpoint();
          if (songs.add(song.id)) yield song;
          if (songs.length > 500000) {
            throw const HttpException('Subsonic library is too large');
          }
        }
      }
      if (page.length < 200) return;
      if (pendingIds.isEmpty) {
        throw const HttpException('Subsonic pagination did not advance');
      }
    }
    throw const HttpException('Subsonic library is too large');
  }

  Stream<SubsonicSong> _searchCatalog(
    Future<void> Function() checkpoint,
  ) async* {
    final songs = <String>{};
    final videos = <String>{};
    var offset = 0;
    while (offset <= 1000000) {
      await checkpoint();
      final page = _subsonicList(
        _subsonicMap(
          (await request('search3', {
            'query': '',
            'artistCount': '0',
            'albumCount': '0',
            'songCount': '500',
            'songOffset': '$offset',
          }))['searchResult3'],
        )['song'],
      );
      await checkpoint();
      // A server may cap pages below songCount, so only an empty page ends.
      if (page.isEmpty) return;
      var advanced = false;
      for (final value in page) {
        await checkpoint();
        if (value['isVideo'] == true) {
          advanced |= videos.add(_subsonicText(value, 'id'));
          continue;
        }
        final song = SubsonicSong(value);
        if (!songs.add(song.id)) continue;
        advanced = true;
        yield song;
        if (songs.length > 500000) {
          throw const HttpException('Subsonic library is too large');
        }
      }
      if (!advanced) {
        throw const HttpException('Subsonic pagination did not advance');
      }
      offset += page.length;
    }
    throw const HttpException('Subsonic library is too large');
  }

  Future<String?> cachedCover(
    SubsonicSong song,
    Directory directory, {
    bool refresh = false,
  }) async {
    if (song.coverId.isEmpty) return null;
    await directory.create(recursive: true);
    final hash = sha256.convert(
      utf8.encode('${connection.id}/${song.coverId}'),
    );
    final base = File('${directory.path}/subsonic_$hash.image');
    final current = File('${base.path}.current');
    var target = base;
    try {
      final name = await current.readAsString();
      final prefix = 'subsonic_${hash}_';
      if (name.startsWith(prefix) &&
          name.endsWith('.image') &&
          RegExp(
            r'^[a-f0-9]{48}$',
          ).hasMatch(name.substring(prefix.length, name.length - 6))) {
        target = File('${directory.path}/$name');
      }
    } on FileSystemException {
      // Older caches have only the original image path.
    }
    final stat = await target.stat();
    final published = stat.type == FileSystemEntityType.file;
    if (!refresh &&
        published &&
        stat.size > 0 &&
        DateTime.now().difference(stat.modified) < const Duration(days: 1)) {
      return target.path;
    }
    final staged = File('${base.path}.${NetworkStorageService.newId()}.tmp');
    File? pointer;
    try {
      final etag = !refresh && published && stat.size > 0
          ? await _storedEtag(target, stat.size)
          : null;
      final fetched = await _protectTransport(
        () => _saveCover(song, staged, etag: etag),
      );
      if (fetched.unchanged ||
          (published && await _sameBytes(staged, target))) {
        // Unchanged artwork keeps its path, so decoded sizes stay valid.
        try {
          await target.setLastModified(DateTime.now());
        } on FileSystemException {
          // A 304 cannot restore an image removed since the check.
          if (fetched.unchanged && !await target.exists()) rethrow;
          // The next lookup asks the server again.
        }
        if (!fetched.unchanged) {
          await _storeEtag(target, fetched.etag, fetched.size);
        }
        return target.path;
      }
      if (published || target.path != base.path) {
        // A new path invalidates every decoded size of the old artwork.
        // Existing Library rows keep their old image until the scan commits.
        final name = 'subsonic_${hash}_${NetworkStorageService.newId()}.image';
        target = File('${directory.path}/$name');
        await staged.rename(target.path);
        await _storeEtag(target, fetched.etag, fetched.size);
        pointer = File('${current.path}.${NetworkStorageService.newId()}.tmp');
        await pointer.writeAsString(name, flush: true);
        await pointer.rename(current.path);
      } else {
        await staged.rename(target.path);
        await _storeEtag(target, fetched.etag, fetched.size);
      }
      return target.path;
    } finally {
      if (await staged.exists()) await staged.delete();
      if (pointer != null && await pointer.exists()) await pointer.delete();
    }
  }

  static Future<bool> _sameBytes(File a, File b) async =>
      await a.length() == await b.length() &&
      listEquals(await a.readAsBytes(), await b.readAsBytes());

  static final _etag = RegExp(r'^[\x21-\x7e]{1,512}$');

  /// The ETag the server sent with [image], kept in `<image>.etag` with the
  /// image length; null when unknown or when the image changed since.
  static Future<String?> _storedEtag(File image, int size) async {
    try {
      if ((await File('${image.path}.etag').readAsString()).split('\n') case [
        final etag,
        final length,
      ] when length == '$size' && _etag.hasMatch(etag)) {
        return etag;
      }
    } on FileSystemException {
      // Older caches and servers without ETags keep no validator.
    } on FormatException {
      // An unreadable validator is ignored like a missing one.
    }
    return null;
  }

  static Future<void> _storeEtag(File image, String? etag, int size) async {
    final validator = File('${image.path}.etag');
    try {
      if (etag == null || !_etag.hasMatch(etag)) {
        if (await validator.exists()) await validator.delete();
        return;
      }
      final staged = File(
        '${validator.path}.${NetworkStorageService.newId()}.tmp',
      );
      try {
        await staged.writeAsString('$etag\n$size');
        await staged.rename(validator.path);
      } finally {
        if (await staged.exists()) await staged.delete();
      }
    } on FileSystemException {
      // Without a validator the next check downloads the image again.
    }
  }

  /// Saves the original file of the song [id] (the `download` method) to
  /// [output]. [progress] receives the bytes written and the size the server
  /// announced; [checkpoint] may throw between chunks to cancel.
  Future<void> download(
    String id,
    File output, {
    void Function()? checkpoint,
    void Function(int received, int? total)? progress,
  }) => _protectTransport(
    () => _download(id, output, checkpoint: checkpoint, progress: progress),
  );

  Future<void> _download(
    String id,
    File output, {
    void Function()? checkpoint,
    void Function(int received, int? total)? progress,
  }) async {
    if (_closed) throw StateError('Subsonic request cancelled');
    final response = await _storage._request(
      _http,
      connection,
      'GET',
      _subsonicTarget(connection, 'download', {'id': id}),
    );
    if (response.statusCode != 200 ||
        const {
          'application/json',
          'application/xml',
          'text/xml',
        }.contains(response.headers.contentType?.mimeType)) {
      await _storage._discardResponse(response);
      throw HttpException(
        response.statusCode == 200
            ? 'Subsonic media unavailable'
            : 'Server returned ${response.statusCode}',
      );
    }
    await _writeDownload(
      response,
      output,
      from: 0,
      total: response.contentLength >= 0 ? response.contentLength : null,
      checkpoint: checkpoint,
      progress: progress,
    );
  }

  /// How long the computer may take to prove a joined file: it reads all of
  /// it first, from a slow disk perhaps.
  static const proofTimeout = Duration(minutes: 10);

  /// [download] into [output] that goes on from the bytes [output] holds
  /// when [validator], the strong `ETag` they came with, still names the
  /// server's file of [total] bytes (`Range` with `If-Range`, Link contract
  /// 13.9). Any other answer starts the file over. A joined file is then
  /// proven in a request of its own, the last byte with the server's
  /// `Repr-Digest`, within [proofTimeout]; one that is not comes again
  /// whole, and a held file of [total] bytes only waits for its proof.
  /// [onStart] hears the `ETag` (null when weak or missing) and size of the
  /// file before its bytes are written, and after the bytes of another
  /// version are gone. [onRangeUnanswered] hears when a request for the
  /// held bytes, asked at the time it gets, went out and got no answer in
  /// time; a connection that failed or did not open in time is not that.
  Future<void> downloadResuming(
    String id,
    File output, {
    required String? validator,
    int? total,
    required Future<void> Function(String? validator, int? total) onStart,
    Future<void> Function(DateTime asked)? onRangeUnanswered,
    void Function()? checkpoint,
    void Function(int received, int? total)? progress,
  }) => _protectTransport(
    () => _downloadResuming(
      id,
      output,
      validator: validator,
      total: total,
      onStart: onStart,
      onRangeUnanswered: onRangeUnanswered,
      checkpoint: checkpoint,
      progress: progress,
    ),
  );

  Future<void> _downloadResuming(
    String id,
    File output, {
    required String? validator,
    required int? total,
    required Future<void> Function(String? validator, int? total) onStart,
    required Future<void> Function(DateTime asked)? onRangeUnanswered,
    void Function()? checkpoint,
    void Function(int received, int? total)? progress,
  }) async {
    if (_closed) throw StateError('Subsonic request cancelled');
    var held = validator != null && await output.exists()
        ? await output.length()
        : 0;
    while (true) {
      // All there from an earlier try whose proof did not come back.
      if (held > 0 && held == total) {
        if (await _proves(id, output, validator!, total!, onRangeUnanswered)) {
          return;
        }
        NetworkStorageService._log.w(
          'A resumed Subsonic download did not match; fetching it whole',
        );
        held = 0;
        continue;
      }
      final HttpClientResponse response;
      final asked = DateTime.now();
      try {
        response = await _storage._request(
          _http,
          connection,
          'GET',
          _subsonicTarget(connection, 'download', {'id': id}),
          range: held > 0 ? 'bytes=$held-' : null,
          headers: {if (held > 0) HttpHeaders.ifRangeHeader: validator!},
        );
      } on _UnansweredException {
        if (held > 0) await onRangeUnanswered?.call(asked);
        rethrow;
      }
      final media = !const {
        'application/json',
        'application/xml',
        'text/xml',
      }.contains(response.headers.contentType?.mimeType);
      final etag = response.headers.value(HttpHeaders.etagHeader);
      final tag = etag != null && etag.startsWith('"') ? etag : null;
      if (held > 0 && media && response.statusCode == 206) {
        final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(
          response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
        );
        final start = int.tryParse(range?.group(1) ?? '');
        final end = int.tryParse(range?.group(2) ?? '');
        final size = int.tryParse(range?.group(3) ?? '');
        // Only the rest of the same version joins the bytes held.
        if (tag == validator &&
            start == held &&
            size != null &&
            end == size - 1) {
          await _writeDownload(
            response,
            output,
            from: held,
            total: size,
            validator: tag,
            onStart: onStart,
            checkpoint: checkpoint,
            progress: progress,
          );
          // A file joined from two downloads counts once proven whole;
          // otherwise it comes again in one piece.
          held = size;
          total = size;
          continue;
        }
      }
      if (held > 0 &&
          (response.statusCode == 206 || response.statusCode == 416)) {
        await _storage._discardResponse(response);
        held = 0;
        continue;
      }
      if (response.statusCode != 200 || !media) {
        await _storage._discardResponse(response);
        throw HttpException(
          response.statusCode == 200
              ? 'Subsonic media unavailable'
              : 'Server returned ${response.statusCode}',
        );
      }
      return _writeDownload(
        response,
        output,
        from: 0,
        total: response.contentLength >= 0 ? response.contentLength : null,
        validator: tag,
        onStart: onStart,
        checkpoint: checkpoint,
        progress: progress,
      );
    }
  }

  /// Writes [response] into [output] after its first [from] bytes, which
  /// it keeps, and checks that the file came whole.
  Future<void> _writeDownload(
    HttpClientResponse response,
    File output, {
    required int from,
    required int? total,
    String? validator,
    Future<void> Function(String? validator, int? total)? onStart,
    void Function()? checkpoint,
    void Function(int received, int? total)? progress,
  }) async {
    // The old bytes go before a record names the new version.
    if (from == 0 && onStart != null) {
      await output.writeAsBytes(const [], flush: true);
    }
    await onStart?.call(validator, total);
    final writer = output.openWrite(
      mode: from > 0 || onStart != null
          ? FileMode.writeOnlyAppend
          : FileMode.write,
    );
    // Progress comes with the bytes of this answer, not the ones held.
    var received = from;
    try {
      // Let file writes pause the HTTP stream instead of queueing the entire
      // download in the sink when storage is slower than the connection.
      await writer.addStream(
        response.timeout(NetworkStorageService.timeout).map((chunk) {
          if (_closed) throw StateError('Subsonic request cancelled');
          checkpoint?.call();
          received += chunk.length;
          progress?.call(received, total);
          return chunk;
        }),
      );
    } on Object {
      // The failed stream may have closed the file already; that error must
      // not hide why the download stopped.
      await writer.close().catchError((Object _) => null);
      rethrow;
    }
    await writer.close();
    if (total != null && received != total) {
      throw const HttpException('Subsonic download ended early');
    }
  }

  /// The SHA-256 in a `Repr-Digest` value (RFC 9530), base64 as sent.
  static String? _sha256OfReprDigest(String? header) {
    for (final item in (header ?? '').split(',')) {
      final at = item.indexOf('=');
      if (at < 0 || item.substring(0, at).trim().toLowerCase() != 'sha-256') {
        continue;
      }
      final value = item.substring(at + 1).trim();
      if (value.length > 2 && value.startsWith(':') && value.endsWith(':')) {
        return value.substring(1, value.length - 1);
      }
    }
    return null;
  }

  /// Whether [output], [total] bytes held as [validator], is the server's
  /// file: asks for its last byte with the digest of all of it, which may
  /// take the server [proofTimeout], and hashes [output] meanwhile off this
  /// isolate. [onUnanswered] hears of a request that got no answer in time.
  Future<bool> _proves(
    String id,
    File output,
    String validator,
    int total,
    Future<void> Function(DateTime asked)? onUnanswered,
  ) async {
    final local = compute(_sha256OfPath, output.path);
    local.ignore();
    final HttpClientResponse response;
    final asked = DateTime.now();
    try {
      response = await _storage._request(
        _http,
        connection,
        'GET',
        _subsonicTarget(connection, 'download', {'id': id}),
        range: 'bytes=${total - 1}-',
        headers: {
          HttpHeaders.ifRangeHeader: validator,
          'want-repr-digest': 'sha-256=1',
        },
        answerTimeout: proofTimeout,
      );
    } on _UnansweredException {
      await onUnanswered?.call(asked);
      rethrow;
    }
    final digest = _sha256OfReprDigest(response.headers.value('repr-digest'));
    final same =
        response.statusCode == 206 &&
        response.headers.value(HttpHeaders.etagHeader) == validator &&
        response.headers.value(HttpHeaders.contentRangeHeader) ==
            'bytes ${total - 1}-${total - 1}/$total';
    // One byte, or the whole of another version: not read.
    await _storage._discardResponse(response);
    return same && digest != null && digest == await local;
  }

  /// Saves the artwork of [song] to [output] and returns the ETag the server
  /// sent with it. With [etag], a server that still has that image answers
  /// 304 instead and nothing is written ([unchanged]).
  Future<({bool unchanged, String? etag, int size})> _saveCover(
    SubsonicSong song,
    File output, {
    String? etag,
  }) async {
    if (song.coverPath == null) return (unchanged: false, etag: null, size: 0);
    final response = await _storage._request(
      _http,
      connection,
      'GET',
      _subsonicMediaTarget(connection, song.coverPath!),
      headers: {HttpHeaders.ifNoneMatchHeader: ?etag},
    );
    if (etag != null && response.statusCode == 304) {
      await response.drain<void>().timeout(NetworkStorageService.timeout);
      return (unchanged: true, etag: etag, size: 0);
    }
    if (response.statusCode != 200 ||
        !(response.headers.contentType?.mimeType.startsWith('image/') ??
            false)) {
      await _storage._discardResponse(response);
      throw const HttpException('Subsonic artwork unavailable');
    }
    final writer = output.openWrite();
    var size = 0;
    try {
      await for (final chunk in response.timeout(
        NetworkStorageService.timeout,
      )) {
        size += chunk.length;
        if (size > NetworkStorageService.maxCoverBytes) {
          throw const HttpException('Subsonic artwork is too large');
        }
        writer.add(chunk);
      }
      if (size == 0) throw const HttpException('Subsonic artwork is empty');
    } finally {
      await writer.close();
    }
    final tags = response.headers[HttpHeaders.etagHeader];
    return (
      unchanged: false,
      etag: tags != null && tags.length == 1 ? tags.single : null,
      size: size,
    );
  }
}
