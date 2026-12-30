import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/sync/link_collection_sync_store.dart';
import 'package:mornye/services/link/sync/link_history_sync_store.dart';
import 'package:mornye/services/link/sync/link_history_artwork.dart';
import 'package:mornye/services/link/sync/link_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sync_store.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkSyncRunner');

/// Sync timing. Tests override [linkSyncSettingsProvider] with short delays.
class LinkSyncSettings {
  const LinkSyncSettings({
    this.localDebounce = const Duration(seconds: 5),
    this.messageDebounce = const Duration(milliseconds: 500),
    this.historyInterval = const Duration(minutes: 1),
    this.historyPeriod = const Duration(minutes: 10),
  });

  /// Quiet time after a local collection change before it is pushed.
  final Duration localDebounce;

  /// Coalesces bursts of `collections.changed` messages.
  final Duration messageDebounce;

  /// History runs with a collections sync at most this often.
  final Duration historyInterval;

  /// History also runs on its own this often while connected.
  final Duration historyPeriod;
}

final linkSyncSettingsProvider = Provider<LinkSyncSettings>(
  (ref) => const LinkSyncSettings(),
);

/// Writes buffered listening time before history is pushed.
final linkHistoryFlushProvider = Provider<Future<void> Function()>(
  (ref) => listeningRecorder.flush,
);

/// Reloads the statistics screens after peer listening was applied.
void refreshLinkListeningProviders(Ref ref) =>
    listeningRecordProviders.forEach(ref.invalidate);

/// What the phone's sync is doing, for the Link UI.
class LinkSyncStatus {
  const LinkSyncStatus({
    this.serverId,
    this.syncing = false,
    this.lastSyncedMs,
    this.error,
  });

  /// The linked desktop, or null when none is paired.
  final String? serverId;
  final bool syncing;

  /// When the last sync with [serverId] finished, in Unix milliseconds.
  final int? lastSyncedMs;

  /// The last sync's failure, cleared by the next success.
  final String? error;

  LinkSyncStatus copyWith({
    bool? syncing,
    int? lastSyncedMs,
    String? Function()? error,
  }) => LinkSyncStatus(
    serverId: serverId,
    syncing: syncing ?? this.syncing,
    lastSyncedMs: lastSyncedMs ?? this.lastSyncedMs,
    error: error == null ? this.error : error(),
  );
}

class _SyncRequest {
  const _SyncRequest({
    this.collections = false,
    this.history = false,
    this.pull = false,
  });

  static const all = _SyncRequest(collections: true, history: true, pull: true);

  final bool collections;
  final bool history;

  /// Pull even when there is nothing local to push.
  final bool pull;

  _SyncRequest merge(_SyncRequest other) => _SyncRequest(
    collections: collections || other.collections,
    history: history || other.history,
    pull: pull || other.pull,
  );
}

String _prefsKey(String serverId, String name) => 'link_sync_${serverId}_$name';

class _SyncCancelled implements Exception {
  const _SyncCancelled();
}

/// Keeps the phone's collections and listening history in sync with the
/// linked desktop: on connect, when the desktop sends `collections.changed`,
/// after local collection edits (debounced), and on [syncNow]. Pull applies
/// the desktop's changes since the stored cursor by last writer wins, push
/// sends the changes the desktop did not author since this device's own
/// cursor, and a push that changed something tells the desktop with
/// `collections.changed`. Cursors per `serverId` live in SharedPreferences
/// (`link_sync_*`) and only advance after a page succeeded, so an
/// interrupted sync resumes safely; a replaced desktop database (new sync
/// id or lower sequence) restarts both directions from zero.
///
/// App-lifetime on phones: the app root keeps it alive.
class LinkSyncRunner extends Notifier<LinkSyncStatus> {
  LinkSyncRunner(this._serverId);

  final String _serverId;
  LinkClientApi? _client;
  ProviderSubscription<LibraryCollectionsState>? _collections;
  StreamSubscription<LinkConnectionState>? _states;
  StreamSubscription<Map<String, dynamic>>? _messages;
  StreamSubscription<void>? _regranted;
  Timer? _debounce;
  Timer? _historyTimer;
  _SyncRequest? _debounced;
  Future<void>? _running;
  _SyncRequest? _pending;
  DateTime? _lastHistory;
  var _artworkDue = true;

  @override
  LinkSyncStatus build() {
    ref.onDispose(_detach);
    final clientProvider = linkClientForServerProvider(_serverId);
    ref.listen(clientProvider, (_, client) => _attach(client));
    final client = ref.read(clientProvider);
    linkComputerRegrants(
      ref,
      () => _client,
      LinkPermission.collections,
      () => unawaited(syncNow()),
    );
    _attach(client, building: true);
    return LinkSyncStatus(serverId: client?.server.serverId);
  }

  /// Syncs collections and history now; completes when done.
  Future<void> syncNow() {
    _artworkDue = true;
    return _run(_SyncRequest.all);
  }

  void _attach(LinkClientApi? client, {bool building = false}) {
    if (identical(client, _client)) return;
    _detach();
    _client = client;
    if (!building) {
      state = LinkSyncStatus(serverId: client?.server.serverId);
    }
    if (client == null) return;
    _collections = ref.listen(
      libraryCollectionsProvider,
      (_, _) => _schedule(
        const _SyncRequest(collections: true),
        ref.read(linkSyncSettingsProvider).localDebounce,
      ),
    );
    _states = client.connectionStates.listen((connection) {
      if (connection == LinkConnectionState.connected) {
        _connected();
      } else {
        _debounce?.cancel();
        _historyTimer?.cancel();
      }
    });
    _messages = client.messages.listen((message) {
      if (message['type'] == LinkMessageTypes.collectionsChanged) {
        _schedule(
          const _SyncRequest(collections: true, pull: true),
          ref.read(linkSyncSettingsProvider).messageDebounce,
        );
      }
    });
    // Changes the host held back while collections were off.
    _regranted = linkOnRegranted(client, const {
      LinkPermission.collections,
    }, () => unawaited(syncNow()));
    unawaited(_loadLastSynced(client));
    if (client.connectionState == LinkConnectionState.connected) {
      // Never change state while building; start after build returns.
      scheduleMicrotask(_connected);
    }
  }

  void _connected() {
    final client = _client;
    if (client == null || !ref.mounted) return;
    _historyTimer?.cancel();
    _historyTimer = Timer.periodic(
      ref.read(linkSyncSettingsProvider).historyPeriod,
      (_) => unawaited(_run(const _SyncRequest(history: true))),
    );
    unawaited(syncNow());
  }

  Future<void> _loadLastSynced(LinkClientApi client) async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(_prefsKey(client.server.serverId, 'last_ms'));
    if (last == null || !ref.mounted || !identical(client, _client)) return;
    state = state.copyWith(lastSyncedMs: last);
  }

  void _detach() {
    _debounce?.cancel();
    _historyTimer?.cancel();
    _debounced = null;
    _pending = null;
    _lastHistory = null;
    _collections?.close();
    _collections = null;
    unawaited(_states?.cancel());
    unawaited(_messages?.cancel());
    unawaited(_regranted?.cancel());
    _states = null;
    _messages = null;
    _regranted = null;
    _client = null;
  }

  void _schedule(_SyncRequest request, Duration delay) {
    if (_client == null) return;
    _debounced = _debounced?.merge(request) ?? request;
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      final next = _debounced;
      _debounced = null;
      if (next != null) unawaited(_run(next));
    });
  }

  /// Merge calls in this turn. Changes during a sync still get a follow-up.
  Future<void> _run(_SyncRequest request) {
    _pending = _pending?.merge(request) ?? request;
    return _running ??= _drain();
  }

  Future<void> _drain() async {
    await Future<void>.value();
    try {
      while (true) {
        final next = _pending;
        if (next == null) break;
        _pending = null;
        final client = _client;
        if (client != null &&
            await linkComputerAllowsSync(
              ref,
              client,
              LinkPermission.collections,
            )) {
          await _syncOnce(client, next);
        }
      }
    } finally {
      _running = null;
    }
  }

  /// The phone can be unlinked or lose permission while a page is in flight.
  void _checkActive(LinkClientApi client) {
    if (!ref.mounted ||
        !identical(client, _client) ||
        client.connectionState != LinkConnectionState.connected ||
        !ref
            .read(linkComputerPermissionsProvider)
            .allows(_serverId, LinkPermission.collections)) {
      throw const _SyncCancelled();
    }
  }

  Future<void> _syncOnce(LinkClientApi client, _SyncRequest request) async {
    final serverId = client.server.serverId;
    try {
      _checkActive(client);
      final settings = ref.read(linkSyncSettingsProvider);
      final collections = ref.read(linkCollectionSyncStoreProvider);
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final lastHistory = _lastHistory;
      final collectionsDue =
          request.collections &&
          (request.pull ||
              await collections.latestLocalSeq() >
                  (prefs.getInt(_prefsKey(serverId, 'collections_push')) ?? 0));
      // History rides along with a collections sync at most once per
      // interval.
      final history =
          request.history ||
          (collectionsDue &&
              (lastHistory == null ||
                  now.difference(lastHistory) >= settings.historyInterval));
      if (!collectionsDue && !history) return;
      _checkActive(client);
      state = state.copyWith(syncing: true);
      var pushed = 0;
      if (collectionsDue) {
        pushed = await _syncCollections(client, collections, prefs);
        _checkActive(client);
      }
      if (history) {
        // A failed attempt counts too, or every edit would repeat it.
        _lastHistory = now;
        await _syncHistory(client, prefs);
        _checkActive(client);
      }
      if (pushed > 0) {
        client.send({'type': LinkMessageTypes.collectionsChanged});
      }
      final finished = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt(_prefsKey(serverId, 'last_ms'), finished);
      if (ref.mounted && identical(client, _client)) {
        state = state.copyWith(
          syncing: false,
          lastSyncedMs: finished,
          error: () => null,
        );
      }
    } on _SyncCancelled {
      if (ref.mounted && identical(client, _client) && state.syncing) {
        state = state.copyWith(syncing: false);
      }
    } on Object catch (error) {
      _log.w('Link sync with $serverId failed: $error');
      if (ref.mounted && identical(client, _client)) {
        state = state.copyWith(syncing: false, error: () => error.toString());
      }
    }
  }

  /// Returns how many pushed changes the desktop applied.
  Future<int> _syncCollections(
    LinkClientApi client,
    LinkCollectionSyncStore store,
    SharedPreferences prefs,
  ) async {
    final (applied, peer) = await _pull(client, prefs, store);
    if (applied > 0 && ref.mounted) {
      await ref.read(libraryCollectionsProvider.notifier).reloadFromDatabase();
    }
    return _push(client, prefs, store, peer);
  }

  Future<void> _syncHistory(
    LinkClientApi client,
    SharedPreferences prefs,
  ) async {
    final store = ref.read(linkHistorySyncStoreProvider);
    final (applied, peer) = await _pull(client, prefs, store);
    _checkActive(client);
    if (applied > 0) refreshLinkListeningProviders(ref);
    await ref.read(linkHistoryFlushProvider)();
    final pushed = await _push(client, prefs, store, peer);
    _checkActive(client);
    // Looking for missing covers names every song; without new listening the
    // answer stays the same for the length of a connection.
    if (applied > 0 || pushed > 0) _artworkDue = true;
    if (!_artworkDue) return;
    try {
      final changed = await ref
          .read(linkHistoryArtworkProvider)
          .sync(client, checkActive: () => _checkActive(client));
      _artworkDue = false;
      if (changed > 0 && ref.mounted) refreshLinkListeningProviders(ref);
    } on LinkException catch (error) {
      if (error.code != 'not_found') rethrow;
      _artworkDue = false;
    }
  }

  /// Returns how many changes applied and the desktop's sync device id.
  Future<(int, String)> _pull<T extends LinkSyncItem>(
    LinkClientApi client,
    SharedPreferences prefs,
    LinkSyncStore<T> store,
  ) async {
    final device = await store.deviceId();
    final serverId = client.server.serverId;
    final cursorKey = _prefsKey(serverId, '${store.op}_pull');
    final peerKey = _prefsKey(serverId, '${store.op}_peer');
    var since = prefs.getInt(cursorKey) ?? 0;
    var applied = 0;
    while (true) {
      _checkActive(client);
      final reply = await client.get(store.op, {
        'since': '$since',
        'device': device,
        'limit': '$linkSyncPageSize',
      });
      _checkActive(client);
      final page = LinkSyncPage.fromJson<T>(
        reply,
        store.listName,
        store.decode,
      );
      if (page == null) {
        throw const LinkException('invalid', 'Malformed sync page');
      }
      if (prefs.getString(peerKey) != page.device || since > page.latest) {
        // A new or replaced desktop database: exchange everything again.
        await prefs.setString(peerKey, page.device);
        await prefs.setInt(_prefsKey(serverId, '${store.op}_push'), 0);
        if (since > 0) {
          since = 0;
          await prefs.setInt(cursorKey, 0);
          continue;
        }
      }
      if (page.more && page.cursor <= since) {
        throw const LinkException('invalid', 'Sync cursor did not advance');
      }
      if (page.items.isNotEmpty) {
        _checkActive(client);
        applied += (await store.apply(page.items)).applied;
      }
      if (page.cursor != since) await prefs.setInt(cursorKey, page.cursor);
      since = page.cursor;
      if (!page.more) return (applied, page.device);
    }
  }

  /// Send everything the peer did not author, including other peers' edits.
  Future<int> _push<T extends LinkSyncItem>(
    LinkClientApi client,
    SharedPreferences prefs,
    LinkSyncStore<T> store,
    String peer,
  ) async {
    final cursorKey = _prefsKey(client.server.serverId, '${store.op}_push');
    var since = prefs.getInt(cursorKey) ?? 0;
    var applied = 0;
    while (true) {
      _checkActive(client);
      final page = await store.changesSince(since, excludeOrigin: peer);
      if (since > page.latest) {
        // The saved cursor belongs to a previous local database.
        since = 0;
        continue;
      }
      if (page.items.isNotEmpty) {
        _checkActive(client);
        final reply = await client.post(store.op, {
          'device': page.device,
          store.listName: [for (final item in page.items) item.toJson()],
        });
        _checkActive(client);
        applied += linkSyncInt(reply is Map ? reply['applied'] : null) ?? 0;
      }
      if (prefs.getInt(cursorKey) != page.cursor) {
        await prefs.setInt(cursorKey, page.cursor);
      }
      since = page.cursor;
      if (!page.more) return applied;
    }
  }
}

final linkSyncRunnerForServerProvider = NotifierProvider.autoDispose
    .family<LinkSyncRunner, LinkSyncStatus, String>(
      (serverId) => LinkSyncRunner(serverId),
    );
