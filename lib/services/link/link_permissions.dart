import 'dart:async';

import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';

/// Per-device permissions (contract section 17). The host feature that says
/// a host enforces them, and the client feature a `hello` names to hear its
/// own (`permissions` in the welcome, `permissions` and `refused` messages).
const linkPermissionsFeature = 'permissions';

/// The `error` code of a request the owner has not allowed (HTTP 403).
const linkForbiddenCode = 'forbidden';

/// `permission` of a refusal for an op the host lists under none: it needs
/// every permission.
const linkPermissionAll = 'all';

/// `permission` of a refusal for a Subsonic app key outside the Subsonic API.
const linkPermissionMornyeApi = 'mornye_api';

/// Message types the host sends about permissions.
abstract final class LinkPermissionMessages {
  /// `{"permissions": [names]}`: what this device may do now.
  static const permissions = 'permissions';

  /// `{"about": <type>, "permission"}`: a message this device sent was
  /// dropped.
  static const refused = 'refused';
}

/// One thing the owner of a device allows another device to do there. A
/// host enforces them in Rust (`permissions.rs`).
enum LinkPermission {
  /// See and control the player.
  player('player'),

  /// Browse and search the Library.
  catalog('catalog'),

  /// Play and download its songs.
  stream('stream'),

  /// Copy songs between the devices, show the other's songs.
  transfers('transfers'),

  /// Sync playlists, loved songs and history.
  collections('collections'),

  /// Sync the profile, sound and app settings.
  settings('settings'),

  /// Change or delete files.
  files('files'),

  /// A phone's own choice: other phones connected to the host may control,
  /// take or move its music through it (section 20). A host shows no row.
  relay('relay');

  const LinkPermission(this.wire);

  final String wire;

  /// What this permission needs as well; it counts only with them.
  List<LinkPermission> get requires => switch (this) {
    stream || collections || files => const [catalog],
    transfers => const [catalog, stream],
    relay => const [player],
    player || catalog || settings => const [],
  };

  static LinkPermission? fromWire(Object? name) {
    for (final permission in values) {
      if (permission.wire == name) return permission;
    }
    return null;
  }

  static final Set<LinkPermission> all = Set.unmodifiable(values);
}

/// [granted] without the permissions whose requirements are missing.
Set<LinkPermission> linkEffectivePermissions(Iterable<LinkPermission> granted) {
  final effective = {...granted};
  var changed = true;
  while (changed) {
    changed = false;
    for (final permission in [...effective]) {
      if (!permission.requires.every(effective.contains)) {
        effective.remove(permission);
        changed = true;
      }
    }
  }
  return effective;
}

/// The owner's [chosen] permissions with [permission] turned on or off. The
/// others keep their choice: one whose requirement is off counts once it is on.
Set<LinkPermission> linkWithPermission(
  Set<LinkPermission> chosen,
  LinkPermission permission, {
  required bool allowed,
}) => allowed ? {...chosen, permission} : ({...chosen}..remove(permission));

/// The known permissions in a JSON list as chosen, also those whose
/// requirements are off; null when [value] is not a list.
Set<LinkPermission>? linkChosenPermissionsFromJson(Object? value) =>
    value is List
    ? {for (final name in value) ?LinkPermission.fromWire(name)}
    : null;

/// The known permissions in force in a JSON list; null when [value] is not
/// a list.
Set<LinkPermission>? linkPermissionsFromJson(Object? value) =>
    switch (linkChosenPermissionsFromJson(value)) {
      final chosen? => linkEffectivePermissions(chosen),
      null => null,
    };

/// The choices a `linkSetPermissions` [reply] stored; what counted when the
/// server sends no `chosen`, else what was [sent].
Set<LinkPermission> linkStoredPermissions(
  Map<String, dynamic> reply,
  Set<LinkPermission> sent,
) =>
    linkChosenPermissionsFromJson(reply['chosen']) ??
    linkPermissionsFromJson(reply['permissions']) ??
    sent;

/// Wire names in [LinkPermission.values] order.
List<String> linkPermissionsToJson(Iterable<LinkPermission> granted) {
  final set = granted.toSet();
  return [
    for (final permission in LinkPermission.values)
      if (set.contains(permission)) permission.wire,
  ];
}

/// A request the other device's owner has not allowed: a 403 `forbidden`
/// naming the [permission] it needs. A missing ability (an older version)
/// is not this: it shows as `not_found` or a feature the host leaves out.
class LinkRefused extends LinkException {
  const LinkRefused(this.permission, [String message = ''])
    : super(linkForbiddenCode, message);

  /// A [LinkPermission] wire name, [linkPermissionAll] or
  /// [linkPermissionMornyeApi].
  final String permission;

  LinkPermission? get known => LinkPermission.fromWire(permission);

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'permission': permission,
  };

  @override
  String toString() => 'LinkRefused($permission)';
}

/// The [LinkRefused] in a failed response's JSON [body], or null.
LinkRefused? linkRefusedFromJson(Object? body) {
  if (body is! Map || body['error'] != linkForbiddenCode) return null;
  final permission = body['permission'];
  final message = body['message'];
  return LinkRefused(
    permission is String ? permission : linkPermissionAll,
    message is String ? message : '',
  );
}

/// The `files.failed` reason of a song the phone could not send because the
/// host refused the upload: the host's own setting, not the phone's.
const linkHostForbiddenCode = 'host_forbidden';

/// What a paired phone's owner did not allow its host: a `refused` message
/// for a dropped command or link, or a `files.failed` or `files.deleted`
/// answer whose reason is `forbidden`. With [here], the host's own setting
/// refused the song the phone was sending for it.
class LinkDeviceRefusal {
  const LinkDeviceRefusal({
    required this.deviceId,
    required this.about,
    required this.permission,
    this.here = false,
  });

  final String deviceId;

  /// The message type the phone dropped or answered.
  final String about;

  /// A [LinkPermission] wire name or [linkPermissionAll].
  final String permission;

  /// This host refused, not the phone.
  final bool here;

  LinkRefused get error => LinkRefused(permission);

  static LinkDeviceRefusal? fromMessage(
    String deviceId,
    Map<String, dynamic> message,
  ) {
    final type = message['type'];
    final reason = message['reason'];
    final about = switch (type) {
      LinkPermissionMessages.refused => message['about'],
      LinkMessageTypes.filesFailed
          when reason == linkForbiddenCode || reason == linkHostForbiddenCode =>
        type,
      LinkMessageTypes.filesDeleted
          when message['error'] == linkForbiddenCode =>
        type,
      _ => null,
    };
    if (about is! String || deviceId.isEmpty) return null;
    // A name this version does not know reads as a plain refusal.
    final permission = message['permission'];
    return LinkDeviceRefusal(
      deviceId: deviceId,
      about: about,
      permission:
          permission is String && LinkPermission.fromWire(permission) != null
          ? permission
          : linkPermissionAll,
      here:
          type == LinkMessageTypes.filesFailed &&
          reason == linkHostForbiddenCode,
    );
  }
}

/// A session that knows what its host allows it.
abstract interface class LinkHostPermissionsClient {
  /// What the host allows this device; null when it did not say (an older
  /// host, which allows everything, or not connected yet).
  Set<LinkPermission>? get hostPermissions;

  /// [hostPermissions] each time it changes.
  Stream<Set<LinkPermission>?> get hostPermissionChanges;
}

/// Calls [regained] when [client]'s host gives back one of [permissions]
/// in a live session: what they cover was held back until then. A welcome
/// after a reconnect does not count; the work done on connecting covers it.
/// Null when the session does not hear its permissions.
StreamSubscription<void>? linkOnRegranted(
  LinkClientApi client,
  Set<LinkPermission> permissions,
  void Function() regained,
) {
  if (client is! LinkHostPermissionsClient) return null;
  final host = client as LinkHostPermissionsClient;
  Set<LinkPermission>? heard() =>
      client.connectionState == LinkConnectionState.connected
      ? host.hostPermissions
      : null;
  return Stream<void>.multi((controller) {
    var last = heard();
    // Forgotten while away; on connecting, what the welcome said.
    final connections = client.connectionStates.listen((_) => last = heard());
    final changes = host.hostPermissionChanges.listen((next) {
      final before = last;
      last = next;
      if (before == null || next == null) return;
      if (client.connectionState != LinkConnectionState.connected) return;
      if (permissions.any((p) => next.contains(p) && !before.contains(p))) {
        regained();
      }
    });
    controller.onCancel = () =>
        Future.wait([connections.cancel(), changes.cancel()]);
  }).listen(null);
}
