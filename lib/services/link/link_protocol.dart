import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:mornye/services/media_kind.dart';

/// Mornye Link: the phone app talking to the desktop app over the local
/// network. Wire constants and models shared by the desktop host and the
/// phone client. The desktop serves HTTPS (OpenSubsonic under `/rest`,
/// Mornye endpoints under [linkApiPath], a WebSocket at [linkSocketPath]).
const linkProtocolVersion = 1;

/// The mDNS service type the desktop advertises.
const linkServiceType = '_mornye._tcp';

/// First port tried by the desktop server; it walks up to [linkPortLast].
const linkPortFirst = 47710;
const linkPortLast = 47729;

const linkApiPath = '/mornye/v1';
const linkSocketPath = '$linkApiPath/ws';

/// `PUT <linkFilesPath>/<id>.<extension>` uploads a song file the phone has
/// and the desktop lacks; [TrackRef.fileId] then names it.
const linkFilesPath = '$linkApiPath/files';

/// The audio extensions the desktop accepts in an upload name.
const linkUploadExtensions = {
  'flac',
  'mp3',
  'm4a',
  'mp4',
  'aac',
  'ogg',
  'oga',
  'opus',
  'wav',
  'aif',
  'aiff',
  'aifc',
  'wv',
  'ape',
  'dsf',
  'dff',
  'mka',
  'wma',
  'webm',
};

final _fileId = RegExp(r'^[0-9a-f]{32}$');

/// Whether [value] is a [TrackRef.fileId]: 32 lowercase hex characters.
bool isLinkFileId(String? value) => value != null && _fileId.hasMatch(value);

/// The extension of the smaller copy a phone sends instead of a lossless
/// song; the phone never converts a song with this extension.
const linkUploadCopyExtension = 'mp4';

/// Whether the received [file] (`<fileId>.<ext>`) is a smaller copy of the
/// song named [name], rather than the song itself.
bool isLinkUploadCopy(String file, String name) =>
    file.endsWith('.$linkUploadCopyExtension') &&
    !name.endsWith('.$linkUploadCopyExtension');

/// A normalized HTTPS origin entered by the person or suggested by a host.
/// Public Link endpoints deliberately accept no path, query or fragment.
String? linkPublicUrl(Object? value) {
  if (value is! String || value.trim().isEmpty || value.length > 2048) {
    return null;
  }
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && (uri.port < 1 || uri.port > 65535)) ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  return Uri(
    scheme: 'https',
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
  ).toString();
}

/// The server's optional public TLS suggestion; it never becomes the user's
/// configured public address without confirmation.
@immutable
class LinkPublicEndpoint {
  const LinkPublicEndpoint({required this.url, this.tls = 'public'});

  final String url;
  final String tls;

  Map<String, dynamic> toJson() => {'url': url, 'tls': tls};

  static LinkPublicEndpoint? fromJson(Object? json) {
    if (json is! Map || json['tls'] != 'public') return null;
    final url = linkPublicUrl(json['url']);
    return url == null ? null : LinkPublicEndpoint(url: url);
  }
}

/// The [TrackRef.fileId] of the phone's file at [source] (a path or content
/// URI) with [size] bytes: the same file keeps its id, so the desktop does
/// not receive it twice.
String linkFileIdFor(String source, int size) =>
    sha256.convert(utf8.encode('$source\n$size')).toString().substring(0, 32);

/// Songs per `POST phone/catalog` page.
const linkPhoneCatalogPage = 500;

/// Embedded lyrics travel separately from the catalog and audio uploads.
const linkFileLyricsMaxBytes = 128 * 1024;

/// A bounded lyrics reply. Empty text is a successful read without lyrics.
String? linkFileLyricsText(Object? value) {
  if (value is! String || value.length > linkFileLyricsMaxBytes) return null;
  return utf8.encode(value).length <= linkFileLyricsMaxBytes ? value : null;
}

/// The `network://` host of a paired phone's songs in the desktop's
/// Library: `link-phone-` and the first 16 hex characters of the SHA-256
/// of its device id.
String linkPhoneSourceId(String deviceId) =>
    'link-phone-${sha256.convert(utf8.encode(deviceId)).toString().substring(0, 16)}';

bool isLinkPhoneSourceId(String id) =>
    RegExp(r'^link-phone-[0-9a-f]{16}$').hasMatch(id);

/// The id the desktop keeps a cover fetched from [url] under: the first 32
/// hex characters of its SHA-256.
String linkCoverUrlId(String url) =>
    sha256.convert(utf8.encode(url)).toString().substring(0, 32);

/// [value] when it is an `https` address of at most 2048 characters.
String? linkCoverUrl(Object? value) {
  if (value is! String || value.length > 2048) return null;
  final uri = Uri.tryParse(value.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return uri.toString();
}

/// Forwarded `/mornye/v1` operations (the path after [linkApiPath]).
abstract final class LinkOps {
  static const state = 'state';
  static const command = 'command';
  static const handoffPlay = 'handoff/play';
  static const handoffAppend = 'handoff/append';
  static const handoffCurrent = 'handoff/current';
  static const queueAdd = 'queue/add';
  static const downloads = 'downloads';

  /// `POST downloads/<job>/<action>` with a [LinkDownloadJobActions] value;
  /// the reply is the job after the change.
  static String downloadJob(String jobId, String action) =>
      'downloads/${Uri.encodeComponent(jobId)}/$action';
  static const open = 'open';
  static const resolve = 'resolve';

  /// Display tags and a bounded thumbnail for an entry in the host's queue.
  static const playbackDetails = 'player/details';
  static const libraryJobs = 'library/jobs';
  static const collections = 'collections';
  static const history = 'history';
  static const historyArtwork = 'history/artwork';

  /// Devices that can play through this host and the selected playback target.
  static const devices = 'devices';
  static const transfer = 'transfer';

  /// A phone's songs for the desktop's Library: GET `{"version"}` held,
  /// POST one page of [LinkPhoneSong]s.
  static const phoneCatalog = 'phone/catalog';

  /// Covers of a phone's songs: GET `{"ids"}` held, POST `{"covers"}`.
  static const phoneCovers = 'phone/covers';

  /// Phone to desktop: copy phone songs into the desktop's Library, POST
  /// `{"transferId","songs":[LinkPhoneSong]}`, reply `{"accepted":int}`.
  static const transfersOffer = 'transfers/offer';

  /// Subsonic calls the server forwards to the app (prefix + method name).
  static const subsonicPrefix = 'subsonic/';
  static const getPlayQueue = 'subsonic/getPlayQueue';
  static const savePlayQueue = 'subsonic/savePlayQueue';
}

/// WebSocket message `type` values.
abstract final class LinkMessageTypes {
  static const hello = 'hello';
  static const welcome = 'welcome';
  static const playerState = 'player.state';
  static const command = 'command';
  static const open = 'open';
  static const downloadsChanged = 'downloads.changed';
  static const downloadsSubscribe = 'downloads.subscribe';
  static const downloadsDelta = 'downloads.delta';

  /// The host's whole download jobs, after `downloads.subscribe` with
  /// `jobs: 1` ([LinkHostFeatures.downloadsJobs]): `{"jobs":[...]}` first,
  /// then deltas `{"jobs","removed","order"?}` as for [downloadsDelta].
  static const downloadsJobsChanged = 'downloads.jobs.changed';
  static const downloadsJobsDelta = 'downloads.jobs.delta';
  static const collectionsChanged = 'collections.changed';
  static const catalogChanged = 'catalog.changed';
  static const lyricsTranslation = 'lyrics.translation';
  static const lyricsTranslationRequest = 'lyrics.translation.request';

  /// Desktop to phone: send the song `{"name"}` (`<fileId>.<suffix>` of a
  /// [LinkPhoneSong]) to `PUT <linkFilesPath>`, or keep `held`, its copy,
  /// which a phone still sending copies answers with `"held": true`.
  static const filesRequest = 'files.request';

  /// Desktop to phone: read embedded lyrics of a catalog song by
  /// `{"requestId","name"}`, without transferring its audio.
  static const filesLyricsRequest = 'files.lyrics.request';

  /// Phone to desktop: `{"requestId","name","lyrics"}` or `{"error"}`.
  static const filesLyrics = 'files.lyrics';

  /// Desktop to phone: delete a shared catalog song by {requestId, name}.
  /// Paths supplied by the desktop are never accepted.
  static const filesDeleteRequest = 'files.delete.request';
  static const devices = 'devices';

  /// Phone to desktop: {requestId, name, deleted} or {error}.
  static const filesDeleted = 'files.deleted';

  /// Phone to desktop: the requested `name` is on its way as `file`, of
  /// `size` bytes; `streamable` is false when it plays only once whole.
  static const filesSending = 'files.sending';

  /// Phone to desktop: the requested `name` cannot be sent (`reason`).
  static const filesFailed = 'files.failed';

  /// Desktop to phone: copy desktop songs to the phone,
  /// `{"transferId","songs":[LinkTransferSong]}`.
  static const transfersOffer = 'transfers.offer';

  /// Either way, from the device receiving a transfer to the one sending
  /// it: a [LinkTransferStatus].
  static const transfersStatus = 'transfers.status';

  /// Either way: stop the transfer `{"transferId"}`.
  static const transfersCancel = 'transfers.cancel';
}

/// The most songs one transfer offer carries; a larger choice is sent as
/// several transfers.
const linkTransferOfferLimit = 1000;

final _transferId = RegExp(r'^[0-9a-f]{32}$');

/// Whether [value] is a transfer id: 32 lowercase hex characters.
bool isLinkTransferId(String? value) =>
    value != null && _transferId.hasMatch(value);

String newLinkTransferId([Random? random]) {
  final source = random ?? Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      source.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// A desktop song offered to the phone (`transfers.offer`): its catalog id,
/// which the phone downloads over Subsonic, and the tags the phone names
/// and records the copy with. [urls], when the desktop sends them, fetch the
/// same file straight from the server its library is on (a NAS), tried in
/// order before Subsonic.
class LinkTransferSong {
  const LinkTransferSong({
    required this.songId,
    required this.suffix,
    required this.title,
    required this.artist,
    this.size = 0,
    this.album,
    this.albumArtist,
    this.track,
    this.disc,
    this.year,
    this.genre,
    this.durationMs,
    this.isrc,
    this.bitRate,
    this.sampleRate,
    this.bitDepth,
    this.explicit = false,
    this.urls = const [],
  });

  /// The desktop catalog id (`l:<library id>` or `d:<history id>`).
  final String songId;

  /// The original file's lowercase extension.
  final String suffix;
  final String title;
  final String artist;

  /// Bytes; 0 when unknown.
  final int size;
  final String? album;
  final String? albumArtist;
  final int? track;
  final int? disc;
  final int? year;
  final String? genre;
  final int? durationMs;
  final String? isrc;

  /// Kilobits per second.
  final int? bitRate;
  final int? sampleRate;
  final int? bitDepth;
  final bool explicit;

  /// Signed http(s) urls of the stored file on the library's server, in the
  /// order to try (home first); empty when it goes only through the desktop.
  final List<String> urls;

  Map<String, dynamic> toJson() => {
    'songId': songId,
    'suffix': suffix,
    'title': title,
    'artist': artist,
    if (size > 0) 'size': size,
    if (album != null) 'album': album,
    if (albumArtist != null) 'albumArtist': albumArtist,
    if (track != null) 'track': track,
    if (disc != null) 'disc': disc,
    if (year != null) 'year': year,
    if (genre != null) 'genre': genre,
    if (durationMs != null) 'durationMs': durationMs,
    if (isrc != null) 'isrc': isrc,
    if (bitRate != null) 'bitRate': bitRate,
    if (sampleRate != null) 'sampleRate': sampleRate,
    if (bitDepth != null) 'bitDepth': bitDepth,
    if (explicit) 'explicit': true,
    if (urls.isNotEmpty) 'url': urls.first,
    if (urls.isNotEmpty) 'urls': urls,
  };

  /// Null for a song without a [songId], [title] or a short alphanumeric
  /// [suffix].
  static LinkTransferSong? fromJson(Object? json) {
    if (json is! Map) return null;
    final songId = _string(json['songId']);
    final suffix = _string(json['suffix'])?.toLowerCase();
    final title = _string(json['title']);
    if (songId == null ||
        suffix == null ||
        !RegExp(r'^[a-z0-9]{1,10}$').hasMatch(suffix) ||
        title == null) {
      return null;
    }
    final size = _int(json['size']) ?? 0;
    return LinkTransferSong(
      songId: songId,
      suffix: suffix,
      title: title,
      artist: _string(json['artist']) ?? '',
      size: size > 0 ? size : 0,
      album: _string(json['album']),
      albumArtist: _string(json['albumArtist']),
      track: _int(json['track']),
      disc: _int(json['disc']),
      year: _int(json['year']),
      genre: _string(json['genre']),
      durationMs: _int(json['durationMs']),
      isrc: _string(json['isrc']),
      bitRate: _int(json['bitRate']),
      sampleRate: _int(json['sampleRate']),
      bitDepth: _int(json['bitDepth']),
      explicit: json['explicit'] == true,
      urls: _directUrls(json['urls'], json['url']),
    );
  }

  /// The http(s) urls of `urls`, else of `url`; at most four, no repeats.
  static List<String> _directUrls(Object? list, Object? single) {
    final values = list is List ? list : [single];
    final urls = <String>[];
    for (final value in values) {
      if (value is! String || urls.length >= 4 || urls.contains(value)) {
        continue;
      }
      final uri = Uri.tryParse(value);
      if (uri == null ||
          !(uri.isScheme('http') || uri.isScheme('https')) ||
          uri.host.isEmpty) {
        continue;
      }
      urls.add(value);
    }
    return List.unmodifiable(urls);
  }
}

/// Where a transfer stands.
enum LinkTransferState {
  /// Accepted, waiting for transfers before it.
  queued,
  running,

  /// Every song was saved, skipped or failed.
  done,
  cancelled,

  /// The transfer could not run at all (no connection, no download folder).
  failed;

  bool get active => this == queued || this == running;

  static LinkTransferState? fromName(Object? name) {
    for (final state in values) {
      if (state.name == name) return state;
    }
    return null;
  }
}

/// How a transfer stands on the device receiving it (`transfers.status`).
/// Songs before [index] are finished: saved unless listed in [skipped] (the
/// receiver already had it) or [failed]; [received] of [size] bytes of the
/// song at [index] have arrived.
class LinkTransferStatus {
  const LinkTransferStatus({
    required this.transferId,
    required this.state,
    required this.total,
    this.index = 0,
    this.received = 0,
    this.size,
    this.skipped = const [],
    this.failed = const [],
    this.reason,
    this.waiting = false,
  });

  final String transferId;
  final LinkTransferState state;
  final int total;
  final int index;
  final int received;
  final int? size;

  /// Indexes of songs the receiver already had, in order.
  final List<int> skipped;

  /// Indexes of songs that could not be copied, in order.
  final List<int> failed;

  /// Why the whole transfer failed, a short code.
  final String? reason;

  /// An active transfer holds until the connection is back (contract 13.8);
  /// older peers ignore it and read the state alone.
  final bool waiting;

  int get saved => index - skipped.length - failed.length;

  /// The whole transfer, 0 to 1; a stopped one keeps the songs it finished.
  double get fraction {
    if (total <= 0 || state == LinkTransferState.done) return 1;
    final size = this.size;
    final part = !state.active || size == null || size <= 0
        ? 0.0
        : (received / size).clamp(0.0, 1.0);
    return ((index + part) / total).clamp(0.0, 1.0);
  }

  LinkTransferStatus copyWith({
    LinkTransferState? state,
    int? index,
    int? received,
    int? size,
    List<int>? skipped,
    List<int>? failed,
    String? reason,
    bool? waiting,
  }) => LinkTransferStatus(
    transferId: transferId,
    state: state ?? this.state,
    total: total,
    index: index ?? this.index,
    received: received ?? this.received,
    size: size ?? this.size,
    skipped: skipped ?? this.skipped,
    failed: failed ?? this.failed,
    reason: reason ?? this.reason,
    waiting: (waiting ?? this.waiting) && (state ?? this.state).active,
  );

  Map<String, dynamic> toJson() => {
    'transferId': transferId,
    'state': state.name,
    'total': total,
    'index': index,
    if (received > 0) 'received': received,
    if (size != null) 'size': size,
    if (skipped.isNotEmpty) 'skipped': skipped,
    if (failed.isNotEmpty) 'failed': failed,
    if (reason != null) 'reason': reason,
    if (waiting && state.active) 'waiting': true,
  };

  /// Null without a valid [transferId], [state] and [total].
  static LinkTransferStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    final transferId = _string(json['transferId']);
    final state = LinkTransferState.fromName(json['state']);
    final total = _int(json['total']);
    if (!isLinkTransferId(transferId) || state == null || total == null) {
      return null;
    }
    List<int> indexes(Object? raw) => raw is List
        ? [
            for (final value in raw)
              if (value is num) value.toInt(),
          ]
        : const [];
    final size = _int(json['size']);
    return LinkTransferStatus(
      transferId: transferId!,
      state: state,
      total: max(0, total),
      index: (_int(json['index']) ?? 0).clamp(0, max(0, total)),
      received: max(0, _int(json['received']) ?? 0),
      size: size == null || size <= 0 ? null : size,
      skipped: indexes(json['skipped']),
      failed: indexes(json['failed']),
      reason: _string(json['reason']),
      waiting: json['waiting'] == true && state.active,
    );
  }
}

// Resumable transfers (contract 13.8). Every ability here is opt-in: a
// host that does not announce it in `features` has none of it.

/// Transfer abilities a host announces in its `features`.
abstract final class LinkTransferFeatures {
  /// The host keeps a phone's incoming transfer through a drop of that phone
  /// and goes on when it is back within [linkTransferReconnectWindow]. A
  /// phone that offered with `"wait": true` keeps answering its file
  /// requests meanwhile and posts the same offer again once back, which the
  /// host answers by sending the transfer's status.
  static const wait = 'transfers.wait';

  /// The host's Subsonic `download` sends a strong `ETag` for the version of
  /// the file and honours `If-Range` (contract 13.9), so a phone continues a
  /// broken-off download from the bytes it holds, and only of that version.
  static const downloadResume = 'download.resume';

  /// The host keeps the bytes of a phone's upload that broke off, by device,
  /// name, version and size, says how many it holds (`GET files/<name>` with
  /// `version` and `size`) and takes the rest (`PUT` with `offset`), as
  /// contract 13.10 has it.
  static const uploadResume = 'upload.resume';

  static const all = [wait, downloadResume, uploadResume];
}

/// Whether a host's announced [features] include the transfer ability
/// [feature]; a host without a list has none.
bool linkHostHasTransferFeature(List<String>? features, String feature) =>
    features?.contains(feature) ?? false;

/// How long a transfer waits for a dropped connection to come back before
/// it fails as `disconnected`.
const linkTransferReconnectWindow = Duration(minutes: 3);

/// How long a transfer that gave up waiting can still be taken up again,
/// when the other device went on with it after its own window.
const linkTransferRevivable = Duration(days: 1);

/// `reason` of a transfer stopped because the receiving device's storage is
/// full; older peers show it as a general error.
const linkTransferNoSpace = 'no_space';

/// `files.preparing` `{name}`: a phone that hosts announcing
/// [LinkTransferFeatures.uploadResume] asked for a song is still getting it
/// ready (copying, hashing) and sends `files.sending` later. It comes every
/// [linkFilesPreparingInterval]; each one gives the phone the host's answer
/// time again.
const linkFilesPreparing = 'files.preparing';
const linkFilesPreparingInterval = Duration(seconds: 5);

/// How long a device may take to prove a file joined from two tries: it
/// reads all of it first, from a slow disk perhaps.
const linkTransferProofTimeout = Duration(minutes: 10);

/// Player command `action` values (`POST command` and the `command`
/// message).
abstract final class LinkActions {
  static const play = 'play';
  static const pause = 'pause';
  static const toggle = 'toggle';
  static const next = 'next';
  static const previous = 'previous';
  static const seek = 'seek';
  static const volume = 'volume';
  static const shuffle = 'shuffle';
  static const repeat = 'repeat';
  static const autoplay = 'autoplay';
  static const autoMix = 'auto_mix';
  static const jump = 'jump';

  /// `{"from","to"}`: moves a queue entry; indexes as for [jump].
  static const move = 'move';

  /// `{"index"}`: removes a queue entry other than the current one.
  static const remove = 'remove';
  static const playQueue = 'play_queue';

  /// Asks a phone to continue its queue on the paired computer.
  static const playOnDesktop = 'play_on_desktop';
}

/// Queue control of a phone from its host, with answers (2026-12-20). A
/// phone that announces [phoneFeature] in [clientFeatures] takes `move`,
/// `remove` and [enqueue] commands and answers each `command` that carries
/// a [commandId] with [commandResult]. A host that announces
/// [hostRemoveMany] takes `remove` with `indexes`.
abstract final class LinkQueueControl {
  /// Phone to host, first on each connection: `{"features":[...]}`.
  static const clientFeatures = 'client.features';

  /// In [clientFeatures]: the phone edits its queue for the host and
  /// answers its commands.
  static const phoneFeature = 'queue.control';

  /// In [clientFeatures]: the permission names the phone itself grants
  /// this host (section 20). Sent again when they change there.
  static const allows = 'allows';

  /// Host feature: `remove {"indexes"}` removes entries of one state at once.
  static const hostRemoveMany = 'queue.remove.many';

  /// Phone to host: a [LinkCommandResult].
  static const commandResult = 'command.result';

  /// `{"queue":[TrackRef],"next":bool}`: adds songs to the phone's queue,
  /// after the current one when `next`.
  static const enqueue = 'queue_add';

  /// `{}`: removes every entry after the phone's current one.
  static const clearUpcoming = 'queue_clear';

  /// [enqueue] field: the songs go before every song in the queue, as the
  /// ones before the picked song of a long Play.
  static const atStart = 'start';

  /// [enqueue] field: the id of the `play_queue` or first [enqueue] whose
  /// songs this part continues. The phone adds it only while that queue is
  /// still its queue, else refuses it [stale].
  static const partOf = 'partOf';

  /// `play_queue` and [enqueue] field: another device sent it through the
  /// host. A locked queue refuses it [locked]; an empty one does not start.
  static const relayed = 'relayed';

  /// The `command` field naming it for its result and for retries.
  static const commandId = 'commandId';

  /// The `player.state` field that numbers its queue window, and the
  /// `jump`, `move` and `remove` argument naming the window they index.
  static const queueRev = 'queueRev';

  /// Why a phone refused a command.
  static const stale = 'stale';
  static const gone = 'gone';
  static const current = 'current';
  static const unavailable = 'unavailable';
  static const invalid = 'invalid';
  static const unknown = 'unknown';
  static const failed = 'failed';

  /// The person locked this phone's queue: nothing [relayed] replaces it.
  static const locked = 'locked';

  /// No answer arrived in time, or the phone is not connected; from a
  /// phone, the command did not finish in time and changed nothing.
  static const timeout = 'timeout';
}

/// A new random command id: 32 lowercase hex characters.
String newLinkCommandId([Random? random]) => newLinkTransferId(random);

/// A phone's answer to a command ([LinkQueueControl.commandResult]).
class LinkCommandResult {
  const LinkCommandResult({
    required this.ok,
    this.reason,
    this.added,
    this.missing = const [],
  });

  const LinkCommandResult.refused(String this.reason, {this.missing = const []})
    : ok = false,
      added = null;

  /// Delivered to a phone that does not answer: not known to be applied.
  static const delivered = LinkCommandResult(ok: true);

  final bool ok;

  /// A [LinkQueueControl] refusal code when not [ok].
  final String? reason;

  /// How many songs went into the queue, for `queue_add` and `play_queue`.
  final int? added;

  /// Indexes of the sent songs the phone could not find.
  final List<int> missing;

  Map<String, dynamic> toJson(String commandId) => {
    'type': LinkQueueControl.commandResult,
    LinkQueueControl.commandId: commandId,
    'ok': ok,
    'reason': ?reason,
    'added': ?added,
    if (missing.isNotEmpty) 'missing': missing,
  };

  static LinkCommandResult fromJson(Map<String, dynamic> json) {
    final missing = json['missing'];
    return LinkCommandResult(
      ok: json['ok'] == true,
      reason: _string(json['reason']),
      added: _int(json['added']),
      missing: missing is List
          ? [
              for (final index in missing)
                if (index is num) index.toInt(),
            ]
          : const [],
    );
  }
}

String? _string(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int? _int(Object? value) => value is num ? value.toInt() : null;

/// A track as another device can resolve it: by desktop catalog id when the
/// server matches, else ISRC, match key, then title and artist with the
/// duration within two seconds. A [kind] other than a song names a station,
/// episode or audiobook file that only the device playing it has.
class TrackRef {
  const TrackRef({
    required this.title,
    required this.artist,
    this.album,
    this.durationMs,
    this.isrc,
    this.matchKey,
    this.songId,
    this.serverId,
    this.fileId,
    this.kind = MediaKind.song,
  });

  final String title;
  final String artist;
  final String? album;
  final int? durationMs;
  final String? isrc;
  final String? matchKey;

  /// A desktop catalog id, valid for [serverId].
  final String? songId;
  final String? serverId;

  /// The phone catalog file for this track ([linkFileIdFor]), which also
  /// identifies its cover before the audio is sent. The desktop plays the
  /// received copy when its own Library lacks the track.
  final String? fileId;

  /// What the entry is. Only a song is looked up on another device; other
  /// kinds show as they are described and never count as not found.
  final MediaKind kind;

  Map<String, dynamic> toJson() => {
    'title': title,
    'artist': artist,
    if (album != null) 'album': album,
    if (durationMs != null) 'durationMs': durationMs,
    if (isrc != null) 'isrc': isrc,
    if (matchKey != null) 'matchKey': matchKey,
    if (songId != null) 'songId': songId,
    if (serverId != null) 'serverId': serverId,
    if (fileId != null) 'fileId': fileId,
    if (!kind.isSong) 'kind': kind.name,
  };

  /// This ref naming the uploaded file [fileId].
  TrackRef withFileId(String fileId) => TrackRef(
    title: title,
    artist: artist,
    album: album,
    durationMs: durationMs,
    isrc: isrc,
    matchKey: matchKey,
    songId: songId,
    serverId: serverId,
    fileId: fileId,
    kind: kind,
  );

  static TrackRef? fromJson(Object? json) {
    if (json is! Map) return null;
    final title = _string(json['title']);
    if (title == null) return null;
    return TrackRef(
      title: title,
      artist: _string(json['artist']) ?? '',
      album: _string(json['album']),
      durationMs: _int(json['durationMs']),
      isrc: _string(json['isrc']),
      matchKey: _string(json['matchKey']),
      songId: _string(json['songId']),
      serverId: _string(json['serverId']),
      fileId: switch (_string(json['fileId'])) {
        final fileId? when isLinkFileId(fileId) => fileId,
        _ => null,
      },
      kind: MediaKind.parse(json['kind']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TrackRef &&
      other.title == title &&
      other.artist == artist &&
      other.album == album &&
      other.durationMs == durationMs &&
      other.isrc == isrc &&
      other.matchKey == matchKey &&
      other.songId == songId &&
      other.serverId == serverId &&
      other.fileId == fileId &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(
    title,
    artist,
    album,
    durationMs,
    isrc,
    matchKey,
    songId,
    serverId,
    fileId,
    kind,
  );
}

/// One song of a phone's Library as the desktop lists it (`phone/catalog`).
/// The desktop asks for `<fileId>.<suffix>` when it plays the song.
class LinkPhoneSong {
  const LinkPhoneSong({
    required this.fileId,
    required this.suffix,
    required this.title,
    required this.artist,
    this.size = 0,
    this.album,
    this.albumArtist,
    this.track,
    this.disc,
    this.year,
    this.genre,
    this.durationMs,
    this.isrc,
    this.bitRate,
    this.sampleRate,
    this.bitDepth,
    this.explicit = false,
    this.coverId,
    this.coverUrl,
    this.addedMs,
  });

  /// [linkFileIdFor] of the file, as Play on desktop names its upload.
  final String fileId;

  /// One of [linkUploadExtensions].
  final String suffix;
  final String title;
  final String artist;

  /// Bytes; 0 when the phone does not know before reading the file.
  final int size;
  final String? album;
  final String? albumArtist;
  final int? track;
  final int? disc;
  final int? year;
  final String? genre;
  final int? durationMs;
  final String? isrc;

  /// Kilobits per second.
  final int? bitRate;
  final int? sampleRate;
  final int? bitDepth;
  final bool explicit;

  /// The cover sent with `phone/covers`: 32 lowercase hex characters.
  final String? coverId;

  /// The `https` address of the cover when the phone holds no cover file,
  /// as for a downloaded song; the desktop fetches it.
  final String? coverUrl;
  final int? addedMs;

  /// The upload name: `<fileId>.<suffix>`.
  String get name => '$fileId.$suffix';

  /// The id the desktop keeps the cover under: [coverId], else the
  /// [linkCoverUrlId] of [coverUrl].
  String? get coverKey {
    final url = coverUrl;
    return coverId ?? (url == null ? null : linkCoverUrlId(url));
  }

  Map<String, dynamic> toJson() => {
    'fileId': fileId,
    'suffix': suffix,
    'title': title,
    'artist': artist,
    if (size > 0) 'size': size,
    if (album != null) 'album': album,
    if (albumArtist != null) 'albumArtist': albumArtist,
    if (track != null) 'track': track,
    if (disc != null) 'disc': disc,
    if (year != null) 'year': year,
    if (genre != null) 'genre': genre,
    if (durationMs != null) 'durationMs': durationMs,
    if (isrc != null) 'isrc': isrc,
    if (bitRate != null) 'bitRate': bitRate,
    if (sampleRate != null) 'sampleRate': sampleRate,
    if (bitDepth != null) 'bitDepth': bitDepth,
    if (explicit) 'explicit': true,
    if (coverId != null) 'coverId': coverId,
    if (coverUrl != null) 'coverUrl': coverUrl,
    if (addedMs != null) 'addedMs': addedMs,
  };

  /// Null for a song without a valid [fileId], [suffix] or [title].
  static LinkPhoneSong? fromJson(Object? json) {
    if (json is! Map) return null;
    final fileId = _string(json['fileId']);
    final suffix = _string(json['suffix'])?.toLowerCase();
    final title = _string(json['title']);
    if (!isLinkFileId(fileId) ||
        !linkUploadExtensions.contains(suffix) ||
        title == null) {
      return null;
    }
    final size = _int(json['size']) ?? 0;
    return LinkPhoneSong(
      fileId: fileId!,
      suffix: suffix!,
      title: title,
      artist: _string(json['artist']) ?? '',
      size: size > 0 ? size : 0,
      album: _string(json['album']),
      albumArtist: _string(json['albumArtist']),
      track: _int(json['track']),
      disc: _int(json['disc']),
      year: _int(json['year']),
      genre: _string(json['genre']),
      durationMs: _int(json['durationMs']),
      isrc: _string(json['isrc']),
      bitRate: _int(json['bitRate']),
      sampleRate: _int(json['sampleRate']),
      bitDepth: _int(json['bitDepth']),
      explicit: json['explicit'] == true,
      coverId: switch (_string(json['coverId'])) {
        final coverId? when isLinkFileId(coverId) => coverId,
        _ => null,
      },
      coverUrl: linkCoverUrl(json['coverUrl']),
      addedMs: _int(json['addedMs']),
    );
  }
}

enum LinkRepeatMode { none, one, all }

/// One device's player, as sent in `player.state` and `GET state`.
class LinkPlayerState {
  const LinkPlayerState({
    this.track,
    this.playing = false,
    this.positionMs = 0,
    this.durationMs,
    required this.updatedMs,
    this.queue = const [],
    this.index = -1,
    this.shuffle = false,
    this.repeat = LinkRepeatMode.none,
    this.volume = 1,
    this.autoplay,
    this.autoMix,
    this.queueRev,
  });

  /// At most this many queue entries around the current one are sent.
  static const maxQueue = 200;

  final TrackRef? track;
  final bool playing;
  final int positionMs;
  final int? durationMs;

  /// When [positionMs] was read, in Unix milliseconds.
  final int updatedMs;
  final List<TrackRef> queue;

  /// Index of the current item in [queue], or -1.
  final int index;
  final bool shuffle;
  final LinkRepeatMode repeat;

  /// 0 to 1.
  final double volume;

  /// Null when a peer predates playback preference synchronization.
  final bool? autoplay;
  final bool? autoMix;

  /// A phone's number for this [queue] window, which queue commands name
  /// ([LinkQueueControl.queueRev]); null from other senders.
  final int? queueRev;

  /// The position at [nowMs], advanced while playing.
  int positionAt(int nowMs) {
    if (!playing) return positionMs;
    final advanced = positionMs + (nowMs - updatedMs).clamp(0, 1 << 31);
    final duration = durationMs;
    return duration == null ? advanced : advanced.clamp(0, duration);
  }

  Map<String, dynamic> toJson() => {
    if (track != null) 'track': track!.toJson(),
    'playing': playing,
    'positionMs': positionMs,
    if (durationMs != null) 'durationMs': durationMs,
    'updatedMs': updatedMs,
    'queue': [for (final item in queue) item.toJson()],
    'index': index,
    'shuffle': shuffle,
    'repeat': repeat.name,
    'volume': volume,
    if (autoplay != null) 'autoplay': autoplay,
    if (autoMix != null) 'autoMix': autoMix,
    LinkQueueControl.queueRev: ?queueRev,
  };

  static LinkPlayerState? fromJson(Object? json) {
    if (json is! Map) return null;
    final queue = json['queue'];
    return LinkPlayerState(
      track: TrackRef.fromJson(json['track']),
      playing: json['playing'] == true,
      positionMs: _int(json['positionMs']) ?? 0,
      durationMs: _int(json['durationMs']),
      updatedMs: _int(json['updatedMs']) ?? 0,
      queue: queue is List
          ? [for (final item in queue) ?TrackRef.fromJson(item)]
          : const [],
      index: _int(json['index']) ?? -1,
      shuffle: json['shuffle'] == true,
      repeat:
          LinkRepeatMode.values.asNameMap()[json['repeat']] ??
          LinkRepeatMode.none,
      volume: ((json['volume'] as num?)?.toDouble() ?? 1).clamp(0, 1),
      autoplay: json['autoplay'] is bool ? json['autoplay'] as bool : null,
      autoMix: json['autoMix'] is bool ? json['autoMix'] as bool : null,
      queueRev: _int(json[LinkQueueControl.queueRev]),
    );
  }
}

/// A player command (`POST command`, or the `command` message to a phone).
class LinkCommand {
  const LinkCommand(this.action, [this.args = const {}]);

  final String action;
  final Map<String, dynamic> args;

  Map<String, dynamic> toJson() => {'action': action, 'args': args};

  static LinkCommand? fromJson(Object? json) {
    if (json is! Map) return null;
    final action = _string(json['action']);
    if (action == null) return null;
    final args = json['args'];
    return LinkCommand(
      action,
      args is Map ? Map<String, dynamic>.from(args) : const {},
    );
  }
}

/// The optional abilities a host announces in its info and welcome
/// (`features`). A host that announces no list is an older one with all of
/// them.
abstract final class LinkHostFeatures {
  /// The host downloads what a phone asks for ([LinkOps.downloads]).
  static const downloads = 'downloads';

  /// The host lists its downloads as whole jobs with their progress
  /// (`GET downloads` with `jobs=1`) and pauses, resumes, cancels or retries
  /// them ([LinkOps.downloadJob]). Opt-in like [connectDevices]: a missing
  /// feature list does not mean support.
  static const downloadsJobs = 'downloads.jobs';

  /// The host opens a link a phone shares ([LinkOps.open]).
  static const open = 'open';

  /// The host runs file changes on its songs ([LinkOps.libraryJobs]).
  static const libraryJobs = 'library.jobs';

  /// The host exposes a multi-device playback target ([LinkOps.devices]).
  /// This is opt-in: hosts must not treat a missing feature list as support.
  static const connectDevices = 'connect.devices';

  /// Pairing with a key exchange (`pair/start`, `pair/finish`). The server
  /// announces it itself; a host without it needs an update to pair.
  static const pairExchange = 'pair.pake';

  /// Pairing that asks the host's owner instead of requiring a PIN, with a
  /// code to compare on both screens. Before 5.6.0 this was `pair.request`,
  /// whose code proved nothing.
  static const pairCompare = 'pair.compare';

  static const all = [downloads, open, libraryJobs];
}

/// Error codes of the built-in host when a request names another device
/// (`target`) or moves playback (`transfer`), contract section 20. None is
/// `not_found`, which phones read as an older host.
abstract final class LinkDeviceErrors {
  /// The device named is not connected.
  static const away = 'device_away';

  /// The request cannot go to another device.
  static const unsupported = 'invalid';

  /// The device cannot say it started (an older phone), may not play here,
  /// or Play together runs.
  static const cannotPlay = 'device_cannot_play';

  /// The device did not answer in time; nothing moved.
  static const noAnswer = 'device_no_answer';

  /// The device does not let this host control its player.
  static const refused = 'device_refused';

  /// The device that plays does not let its music move from here.
  static const sourceRefused = 'device_source_refused';

  /// The device's queue is locked, so a move does not replace it.
  static const locked = 'device_locked';

  /// None of the songs plays on the device; nothing moved.
  static const noneFound = 'device_none_found';

  /// Nothing plays that could move.
  static const nothing = 'device_nothing';

  /// Another move is still waiting for its device.
  static const busy = 'device_busy';

  /// The device took the request but could not do it.
  static const failed = 'device_failed';
}

/// `why` of a built-in host's `devices` row with `canPlay` false, contract
/// section 20. A phone shows an unknown one as plain "can't play".
abstract final class LinkDeviceWhy {
  /// Play together runs on this host.
  static const together = 'together';

  /// The device is too old to say when it started.
  static const update = 'update';

  /// The device itself does not let this host control its player.
  static const notAllowed = 'not_allowed';

  /// This host does not let the device play (section 17).
  static const offHere = 'off_here';
}

/// The actions of [LinkOps.downloadJob].
abstract final class LinkDownloadJobActions {
  static const pause = 'pause';
  static const resume = 'resume';
  static const cancel = 'cancel';
  static const retry = 'retry';
}

/// `GET /mornye/v1/info`.
class LinkServerInfo {
  const LinkServerInfo({
    required this.serverId,
    required this.name,
    required this.protocol,
    required this.appVersion,
    required this.fingerprint,
    required this.pairing,
    this.platform = '',
    this.features,
    this.publicEndpoint,
    this.libraryId,
  });

  final String serverId;
  final String name;
  final int protocol;
  final String appVersion;
  final String fingerprint;

  /// Whether a pairing window is open.
  final bool pairing;

  /// The host's platform (`macos`, `android`, ...), empty when not told.
  final String platform;

  /// [LinkHostFeatures] the host has; null when not told (all of them).
  final List<String>? features;

  /// Public HTTPS endpoint the user may choose to save.
  final LinkPublicEndpoint? publicEndpoint;

  /// The id of the library the host serves; see
  /// [LinkServerRecord.libraryId].
  final String? libraryId;

  Map<String, dynamic> toJson() => {
    'serverId': serverId,
    'name': name,
    'protocol': protocol,
    'appVersion': appVersion,
    'fingerprint': fingerprint,
    'pairing': pairing,
    if (platform.isNotEmpty) 'platform': platform,
    'features': ?features,
    if (publicEndpoint != null) 'public': publicEndpoint!.toJson(),
    'libraryId': ?libraryId,
  };

  static LinkServerInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final serverId = _string(json['serverId']);
    final fingerprint = _string(json['fingerprint']);
    if (serverId == null || fingerprint == null) return null;
    return LinkServerInfo(
      serverId: serverId,
      name: _string(json['name']) ?? '',
      protocol: _int(json['protocol']) ?? 0,
      appVersion: _string(json['appVersion']) ?? '',
      fingerprint: fingerprint.toLowerCase(),
      pairing: json['pairing'] == true,
      platform: _string(json['platform']) ?? '',
      features: linkHostFeaturesFromJson(json['features']),
      publicEndpoint: LinkPublicEndpoint.fromJson(json['public']),
      libraryId: linkLibraryIdFromJson(json['libraryId']),
    );
  }
}

/// The `libraryId` a host announced, or null when it sent none usable.
String? linkLibraryIdFromJson(Object? value) =>
    value is String && value.isNotEmpty && value.length <= 128 ? value : null;

/// A host's announced `features`, or null when it sent no list.
List<String>? linkHostFeaturesFromJson(Object? value) => value is List
    ? [
        for (final feature in value)
          if (feature is String && feature.isNotEmpty) feature,
      ]
    : null;

/// A WebSocket client as the desktop sees it (`linkClients`, `linkStatus`).
class LinkClientInfo {
  const LinkClientInfo({
    required this.deviceId,
    required this.name,
    required this.platform,
    this.appVersion = '',
    this.connectedMs = 0,
  });

  final String deviceId;
  final String name;
  final String platform;
  final String appVersion;
  final int connectedMs;

  Map<String, dynamic> toJson() => {
    'deviceId': deviceId,
    'name': name,
    'platform': platform,
    'appVersion': appVersion,
    'connectedMs': connectedMs,
  };

  static LinkClientInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final deviceId = _string(json['deviceId']);
    if (deviceId == null) return null;
    return LinkClientInfo(
      deviceId: deviceId,
      name: _string(json['name']) ?? '',
      platform: _string(json['platform']) ?? '',
      appVersion: _string(json['appVersion']) ?? '',
      connectedMs: _int(json['connectedMs']) ?? 0,
    );
  }
}

/// A forwarded request failed. [code] follows the contract: `invalid`,
/// `not_found`, `unavailable`, `timeout` or another code.
class LinkException implements Exception {
  const LinkException(this.code, [this.message = '']);

  final String code;
  final String message;

  Map<String, dynamic> toJson() => {'code': code, 'message': message};

  @override
  String toString() =>
      'LinkException($code${message.isEmpty ? '' : ': $message'})';
}
