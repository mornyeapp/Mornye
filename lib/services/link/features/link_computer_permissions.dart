import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('LinkComputerPermissions');

/// What [permission] needs on this phone before it does anything: showing
/// this phone's songs, for playing or deleting them there.
List<LinkPermission> linkComputerRequires(LinkPermission permission) =>
    switch (permission) {
      LinkPermission.stream ||
      LinkPermission.files => const [LinkPermission.catalog],
      LinkPermission.relay => const [LinkPermission.player],
      _ => const [],
    };

/// Whether other phones may reach this phone's music through a computer,
/// and through a phone shared with others, until the owner chooses.
const linkRelayDefaultOnComputer = true;
const linkRelayDefaultOnPhone = false;

bool _defaultChoice(LinkPermission permission, bool phoneHost) =>
    permission != LinkPermission.relay ||
    (phoneHost ? linkRelayDefaultOnPhone : linkRelayDefaultOnComputer);

/// What a host may do on this phone until the owner chooses: everything,
/// with [LinkPermission.relay] by the host's kind.
Set<LinkPermission> linkComputerDefaults({required bool phoneHost}) => {
  for (final permission in LinkPermission.values)
    if (_defaultChoice(permission, phoneHost)) permission,
};

/// [chosen] without the permissions whose requirements are off.
Set<LinkPermission> linkComputerEffective(Set<LinkPermission> chosen) => {
  for (final permission in chosen)
    if (linkComputerRequires(permission).every(chosen.contains)) permission,
};

/// What each paired computer may do on this phone, by server ID. A computer
/// without an entry may do everything, as before these choices existed;
/// one whose choices could not be read may do nothing until they are set.
@immutable
class LinkComputerPermissions {
  const LinkComputerPermissions({
    this.loaded = false,
    this.stored = const {},
    this.unreadable = const {},
    this.allUnreadable = false,
  });

  /// The saved choices were read. Until then no computer is allowed
  /// anything.
  final bool loaded;

  /// The saved names by server ID, with names a newer version wrote.
  final Map<String, List<String>> stored;

  /// Server IDs whose saved choices could not be read, or were lost and
  /// must be set again.
  final Set<String> unreadable;

  /// Nothing could be read, not even which computers are paired: until the
  /// next start no computer without a choice set since may do anything.
  /// Never saved.
  final bool allUnreadable;

  /// Whether [serverId]'s choices could not be read and must be set again.
  bool unreadableFor(String serverId) =>
      !stored.containsKey(serverId) &&
      (allUnreadable || unreadable.contains(serverId));

  /// The owner's choices for [serverId], also those waiting for a
  /// requirement. [phoneHost]: it is a phone shared with others.
  Set<LinkPermission> chosenFor(String serverId, {bool phoneHost = false}) =>
      switch (stored[serverId]) {
        final names? => linkChosenPermissionsFromJson(names)!,
        null when unreadableFor(serverId) => const {},
        null => linkComputerDefaults(phoneHost: phoneHost),
      };

  LinkComputerPermissions _withChoice(String serverId, List<String> names) =>
      LinkComputerPermissions(
        loaded: loaded,
        stored: {...stored, serverId: names},
        unreadable: {...unreadable}..remove(serverId),
        allUnreadable: allUnreadable,
      );

  /// What [serverId] may do now.
  Set<LinkPermission> grantedTo(String serverId, {bool phoneHost = false}) =>
      loaded
      ? linkComputerEffective(chosenFor(serverId, phoneHost: phoneHost))
      : const {};

  /// Messages and sync pages only need one permission. Check its current
  /// choice and dependencies without building the full sets for the UI.
  bool allows(
    String serverId,
    LinkPermission permission, {
    bool phoneHost = false,
  }) {
    if (!loaded) return false;
    final names = stored[serverId];
    if (names == null && unreadableFor(serverId)) return false;
    bool chosen(LinkPermission p) =>
        names?.contains(p.wire) ?? _defaultChoice(p, phoneHost);
    return chosen(permission) && linkComputerRequires(permission).every(chosen);
  }

  /// Whether [serverId] may do less than it may before the owner chooses.
  bool limited(String serverId, {bool phoneHost = false}) =>
      !linkComputerEffective(
        chosenFor(serverId, phoneHost: phoneHost),
      ).containsAll(linkComputerDefaults(phoneHost: phoneHost));
}

/// Keeps [LinkComputerPermissions] in shared preferences. Tests pass
/// [initial], which skips reading them.
class LinkComputerPermissionsNotifier
    extends Notifier<LinkComputerPermissions> {
  LinkComputerPermissionsNotifier({this.initial});

  static const prefsKey = 'link_computer_permissions';

  /// The entry saved for a computer whose choices were lost: it may do
  /// nothing until they are set again.
  static const setAgain = {'setAgain': true};

  final LinkComputerPermissions? initial;
  Future<void>? _loading;

  /// The saved entries as read, also those that could not be: a save keeps
  /// every entry it does not change.
  var _saved = <String, Object?>{};
  Future<void> _saving = Future.value();

  Future<void> ensureLoaded() => _loading ?? Future.value();

  @override
  LinkComputerPermissions build() {
    if (initial case final permissions?) {
      _saved = {...permissions.stored};
      return permissions;
    }
    _loading = _restore();
    return const LinkComputerPermissions();
  }

  Future<void> _restore() async {
    final stored = <String, List<String>>{};
    final unreadable = <String>{};
    var saved = <String, Object?>{};
    var allUnreadable = false;
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw != null) {
        final json = jsonDecode(raw);
        if (json is! Map) throw const FormatException('Not an object');
        saved = {
          for (final MapEntry(:key, :value) in json.entries) '$key': value,
        };
      }
    } on Object catch (error) {
      _log.w('Could not read what paired computers may do: $error');
      final lost = await _lose(prefs);
      allUnreadable = lost == null;
      saved = lost ?? {};
    }
    // Each computer on its own: one damaged entry narrows only its own.
    for (final MapEntry(:key, :value) in saved.entries) {
      if (value is List && value.every((name) => name is String)) {
        stored[key] = value.cast<String>().toList();
      } else {
        unreadable.add(key);
      }
    }
    _saved = saved;
    if (ref.mounted) {
      state = LinkComputerPermissions(
        loaded: true,
        stored: stored,
        unreadable: unreadable,
        allUnreadable: allUnreadable,
      );
    }
  }

  /// Saves [setAgain] for each computer paired now in place of choices that
  /// could not be read, so one paired later starts with everything as usual.
  /// Null when the paired computers cannot be told.
  Future<Map<String, Object?>?> _lose(SharedPreferences? prefs) async {
    if (prefs == null) return null;
    final Map<String, Object?> lost;
    try {
      lost = {
        for (final server in await ref.read(linkClientStoreProvider).servers())
          server.serverId: setAgain,
      };
    } on Object catch (error) {
      _log.w('Could not list the paired computers: $error');
      return null;
    }
    try {
      if (!await prefs.setString(prefsKey, jsonEncode(lost))) {
        throw StateError('Shared preferences refused the value');
      }
    } on Object catch (error) {
      // Read damaged again at the next start, so it narrows again.
      _log.w('Could not save that the choices must be set again: $error');
    }
    return lost;
  }

  /// Sets what [serverId] may do on this phone, at once for its session.
  /// Throws, with the choices back as they were, when they were not saved.
  Future<void> set(String serverId, Set<LinkPermission> chosen) =>
      _change(serverId, (_) => chosen);

  /// Turns [permission] on or off for [serverId], from its newest choices;
  /// [phoneHost] as in [LinkComputerPermissions.chosenFor].
  Future<void> setOne(
    String serverId,
    LinkPermission permission, {
    required bool allowed,
    bool phoneHost = false,
  }) => _change(
    serverId,
    (chosen) => linkWithPermission(chosen, permission, allowed: allowed),
    phoneHost: phoneHost,
  );

  /// Saves changes one after another, each from the choices before it.
  Future<void> _change(
    String serverId,
    Set<LinkPermission> Function(Set<LinkPermission> chosen) next, {
    bool phoneHost = false,
  }) {
    final change = _saving.then((_) async {
      await ensureLoaded();
      if (!ref.mounted) return;
      final before = state;
      final names = [
        ...linkPermissionsToJson(
          next(before.chosenFor(serverId, phoneHost: phoneHost)),
        ),
        // Names of a newer version stay for when it runs again.
        for (final name in before.stored[serverId] ?? const <String>[])
          if (LinkPermission.fromWire(name) == null) name,
      ];
      final saved = {..._saved, serverId: names};
      state = before._withChoice(serverId, names);
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(prefsKey, jsonEncode(saved))) {
          throw StateError('Shared preferences refused the value');
        }
        _saved = saved;
      } on Object catch (error) {
        _log.w('Could not save what a paired computer may do: $error');
        // Unsaved, it would be lost at the next start.
        if (ref.mounted) state = before;
        rethrow;
      }
    });
    _saving = change.then<void>((_) {}, onError: (Object _) {});
    return change;
  }
}

final linkComputerPermissionsProvider =
    NotifierProvider<LinkComputerPermissionsNotifier, LinkComputerPermissions>(
      LinkComputerPermissionsNotifier.new,
    );

/// Whether the computer [serverId] may do [permission] on this phone.
typedef LinkComputerAllows =
    bool Function(String serverId, LinkPermission permission);

/// Reads [linkComputerPermissionsProvider] when a computer asks.
LinkComputerAllows linkComputerAllowsFrom(Ref ref) =>
    (serverId, permission) =>
        ref.read(linkComputerPermissionsProvider).allows(serverId, permission);

/// Whether [client]'s computer may sync [permission] with this phone, once
/// the saved choices are read.
Future<bool> linkComputerAllowsSync(
  Ref ref,
  LinkClientApi client,
  LinkPermission permission,
) async {
  await ref.read(linkComputerPermissionsProvider.notifier).ensureLoaded();
  return ref.mounted &&
      ref
          .read(linkComputerPermissionsProvider)
          .allows(client.server.serverId, permission);
}

/// Calls [run] when the owner gives [permission] back to [client]'s
/// computer, so a sync it missed runs at once.
void linkComputerRegrants(
  Ref ref,
  LinkClientApi? Function() client,
  LinkPermission permission,
  void Function() run,
) {
  ref.listen(linkComputerPermissionsProvider, (previous, next) {
    final serverId = client()?.server.serverId;
    if (serverId == null || previous == null || !previous.loaded) return;
    if (!previous.allows(serverId, permission) &&
        next.allows(serverId, permission)) {
      run();
    }
  });
}

/// Whether [client]'s computer may do [permission] on this phone; null
/// [allows] lets it do everything. When it may not, tells a computer that
/// knows permissions why its [about] message was dropped.
bool linkComputerAllows(
  LinkClientApi client,
  LinkComputerAllows? allows,
  LinkPermission permission, {
  required String about,
}) {
  if (allows?.call(client.server.serverId, permission) ?? true) return true;
  if (client case final LinkHostPermissionsClient host
      when host.hostPermissions != null) {
    client.send({
      'type': LinkPermissionMessages.refused,
      'about': about,
      'permission': permission.wire,
    });
  }
  return false;
}
