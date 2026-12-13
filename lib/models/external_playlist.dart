import 'package:mornye/models/track.dart';

/// Device-local metadata only. History is read separately, one sync at a time.
class ExternalPlaylistLink {
  const ExternalPlaylistLink({
    required this.playlistId,
    required this.providerId,
    required this.providerName,
    required this.remoteId,
    required this.name,
    required this.lastSync,
    required this.revision,
  });

  final String playlistId;
  final String providerId;
  final String providerName;
  final String remoteId;
  final String name;
  final DateTime lastSync;

  /// Changes on each commit, including reconnecting the same URL.
  final String revision;
}

/// A verified, complete result. The pasted URL never enters collection storage.
class ExternalPlaylist {
  const ExternalPlaylist({
    required this.providerId,
    required this.providerName,
    required this.remoteId,
    required this.name,
    required this.tracks,
  });

  final String providerId;
  final String providerName;
  final String remoteId;
  final String name;
  final List<Track> tracks;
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
