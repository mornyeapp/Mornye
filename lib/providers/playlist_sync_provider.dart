import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/external_playlist.dart';
import 'package:mornye/providers/extension_auto_update_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/external_playlist_source.dart';
import 'package:mornye/services/external_playlist_store.dart';
import 'package:mornye/utils/logger.dart';

final playlistSyncProvider =
    NotifierProvider<PlaylistSyncNotifier, Map<String, AsyncValue<int>>>(
      PlaylistSyncNotifier.new,
    );

final _log = AppLogger('PlaylistSync');

/// Scheduling is per app session, never persisted. The map holds only active
/// requests and failures keyed by link revision, so an old result cannot
/// supply progress or an error to a different link.
class PlaylistSyncNotifier extends Notifier<Map<String, AsyncValue<int>>> {
  PlaylistSyncNotifier({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const cooldown = Duration(minutes: 15);
  static const retryCooldown = Duration(minutes: 1);
  final DateTime Function() _clock;
  DateTime? _lastCheck;
  DateTime? _lastAttempt;
  Future<void>? _checking;
  Future<void> _tail = Future.value();
  final _requests = <String, Future<int>>{};

  @override
  Map<String, AsyncValue<int>> build() => const {};

  Future<void> checkAfterStartup() =>
      _lastCheck == null ? _check() : _checking ?? Future.value();

  Future<void> checkOnResume() {
    final last = _lastCheck;
    if (last == null) return _checking ?? Future.value();
    if (_clock().difference(last) >= cooldown) return _check();
    // Links that failed, such as while offline, need not wait as long.
    final failed = {
      for (final MapEntry(:key, :value) in state.entries)
        if (value.error == PlaylistSyncFailure.unavailable) key,
    };
    if (failed.isEmpty || _clock().difference(_lastAttempt!) < retryCooldown) {
      return _checking ?? Future.value();
    }
    return _check(only: failed);
  }

  Future<void> _check({Set<String>? only}) {
    if (_checking case final running?) return running;
    _lastAttempt = _clock();
    if (only == null) _lastCheck = _lastAttempt;
    return _checking = _scan(only).whenComplete(() => _checking = null);
  }

  Future<void> _scan(Set<String>? only) async {
    try {
      final db = await ref.read(libraryCollectionsDatabaseProvider).database;
      final links = await readExternalPlaylistLinks(db);
      if (!ref.mounted) return;
      final current = links.values.map((e) => e.revision).toSet();
      if (state.isNotEmpty) {
        state = Map.of(state)..removeWhere((key, _) => !current.contains(key));
      }
      if (links.isEmpty) return;
      await ref.read(libraryCollectionsProvider.notifier).ensureLoaded();
      final rateLimited = <String>{};
      for (final link in links.values) {
        if (!ref.mounted) return;
        if (only?.contains(link.revision) == false ||
            rateLimited.contains(link.providerId)) {
          continue;
        }
        final collections = ref.read(libraryCollectionsProvider);
        if (collections.playlistById(link.playlistId) == null) continue;
        try {
          await _automaticSync(link);
        } catch (failure) {
          // A provider failure is visible in management, never a startup dialog.
          if (failure == PlaylistSyncFailure.rateLimited) {
            rateLimited.add(link.providerId);
          }
        }
      }
    } catch (error) {
      _log.w('Could not read linked playlists (${error.runtimeType})');
    }
  }

  Future<void> _automaticSync(ExternalPlaylistLink link) async {
    const limit = Duration(seconds: 30);
    final updates = ref.read(extensionAutoUpdateProvider.notifier);
    final before = updates.latestInstallation(link.providerId);
    if (before != null) await before.timeout(limit);
    if (!ref.mounted) return;
    try {
      await sync(link);
    } on PlaylistSyncFailure catch (failure) {
      // Retry once only if this provider was replaced during the request.
      if (!ref.mounted || failure != PlaylistSyncFailure.unavailable) rethrow;
      final after = updates.latestInstallation(link.providerId);
      if (after == null || identical(before, after)) rethrow;
      await after.timeout(limit);
      if (ref.mounted) await sync(link);
    }
  }

  // One extension request at a time. Enqueue the next automatic check only
  // after this one finishes so a manual request can go next.
  Future<T> _enqueue<T>(Future<T> Function(ExternalPlaylistSource source) run) {
    final task = _tail.then((_) async {
      if (!ref.mounted) throw PlaylistSyncFailure.changed;
      try {
        await ref
            .read(extensionProvider.notifier)
            .ensureInitialized()
            .timeout(const Duration(seconds: 30));
      } catch (_) {
        throw PlaylistSyncFailure.unavailable;
      }
      if (!ref.mounted) throw PlaylistSyncFailure.changed;
      return run(_source);
    });
    _tail = task.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return task;
  }

  ExternalPlaylistSource get _source => ExternalPlaylistSource(() {
    if (!ref.mounted) throw PlaylistSyncFailure.changed;
    final extensions = ref.read(extensionProvider);
    if (!ref.read(settingsProvider).useExtensionProviders) {
      throw PlaylistSyncFailure.unsupported;
    }
    if (!extensions.isInitialized || extensions.isLoading) {
      throw PlaylistSyncFailure.unavailable;
    }
    return extensions.extensions;
  });

  Future<ExternalPlaylist> preview(
    String url, {
    VerifyPlaylistProvider? verify,
  }) => _enqueue((source) => source.resolve(url, verify: verify));

  Future<int> link(String playlistId, ExternalPlaylist playlist) =>
      _apply(playlistId, playlist, null);

  Future<int> _apply(
    String id,
    ExternalPlaylist remote,
    ExternalPlaylistLink? link,
  ) async {
    _source.provider(remote.providerId);
    try {
      return await ref
          .read(libraryCollectionsProvider.notifier)
          .applyExternalPlaylist(id, remote, previous: link);
    } on PlaylistSyncFailure {
      rethrow;
    } catch (_) {
      throw PlaylistSyncFailure.storage;
    }
  }

  /// Join a manual and automatic request for the same version. A new version
  /// always gets a fresh lookup, even within the foreground cooldown.
  Future<int> sync(
    ExternalPlaylistLink link, {
    VerifyPlaylistProvider? verify,
  }) {
    final key = link.revision;
    if (_requests[key] case final pending?) return pending;
    final request = _requests[key] = _refresh(link, verify);
    state = {...state, key: const AsyncLoading<int>()};
    return request;
  }

  Future<int> _refresh(
    ExternalPlaylistLink link,
    VerifyPlaylistProvider? verify,
  ) async {
    final key = link.revision;
    try {
      final added = await _enqueue((source) async {
        final db = await ref.read(libraryCollectionsDatabaseProvider).database;
        if (!await isCurrentExternalPlaylist(db, link)) {
          throw PlaylistSyncFailure.changed;
        }
        final remote = await source.refresh(link, verify: verify);
        return _apply(link.playlistId, remote, link);
      });
      if (ref.mounted) state = Map.of(state)..remove(key);
      return added;
    } catch (error, stack) {
      final failure = error is PlaylistSyncFailure
          ? error
          : PlaylistSyncFailure.unavailable;
      if (ref.mounted) {
        state = {...state, key: AsyncError<int>(failure, stack)};
      }
      throw failure;
    } finally {
      _requests.remove(key);
    }
  }
}
