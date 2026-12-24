import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';

/// How another Mornye computer lists the computer with server ID
/// [serverId] among its devices (`mornye:<serverId>`, Mornye-Python's
/// `peer_device_id`).
String linkPeerDeviceId(String serverId) => 'mornye:$serverId';

/// Whether [device], listed by one host, is another paired computer that
/// lists its own devices already: [listing] holds the server IDs of the
/// hosts whose devices are shown. Two computers paired with each other
/// list each other, so each showed twice: once by its own devices (its
/// window) and once as the other host's peer.
///
/// The host names that computer after whichever side paired: `mornye:<id>`
/// when the host paired with it, `phone:<id>` when that computer paired
/// with the host and connects to it as a client (Mornye-Python's
/// `phone_device_id`, still with kind `mornye`).
bool linkConnectDeviceListedElsewhere(
  LinkConnectDevice device,
  Set<String> listing,
) {
  if (device.kind != 'mornye') return false;
  for (final prefix in const ['mornye:', 'phone:']) {
    if (device.id.startsWith(prefix)) {
      return listing.contains(device.id.substring(prefix.length));
    }
  }
  return false;
}

/// A device announced by the `connect.devices` extension.
@immutable
class LinkConnectDevice {
  const LinkConnectDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.canPlay,
    required this.active,
    required this.self,
    this.state,
    this.why,
  });

  final String id;
  final String name;
  final String kind;
  final bool canPlay;
  final bool active;
  final bool self;
  final LinkPlayerState? state;

  /// Why it cannot play, a [LinkDeviceWhy] value from the built-in host.
  final String? why;

  static LinkConnectDevice? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id is! String || id.isEmpty) return null;
    return LinkConnectDevice(
      id: id,
      name: json['name'] is String ? json['name'] as String : '',
      kind: json['kind'] is String ? json['kind'] as String : '',
      canPlay: json['canPlay'] == true,
      active: json['active'] == true,
      self: json['self'] == true,
      state: LinkPlayerState.fromJson(json['state']),
      why: json['why'] is String ? json['why'] as String : null,
    );
  }
}

/// The `GET devices` response and `devices` push frame.
@immutable
class LinkConnectDevicesState {
  const LinkConnectDevicesState({
    this.enabled = false,
    this.activeId,
    this.targetId,
    this.devices = const [],
    this.loading = false,
    this.transferringTo,
    this.error,
  });

  final bool enabled;
  final String? activeId;
  final String? targetId;
  final List<LinkConnectDevice> devices;
  final bool loading;

  /// The device a running `transfer` moves playback to.
  final String? transferringTo;
  final Object? error;

  bool get transferring => transferringTo != null;

  /// The device currently playing. `targetId` is the server's implicit
  /// routing choice and is not the selected row in the picker.
  String? get selectedId => activeId;

  LinkConnectDevicesState copyWith({
    String? activeId,
    String? targetId,
    List<LinkConnectDevice>? devices,
    bool? loading,
    String? Function()? transferringTo,
    Object? error,
    bool clearError = false,
  }) => LinkConnectDevicesState(
    enabled: enabled,
    activeId: activeId ?? this.activeId,
    targetId: targetId ?? this.targetId,
    devices: devices ?? this.devices,
    loading: loading ?? this.loading,
    transferringTo: transferringTo == null
        ? this.transferringTo
        : transferringTo(),
    error: clearError ? null : error ?? this.error,
  );

  static LinkConnectDevicesState? fromJson(
    Object? json, {
    required bool enabled,
  }) {
    if (json is! Map) return null;
    final devices = json['devices'];
    return LinkConnectDevicesState(
      enabled: enabled,
      activeId: json['activeId'] is String ? json['activeId'] as String : null,
      targetId: json['targetId'] is String ? json['targetId'] as String : null,
      devices: devices is List
          ? [for (final item in devices) ?LinkConnectDevice.fromJson(item)]
          : const [],
    );
  }
}

/// Reads one paired host's available playback devices only when it
/// explicitly advertises `connect.devices`. Every paired host has its own, so
/// the Devices sheet lists them all at once.
class LinkConnectDevices extends Notifier<LinkConnectDevicesState> {
  LinkConnectDevices(this.serverId);

  /// The paired host whose devices these are.
  final String serverId;

  LinkClientApi? _client;
  int _generation = 0;

  @override
  LinkConnectDevicesState build() {
    final client = _client = ref.watch(linkPairedClientProvider(serverId));
    final generation = ++_generation;
    if (client == null) return const LinkConnectDevicesState();
    bool supportsDevices() =>
        client.server.features?.contains(LinkHostFeatures.connectDevices) ??
        false;
    final enabled = supportsDevices();
    final connections = client.connectionStates.listen((connection) {
      if (!ref.mounted || generation != _generation) return;
      if (connection != LinkConnectionState.connected) return;
      // A new welcome can add or remove device listing on the same session.
      if (enabled != supportsDevices()) {
        ref.invalidateSelf();
      } else if (enabled) {
        unawaited(refresh());
      }
    });
    ref.onDispose(() {
      _generation++;
      unawaited(connections.cancel());
    });
    if (!enabled) return const LinkConnectDevicesState();

    final messages = client.messages.listen((message) {
      if (_client != client || message['type'] != LinkMessageTypes.devices) {
        return;
      }
      _apply(message);
    });
    final regranted = linkOnRegranted(client, const {
      LinkPermission.player,
    }, () => ref.mounted && _client == client ? unawaited(refresh()) : null);
    ref.onDispose(() {
      unawaited(messages.cancel());
      unawaited(regranted?.cancel());
    });
    if (client.connectionState == LinkConnectionState.connected) {
      Future<void>.microtask(() {
        if (ref.mounted && generation == _generation) return refresh();
      });
    }
    return LinkConnectDevicesState(
      enabled: true,
      loading: client.connectionState == LinkConnectionState.connected,
    );
  }

  void _apply(Object? json) {
    final next = LinkConnectDevicesState.fromJson(json, enabled: true);
    if (next != null && ref.mounted) {
      final transferringTo = state.transferringTo;
      state = next.copyWith(transferringTo: () => transferringTo);
    }
  }

  Future<void> refresh() async {
    final client = _client;
    if (client == null || !state.enabled) return;
    final generation = _generation;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final response = await client.get(LinkOps.devices);
      if (!ref.mounted || generation != _generation || _client != client) {
        return;
      }
      _apply(response);
      state = state.copyWith(loading: false);
    } on Object catch (error) {
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(loading: false, error: error);
    }
  }

  /// Asks the host to move playback to [deviceId] and uses its reply as the
  /// latest device snapshot. Tells how many songs [deviceId] did not have
  /// and left out (0 from a host that does not say).
  Future<int> transferTo(String deviceId) async {
    final client = _client;
    if (client == null || !state.enabled || state.transferring) return 0;
    final response = await moving(
      deviceId,
      () => client.post(LinkOps.transfer, {'target': deviceId}),
    );
    if (!ref.mounted || _client != client) return 0;
    _apply(response);
    final skipped = response is Map ? response['skipped'] : null;
    return skipped is int && skipped > 0 ? skipped : 0;
  }

  /// Runs [move], which moves playback to [deviceId], as [transferringTo]
  /// for the Devices rows. Refused while another move runs.
  Future<T> moving<T>(String deviceId, Future<T> Function() move) async {
    if (state.transferring) {
      throw const LinkException(
        LinkDeviceErrors.busy,
        'Playback is already moving',
      );
    }
    final client = _client;
    state = state.copyWith(transferringTo: () => deviceId, clearError: true);
    try {
      final result = await move();
      if (ref.mounted && _client == client) {
        state = state.copyWith(transferringTo: () => null);
      }
      return result;
    } on Object catch (error) {
      if (ref.mounted && _client == client) {
        state = state.copyWith(transferringTo: () => null, error: error);
      }
      rethrow;
    }
  }
}

/// The playback devices of the paired host [serverId].
final linkConnectDevicesProvider =
    NotifierProvider.family<
      LinkConnectDevices,
      LinkConnectDevicesState,
      String
    >(LinkConnectDevices.new);

/// The devices of the host the phone's Link features talk to: the one that
/// plays, or the one picked on its own while the phone plays.
final linkActiveConnectDevicesProvider = Provider<LinkConnectDevicesState>((
  ref,
) {
  final serverId = ref.watch(linkPhoneClientProvider)?.server.serverId;
  if (serverId == null) return const LinkConnectDevicesState();
  return ref.watch(linkConnectDevicesProvider(serverId));
});

/// The name of the listed device that plays, when it is not this phone;
/// null when the host lists no devices or the device has no name.
final linkActiveConnectDeviceNameProvider = Provider<String?>((ref) {
  final state = ref.watch(linkActiveConnectDevicesProvider);
  if (!state.enabled) return null;
  for (final device in state.devices) {
    if (device.id != state.activeId) continue;
    return device.self || device.name.isEmpty ? null : device.name;
  }
  return null;
});

/// Adds the optional `target` routing field without changing legacy requests.
Map<String, dynamic> linkTargetBody(
  Map<String, dynamic> body,
  String? target,
) => {...body, 'target': ?target};

/// Adds the optional `target` query parameter without changing legacy calls.
Map<String, String> linkTargetQuery(
  Map<String, String> query,
  String? target,
) => {...query, 'target': ?target};
