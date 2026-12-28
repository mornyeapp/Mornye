import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/link_protocol.dart';

/// A paired desktop as the phone remembers it.
class LinkServerRecord {
  const LinkServerRecord({
    required this.serverId,
    required this.name,
    required this.connectionId,
    required this.address,
    required this.fingerprint,
    this.typedAddress = false,
    bool? autoRediscover,
    this.platform = '',
    this.features,
    this.publicAddress,
    this.suggestedPublicAddress,
    this.publicAddressInvalid = false,
    this.libraryId,
  }) : autoRediscover = autoRediscover ?? !typedAddress;

  final String serverId;
  final String name;

  /// The `NetworkConnection` (Subsonic, API key, pinned certificate) that
  /// browses and streams this desktop's library.
  final String connectionId;

  /// `https://host:port`.
  final String address;
  final String fingerprint;

  /// The person typed [address], for example a VPN address.
  final bool typedAddress;

  /// Whether discovery may update the saved address. A manual address
  /// stays fixed by default, including for pairings from earlier versions.
  final bool autoRediscover;

  /// The host's platform as it announced it, empty for an older host.
  final String platform;

  /// The [LinkHostFeatures] the host announced; null for an older host,
  /// which has all of them.
  final List<String>? features;

  /// Public HTTPS origin explicitly configured by the person for this host.
  final String? publicAddress;

  /// The latest host advertisement, shown only as an editor suggestion.
  final String? suggestedPublicAddress;

  /// The configured URL failed the public identity sanity check and stays
  /// disabled until the person edits it.
  final bool publicAddressInvalid;

  /// The id of the library the host serves, the same on every computer
  /// whose library holds the same files (one NAS folder shared by two
  /// computers); null for an older host or an empty library.
  final String? libraryId;

  /// Whether the host has the optional ability [feature].
  bool supports(String feature) => features?.contains(feature) ?? true;

  /// Whether the host is another phone rather than a computer.
  bool get isPhone => platform == 'android' || platform == 'ios';

  LinkServerRecord copyWith({
    String? name,
    String? address,
    bool? typedAddress,
    bool? autoRediscover,
    String? platform,
    Object? features = _keepFeatures,
    Object? publicAddress = _keepPublicAddress,
    Object? suggestedPublicAddress = _keepPublicAddress,
    bool? publicAddressInvalid,
    Object? libraryId = _keepLibraryId,
  }) => LinkServerRecord(
    serverId: serverId,
    name: name ?? this.name,
    connectionId: connectionId,
    address: address ?? this.address,
    fingerprint: fingerprint,
    typedAddress: typedAddress ?? this.typedAddress,
    autoRediscover: autoRediscover ?? this.autoRediscover,
    platform: platform ?? this.platform,
    features: identical(features, _keepFeatures)
        ? this.features
        : features as List<String>?,
    publicAddress: identical(publicAddress, _keepPublicAddress)
        ? this.publicAddress
        : publicAddress as String?,
    suggestedPublicAddress:
        identical(suggestedPublicAddress, _keepPublicAddress)
        ? this.suggestedPublicAddress
        : suggestedPublicAddress as String?,
    publicAddressInvalid: publicAddressInvalid ?? this.publicAddressInvalid,
    libraryId: identical(libraryId, _keepLibraryId)
        ? this.libraryId
        : libraryId as String?,
  );

  /// The same record with what the host announced in [info] or a welcome.
  LinkServerRecord announced({
    required String platform,
    required List<String>? features,
    String? suggestedPublicAddress,
    String? libraryId,
  }) =>
      platform == this.platform &&
          listEquals(features, this.features) &&
          suggestedPublicAddress == this.suggestedPublicAddress &&
          libraryId == this.libraryId
      ? this
      : copyWith(
          platform: platform,
          features: features,
          suggestedPublicAddress: suggestedPublicAddress,
          libraryId: libraryId,
        );

  Map<String, dynamic> toJson() => {
    'serverId': serverId,
    'name': name,
    'connectionId': connectionId,
    'address': address,
    'fingerprint': fingerprint,
    if (typedAddress) 'typedAddress': true,
    'autoRediscover': autoRediscover,
    if (platform.isNotEmpty) 'platform': platform,
    'features': ?features,
    'publicAddress': ?publicAddress,
    'suggestedPublicAddress': ?suggestedPublicAddress,
    if (publicAddressInvalid) 'publicAddressInvalid': true,
    'libraryId': ?libraryId,
  };

  static LinkServerRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final serverId = json['serverId'];
    final connectionId = json['connectionId'];
    final address = json['address'];
    final fingerprint = json['fingerprint'];
    if (serverId is! String ||
        connectionId is! String ||
        address is! String ||
        fingerprint is! String) {
      return null;
    }
    return LinkServerRecord(
      serverId: serverId,
      name: json['name'] as String? ?? '',
      connectionId: connectionId,
      address: address,
      fingerprint: fingerprint,
      typedAddress: json['typedAddress'] == true,
      autoRediscover: json['autoRediscover'] as bool?,
      platform: json['platform'] as String? ?? '',
      features: linkHostFeaturesFromJson(json['features']),
      publicAddress: linkPublicUrl(json['publicAddress']),
      suggestedPublicAddress: linkPublicUrl(json['suggestedPublicAddress']),
      publicAddressInvalid: json['publicAddressInvalid'] == true,
      libraryId: linkLibraryIdFromJson(json['libraryId']),
    );
  }
}

const Object _keepFeatures = Object();
const Object _keepPublicAddress = Object();
const Object _keepLibraryId = Object();

enum LinkConnectionState { disconnected, connecting, connected }

/// The phone's session with one paired desktop. Implemented by the client
/// unit; features and sync use only this interface and fake it in tests.
abstract interface class LinkClientApi {
  LinkServerRecord get server;

  LinkConnectionState get connectionState;
  Stream<LinkConnectionState> get connectionStates;

  /// Messages the desktop pushed over the WebSocket (`player.state`,
  /// `command`, `open`, `downloads.changed`, `collections.changed`,
  /// `catalog.changed`), each a decoded JSON map with a `type`.
  Stream<Map<String, dynamic>> get messages;

  /// Sends one message over the WebSocket; dropped while disconnected.
  void send(Map<String, dynamic> message);

  /// `GET /mornye/v1/<op>` with [query]; throws [LinkException].
  Future<Object?> get(String op, [Map<String, String> query = const {}]);

  /// `POST /mornye/v1/<op>` with a JSON [body]; throws [LinkException].
  Future<Object?> post(String op, Map<String, dynamic> body);

  /// `PUT /mornye/v1/files/<name>` with the bytes of [file], `<name>` being
  /// a [TrackRef.fileId] and an audio extension. [onProgress] gets the bytes
  /// sent so far. [purpose], the wire name of `player` or `transfers`, says
  /// what it is for, so a refusal names it. Throws [LinkException].
  Future<void> upload(
    String name,
    File file, {
    void Function(int sent)? onProgress,
    String? purpose,
  });
}

/// A session that continues an upload the desktop holds part of, when the
/// desktop announces [LinkTransferFeatures.uploadResume] (contract 13.10).
abstract interface class LinkResumableUploads {
  /// The bytes of [name] the desktop holds from this phone of the source
  /// [version], [size] bytes long; 0 for none. [purpose] as for
  /// [LinkClientApi.upload]. Throws [LinkException].
  Future<int> heldBytes(
    String name, {
    required String version,
    required int size,
    String? purpose,
  });

  /// [LinkClientApi.upload] of [file] from byte [offset] on, the rest of
  /// [version]. From an [offset] above 0 it names [sha256], the base64
  /// SHA-256 of all of [file], which the joined file must have.
  /// [onProgress] counts from the start of the file. Throws
  /// [LinkException]: `conflict` when the desktop holds another offset,
  /// `mismatch` when the joined file is another (its bytes are gone).
  Future<void> uploadFrom(
    String name,
    File file, {
    required String version,
    required int offset,
    String? sha256,
    void Function(int sent)? onProgress,
    String? purpose,
  });
}

/// A session whose current HTTP and WebSocket origin can change between the
/// configured LAN address and its public TLS endpoint.
abstract interface class LinkPublicOriginClient {
  Uri get activeOrigin;

  /// The link runs over the public origin, on CA trust or the pairing pin.
  bool get activeOriginIsPublic;

  bool get activeOriginUsesSystemTrust;
}

/// The phone's session with the desktop it is linked to, or null when none
/// is paired. The client unit sets it; features and sync watch it.
class LinkActiveClient extends Notifier<LinkClientApi?> {
  @override
  LinkClientApi? build() => null;

  void set(LinkClientApi? client) => state = client;
}

final linkActiveClientProvider =
    NotifierProvider<LinkActiveClient, LinkClientApi?>(LinkActiveClient.new);

/// Requests a background session on platforms that otherwise suspend an idle
/// Link session. Android already keeps paired phones available through its
/// connected-device service. The app root sets this while the desktop plays
/// in the phone's place: the notification shows the desktop's song, and
/// only the session hears when the desktop moves to another one.
final linkKeepConnectedProvider = Provider<bool>((ref) => false);
