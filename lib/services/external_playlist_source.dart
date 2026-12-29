import 'dart:async';
import 'dart:isolate';

import 'package:mornye/models/extension.dart';
import 'package:mornye/models/external_playlist.dart';
import 'package:mornye/services/extension_link_resolver.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/extension_session_callback.dart';

typedef VerifyPlaylistProvider = Future<bool> Function(String providerId);

/// Resolves only through an installed metadata provider. An automatic check
/// has no verification callback and cannot launch any authentication UI.
class ExternalPlaylistSource {
  const ExternalPlaylistSource(this.extensions);

  final List<Extension> Function() extensions;
  static const _timeout = Duration(seconds: 40);

  // A timeout cannot stop the extension, so it only frees the sync queue from
  // a hung one. A long playlist is read page by page and needs minutes.
  static const _loadTimeout = Duration(minutes: 5);

  Extension provider(String? id) {
    final result = extensions()
        .where(
          (e) =>
              e.id == id &&
              e.enabled &&
              e.status != 'error' &&
              e.hasMetadataProvider,
        )
        .firstOrNull;
    if (result == null) throw PlaylistSyncFailure.unsupported;
    return result;
  }

  static Uri _playlistUrl(String input) {
    final text = input.trim();
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        text.contains(RegExp(r'\s')) ||
        text.contains('\\')) {
      throw PlaylistSyncFailure.invalidUrl;
    }
    // Keep only resource selectors. In particular never cache or forward
    // share parameters, fragments or access tokens from the clipboard.
    final selectors = {
      for (final entry in uri.queryParameters.entries)
        if (const {'list', 'id', 'playlist_id'}.contains(entry.key) &&
            externalPlaylistResourceId.hasMatch(entry.value))
          entry.key: entry.value,
    };
    final base = Uri.parse(uri.removeFragment().toString().split('?').first);
    return selectors.isEmpty ? base : base.replace(queryParameters: selectors);
  }

  Future<ExternalPlaylist> resolve(
    String input, {
    VerifyPlaylistProvider? verify,
  }) async {
    final uri = _playlistUrl(input);
    final url = uri.toString();
    final handler = provider(
      await PlatformBridge.findURLHandler(url).timeout(_timeout),
    );
    return _request(handler.id, verify, () async {
      final result = await PlatformBridge.handleURLWithExtension(
        url,
        fresh: true,
      ).timeout(_loadTimeout);
      if (result == null ||
          result['extension_id'] != handler.id ||
          result['type'] == null ||
          result['type'] == '') {
        throw PlaylistSyncFailure.unavailable;
      }
      if (result['type'] != 'playlist') throw PlaylistSyncFailure.notPlaylist;
      var id = (result['id'] as String?)?.trim() ?? '';
      // Some URL handlers only return the name and songs. Accept a standard
      // playlist path after type resolution, then verify it by ID below.
      if (id.isEmpty) {
        final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
        if (parts.length >= 2 && parts[parts.length - 2] == 'playlist') {
          id = parts.last;
        }
      }
      if (!externalPlaylistResourceId.hasMatch(id)) {
        throw PlaylistSyncFailure.unsupported;
      }
      return _load(handler, id);
    });
  }

  Future<ExternalPlaylist> refresh(
    ExternalPlaylistLink link, {
    VerifyPlaylistProvider? verify,
  }) => _request(
    link.providerId,
    verify,
    () => _load(provider(link.providerId), link.remoteId),
  );

  Future<ExternalPlaylist> _request(
    String id,
    VerifyPlaylistProvider? verify,
    Future<ExternalPlaylist> Function() request,
  ) async {
    try {
      return await request();
    } on PlaylistSyncFailure {
      rethrow;
    } catch (error) {
      if (isExtensionVerificationRequired(error)) {
        if (verify != null && await verify(id)) {
          return _request(id, null, request);
        }
        throw PlaylistSyncFailure.verification;
      }
      if (RegExp(
        r'\b429\b|rate limit|too many requests',
        caseSensitive: false,
      ).hasMatch(error.toString())) {
        throw PlaylistSyncFailure.rateLimited;
      }
      throw PlaylistSyncFailure.unavailable;
    }
  }

  Future<ExternalPlaylist> _load(Extension handler, String id) async {
    final data = await PlatformBridge.getProviderMetadata(
      handler.id,
      'playlist',
      id,
      fresh: true,
    ).timeout(_loadTimeout);
    final info = data['playlist_info'];
    final items = data['track_list'];
    if (info is! Map ||
        items is! List ||
        info['id'] != id ||
        info['provider_id'] != handler.id ||
        info['name'] is! String ||
        (info['name'] as String).trim().isEmpty) {
      throw PlaylistSyncFailure.incomplete;
    }
    final name = (info['name'] as String).trim();
    final complete = info['tracks_complete'] == true;
    final providerId = handler.id;
    final providerName = handler.displayName.trim().isEmpty
        ? handler.id
        : handler.displayName;
    if (items.length >= 256) {
      return Isolate.run(
        () => _decode(providerId, providerName, id, name, items, complete),
      );
    }
    return _decode(providerId, providerName, id, name, items, complete);
  }

  static ExternalPlaylist _decode(
    String providerId,
    String providerName,
    String id,
    String name,
    List<dynamic> items,
    bool complete,
  ) {
    final tracks =
        ExtensionLinkResolver.tracksOf({
              'type': 'playlist',
              'extension_id': providerId,
              'name': name,
              'tracks': items,
            })
            .where(
              (track) =>
                  track.id.trim().isNotEmpty &&
                  track.name.trim().isNotEmpty &&
                  !track.isCollection,
            )
            .toList();
    final whole = complete && tracks.length == items.length;
    if (tracks.isEmpty && !whole) throw PlaylistSyncFailure.incomplete;
    return ExternalPlaylist(
      providerId: providerId,
      providerName: providerName,
      remoteId: id,
      name: name,
      tracks: tracks,
      complete: whole,
    );
  }
}
