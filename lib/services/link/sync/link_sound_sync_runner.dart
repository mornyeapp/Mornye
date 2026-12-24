import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/sync/link_sound_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sound_sync_store.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkSoundSync');

/// Sound sync timing. Tests override it with short delays.
class LinkSoundSyncSettings {
  const LinkSoundSyncSettings({
    this.localDebounce = const Duration(seconds: 3),
    this.messageDebounce = const Duration(milliseconds: 500),
  });

  /// Quiet time after a local edit (a slider being dragged, a preset being
  /// saved) before it is sent.
  final Duration localDebounce;

  /// Coalesces bursts of `preferences.changed` messages.
  final Duration messageDebounce;
}

final linkSoundSyncSettingsProvider = Provider<LinkSoundSyncSettings>(
  (ref) => const LinkSoundSyncSettings(),
);

/// The phone's "Sync sound settings" choice, off until turned on.
@immutable
class LinkSoundSyncOption {
  const LinkSoundSyncOption({this.loaded = false, this.enabled = false});

  /// The saved choice was read.
  final bool loaded;
  final bool enabled;
}

/// Keeps [LinkSoundSyncOption] in shared preferences. Tests pass [initial],
/// which skips reading it.
class LinkSoundSyncOptionNotifier extends Notifier<LinkSoundSyncOption> {
  LinkSoundSyncOptionNotifier({this.initial, this.preference = enabledKey});

  static const enabledKey = 'link_phone_sync_sound';
  static const profileKey = 'link_phone_sync_profile';
  static const appKey = 'link_phone_sync_app';

  final LinkSoundSyncOption? initial;

  /// The preference holding this switch; each synced group has its own.
  final String preference;

  @override
  LinkSoundSyncOption build() {
    if (initial case final option?) return option;
    unawaited(_restore());
    return const LinkSoundSyncOption();
  }

  Future<void> _restore() async {
    var enabled = false;
    try {
      enabled =
          (await SharedPreferences.getInstance()).getBool(preference) ?? false;
    } on Object catch (error) {
      _log.w('Could not read the sync choice $preference: $error');
    }
    // A choice made meanwhile stands.
    if (ref.mounted && !state.loaded) {
      state = LinkSoundSyncOption(loaded: true, enabled: enabled);
    }
  }

  /// Turning it off only stops syncing; nothing synced is removed.
  void setEnabled(bool enabled) {
    state = LinkSoundSyncOption(loaded: true, enabled: enabled);
    unawaited(() async {
      try {
        await (await SharedPreferences.getInstance()).setBool(
          preference,
          enabled,
        );
      } on Object catch (error) {
        _log.w('Could not save the sync choice $preference: $error');
      }
    }());
  }
}

final linkSoundSyncOptionProvider =
    NotifierProvider<LinkSoundSyncOptionNotifier, LinkSoundSyncOption>(
      LinkSoundSyncOptionNotifier.new,
    );

/// What a synced group moves beside its items, such as a picture too large
/// to keep in them. The phone and the desktop use the same one.
abstract interface class LinkSyncCarrier {
  /// Before merging a peer's [items], which came in [message]. Returns the
  /// items to merge and whether one was left out because what it needs did
  /// not come along; the peer then sends again with [attach].
  Future<(List<LinkSoundItem>, bool)> receive(
    Map<dynamic, dynamic> message,
    List<LinkSoundItem> items,
  );

  /// Fields to send beside this device's items [mine] to a peer that sent
  /// [theirs], or that [asked] for them.
  Future<Map<String, dynamic>> attach(
    List<LinkSoundItem> mine,
    List<LinkSoundItem> theirs, {
    bool asked = false,
  });
}

/// The reply field that asks the phone to send again with what its
/// [LinkSyncCarrier.attach] gives.
const linkSyncResendField = 'resend';

/// One group of values Mornye Link keeps equal on two devices: where it is
/// exchanged, the phone's switch for it and what counts as editing it.
@immutable
class LinkSyncGroup {
  const LinkSyncGroup({
    required this.op,
    required this.label,
    required this.option,
    required this.sync,
    required this.edits,
    this.scope,
    this.carrier,
  });

  /// The operation this group exchanges through.
  final String op;

  /// The `scope` of this group's `preferences.changed`; null for sound.
  final String? scope;

  /// What this group syncs, for the log.
  final String label;

  /// The phone's switch for this group.
  final ProviderListenable<LinkSoundSyncOption> option;

  /// This group's state on this device.
  final ProviderListenable<LinkSoundSync> sync;

  /// What changes when this device edits one of the group's values.
  final List<ProviderListenable<Object?>> edits;

  /// Moves what the group keeps outside its items, if anything.
  final ProviderListenable<LinkSyncCarrier>? carrier;
}

final linkSoundSyncGroup = LinkSyncGroup(
  op: LinkSoundSyncOps.preferences,
  label: 'sound settings',
  option: linkSoundSyncOptionProvider,
  sync: linkSoundSyncProvider,
  edits: [
    equalizerProvider.select((state) => state.presets),
    settingsProvider.select(
      (settings) => linkSoundCanonical(linkSoundSettingValues(settings)),
    ),
    songLyricsOffsetsProvider,
  ],
);

/// Keeps one group of the phone's values equal to the linked computer's
/// while the group's switch is on: when the switch turns on, on connect,
/// when the computer sends `preferences.changed` for the group, and after a
/// local edit (debounced). Each run is one `POST` exchange of the group's
/// operation (see link_sound_sync_protocol.dart). A computer without the
/// operation is left alone until the next connection.
///
/// App-lifetime on phones: the app root keeps it alive.
class LinkPreferenceSyncRunner extends Notifier<void> {
  LinkPreferenceSyncRunner(this._group, this._serverId);

  final LinkSyncGroup _group;
  final String _serverId;
  int? _sentRevision;

  LinkClientApi? _client;
  StreamSubscription<LinkConnectionState>? _states;
  StreamSubscription<Map<String, dynamic>>? _messages;
  StreamSubscription<void>? _regranted;
  Timer? _debounce;
  bool _debouncedForce = false;
  Future<void>? _running;
  bool? _pendingForce;
  bool _unsupported = false;

  bool get _enabled => ref.read(_group.option).enabled;

  @override
  void build() {
    ref.onDispose(_detach);
    linkComputerRegrants(
      ref,
      () => _client,
      LinkPermission.settings,
      () => unawaited(_run(force: true)),
    );
    ref.listen(_group.option, (previous, option) {
      if (previous?.enabled == option.enabled) return;
      if (option.enabled) {
        unawaited(_run(force: true));
      } else {
        _debounce?.cancel();
        _debouncedForce = false;
      }
    });
    for (final edit in _group.edits) {
      ref.listen(edit, (_, _) => _localChanged());
    }
    final clientProvider = linkClientForServerProvider(_serverId);
    final changes = ref.watch(_group.sync).changes;
    void changed() {
      if (changes.value != _sentRevision) _localChanged();
    }

    changes.addListener(changed);
    ref.onDispose(() => changes.removeListener(changed));
    ref.listen(clientProvider, (_, client) => _attach(client));
    _attach(ref.read(clientProvider));
  }

  /// Syncs now; completes when done. Does nothing while the switch is off.
  Future<void> syncNow() => _run(force: true);

  void _attach(LinkClientApi? client) {
    if (identical(client, _client)) return;
    _detach();
    _client = client;
    if (client == null) return;
    _states = client.connectionStates.listen((connection) {
      if (connection == LinkConnectionState.connected) {
        _unsupported = false;
        unawaited(_run(force: true));
      } else {
        _debounce?.cancel();
      }
    });
    _messages = client.messages.listen((message) {
      if (message['type'] == LinkSoundSyncMessages.preferencesChanged &&
          message['scope'] == _group.scope) {
        _schedule(
          ref.read(linkSoundSyncSettingsProvider).messageDebounce,
          force: true,
        );
      }
    });
    // Changes the host held back while settings were off.
    _regranted = linkOnRegranted(client, const {
      LinkPermission.settings,
    }, () => unawaited(_run(force: true)));
    if (client.connectionState == LinkConnectionState.connected) {
      // Never start work while building; start after build returns.
      scheduleMicrotask(() {
        if (ref.mounted && identical(client, _client)) {
          unawaited(_run(force: true));
        }
      });
    }
  }

  void _detach() {
    _debounce?.cancel();
    _debouncedForce = false;
    unawaited(_states?.cancel());
    unawaited(_messages?.cancel());
    unawaited(_regranted?.cancel());
    _states = null;
    _messages = null;
    _regranted = null;
    _client = null;
    _sentRevision = null;
    _unsupported = false;
  }

  void _localChanged() {
    if (!_enabled) return;
    _schedule(ref.read(linkSoundSyncSettingsProvider).localDebounce);
  }

  void _schedule(Duration delay, {bool force = false}) {
    if (_client == null || !_enabled) return;
    _debouncedForce = _debouncedForce || force;
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      final next = _debouncedForce;
      _debouncedForce = false;
      unawaited(_run(force: next));
    });
  }

  /// Runs after the sync in progress, merging requests that arrive
  /// meanwhile. [force] exchanges even without a local edit.
  Future<void> _run({bool force = false}) {
    final running = _running;
    if (running != null) {
      _pendingForce = (_pendingForce ?? false) || force;
      return running;
    }
    final done = () async {
      // The caller's synchronous code (and build) finishes first.
      await Future<void>.value();
      var next = force;
      try {
        while (true) {
          final client = _client;
          if (client != null) await _syncOnce(client, force: next);
          final pending = _pendingForce;
          _pendingForce = null;
          if (pending == null) break;
          next = pending;
        }
      } finally {
        _running = null;
      }
    }();
    _running = done;
    return done;
  }

  Future<void> _syncOnce(LinkClientApi client, {required bool force}) async {
    if (!ref.mounted ||
        !_enabled ||
        _unsupported ||
        client.connectionState != LinkConnectionState.connected ||
        !await linkComputerAllowsSync(ref, client, LinkPermission.settings)) {
      return;
    }
    final op = _group.op;
    final label = _group.label;
    final sync = ref.read(_group.sync);
    final carrier = switch (_group.carrier) {
      final provider? => ref.read(provider),
      null => null,
    };
    try {
      final mine = await sync.exchange(const []);
      // Another computer may already have captured this edit in the
      // shared ledger. Each host acknowledges its own last revision.
      bool current() =>
          ref.mounted &&
          identical(_client, client) &&
          _enabled &&
          client.connectionState == LinkConnectionState.connected &&
          ref
              .read(linkComputerPermissionsProvider)
              .allows(_serverId, LinkPermission.settings);
      if (!current() || (!force && _sentRevision == mine.revision)) return;
      final body = {
        'device': mine.device,
        'items': [for (final item in mine.items) item.toJson()],
      };
      var reply = await client.post(op, body);
      if (!current()) return;
      if (carrier != null &&
          reply is Map &&
          reply[linkSyncResendField] == true) {
        final attachments = await carrier.attach(
          mine.items,
          const [],
          asked: true,
        );
        if (!current()) return;
        reply = await client.post(op, {...body, ...attachments});
        if (!current()) return;
      }
      if (reply is! Map || reply['items'] is! List) {
        throw const LinkException('invalid', 'Malformed preferences reply');
      }
      final peer = reply['device'];
      var items = LinkSoundItem.listFromJson(
        reply['items'],
        fallbackOrigin: peer is String ? peer : null,
      );
      if (carrier != null) (items, _) = await carrier.receive(reply, items);
      if (!current()) return;
      final applied = await sync.exchange(items);
      if (!current()) return;
      // Don't echo a peer's own reply. If a different edit landed during
      // the request, only the version we actually sent was acknowledged.
      _sentRevision =
          applied.captured == 0 &&
              applied.revision == mine.revision + (applied.applied > 0 ? 1 : 0)
          ? applied.revision
          : mine.revision;
      if (applied.applied > 0) {
        _log.i('Applied ${applied.applied} $label from the computer');
      }
    } on LinkException catch (error) {
      if (error.code == 'not_found') {
        // An older computer: try again after the next connection.
        _unsupported = true;
        return;
      }
      _log.w('Sync of $label failed: $error');
    } on Object catch (error) {
      _log.w('Sync of $label failed: $error');
    }
  }
}

class LinkSoundSyncRunner extends LinkPreferenceSyncRunner {
  LinkSoundSyncRunner(String serverId) : super(linkSoundSyncGroup, serverId);
}

final linkSoundSyncRunnerForServerProvider = NotifierProvider.autoDispose
    .family<LinkSoundSyncRunner, void, String>(
      (serverId) => LinkSoundSyncRunner(serverId),
    );
