import 'package:mornye/models/track.dart';

/// Stable resource IDs accepted both from extensions and collection backups.
final externalPlaylistResourceId = RegExp(r'^[a-zA-Z0-9._~-]{1,256}$');

/// Track membership lives in the playlist itself.
class ExternalPlaylistLink {
  const ExternalPlaylistLink({
    required this.playlistId,
    required this.providerId,
    required this.providerName,
    required this.remoteId,
    required this.name,
    required this.lastSync,
    required this.revision,
    this.complete = true,
  });

  final String playlistId;
  final String providerId;
  final String providerName;
  final String remoteId;
  final String name;
  final DateTime lastSync;

  /// Whether the last sync received the whole playlist.
  final bool complete;

  /// Changes on each commit, including reconnecting the same URL.
  final String revision;

  /// The containing playlist supplies the local ID. A restore gets a fresh
  /// revision so requests started before the restore cannot publish to it.
  Map<String, String> toBackupJson() => {
    'providerId': providerId,
    'providerName': providerName,
    'remoteId': remoteId,
    'name': name,
    'lastSync': lastSync.toUtc().toIso8601String(),
  };
}

/// A verified result. The pasted URL never enters collection storage.
class ExternalPlaylist {
  const ExternalPlaylist({
    required this.providerId,
    required this.providerName,
    required this.remoteId,
    required this.name,
    required this.tracks,
    this.complete = true,
  });

  final String providerId;
  final String providerName;
  final String remoteId;
  final String name;
  final List<Track> tracks;

  /// False when the provider left songs out. Sync only adds, so the songs it
  /// did return are still safe to use.
  final bool complete;
}

enum PlaylistSyncFailure {
  invalidUrl,
  unsupported,
  notPlaylist,
  incomplete,
  unavailable,
  verification,
  rateLimited,
  changed,
  storage,
}
