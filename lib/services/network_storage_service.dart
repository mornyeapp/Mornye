import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:dart_smb2/dart_smb2.dart' show Smb2DirEntry, Smb2Exception;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:html/parser.dart' as html;
import 'package:mornye/services/link/link_protocol.dart'
    show isLinkPhoneSourceId;
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/services/network_certificate.dart';
import 'package:mornye/services/network_smb_client.dart';
import 'package:mornye/services/network_stream_quality.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/secure_storage_options.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/utils/logger.dart';
import 'package:xml/xml.dart';

part 'network_storage_upload.dart';
part 'network_storage_delete.dart';
part 'network_storage_edit.dart';
part 'network_storage_subsonic.dart';
part 'network_storage_download.dart';

typedef _SmbListingInput = ({
  List<({String name, bool directory, int size, int modifiedTime})> files,
  String path,
});

typedef _NetworkRoute = ({String id, String path, int kbps});

/// A file under a connection opened for one read: the status and headers a
/// proxy answers with and the `bytes` of a GET. Read `bytes` or call
/// `discard`, then `close`.
typedef _NetworkRead = ({
  int status,
  Map<String, String> headers,
  Stream<List<int>> bytes,
  Future<void> Function() discard,
  Future<void> Function() close,
});

List<NetworkEntry> _prepareSmbListingInBackground(_SmbListingInput input) =>
    NetworkStorageService._sorted([
      for (final file in input.files)
        if (file.name != '.' && file.name != '..')
          NetworkEntry(
            '${input.path}${file.name}${file.directory ? '/' : ''}',
            file.name,
            directory: file.directory,
            size: file.size,
            modifiedTime: file.modifiedTime,
          ),
    ]);

List<NetworkEntry> _parseNetworkListingInBackground(
  Map<String, dynamic> request,
) {
  final connection = NetworkConnection(
    id: 'listing',
    name: 'listing',
    protocol: NetworkProtocol.values.byName(request['protocol'] as String),
    address: request['address'] as String,
  );
  return NetworkStorageService.parseListing(
    connection,
    request['path'] as String,
    utf8.decode(request['bytes'] as Uint8List, allowMalformed: true),
  );
}

List<NetworkEntry> _hydrateNetworkEntriesInBackground(List<dynamic> entries) =>
    [
      for (final raw in entries)
        NetworkEntry(
          (raw as Map)['path'] as String,
          raw['name'] as String,
          directory: raw['directory'] as bool,
          size: (raw['size'] as num?)?.toInt(),
          modifiedTime: (raw['modifiedTime'] as num?)?.toInt(),
          etag: raw['etag'] as String?,
        ),
    ];

enum NetworkProtocol { smb, webdav, http, subsonic }

class NetworkListingException extends HttpException {
  const NetworkListingException()
    : super('Server folder listing could not be read');
}

enum SubsonicAuth { saltedToken, password, apiKey }

class NetworkConnection {
  const NetworkConnection({
    required this.id,
    required this.name,
    required this.protocol,
    required this.address,
    this.username = '',
    this.password = '',
    this.domain = '',
    this.trustedCertificateSha256,
    this.onlyTrustedCertificate = false,
    this.subsonicAuth = SubsonicAuth.saltedToken,
    this.apiKey = '',
    this.smbEncrypt = false,
    this.streamWifiKbps = 0,
    this.streamMobileKbps = 0,
  });
  final String id, name, address, username, password, domain;

  /// Subsonic only: the most a song streams at, in kb/s, on Wi-Fi and on
  /// mobile data (network_stream_quality.dart); 0 plays it as stored.
  final int streamWifiKbps, streamMobileKbps;

  int streamKbps({required bool mobile}) => protocol == NetworkProtocol.subsonic
      ? (mobile ? streamMobileKbps : streamWifiKbps)
      : 0;

  NetworkConnection copyWith({
    String? address,
    String? name,
    String? apiKey,
    String? Function()? trustedCertificateSha256,
    bool? onlyTrustedCertificate,
    int? streamWifiKbps,
    int? streamMobileKbps,
  }) => NetworkConnection(
    id: id,
    name: name ?? this.name,
    protocol: protocol,
    address: address ?? this.address,
    username: username,
    password: password,
    domain: domain,
    trustedCertificateSha256: trustedCertificateSha256 != null
        ? trustedCertificateSha256()
        : this.trustedCertificateSha256,
    onlyTrustedCertificate:
        onlyTrustedCertificate ?? this.onlyTrustedCertificate,
    subsonicAuth: subsonicAuth,
    apiKey: apiKey ?? this.apiKey,
    smbEncrypt: smbEncrypt,
    streamWifiKbps: streamWifiKbps ?? this.streamWifiKbps,
    streamMobileKbps: streamMobileKbps ?? this.streamMobileKbps,
  );

  final NetworkProtocol protocol;

  /// SMB only: require SMB3 encryption for the session.
  final bool smbEncrypt;
  final String? trustedCertificateSha256;

  /// Refuses every certificate but [trustedCertificateSha256], publicly
  /// trusted ones too: a paired computer keeps the one it was paired with.
  final bool onlyTrustedCertificate;
  final SubsonicAuth subsonicAuth;
  final String apiKey;
  bool get writable =>
      protocol == NetworkProtocol.smb || protocol == NetworkProtocol.webdav;
  Uri get root => Uri.parse(address);
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol.name,
    'address': address,
    'username': username,
    'password': password,
    'domain': domain,
    if (protocol == NetworkProtocol.smb && smbEncrypt) 'smbEncrypt': true,
    if (protocol == NetworkProtocol.subsonic) ...{
      'subsonicAuth': subsonicAuth.name,
      'apiKey': apiKey,
      if (streamWifiKbps > 0) 'streamWifiKbps': streamWifiKbps,
      if (streamMobileKbps > 0) 'streamMobileKbps': streamMobileKbps,
    },
    if (trustedCertificateSha256 != null)
      'trustedCertificateSha256': trustedCertificateSha256,
    if (onlyTrustedCertificate) 'onlyTrustedCertificate': true,
  };
  factory NetworkConnection.fromJson(Map<String, dynamic> json) =>
      NetworkConnection(
        id: json['id'] as String,
        name: json['name'] as String,
        protocol: NetworkProtocol.values.byName(json['protocol'] as String),
        address: json['address'] as String,
        username: json['username'] as String? ?? '',
        password: json['password'] as String? ?? '',
        domain: json['domain'] as String? ?? '',
        trustedCertificateSha256: json['trustedCertificateSha256'] as String?,
        onlyTrustedCertificate:
            json['onlyTrustedCertificate'] as bool? ?? false,
        subsonicAuth: SubsonicAuth.values.byName(
          json['subsonicAuth'] as String? ?? 'saltedToken',
        ),
        apiKey: json['apiKey'] as String? ?? '',
        smbEncrypt: json['smbEncrypt'] as bool? ?? false,
        streamWifiKbps: _kbps(json['streamWifiKbps']),
        streamMobileKbps: _kbps(json['streamMobileKbps']),
      );

  static int _kbps(Object? value) =>
      value is int && networkStreamBitrates.contains(value) ? value : 0;

  void validate() {
    if (!RegExp(r'^[a-z0-9_-]+$').hasMatch(id) ||
        name.trim().isEmpty ||
        root.host.isEmpty ||
        root.userInfo.isNotEmpty ||
        root.hasFragment ||
        root.pathSegments.any((s) => s == '..') ||
        (root.hasQuery && protocol != NetworkProtocol.http) ||
        (protocol == NetworkProtocol.smb
            ? root.scheme != 'smb' ||
                  (root.hasPort && (root.port < 1 || root.port > 65535))
            : !['http', 'https'].contains(root.scheme))) {
      throw const FormatException('Invalid network address');
    }
  }
}

class NetworkEntry {
  const NetworkEntry(
    this.path,
    this.name, {
    this.directory = false,
    this.size,
    this.modifiedTime,
    this.etag,
    this.song,
  });
  final String path, name;
  final bool directory;
  final int? size;
  final int? modifiedTime;
  final String? etag;
  final SubsonicSong? song;
  String get extension => song?.format ?? name.split('.').last.toLowerCase();
  bool get audio =>
      !directory &&
      (song != null ||
          const {
            'flac',
            'mp3',
            'm4a',
            'mp4',
            'aac',
            'adts',
            'ac3',
            'ec3',
            'eac3',
            'ac4',
            'ogg',
            'oga',
            'opus',
            'wav',
            'wave',
            'aiff',
            'aif',
            'aifc',
            'alac',
            'dsf',
            'dff',
          }.contains(extension));
}

/// Paths remain relative to the selected root, never credential-bearing URLs.
String networkPath(String path) {
  if (path.startsWith('/') ||
      path.contains('\\') ||
      path.split('/').any((part) => part == '..' || part == '.') ||
      path.contains('\u0000')) {
    throw const FormatException('Invalid network path');
  }
  return path;
}

Uri networkTarget(NetworkConnection connection, String path) {
  networkPath(path);
  final root = connection.root;
  if (path.isEmpty) return root;
  final segments = [...root.pathSegments];
  if (segments.isNotEmpty && segments.last.isEmpty) segments.removeLast();
  return Uri(
    scheme: root.scheme,
    host: root.host,
    port: root.hasPort ? root.port : null,
    pathSegments: [...segments, ...path.split('/')],
  );
}

/// Inclusive byte range; a null header means the entire representation.
({int start, int end}) networkByteRange(String? header, int size) {
  if (header == null) return (start: 0, end: size - 1);
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header);
  if (match == null || size <= 0 || (match[1]!.isEmpty && match[2]!.isEmpty)) {
    throw const FormatException('Invalid range');
  }
  final suffix = match[1]!.isEmpty;
  final start = suffix
      ? max(0, size - int.parse(match[2]!))
      : int.parse(match[1]!);
  final end = suffix || match[2]!.isEmpty
      ? size - 1
      : min(size - 1, int.parse(match[2]!));
  if (start >= size || start > end) {
    throw const FormatException('Invalid range');
  }
  return (start: start, end: end);
}

/// Bytes [start] to [end] (inclusive) of a whole representation's [bytes].
/// Stops reading [bytes] after [end].
Stream<List<int>> networkByteWindow(
  Stream<List<int>> bytes,
  int start,
  int end,
) async* {
  var offset = 0;
  await for (final chunk in bytes) {
    final from = max(0, start - offset);
    final to = min(chunk.length, end + 1 - offset);
    if (from < to) {
      yield from == 0 && to == chunk.length ? chunk : chunk.sublist(from, to);
    }
    offset += chunk.length;
    if (offset > end) break;
  }
}

/// One song of a [NetworkVirtualSources] host for a Library scan: its
/// `path` under the host, its `tags` (the keys
/// [NetworkVirtualSources.metadata] answers), its local cover file and file
/// details when known.
typedef NetworkVirtualSong = ({
  String path,
  Map<String, dynamic> tags,
  String? coverPath,
  int? size,
  int? modifiedTime,
});

/// `network://` hosts that are not saved connections, such as a paired
/// phone's songs on the Mornye Link desktop. Their owner installs them as
/// [NetworkStorageService.virtualSources]; Library scans, playback and tag
/// reads of a host they own go to them. Saved connection lists never show
/// them.
abstract interface class NetworkVirtualSources {
  /// Whether the `network://` host [id] is one of these sources.
  bool owns(String id);

  /// The songs a Library scan of the host [id] lists.
  Stream<NetworkVirtualSong> songs(String id);

  /// A local path or URL the player opens for [path] under [id].
  Future<String> resolve(String id, String path);

  /// The tags of [path] under [id], with the keys a network tag read
  /// answers. Answers what it knows while the song cannot be reached.
  Future<Map<String, dynamic>> metadata(String id, String path);

  /// Whether songs under the host [id] can play now.
  bool reachable(String id);
}

/// [NetworkVirtualSources] that keep local copies of the songs they play,
/// such as the songs paired phones sent the Mornye Link desktop, and fetch
/// one again once it is gone.
abstract interface class NetworkLocalCopies implements NetworkVirtualSources {
  /// An upload in this source's own received folder, whether or not its
  /// copy is still there. Does not read a file or ask the sending device.
  bool ownsCopy(String path);

  /// What plays in place of the local file [path] when it is one of these
  /// copies and gone: a path, or a URL streaming it as it arrives again.
  /// Null for another path or a copy still there; throws when it cannot be
  /// fetched.
  Future<String?> recover(String path);
}

/// Virtual sources that can delete a shared file on its owning device.
abstract interface class NetworkVirtualFileDeletion
    implements NetworkVirtualSources {
  Future<bool> canDeleteFile(String id, String path);

  /// True only after the owner confirms the file is absent.
  Future<bool> deleteFile(String id, String path);
}

/// A server's answer that the media at a network source is missing or not
/// what was asked for, such as a 404 or a song where a cover was asked.
/// Asking again soon gets the same answer.
class NetworkMediaUnavailable extends HttpException {
  const NetworkMediaUnavailable(super.message);
}

/// A request that went out got no answer in time; a connection that did not
/// open in time is a plain [TimeoutException].
class _UnansweredException extends TimeoutException {
  _UnansweredException() : super('Network response timed out');
}

class NetworkStorageService {
  static final _log = AppLogger('NetworkStorage');
  NetworkStorageService({
    Future<String?> Function()? read,
    Future<void> Function(String)? write,
    Future<void> Function(Uri)? ensureAccess,
    NetworkSmbSessions? smbSessions,
    Future<bool> Function()? mobileData,
  }) : _mobileData = mobileData ?? onMobileData,
       _read = read ?? (() => _storage.read(key: _key)),
       _write = write ?? ((value) => _storage.write(key: _key, value: value)),
       _ensureAccess = ensureAccess ?? LocalNetworkAccess.instance.ensureAccess,
       _smbSessions = smbSessions ?? NetworkSmbSessions(idle: timeout);
  static final instance = NetworkStorageService();
  static const _storage = FlutterSecureStorage(
    aOptions: secureStorageAndroidOptions,
    mOptions: secureStorageMacOsOptions,
  );
  static const _key = 'network_storage_connections_v1';
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  final Future<void> Function(Uri) _ensureAccess;
  final NetworkSmbSessions _smbSessions;

  /// Whether the device is on mobile data now, for the stream quality.
  final Future<bool> Function() _mobileData;

  /// Owners stop scans before removing the connection finishes.
  final connectionRemovals = SourceDeletionEvents();
  static const _probeTimeout = Duration(seconds: 3);
  static const _probeReuse = Duration(seconds: 10);

  /// The largest cover image [downloadCover] saves.
  static const maxCoverBytes = 16 * 1024 * 1024;

  /// Hosts that are not saved connections; set by their owner.
  NetworkVirtualSources? virtualSources;

  /// Connections known to be out of reach, with when a probe last failed.
  final _unreachable = <String, DateTime?>{};

  /// Default timeout for general network operations, listings, and downloads.
  static const timeout = Duration(seconds: 20);

  /// Maximum socket backpressure wait time per chunk during file uploads.
  /// Prevents false stall failures on slow or fluctuating mobile networks.
  static const uploadChunkTimeout = Duration(minutes: 2);

  /// Maximum wait time for the server to commit and return response headers
  /// after all upload bytes have been flushed. Accommodates slow NAS disk I/O.
  static const uploadResponseTimeout = Duration(minutes: 30);

  /// Waits between attempts to restore or clean up after a failed edit.
  static const editRecoveryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  @visibleForTesting
  static List<Duration>? debugEditRecoveryDelaysOverride;

  @visibleForTesting
  static Duration? debugTimeoutOverride;

  @visibleForTesting
  static Duration? debugUploadChunkTimeoutOverride;

  @visibleForTesting
  static Duration? debugUploadResponseTimeoutOverride;
  Future<List<NetworkConnection>>? _loading;
  List<NetworkConnection>? _connections;
  Future<HttpServer>? _server;
  Future<void> _mutation = Future.value();
  // A library scan can issue hundreds of URLs before the player seeks again.
  final _routes = <String, _NetworkRoute>{};
  final _playbackRoutes = <String, _NetworkRoute>{};
  final _readClients =
      <
        ({
          String id,
          String address,
          String username,
          String password,
          SubsonicAuth auth,
          String apiKey,
          String? certificate,
          bool onlyCertificate,
          bool playback,
        }),
        HttpClient
      >{};

  static String newId() {
    final random = Random.secure();
    return List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void> _mutate(Future<void> Function() action) {
    final result = _mutation.then((_) => action());
    _mutation = result.catchError((Object _) {});
    return result;
  }

  /// The saved connections once read, so a page can open with them.
  List<NetworkConnection>? get knownConnections => _connections;

  Future<List<NetworkConnection>> connections() async {
    if (_connections != null) return _connections!;
    return _loading ??= () async {
      try {
        final raw = await _read();
        final result = raw == null
            ? <NetworkConnection>[]
            : [
                for (final row in jsonDecode(raw) as List)
                  NetworkConnection.fromJson(
                    Map<String, dynamic>.from(row as Map),
                  ),
              ];
        _connections = List<NetworkConnection>.unmodifiable(result);
        return _connections!;
      } finally {
        _loading = null;
      }
    }();
  }

  Future<void> save(NetworkConnection connection) => _mutate(() async {
    connection.validate();
    final next = [...await connections()]
      ..removeWhere((c) => c.id == connection.id);
    next.add(connection);
    await _write(jsonEncode(next.map((c) => c.toJson()).toList()));
    _connections = List.unmodifiable(next);
    _closeReadClients(connection.id);
  });

  Future<void> remove(String id) => _mutate(() async {
    final next = [...await connections()]..removeWhere((c) => c.id == id);
    await _write(jsonEncode(next.map((c) => c.toJson()).toList()));
    _connections = List.unmodifiable(next);
    _routes.removeWhere((_, route) => route.id == id);
    _playbackRoutes.removeWhere((_, route) => route.id == id);
    _closeReadClients(id, force: true);
    await connectionRemovals.publish(id);
  });

  Future<NetworkConnection> connection(String id) async =>
      (await connections()).firstWhere(
        (c) => c.id == id,
        orElse: () => throw StateError('Network connection unavailable'),
      );

  /// Whether the `network://` [source] can play now: a host its virtual
  /// source reaches, or a saved connection not known to be out of reach.
  /// Songs of a host neither knows, such as a phone after Link stopped,
  /// cannot.
  Future<bool> reachable(String source) async {
    final host = Uri.tryParse(source)?.host ?? '';
    if (virtualFor(host) case final virtual?) return virtual.reachable(host);
    if (_unreachable.containsKey(host)) return false;
    return (await connections()).any((c) => c.id == host);
  }

  /// The [virtualSources] when they own the host [id], else null.
  NetworkVirtualSources? virtualFor(String id) {
    final sources = virtualSources;
    return sources != null && sources.owns(id) ? sources : null;
  }

  Future<void> checkUploadAccess(String folder) => _checkUploadAccess(folder);

  static String source(String id, String path) => Uri(
    scheme: 'network',
    host: id,
    pathSegments: networkPath(path).split('/'),
  ).toString();

  /// Identity of a remote file across saved connections to the same NAS root.
  /// Resolve relative paths before comparing; connection IDs are aliases, not
  /// physical storage identities. Credentials never leave this service.
  static String? physicalFileKey(
    String source,
    Map<String, NetworkConnection> connections,
  ) {
    final uri = Uri.tryParse(source);
    if (uri == null ||
        uri.scheme != 'network' ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final connection = connections[uri.host];
    if (connection == null) return null;
    try {
      connection.validate();
      final target = networkTarget(
        connection,
        networkPath(uri.pathSegments.join('/')),
      );
      // Accounts can expose different virtual trees at an identical address.
      // Keep them separate and preserve path case, including on WebDAV.
      final identity = jsonEncode([
        connection.protocol.name,
        target.host,
        connection.protocol == NetworkProtocol.smb && !target.hasPort
            ? 445
            : target.port,
        connection.username,
        connection.protocol == NetworkProtocol.subsonic
            ? connection.id
            : connection.domain,
        target.pathSegments,
      ]);
      return 'network-file:${sha256.convert(utf8.encode(identity))}';
    } on FormatException {
      return null;
    }
  }

  /// The host and path of the `network://` [source]; throws a
  /// [FormatException] for any other source.
  static ({String host, String path}) _sourceParts(String source) {
    final uri = Uri.parse(source);
    if (uri.scheme != 'network' ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const FormatException('Invalid network source');
    }
    return (host: uri.host, path: networkPath(uri.pathSegments.join('/')));
  }

  /// The saved connection [id] for a read of [path], once local network
  /// access allows its server and, when it is marked out of reach, the
  /// server answers again.
  Future<NetworkConnection> _readyConnection(String id, String path) async {
    final c = await connection(id);
    final target = networkTarget(c, path);
    await _ensureAccess(target);
    await _checkReachable(c.id, target);
    return c;
  }

  /// For local processing, stream the original NAS file straight to the
  /// caller. Other sources keep their existing playback proxy or owner.
  Future<Stream<List<int>>?> readNasFile(String source) async {
    final (:host, :path) = _sourceParts(source);
    if (virtualFor(host) != null) return null;
    final c = await connection(host);
    if (c.protocol != NetworkProtocol.smb &&
        c.protocol != NetworkProtocol.webdav) {
      return null;
    }
    return _nasBytes(host, path);
  }

  Stream<List<int>> _nasBytes(String host, String path) async* {
    final c = await _readyConnection(host, path);
    _NetworkRead? read;
    try {
      read = await _openRead(c, path);
      if (read.status != HttpStatus.ok) {
        await read.discard();
        throw HttpException('Audio server returned ${read.status}');
      }
      final length = int.tryParse(
        read.headers[HttpHeaders.contentLengthHeader] ?? '',
      );
      var received = 0;
      await for (final chunk in read.bytes) {
        received += chunk.length;
        yield chunk;
      }
      if (length != null && received != length) {
        throw const HttpException('Incomplete network audio file');
      }
    } on HttpException catch (error) {
      // Keep authenticated request URLs inside the storage service.
      throw HttpException(error.message);
    } finally {
      await read?.close();
    }
  }

  /// Saves the cover image at the `network://` [source] to [output], read
  /// over its connection directly instead of through a loopback route:
  /// Subsonic cover art, a WebDAV, HTTP or SMB file, or the local file a
  /// virtual source answers with. Throws when the cover is unavailable,
  /// empty, a text document (such as a Subsonic error), audio or video, or
  /// larger than [maxCoverBytes], with a [NetworkMediaUnavailable] when the
  /// answer will not change soon; [output] may then hold part of it, so
  /// callers write to a staged file and rename it once this returns.
  Future<void> downloadCover(String source, File output) async {
    final (:host, :path) = _sourceParts(source);
    if (virtualFor(host) case final virtual?) {
      // Virtual sources answer URLs only for songs on their way.
      final file = _localFile(await virtual.resolve(host, path));
      if (file == null) throw const HttpException('Network cover unavailable');
      return _writeCover(file.openRead(), output);
    }
    final c = await _readyConnection(host, path);
    if (c.protocol == NetworkProtocol.subsonic &&
        !path.startsWith('subsonic/cover/')) {
      throw const FormatException('Expected a Subsonic cover');
    }
    _NetworkRead? read;
    var consumed = false;
    try {
      read = await _openRead(c, path);
      final problem = _coverProblem(
        read.status,
        read.headers[HttpHeaders.contentTypeHeader]
            ?.split(';')
            .first
            .trim()
            .toLowerCase(),
        int.tryParse(read.headers[HttpHeaders.contentLengthHeader] ?? ''),
      );
      if (problem != null) throw problem;
      consumed = true;
      await _writeCover(read.bytes, output);
    } on HttpException catch (error) {
      // HttpClient exceptions can carry the credential-bearing request URI.
      if (error.uri == null) rethrow;
      throw HttpException(error.message);
    } finally {
      // An unread response would hold its pooled connection.
      if (!consumed) {
        try {
          await read?.discard();
        } catch (_) {}
      }
      try {
        await read?.close();
      } catch (_) {}
    }
  }

  /// Why a cover answer of [status], [mime] type and declared [size]
  /// cannot be saved; null when it can.
  static HttpException? _coverProblem(int status, String? mime, int? size) {
    if (status != HttpStatus.ok) {
      return status == HttpStatus.notFound || status == HttpStatus.gone
          ? NetworkMediaUnavailable('Server returned $status')
          : HttpException('Server returned $status');
    }
    if (mime != null &&
        (mime.startsWith('audio/') || mime.startsWith('video/'))) {
      return const NetworkMediaUnavailable('Network cover is not an image');
    }
    if (mime != null &&
        (mime.startsWith('text/') ||
            mime == 'application/json' ||
            mime == 'application/xml')) {
      return const HttpException('Network cover unavailable');
    }
    if (size != null && size > maxCoverBytes) {
      return const NetworkMediaUnavailable('Network cover is too large');
    }
    return null;
  }

  /// The local file a virtual source answers with: an absolute path or a
  /// `file://` URI. Null for a URL.
  static File? _localFile(String location) {
    final file = File(location);
    if (file.isAbsolute) return file;
    final uri = Uri.tryParse(location);
    if (uri == null || !uri.isScheme('file')) return null;
    try {
      return File(uri.toFilePath());
    } on UnsupportedError {
      return null;
    }
  }

  static Future<void> _writeCover(Stream<List<int>> bytes, File output) async {
    final writer = output.openWrite();
    var size = 0;
    try {
      await for (final chunk in bytes) {
        size += chunk.length;
        if (size > maxCoverBytes) {
          throw const NetworkMediaUnavailable('Network cover is too large');
        }
        writer.add(chunk);
        await writer.flush();
      }
      if (size == 0) {
        throw const NetworkMediaUnavailable('Network cover is empty');
      }
    } finally {
      await writer.close();
    }
  }

  Future<int> _streamKbps(NetworkConnection connection, String path) async {
    if (connection.protocol != NetworkProtocol.subsonic ||
        !path.startsWith('subsonic/song/')) {
      return 0;
    }
    if (connection.streamWifiKbps == connection.streamMobileKbps) {
      return connection.streamWifiKbps;
    }
    return connection.streamKbps(mobile: await _mobileData());
  }

  /// The quality a new playback of [source] would use, without opening a
  /// proxy route or contacting the server. Zero means the original file.
  Future<int> playbackKbps(String source) async {
    final (:host, :path) = _sourceParts(source);
    if (!path.startsWith('subsonic/song/') || virtualFor(host) != null) {
      return 0;
    }
    return _streamKbps(await connection(host), path);
  }

  /// A loopback URL for [source]. The player gets its own SMB or WebDAV
  /// connections and the selected Subsonic quality. Other reads get the
  /// original file.
  Future<String> resolve(String source, {bool playback = false}) async {
    final (:host, :path) = _sourceParts(source);
    if (virtualFor(host) case final virtual?) {
      return virtual.resolve(host, path);
    }
    final c = await _readyConnection(host, path);
    final pending = _server ??= _bindProxy();
    HttpServer server;
    try {
      server = await pending;
    } catch (_) {
      if (identical(_server, pending)) _server = null;
      rethrow;
    }
    // iOS closes a suspended app's listening socket without telling Dart.
    if (!await _accepts(server)) {
      if (identical(_server, pending)) {
        _log.w('Loopback proxy stopped accepting; binding it again');
        unawaited(server.close().catchError((Object _) {}));
        _server = _bindProxy();
      }
      server = await _server!;
    }
    final name = _networkFileName(c, path);
    final dot = name.lastIndexOf('.');
    var suffix = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    // A Subsonic song streams at the quality of the network it starts on;
    // its route keeps it, so a seek asks the same copy.
    final kbps = playback ? await _streamKbps(c, path) : 0;
    if (kbps > 0) {
      suffix = networkStreamSuffix(kbps: kbps, suffix: suffix);
    }
    // AVPlayer needs a file-type hint even when a NAS serves generic bytes.
    // Keep names and credentials private behind the unguessable route.
    final token = RegExp(r'^[a-z0-9]{1,10}$').hasMatch(suffix)
        ? '${newId()}.$suffix'
        : newId();
    final routes = playback ? _playbackRoutes : _routes;
    if (routes.length >= 256) routes.remove(routes.keys.first);
    routes[token] = (id: host, path: path, kbps: kbps);
    return 'http://127.0.0.1:${server.port}/$token';
  }

  Future<HttpServer> _bindProxy() =>
      HttpServer.bind(InternetAddress.loopbackIPv4, 0).then((server) {
        server.listen((request) => unawaited(_serve(request)));
        return server;
      });

  static Future<bool> _accepts(HttpServer server) async {
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        server.port,
        timeout: const Duration(seconds: 1),
      );
      socket.destroy();
      return true;
    } on IOException {
      return false;
    }
  }

  /// Marks connection [id] out of reach, as a paired Mornye Link desktop
  /// whose session cannot connect, or reachable again. Songs of a marked
  /// connection check its server briefly before playing instead of
  /// waiting [timeout] for it.
  void setReachable(String id, {required bool reachable}) {
    if (reachable) {
      _unreachable.remove(id);
    } else {
      _unreachable.putIfAbsent(id, () => null);
    }
  }

  /// Throws at once for a connection marked out of reach, unless its
  /// server accepts a connection again. A failed check is reused briefly
  /// so a song and its cover wait for one check.
  Future<void> _checkReachable(String id, Uri target) async {
    if (!_unreachable.containsKey(id) || target.port == 0) return;
    final failedAt = _unreachable[id];
    if (failedAt == null || DateTime.now().difference(failedAt) > _probeReuse) {
      try {
        final socket = await Socket.connect(
          target.host,
          target.port,
          timeout: _probeTimeout,
        );
        socket.destroy();
        _unreachable.remove(id);
        return;
      } on SocketException {
        if (!_unreachable.containsKey(id)) return;
        _unreachable[id] = DateTime.now();
      }
    }
    throw const SocketException('The server cannot be reached');
  }

  /// An SMB client for [target]: a lease on the connection's shared session
  /// for reads ([shared]), else a session of its own.
  Future<NetworkSmbClient> _smb(
    NetworkConnection c,
    Uri target, {
    bool shared = false,
    bool playback = false,
  }) async {
    await _ensureAccess(target);
    var expired = false;
    final pending = shared
        ? _smbSessions.lease(
            c.id,
            target,
            username: c.username,
            password: c.password,
            domain: c.domain,
            encrypt: c.smbEncrypt,
            timeout: timeout,
            playback: playback,
          )
        : _smbSessions.connect(
            target,
            username: c.username,
            password: c.password,
            domain: c.domain,
            encrypt: c.smbEncrypt,
            timeout: timeout,
          );
    unawaited(
      pending
          .then((smb) async {
            if (expired) await smb.close();
          })
          .catchError((Object _) {}),
    );
    return pending.timeout(
      timeout,
      onTimeout: () {
        expired = true;
        throw TimeoutException('Network connection timed out');
      },
    );
  }

  /// Without the platform's roots every certificate reaches the check in
  /// [_request], which knows the connection's own.
  HttpClient _client([NetworkConnection? connection]) =>
      HttpClient(
          context:
              connection != null &&
                  connection.onlyTrustedCertificate &&
                  connection.trustedCertificateSha256 != null
              ? SecurityContext(withTrustedRoots: false)
              : null,
        )
        ..connectionTimeout = timeout
        ..idleTimeout = timeout
        ..autoUncompress = false;

  HttpClient _readClient(
    NetworkConnection connection, {
    bool playback = false,
  }) {
    // A player seek must not queue behind a full set of WebDAV tag reads.
    // Uploads retain their own scoped client and cancellation lifecycle.
    final key = (
      id: connection.id,
      address: connection.address,
      username: connection.username,
      password: connection.password,
      auth: connection.subsonicAuth,
      apiKey: connection.apiKey,
      certificate: connection.trustedCertificateSha256,
      onlyCertificate: connection.onlyTrustedCertificate,
      playback: playback && connection.protocol == NetworkProtocol.webdav,
    );
    final client =
        _readClients.remove(key) ??
        (_client(connection)..maxConnectionsPerHost = key.playback ? 2 : 6);
    while (_readClients.length >= 8) {
      _readClients.remove(_readClients.keys.first)!.close();
    }
    _readClients[key] = client;
    return client;
  }

  void _closeReadClients(String id, {bool force = false}) {
    for (final key in _readClients.keys.where((key) => key.id == id).toList()) {
      // Edits let existing reads finish; removal aborts the old connection.
      _readClients.remove(key)!.close(force: force);
    }
    _smbSessions.retire(id);
  }

  Future<void> _discardResponse(HttpClientResponse response) =>
      response.listen((_) {}).cancel();

  Future<HttpClientResponse> _request(
    HttpClient client,
    NetworkConnection c,
    String method,
    Uri uri, {
    String? range,
    bool dav = false,
    int davDepth = 1,
    bool directoryListing = false,
    int redirects = 0,
    Map<String, String> headers = const {},
    File? upload,
    void Function()? checkpoint,
    void Function(int)? progress,
    Duration? answerTimeout,
  }) async {
    await _ensureAccess(uri);
    NetworkCertificateException? rejectedCertificate;
    client.badCertificateCallback = (certificate, host, port) {
      if (uri.scheme != 'https' ||
          uri.origin != c.root.origin ||
          host != c.root.host ||
          port != c.root.port) {
        return false;
      }
      final presented = NetworkCertificateException.fromCertificate(
        uri,
        certificate,
      );
      if (c.trustedCertificateSha256 == presented.fingerprint) return true;
      rejectedCertificate = presented;
      return false;
    };
    final HttpClientRequest request;
    try {
      var expired = false;
      final opening = client.openUrl(method, uri).then((request) {
        if (expired) request.abort();
        return request;
      });
      request = await opening.timeout(
        timeout,
        onTimeout: () {
          expired = true;
          throw TimeoutException('Network connection timed out');
        },
      );
    } on HandshakeException {
      if (rejectedCertificate != null) throw rejectedCertificate!;
      rethrow;
    }
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (c.protocol != NetworkProtocol.subsonic &&
        (c.username.isNotEmpty || c.password.isNotEmpty)) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Basic ${base64Encode(utf8.encode('${c.username}:${c.password}'))}',
      );
    }
    if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
    headers.forEach(request.headers.set);
    if (upload != null) {
      request.contentLength = await upload.length();
      var sent = 0;
      try {
        final chunkTimeout =
            debugUploadChunkTimeoutOverride ?? uploadChunkTimeout;
        await for (final chunk in upload.openRead()) {
          checkpoint?.call();
          request.add(chunk);
          await _waitForUpload(
            request.flush(),
            request,
            chunkTimeout,
            checkpoint: checkpoint,
          );
          sent += chunk.length;
          progress?.call(sent);
        }
      } catch (error) {
        request.abort();
        rethrow;
      }
    }
    if (dav) {
      request.headers.set('Depth', davDepth.toString());
      request.headers.contentType = ContentType(
        'application',
        'xml',
        charset: 'utf-8',
      );
      request.write(
        '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop>'
        '<d:resourcetype/><d:getcontentlength/>'
        '<d:getlastmodified/><d:getetag/></d:prop></d:propfind>',
      );
    }
    final HttpClientResponse response;
    try {
      final effectiveTimeout = upload != null
          ? (debugUploadResponseTimeoutOverride ?? uploadResponseTimeout)
          : (debugTimeoutOverride ?? answerTimeout ?? timeout);
      response = upload != null
          ? await _waitForUpload(
              request.close(),
              request,
              effectiveTimeout,
              checkpoint: checkpoint,
            )
          : await request.close().timeout(
              effectiveTimeout,
              onTimeout: () {
                request.abort();
                throw _UnansweredException();
              },
            );
    } on HandshakeException {
      if (rejectedCertificate != null) throw rejectedCertificate!;
      rethrow;
    }
    if ([301, 302, 307, 308].contains(response.statusCode) ||
        (response.statusCode == HttpStatus.seeOther &&
            (method == 'GET' || method == 'HEAD'))) {
      // Never replay a mutating request to an unselected path.
      if (!['GET', 'HEAD', 'PROPFIND'].contains(method)) {
        await _discardResponse(response);
        throw const HttpException('Write destination redirected');
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      final next = location == null ? null : uri.resolve(location);
      // Keep credentials on the configured server; never forward them to a CDN
      // or follow a TLS downgrade, even when requested by a redirect.
      if (next == null ||
          next.origin != uri.origin ||
          next.userInfo.isNotEmpty ||
          (directoryListing &&
              next.path != uri.path &&
              next.path != '${uri.path}/') ||
          redirects >= 3) {
        await _discardResponse(response);
        throw const HttpException('Unsupported server redirect');
      }
      await response.drain<void>().timeout(timeout);
      return _request(
        client,
        c,
        method,
        next,
        range: range,
        dav: dav,
        davDepth: davDepth,
        directoryListing: directoryListing,
        redirects: redirects + 1,
        answerTimeout: answerTimeout,
      );
    }
    return response;
  }

  /// Lists the root of [c] to check it before saving: SMB logs on again
  /// instead of reusing a live session, which survives a password change.
  Future<List<NetworkEntry>> verify(NetworkConnection c) {
    _smbSessions.retire(c.id);
    return list(c);
  }

  Future<List<NetworkEntry>> list(
    NetworkConnection c, [
    String path = '',
  ]) async {
    c.validate();
    if (c.protocol == NetworkProtocol.subsonic) {
      final client = openSubsonic(c);
      try {
        return await client.list(path);
      } finally {
        client.close();
      }
    }
    final target = networkTarget(c, path);
    if (c.protocol == NetworkProtocol.smb) {
      if (target.pathSegments.every((s) => s.isEmpty)) {
        await _ensureAccess(target);
        final shares = await NetworkSmbClient.shares(
          target,
          username: c.username,
          password: c.password,
          domain: c.domain,
          timeout: timeout,
        ).timeout(timeout);
        return _sorted([
          for (final share in shares)
            if (share.isDisk)
              NetworkEntry('$path${share.name}/', share.name, directory: true),
        ]);
      }
      final smb = await _smb(c, target, shared: true);
      final List<Smb2DirEntry> files;
      try {
        files = await smb.list().timeout(timeout);
      } finally {
        // A failed disconnect must not hide the original share/login error.
        try {
          await smb.close();
        } catch (_) {}
      }
      return prepareSmbEntries(files, path);
    }
    final client = _readClient(c);
    if (c.protocol == NetworkProtocol.http &&
        NetworkEntry('', target.pathSegments.lastOrNull ?? '').audio) {
      final response = await _request(
        client,
        c,
        'GET',
        target,
        range: 'bytes=0-0',
      );
      if (response.statusCode != 200 && response.statusCode != 206) {
        await _discardResponse(response);
        throw HttpException('Server returned ${response.statusCode}');
      }
      // Do not download a whole track when a server ignores the range.
      if (response.statusCode == 206 && response.contentLength == 1) {
        await response.drain<void>().timeout(timeout);
      } else {
        await _discardResponse(response);
      }
      return [NetworkEntry(path, target.pathSegments.last)];
    }
    final response = await _request(
      client,
      c,
      c.protocol == NetworkProtocol.webdav ? 'PROPFIND' : 'GET',
      target,
      dav: c.protocol == NetworkProtocol.webdav,
      directoryListing: true,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _discardResponse(response);
      _log.w(
        'Directory request failed: protocol=${c.protocol.name}, status=${response.statusCode}',
      );
      throw HttpException('Server returned ${response.statusCode}');
    }
    final bytes = BytesBuilder();
    await for (final chunk in response.timeout(timeout)) {
      if (bytes.length + chunk.length > 4 * 1024 * 1024) {
        throw const HttpException('Directory listing is too large');
      }
      bytes.add(chunk);
    }
    final contentType = response
        .headers[HttpHeaders.contentTypeHeader]
        ?.firstOrNull
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    final bodyType = switch (contentType) {
      'text/html' || 'application/xhtml+xml' => 'html',
      'application/xml' || 'text/xml' => 'xml',
      'application/json' => 'json',
      _ => 'other',
    };
    _log.d(
      'Directory response received: protocol=${c.protocol.name}, status=${response.statusCode}, body=$bodyType, bytes=${bytes.length}',
    );
    try {
      final entries = await parseListingInBackground(
        c,
        path,
        bytes.takeBytes(),
      );
      _log.d(
        'Directory listing parsed: protocol=${c.protocol.name}, entries=${entries.length}',
      );
      return entries;
    } on TimeoutException {
      rethrow;
    } catch (error) {
      _log.w(
        'Directory listing parse failed: protocol=${c.protocol.name}, type=${error.runtimeType}',
      );
      throw const NetworkListingException();
    }
  }

  /// Large SMB listings arrive from native I/O as plain stat objects. Transfer
  /// only fields used by browsing and incremental Library scans.
  static Future<List<NetworkEntry>> prepareSmbEntries(
    List<Smb2DirEntry> files,
    String path,
  ) async {
    final input = (
      path: path,
      files: [
        for (final file in files)
          (
            name: file.name,
            directory: file.stat.isDirectory,
            size: file.stat.size,
            modifiedTime: file.stat.modified.millisecondsSinceEpoch,
          ),
      ],
    );
    // Small lists are cheaper inline; large sorts must leave the UI isolate.
    if (files.length < 4096) return _prepareSmbListingInBackground(input);
    return compute(_prepareSmbListingInBackground, input);
  }

  static List<NetworkEntry> _sorted(List<NetworkEntry> entries) {
    final keyed =
        [
          for (final entry in entries)
            (entry: entry, key: entry.name.toLowerCase()),
        ]..sort(
          (a, b) => a.entry.directory != b.entry.directory
              ? (a.entry.directory ? -1 : 1)
              : a.key.compareTo(b.key),
        );
    for (var index = 0; index < entries.length; index++) {
      entries[index] = keyed[index].entry;
    }
    return entries;
  }

  static List<NetworkEntry> parseListing(
    NetworkConnection c,
    String path,
    String body, {
    bool requireResourceType = false,
  }) {
    final target = networkTarget(c, path);
    final base = target.path.endsWith('/')
        ? target
        : target.replace(path: '${target.path}/');
    final baseSegments = [...base.pathSegments];
    if (baseSegments.isNotEmpty && baseSegments.last.isEmpty) {
      baseSegments.removeLast();
    }
    String? advertisedOrigin;
    final found = <String, NetworkEntry>{};
    void add(
      String href,
      bool directory,
      int? size, {
      int? modifiedTime,
      String? etag,
    }) {
      final uri = base.resolve(href);
      // A DAV server can advertise its LAN address behind a tunnel. Accept
      // that origin only when it identifies the requested collection itself.
      // Reads and writes still use child paths on the saved connection.
      final sameServer =
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          (uri.origin == base.origin ||
              (c.protocol == NetworkProtocol.webdav &&
                  (uri.host == base.host || uri.origin == advertisedOrigin)));
      if (!sameServer ||
          uri.hasQuery ||
          uri.hasFragment ||
          uri.userInfo.isNotEmpty) {
        return;
      }
      // Servers may encode '&', '+', brackets or percent escapes differently
      // from the request. Compare decoded components once, never a raw prefix
      // or a fully decoded path that could turn an encoded '/' into a folder.
      final segments = [...uri.pathSegments];
      if (segments.isNotEmpty && segments.last.isEmpty) segments.removeLast();
      if (segments.length != baseSegments.length + 1 ||
          segments.any(
            (segment) =>
                segment.contains('/') ||
                segment.contains('\\') ||
                segment.contains('\u0000') ||
                segment == '.' ||
                segment == '..',
          )) {
        return;
      }
      for (var index = 0; index < baseSegments.length; index++) {
        if (segments[index] != baseSegments[index]) return;
      }
      final name = segments.last;
      if (name.isEmpty) return;
      final relative = '$path$name${directory ? '/' : ''}';
      found[relative] = NetworkEntry(
        relative,
        name,
        directory: directory,
        size: size,
        modifiedTime: modifiedTime,
        etag: etag,
      );
    }

    if (c.protocol == NetworkProtocol.webdav) {
      final doc = XmlDocument.parse(body);
      if (doc.rootElement.name.local != 'multistatus') {
        throw const HttpException(
          'Server did not return a WebDAV directory listing',
        );
      }
      final successfulStatus = RegExp(r'^HTTP/\S+\s+200(?:\s|$)');
      final responses = doc.descendants.whereType<XmlElement>().where(
        (e) => e.name.local == 'response',
      );
      Iterable<XmlElement> properties(XmlElement response) =>
          response.descendants.whereType<XmlElement>().where(
            (e) =>
                e.name.local == 'propstat' &&
                e.childElements.any(
                  (s) =>
                      s.name.local == 'status' &&
                      successfulStatus.hasMatch(s.innerText.trim()),
                ),
          );
      final origins = <String>{};
      for (final response in responses) {
        final href = response.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'href')
            .firstOrNull
            ?.innerText;
        if (href == null) continue;
        final uri = base.resolve(href);
        if ((uri.scheme != 'http' && uri.scheme != 'https') ||
            uri.hasQuery ||
            uri.hasFragment ||
            uri.userInfo.isNotEmpty) {
          continue;
        }
        final segments = [...uri.pathSegments];
        if (segments.isNotEmpty && segments.last.isEmpty) segments.removeLast();
        if (listEquals(segments, baseSegments) &&
            properties(response).any(
              (prop) => prop.descendants.whereType<XmlElement>().any(
                (e) => e.name.local == 'collection',
              ),
            )) {
          origins.add(uri.origin);
        }
      }
      if (origins.length == 1) advertisedOrigin = origins.single;
      for (final response in responses) {
        final elements = response.descendants.whereType<XmlElement>();
        final href = elements
            .where((e) => e.name.local == 'href')
            .firstOrNull
            ?.innerText;
        final props = properties(response);
        final values = props.expand(
          (p) => p.descendants.whereType<XmlElement>(),
        );
        if (requireResourceType &&
            !values.any((e) => e.name.local == 'resourcetype')) {
          continue;
        }
        if (href != null && props.isNotEmpty) {
          String? property(String name) => values
              .where((element) => element.name.local == name)
              .firstOrNull
              ?.innerText
              .trim();
          int? modifiedTime;
          try {
            final date = property('getlastmodified');
            if (date != null) {
              modifiedTime = HttpDate.parse(date).millisecondsSinceEpoch;
            }
          } on HttpException {
            // Missing or malformed validators require a fresh metadata read.
          }
          add(
            href,
            values.any((e) => e.name.local == 'collection'),
            int.tryParse(property('getcontentlength') ?? ''),
            modifiedTime: modifiedTime,
            etag: property('getetag'),
          );
        }
      }
    } else {
      for (final a in html.parse(body).querySelectorAll('a[href]')) {
        final href = a.attributes['href']!;
        add(href, Uri.tryParse(href)?.path.endsWith('/') == true, null);
      }
    }
    return _sorted(found.values.toList());
  }

  /// Keep DOM parsing and sorting away from the Flutter frame while retaining
  /// the synchronous parser for unsupported native hosts and contract tests.
  static Future<List<NetworkEntry>> parseListingInBackground(
    NetworkConnection connection,
    String path,
    Uint8List bytes,
  ) async {
    List<dynamic> entries;
    try {
      final result = await PlatformBridge.runNativeDataJob({
        'operation': 'parse_network_listing',
        'protocol': connection.protocol.name,
        'base_url': networkTarget(connection, path).toString(),
        'path': path,
      }, bytes: bytes);
      entries = result['entries'] as List;
    } on MissingPluginException {
      return compute(_parseNetworkListingInBackground, {
        'protocol': connection.protocol.name,
        'address': connection.address,
        'path': path,
        'bytes': bytes,
      });
    } on PlatformException catch (error) {
      if (error.message?.contains('XML nesting exceeds') != true) rethrow;
      return compute(_parseNetworkListingInBackground, {
        'protocol': connection.protocol.name,
        'address': connection.address,
        'path': path,
        'bytes': bytes,
      });
    }
    return compute(_hydrateNetworkEntriesInBackground, entries);
  }

  /// Opens [path] under [c] for one [method] read over the connection's own
  /// client, limited to the HTTP [range] when one is given. Subsonic error
  /// documents (JSON or XML) throw instead of passing as media.
  Future<_NetworkRead> _openRead(
    NetworkConnection c,
    String path, {
    String method = 'GET',
    String? range,
    int kbps = 0,
    bool playback = false,
  }) async {
    final target = c.protocol == NetworkProtocol.subsonic
        ? _subsonicMediaTarget(c, path, kbps: kbps)
        : networkTarget(c, path);
    if (c.protocol == NetworkProtocol.smb) {
      final smb = await _smb(c, target, shared: true, playback: playback);
      try {
        final size = await smb
            .readSize(head: method == 'HEAD')
            .timeout(timeout);
        final ({int start, int end}) part;
        try {
          part = networkByteRange(range, size);
        } on FormatException {
          return (
            status: HttpStatus.requestedRangeNotSatisfiable,
            headers: {
              if (method == 'GET') HttpHeaders.contentLengthHeader: '0',
              HttpHeaders.contentRangeHeader: 'bytes */$size',
            },
            bytes: const Stream<List<int>>.empty(),
            discard: () async {},
            close: smb.close,
          );
        }
        return (
          status: range == null ? HttpStatus.ok : HttpStatus.partialContent,
          headers: {
            HttpHeaders.acceptRangesHeader: 'bytes',
            HttpHeaders.contentTypeHeader: networkContentType(
              target.pathSegments.last,
            ),
            HttpHeaders.contentLengthHeader: '${part.end - part.start + 1}',
            if (range != null)
              HttpHeaders.contentRangeHeader:
                  'bytes ${part.start}-${part.end}/$size',
          },
          bytes: size > 0 && method == 'GET'
              ? smb.read(part.start, part.end + 1).timeout(timeout)
              : const Stream<List<int>>.empty(),
          discard: () async {},
          close: smb.close,
        );
      } catch (_) {
        try {
          await smb.close();
        } catch (_) {}
        rethrow;
      }
    }
    final subsonic = c.protocol == NetworkProtocol.subsonic;
    final response = await _request(
      _readClient(c, playback: playback),
      c,
      subsonic ? 'GET' : method,
      target,
      range: range,
    );
    try {
      if (subsonic &&
          const {
            'application/json',
            'application/xml',
            'text/xml',
          }.contains(response.headers.contentType?.mimeType)) {
        throw response.statusCode == HttpStatus.notFound ||
                response.statusCode == HttpStatus.gone
            ? const NetworkMediaUnavailable('Subsonic media unavailable')
            : const HttpException('Subsonic media unavailable');
      }
      return (
        status: response.statusCode,
        headers: {
          for (final header in const [
            HttpHeaders.contentTypeHeader,
            HttpHeaders.contentLengthHeader,
            HttpHeaders.contentRangeHeader,
            HttpHeaders.acceptRangesHeader,
          ])
            header: ?response.headers.value(header),
        },
        bytes: response.timeout(timeout),
        discard: subsonic || method == 'GET'
            ? () => _discardResponse(response)
            : () => response.drain<void>().timeout(timeout),
        close: () async {},
      );
    } catch (_) {
      // Malformed headers throw here; release the connection all the same.
      try {
        await _discardResponse(response);
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> _serve(HttpRequest request) async {
    _NetworkRead? read;
    var consumed = false;
    try {
      final token = request.uri.path.replaceFirst('/', '');
      final playback = _playbackRoutes[token];
      final route = playback ?? _routes[token];
      if (route == null || !['GET', 'HEAD'].contains(request.method)) {
        request.response.statusCode = HttpStatus.notFound;
        return;
      }
      final c = await connection(route.id);
      final range = request.headers.value(HttpHeaders.rangeHeader);
      read = await _openRead(
        c,
        route.path,
        method: request.method,
        range: range,
        kbps: route.kbps,
        playback: playback != null,
      );
      request.response.statusCode = read.status >= 300 && read.status < 400
          ? HttpStatus.badGateway
          : read.status;
      read.headers.forEach(request.response.headers.set);
      final mime = read.headers[HttpHeaders.contentTypeHeader]
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      if (read.status >= 200 &&
          read.status < 300 &&
          (mime == null ||
              mime == 'application/octet-stream' ||
              mime == 'binary/octet-stream')) {
        request.response.headers.set(
          HttpHeaders.contentTypeHeader,
          networkContentType(_networkFileName(c, route.path)),
        );
      }
      var bytes = read.bytes;
      final length = int.tryParse(
        read.headers[HttpHeaders.contentLengthHeader] ?? '',
      );
      if (read.status == HttpStatus.ok && length != null) {
        // AVPlayer refuses every song but MP3 from a server that answers a
        // range request with the whole file, so the proxy cuts the range.
        request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        if (range != null) {
          final ({int start, int end}) part;
          try {
            part = networkByteRange(range, length);
          } on FormatException {
            request.response
              ..statusCode = HttpStatus.requestedRangeNotSatisfiable
              ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length')
              ..headers.set(HttpHeaders.contentLengthHeader, '0');
            return;
          }
          request.response
            ..statusCode = HttpStatus.partialContent
            ..headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes ${part.start}-${part.end}/$length',
            )
            ..headers.set(
              HttpHeaders.contentLengthHeader,
              '${part.end - part.start + 1}',
            );
          if (part.start != 0 || part.end + 1 != length) {
            bytes = networkByteWindow(bytes, part.start, part.end);
          }
        }
      }
      consumed = true;
      if (request.method == 'GET') {
        await request.response.addStream(bytes);
      } else {
        await read.discard();
      }
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
    } finally {
      if (!consumed) {
        try {
          await read?.discard();
        } catch (_) {}
      }
      try {
        await read?.close();
      } catch (_) {}
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  /// Long upload waits still observe the caller's cancellation checkpoint.
  Future<T> _waitForUpload<T>(
    Future<T> operation,
    HttpClientRequest request,
    Duration limit, {
    void Function()? checkpoint,
  }) async {
    Timer? timer;
    var pending = operation;
    if (checkpoint != null) {
      final cancelled = Completer<T>();
      pending = Future.any([operation, cancelled.future]);
      timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (cancelled.isCompleted) return;
        try {
          checkpoint();
        } catch (error, stack) {
          cancelled.completeError(error, stack);
          request.abort();
        }
      });
    }
    try {
      return await pending.timeout(
        limit,
        onTimeout: () {
          request.abort();
          throw TimeoutException('Network response timed out');
        },
      );
    } finally {
      timer?.cancel();
    }
  }

  @visibleForTesting
  Future<HttpClientResponse> debugRequest({
    required HttpClient client,
    required NetworkConnection connection,
    required String method,
    required Uri uri,
    File? upload,
    void Function()? checkpoint,
  }) => _request(
    client,
    connection,
    method,
    uri,
    upload: upload,
    checkpoint: checkpoint,
  );

  /// Closes the playback proxy's listener but keeps it as the proxy, as iOS
  /// does to a suspended app.
  @visibleForTesting
  Future<void> debugCloseProxyListener() async {
    final server = _server;
    if (server != null) await (await server).close(force: true);
  }

  Future<void> dispose() async {
    final server = _server;
    _server = null;
    _routes.clear();
    _playbackRoutes.clear();
    for (final client in _readClients.values) {
      client.close(force: true);
    }
    _readClients.clear();
    if (server != null) await (await server).close(force: true);
    await _smbSessions.close();
  }
}

String _networkFileName(NetworkConnection connection, String path) =>
    networkTarget(connection, path).pathSegments.lastOrNull ?? '';

String networkContentType(String name) =>
    switch (name.split('.').last.toLowerCase()) {
      'mp3' => 'audio/mpeg',
      'flac' => 'audio/flac',
      'm4a' || 'm4b' || 'mp4' || 'alac' => 'audio/mp4',
      'aac' || 'adts' => 'audio/aac',
      'ac3' => 'audio/ac3',
      'ec3' || 'eac3' => 'audio/eac3',
      'ac4' => 'audio/ac4',
      'ogg' || 'oga' || 'opus' => 'audio/ogg',
      'wav' || 'wave' => 'audio/wav',
      'aif' || 'aiff' || 'aifc' => 'audio/aiff',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      _ => 'application/octet-stream',
    };
