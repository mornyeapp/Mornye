import 'package:mornye/models/track.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';

/// One download in the desktop's queue (`GET downloads`,
/// `downloads.changed`).
class LinkDesktopDownload {
  const LinkDesktopDownload({
    required this.id,
    required this.title,
    required this.artist,
    required this.status,
    this.progress,
  });

  final String id;
  final String title;
  final String artist;

  /// The desktop's queue status, such as `queued`, `downloading`,
  /// `completed` or `failed`.
  final String status;

  /// 0 to 1, or null when the desktop does not know yet.
  final double? progress;

  bool get finished =>
      const {'completed', 'done', 'skipped', 'exists'}.contains(status);

  bool get failed => const {'failed', 'error'}.contains(status);

  static LinkDesktopDownload? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id == null) return null;
    final progress = json['progress'];
    return LinkDesktopDownload(
      id: id.toString(),
      title: json['title']?.toString() ?? '',
      artist: json['artist']?.toString() ?? '',
      status: json['status']?.toString().toLowerCase() ?? '',
      progress: progress is num
          // Accept a percentage as well as a fraction.
          ? (progress > 1 ? progress / 100 : progress).toDouble().clamp(0, 1)
          : null,
    );
  }
}

/// The `items` of a `GET downloads` reply or `downloads.changed` message.
List<LinkDesktopDownload> linkParseDownloads(Object? json) {
  final items = json is Map ? json['items'] : null;
  if (items is! List) return const [];
  return [for (final item in items) ?LinkDesktopDownload.fromJson(item)];
}

/// Applies a negotiated update to the newest 200 queue entries. A malformed
/// update needs a fresh snapshot instead of leaving a partial queue visible.
List<LinkDesktopDownload>? linkApplyDownloadDelta(
  List<LinkDesktopDownload> before,
  Map<String, dynamic> message,
) {
  final items = message['items'];
  final removed = message['removed'];
  final order = message['order'];
  if (items is! List ||
      removed is! List ||
      items.length > 200 ||
      removed.length > 200 ||
      (order != null && (order is! List || order.length > 200))) {
    return null;
  }
  final byId = {for (final item in before) item.id: item};
  for (final id in removed) {
    if (id is! String) return null;
    byId.remove(id);
  }
  for (final value in items) {
    final item = LinkDesktopDownload.fromJson(value);
    if (item == null) return null;
    byId[item.id] = item;
  }
  if (byId.length > 200) return null;
  if (order == null) return byId.values.toList();
  final ordered = <LinkDesktopDownload>[];
  final seen = <String>{};
  for (final id in order as List) {
    if (id is! String || !seen.add(id)) return null;
    final item = byId[id];
    if (item == null) return null;
    ordered.add(item);
  }
  return ordered.length == byId.length ? ordered : null;
}

/// [track]'s JSON without the fields it does not know. Mornye-Python reads
/// the shared keys (`id`, `isrc`, `genre`, `composer`, `copyright`, `upc`)
/// as strings and refuses the whole request as "Malformed track" when one
/// is null, so an unknown value is left out instead of sent as null.
Map<String, dynamic> linkDownloadTrackJson(Track track) => {
  for (final entry in track.toJson().entries)
    if (entry.value != null) entry.key: entry.value,
};

/// The `POST downloads` body that queues [tracks] on the desktop.
Map<String, dynamic> linkDownloadTracksBody(
  List<Track> tracks, {
  String? service,
  String? quality,
  String? playlistName,
}) => {
  'tracks': [for (final track in tracks) linkDownloadTrackJson(track)],
  if (service != null && service.isNotEmpty) 'service': service,
  if (quality != null && quality.isNotEmpty) 'quality': quality,
  if (playlistName != null && playlistName.isNotEmpty)
    'playlistName': playlistName,
};

/// The `POST downloads` body that lets the desktop resolve a whole link.
Map<String, dynamic> linkDownloadUrlBody(String url) => {'url': url.trim()};

/// What a `POST downloads` reply says: how many tracks the host queued, and
/// the job they became on a host with [LinkHostFeatures.downloadsJobs].
typedef LinkQueuedDownloads = ({int queued, String? job});

/// Reads a `POST downloads` [reply].
LinkQueuedDownloads linkParseQueuedDownloads(Object? reply) {
  final queued = reply is Map ? reply['queued'] : null;
  final job = reply is Map ? reply['job'] : null;
  return (
    queued: queued is num ? queued.toInt() : 0,
    job: job is String && job.isNotEmpty ? job : null,
  );
}

/// Sends a `POST downloads` [body]; returns how many tracks the host queued
/// and, from a host with [LinkHostFeatures.downloadsJobs], their job.
Future<LinkQueuedDownloads> linkQueueDownloads(
  LinkClientApi client,
  Map<String, dynamic> body,
) async => linkParseQueuedDownloads(await client.post(LinkOps.downloads, body));

/// Sends a `POST downloads` [body]; returns how many tracks the desktop
/// queued.
Future<int> linkQueueDesktopDownloads(
  LinkClientApi client,
  Map<String, dynamic> body,
) async => (await linkQueueDownloads(client, body)).queued;

/// Opens [url] in the desktop app (`POST open`).
Future<void> linkOpenOnDesktop(LinkClientApi client, String url) async {
  await client.post(LinkOps.open, {'url': url.trim()});
}

/// Why a `POST downloads` failed, as far as the phone can tell.
enum LinkDownloadFailure {
  /// The host did not answer: offline, asleep, or no longer pairs this phone.
  unreachable,

  /// The host answered, but downloads from phones are turned off there.
  turnedOff,

  /// The host answered, but has no download queue (the desktop app).
  noQueue,

  /// The host could not resolve the link it was sent with its extensions.
  linkUnresolved,

  /// The host answered and refused for another reason.
  refused,
}

/// Codes that mean the request never got an answer from the host.
const _unreachableCodes = {
  'unavailable',
  'timeout',
  'local_network_permission',
  'certificate',
  'unauthorized',
  'identity_mismatch',
  'incompatible',
  'stale',
};

/// Sorts a failed `POST downloads` [error]. A host answers `not_found` for
/// several reasons, so the answer's message tells them apart; the messages
/// are Mornye-Python's own (`core/connect/link_bridge.py`).
LinkDownloadFailure linkDownloadFailure(Object error) {
  if (error is! LinkException || _unreachableCodes.contains(error.code)) {
    return LinkDownloadFailure.unreachable;
  }
  final message = error.message.toLowerCase();
  if (message.contains('turned off')) return LinkDownloadFailure.turnedOff;
  if (message.contains('could not resolve') ||
      message.contains('unsupported link')) {
    return LinkDownloadFailure.linkUnresolved;
  }
  if (message.contains('downloads are not available')) {
    return LinkDownloadFailure.noQueue;
  }
  return LinkDownloadFailure.refused;
}
