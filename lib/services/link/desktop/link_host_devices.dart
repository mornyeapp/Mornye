import 'dart:convert';

import 'package:mornye/services/link/link_protocol.dart';

/// `kind` of a device the built-in host lists (`connect.devices`). Phones
/// from 5.5.1 on draw `window` as a computer.
abstract final class LinkHostDeviceKinds {
  static const computer = 'window';
  static const phone = 'phone';
}

/// The kind of a connected client by the platform it announced.
String linkHostDeviceKind(String platform) => switch (platform) {
  'macos' || 'windows' || 'linux' => LinkHostDeviceKinds.computer,
  _ => LinkHostDeviceKinds.phone,
};

/// One row of the built-in host's `devices` list, as one requester sees it.
class LinkHostDevice {
  const LinkHostDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.canPlay,
    this.why,
    this.self = false,
    this.state,
  });

  final String id;
  final String name;
  final String kind;

  /// Whether playback can move here and this device says when it started.
  final bool canPlay;

  /// Why it cannot, a [LinkDeviceWhy] value.
  final String? why;

  /// The requester itself.
  final bool self;
  final LinkPlayerState? state;

  Map<String, dynamic> toJson({required String? activeId}) => {
    'id': id,
    'name': name,
    'kind': kind,
    'canPlay': canPlay,
    if (!canPlay) 'why': ?why,
    'active': id == activeId,
    'self': self,
    if (state case final state?) 'state': state.toJson(),
  };
}

/// [player] without its queue: the song, whether it plays and where.
LinkPlayerState linkHostDeviceState(LinkPlayerState player) => LinkPlayerState(
  track: player.track,
  playing: player.playing,
  positionMs: player.positionMs,
  durationMs: player.durationMs,
  updatedMs: player.updatedMs,
);

/// Another phone's player as a requester sees it: only whether it plays.
LinkPlayerState linkHostDeviceBusy(LinkPlayerState player) =>
    LinkPlayerState(playing: player.playing, updatedMs: player.updatedMs);

/// The `GET devices` answer and the `devices` push without its `type`.
/// `targetId` is this host: a request without `target` acts here.
Map<String, dynamic> linkHostDevicesPayload({
  required String hostId,
  required String? activeId,
  required List<LinkHostDevice> devices,
}) => {
  'activeId': ?activeId,
  'targetId': hostId,
  'devices': [for (final device in devices) device.toJson(activeId: activeId)],
};

/// What a `devices` push compares with the last one sent: all but the
/// positions, which move on by themselves.
String linkHostDevicesSignature(Map<String, dynamic> payload) {
  final devices = payload['devices'];
  return jsonEncode({
    'activeId': payload['activeId'],
    'devices': [
      if (devices is List)
        for (final device in devices)
          if (device is Map)
            {
              for (final MapEntry(:key, :value) in device.entries)
                if (key != 'state') key: value,
              'playing': (device['state'] as Map?)?['playing'],
              'track': (device['state'] as Map?)?['track'],
            },
    ],
  });
}
