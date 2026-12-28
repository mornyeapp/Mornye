import 'dart:async';
import 'dart:io';

import 'package:mornye/services/link/desktop/link_arriving_files.dart';
import 'package:mornye/services/link/desktop/link_catalog_index.dart';
import 'package:mornye/services/link/desktop/link_desktop_ops.dart';
import 'package:mornye/services/link/desktop/link_phone_catalogs.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;

final _log = AppLogger('LinkPhoneSources');

/// [song] as the desktop's identity index compares it.
TrackRef linkPhoneSongRef(LinkPhoneSong song) => TrackRef(
  title: song.title,
  artist: song.artist,
  album: song.album,
  durationMs: song.durationMs,
  isrc: song.isrc,
);

/// [song]'s fields under the keys a network tag read answers.
Map<String, dynamic> linkPhoneSongTags(
  LinkPhoneSong song, {
  String? coverPath,
}) => {
  'title': song.title,
  'artist': song.artist,
  'album': ?song.album,
  'album_artist': ?song.albumArtist,
  'track_number': ?song.track,
  'disc_number': ?song.disc,
  if (song.year != null) 'date': '${song.year}',
  'genre': ?song.genre,
  if (song.durationMs != null) 'duration': (song.durationMs! / 1000).round(),
  'isrc': ?song.isrc,
  'bitrate': ?song.bitRate,
  'sample_rate': ?song.sampleRate,
  'bit_depth': ?song.bitDepth,
  'explicit': song.explicit,
  'format': song.suffix,
  'cover_path': ?coverPath,
};

/// The upload name `<fileId>.<ext>` of a phone song path, or null.
String? _songName(String path) {
  final dot = path.indexOf('.');
  if (dot <= 0 || path.contains('/')) return null;
  final fileId = path.substring(0, dot);
  final ext = path.substring(dot + 1);
  return isLinkFileId(fileId) && linkUploadExtensions.contains(ext)
      ? path
      : null;
}

typedef _Answer = ({
  String deviceId,
  Completer<Map<String, dynamic>> answer,
  // Gives the phone its answer time again (`files.preparing`).
  void Function() keepWaiting,
});
typedef _LyricsAnswer = ({
  String deviceId,
  String name,
  Completer<String?> answer,
});
typedef _DeleteAnswer = ({
  String deviceId,
  String name,
  Completer<bool> answer,
});

/// A song the phone is sending: the `file` it lands as, its `size`, whether
/// it plays before it is whole, and its arrival.
typedef _Sending = ({
  String file,
  int size,
  bool streamable,
  bool resumable,
  LinkArrival arrival,
  String? deviceId,
});

/// Paired phones' songs in the desktop's Library (contract 12.3 and 12.4):
/// the `network://<sourceId>/` hosts the Link desktop host installs as
/// [NetworkStorageService.virtualSources]. Scans list the committed song
/// list without the songs the desktop has; playback uses the received
/// file, else asks the connected phone to send it. A received file the
/// player misses is asked of the connected phones again ([recover]).
class LinkPhoneSources
    implements NetworkLocalCopies, NetworkVirtualFileDeletion {
  LinkPhoneSources({
    required LinkPhoneCatalogs catalogs,
    required DesktopLinkCatalogIndex? Function() index,
    required String Function() receivedDir,
    required String? Function(String sourceId) connectedDevice,
    required Future<int> Function(Map<String, dynamic> message, String deviceId)
    send,
    required LinkArrivingFiles? Function() arriving,
    List<String> Function()? connectedDevices,
    bool Function(String sourceId)? withheld,
    Future<Map<String, dynamic>> Function(String path)? readTags,
    this.answerTimeout = const Duration(seconds: 15),
    this.preparingLimit = linkTransferProofTimeout,
    this.lyricsTimeout = const Duration(seconds: 5),
    this.deleteTimeout = const Duration(seconds: 20),
    this.progressInterval = const Duration(milliseconds: 250),
  }) : _catalogs = catalogs,
       _index = index,
       _receivedDir = receivedDir,
       _connectedDevice = connectedDevice,
       _connectedDevices = connectedDevices ?? (() => const []),
       _withheld = withheld ?? ((_) => false),
       _send = send,
       _arriving = arriving,
       _readTags = readTags ?? PlatformBridge.readFileMetadata;

  /// How long a phone has to start sending a song it was asked for.
  final Duration answerTimeout;

  /// The most a phone that keeps saying it is getting a song ready
  /// (`files.preparing`) may take to start sending it.
  final Duration preparingLimit;

  /// Wait for the original phone's embedded lyrics without fetching audio.
  final Duration lyricsTimeout;

  /// Wait for the phone to confirm deletion, also bounds older clients
  /// that do not understand deletion requests.
  final Duration deleteTimeout;
  final _deleteAnswers = <String, _DeleteAnswer>{};
  final _deletions = <String, Future<bool>>{};

  /// How often [receive] reports the bytes of a song on its way.
  final Duration progressInterval;

  final LinkPhoneCatalogs _catalogs;
  final DesktopLinkCatalogIndex? Function() _index;
  final String Function() _receivedDir;
  final String? Function(String sourceId) _connectedDevice;

  /// The phones connected now, asked in turn for a received song that is
  /// gone.
  final List<String> Function() _connectedDevices;

  /// Whether this device keeps the songs of the phone source [sourceId]
  /// from it: hidden, and neither played nor asked for.
  final bool Function(String sourceId) _withheld;
  final Future<int> Function(Map<String, dynamic> message, String deviceId)
  _send;
  final LinkArrivingFiles? Function() _arriving;
  final Future<Map<String, dynamic>> Function(String path) _readTags;

  /// Resolves under way by song name; one request serves them all.
  final _requests = <String, Future<String>>{};

  /// Requests under way by song name, until the phone starts sending; plays
  /// and transfers of the same song share one.
  final _asks = <String, Future<_Sending>>{};

  /// Phones asked for a song, by song name, until they answer.
  final _answers = <String, _Answer>{};
  final _lyricsAnswers = <String, _LyricsAnswer>{};
  final _lyricsReads = <String, Future<String?>>{};
  bool _closed = false;

  /// Songs on their way to the received folder, by song name.
  final _sending = <String, _Sending>{};

  /// Sources scanned before the identity index was ready.
  final _unindexed = <String>{};

  @override
  bool owns(String id) => isLinkPhoneSourceId(id);

  /// While the phone is connected; a received copy alone does not count.
  @override
  bool reachable(String id) => _connectedDevice(id) != null;

  @override
  Future<bool> canDeleteFile(String id, String path) async {
    if (_closed || !owns(id) || !reachable(id)) return false;
    final name = _songName(path);
    if (name == null) return false;
    final fileId = name.substring(0, name.indexOf('.'));
    return (await _catalogs.song(id, fileId))?.name == name;
  }

  @override
  Future<bool> deleteFile(String id, String path) {
    final key = '$id/$path';
    return _deletions[key] ??= _deleteFile(id, path).whenComplete(() {
      _deletions.remove(key);
    });
  }

  Future<bool> _deleteFile(String id, String path) async {
    if (!await canDeleteFile(id, path)) return false;
    final deviceId = _connectedDevice(id);
    if (_closed || deviceId == null) return false;
    final requestId = NetworkStorageService.newId();
    final answer = Completer<bool>();
    _deleteAnswers[requestId] = (
      deviceId: deviceId,
      name: path,
      answer: answer,
    );
    try {
      final delivered = await _send({
        'type': LinkMessageTypes.filesDeleteRequest,
        'requestId': requestId,
        'name': path,
      }, deviceId).timeout(deleteTimeout, onTimeout: () => 0);
      if (delivered <= 0) return false;
      if (!await answer.future.timeout(deleteTimeout, onTimeout: () => false)) {
        _log.w('The phone did not confirm deletion of a shared song');
        return false;
      }
      final fileId = path.substring(0, path.indexOf('.'));
      await _catalogs.recordDeleted(deviceId, fileId);
      return true;
    } on Object catch (error) {
      _log.w('Could not delete a shared phone song: $error');
      return false;
    } finally {
      _deleteAnswers.remove(requestId);
    }
  }

  @override
  Stream<NetworkVirtualSong> songs(String id) async* {
    final index = _index();
    if (index == null) _unindexed.add(id);
    final covers = await _catalogs.coverPaths(id);
    await for (final song in _catalogs.songs(id)) {
      // The desktop's own copy stands for it.
      if (index?.songIdForRef(linkPhoneSongRef(song)) != null) continue;
      final cover = covers[song.coverKey];
      yield (
        path: song.name,
        tags: linkPhoneSongTags(song, coverPath: cover),
        coverPath: cover,
        size: song.size > 0 ? song.size : null,
        modifiedTime: song.addedMs,
      );
    }
  }

  /// The sources scanned without the identity index, to scan again now
  /// that it is ready.
  List<String> takeUnindexed() {
    final ids = _unindexed.toList();
    _unindexed.clear();
    return ids;
  }

  @override
  Future<String> resolve(String id, String path) async {
    final name = _songName(path);
    if (name == null) throw const FormatException('Invalid phone song');
    if (_withheld(id)) throw _notHere;
    return _play(name, () => [?_connectedDevice(id)]);
  }

  @override
  bool ownsCopy(String path) {
    final dir = _receivedDir();
    return dir.isNotEmpty &&
        p.equals(p.dirname(path), dir) &&
        _songName(p.basename(path)) != null;
  }

  /// The received song file [path] once it is gone, as the received folder
  /// keeps 4 GiB and removes the oldest files first: asked again of the
  /// connected phones in turn and streamed as it arrives.
  @override
  Future<String?> recover(String path) async {
    if (!ownsCopy(path) || await File(path).exists()) return null;
    return _play(p.basename(path), _connectedDevices);
  }

  /// What the player opens for the phone song [name]: its received file,
  /// else its stream while on its way, else the song asked of [devices].
  /// A smaller copy received before stands for it only while the phone
  /// still sends copies, or while no phone is there to ask.
  Future<String> _play(String name, List<String> Function() devices) async {
    final fileId = name.substring(0, name.indexOf('.'));
    final received = (await linkReceivedFiles(_receivedDir()))[fileId];
    final held = received != null && isLinkUploadCopy(received, name)
        ? p.basename(received)
        : null;
    if (received != null && (held == null || devices().isEmpty)) {
      return received;
    }
    final sending = _sending[name];
    if (sending != null) {
      final arrival = await _arriving()?.expect(
        _receivedDir(),
        sending.file,
        sending.size,
        resumable: sending.resumable,
      );
      if (arrival != null) return arrival.url;
    }
    // A block body: an arrow would hand whenComplete the removed future
    // itself to wait for.
    return _requests[name] ??= _request(devices(), name, held: held)
        .whenComplete(() {
          _requests.remove(name);
        });
  }

  /// Asks the phones [devices] in turn for [name], or to keep its copy
  /// [held], and waits for one to start.
  Future<String> _request(
    List<String> devices,
    String name, {
    String? held,
  }) async {
    if (devices.isEmpty) {
      throw const LinkException('unavailable', 'The phone is not connected');
    }
    for (var i = 0; ; i++) {
      try {
        final sending = await _ask(devices[i], name, held: held);
        // A file that plays only once whole (an MP4 with its index at the
        // end).
        if (!sending.streamable) {
          await sending.arrival.done;
          return sending.arrival.path;
        }
        return sending.arrival.url;
      } on Object {
        if (i + 1 == devices.length) rethrow;
      }
    }
  }

  /// The whole file of the phone song [name] in the received folder: one
  /// received before, else asked of the phone [deviceId] and waited for
  /// until it is whole, never streamed. [onProgress] hears the bytes written
  /// so far every [progressInterval].
  Future<String> receive(
    String deviceId,
    String name, {
    void Function(int received, int size)? onProgress,
  }) async {
    if (_songName(name) == null) {
      throw const FormatException('Invalid phone song');
    }
    var sending = _sending[name];
    if (sending == null && !_asks.containsKey(name)) {
      final fileId = name.substring(0, name.indexOf('.'));
      final received = (await linkReceivedFiles(_receivedDir()))[fileId];
      if (received != null && !isLinkUploadCopy(received, name)) {
        return received;
      }
      sending = _sending[name];
    }
    sending ??= await _ask(deviceId, name, keep: true);
    // A smaller copy sent for a play is no song to keep: asked again after,
    // and a transfer's own request never gets one.
    if (isLinkUploadCopy(sending.file, name)) {
      await sending.arrival.done.then<void>((_) {}, onError: (Object _) {});
      sending = await _ask(deviceId, name, keep: true);
    }
    final arrival = sending.arrival;
    final file = sending.file;
    final size = sending.size;
    final timer = onProgress == null
        ? null
        : Timer.periodic(
            progressInterval,
            (_) => onProgress(_arriving()?.written(file) ?? 0, size),
          );
    try {
      await arrival.done;
    } on Object {
      // Asked again at once, this one is not waited for.
      if (identical(_sending[name], sending)) _sending.remove(name);
      rethrow;
    } finally {
      timer?.cancel();
    }
    onProgress?.call(size, size);
    return arrival.path;
  }

  /// Asks the phone [deviceId] for [name] and waits for it to start
  /// sending; callers asking meanwhile share the request. With [keep] the
  /// song is to be kept here (contract 13.10).
  Future<_Sending> _ask(
    String deviceId,
    String name, {
    String? held,
    bool keep = false,
  }) {
    // A block body: an arrow would hand whenComplete the removed future
    // itself to wait for.
    return _asks[name] ??= _askPhone(deviceId, name, held, keep: keep)
        .whenComplete(() {
          _asks.remove(name);
        });
  }

  /// Sends `files.request` for [name] to [deviceId] and waits for its
  /// answer.
  Future<_Sending> _askPhone(
    String deviceId,
    String name,
    String? held, {
    bool keep = false,
  }) async {
    if (_withheld(linkPhoneSourceId(deviceId))) throw _notHere;
    final answer = Completer<Map<String, dynamic>>();
    // A disconnect can fail it before the send returns.
    answer.future.ignore();
    Timer? timeout;
    Timer? limit;
    void fail(String reason) {
      if (!answer.isCompleted) {
        answer.completeError(LinkException('timeout', reason));
      }
    }

    void keepWaiting() {
      timeout?.cancel();
      timeout = Timer(
        answerTimeout,
        () => fail('The phone did not send the song'),
      );
      // A copy that hangs on the phone ends too.
      limit ??= Timer(
        preparingLimit,
        () => fail('The phone took too long to get the song ready'),
      );
    }

    final entry = (
      deviceId: deviceId,
      answer: answer,
      keepWaiting: keepWaiting,
    );
    _answers[name] = entry;
    try {
      final delivered = await _send({
        'type': LinkMessageTypes.filesRequest,
        'name': name,
        'held': ?held,
        // Older phones ignore it and send as for a play.
        if (keep) 'keep': true,
      }, deviceId);
      if (delivered == 0) {
        throw const LinkException('unavailable', 'The phone is not connected');
      }
      keepWaiting();
      final message = await answer.future;
      timeout?.cancel();
      limit?.cancel();
      return await _arrive(name, message, held: held, deviceId: deviceId);
    } finally {
      timeout?.cancel();
      limit?.cancel();
      if (identical(_answers[name], entry)) _answers.remove(name);
    }
  }

  static const _notHere = LinkException(
    linkHostForbiddenCode,
    'This device does not allow the phone to send its songs here',
  );

  /// Expects the song the phone started to send, or fails as it answered.
  Future<_Sending> _arrive(
    String name,
    Map<String, dynamic> message, {
    String? held,
    String? deviceId,
  }) async {
    if (message['type'] == LinkMessageTypes.filesFailed) {
      final reason = message['reason'];
      if (linkRefusedFromJson({...message, 'error': reason}) case final no?) {
        throw no;
      }
      if (reason == linkHostForbiddenCode) throw _notHere;
      final (:code, reason: text) = _failure(message);
      throw LinkException(code, text);
    }
    final file = message['file'];
    if (message['held'] == true) {
      final path = p.join(_receivedDir(), held ?? '');
      if (held == null || file != held || !await File(path).exists()) {
        throw const LinkException('invalid', 'The phone sent another file');
      }
      return (
        file: held,
        size: 0,
        streamable: true,
        resumable: false,
        arrival: (path: path, url: path, done: Future<void>.value()),
        deviceId: deviceId,
      );
    }
    final size = message['size'];
    final fileId = name.substring(0, name.indexOf('.'));
    if (file is! String || size is! int || !file.startsWith('$fileId.')) {
      throw const LinkException('invalid', 'The phone sent another file');
    }
    final resumable = message['resumable'] == true;
    final arrival = await _arriving()?.expect(
      _receivedDir(),
      file,
      size,
      resumable: resumable,
    );
    if (arrival == null) {
      throw const LinkException('unavailable', 'The song cannot be received');
    }
    final _Sending sending = (
      file: file,
      size: size,
      streamable: message['streamable'] != false,
      resumable: resumable,
      arrival: arrival,
      deviceId: deviceId,
    );
    _sending[name] = sending;
    unawaited(
      arrival.done.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
        if (identical(_sending[name], sending)) _sending.remove(name);
      }),
    );
    return sending;
  }

  /// Takes `files.sending` and `files.failed` from the phone [deviceId];
  /// returns whether [message] was one of them.
  bool onMessage(String deviceId, Map<String, dynamic> message) {
    final type = message['type'];
    if (type == LinkMessageTypes.filesDeleted) {
      final pending = _deleteAnswers[message['requestId']];
      if (pending != null &&
          pending.deviceId == deviceId &&
          pending.name == message['name'] &&
          !pending.answer.isCompleted) {
        pending.answer.complete(
          message['deleted'] == true && message['error'] == null,
        );
      }
      return true;
    }
    if (type == LinkMessageTypes.filesLyrics) {
      final pending = _lyricsAnswers[message['requestId']];
      if (pending != null &&
          pending.deviceId == deviceId &&
          pending.name == message['name'] &&
          !pending.answer.isCompleted) {
        pending.answer.complete(
          message['error'] == null
              ? linkFileLyricsText(message['lyrics'])
              : null,
        );
      }
      return true;
    }
    if (type == linkFilesPreparing) {
      final name = message['name'];
      final pending = name is String ? _answers[name] : null;
      if (pending != null &&
          pending.deviceId == deviceId &&
          !pending.answer.isCompleted) {
        pending.keepWaiting();
      }
      return true;
    }
    if (type != LinkMessageTypes.filesSending &&
        type != LinkMessageTypes.filesFailed) {
      return false;
    }
    final name = message['name'];
    final pending = name is String ? _answers[name] : null;
    if (pending != null &&
        pending.deviceId == deviceId &&
        !pending.answer.isCompleted) {
      pending.answer.complete(message);
      return true;
    }
    // A song it had started to send broke off: no need to wait for it.
    final sending = name is String ? _sending[name] : null;
    if (type == LinkMessageTypes.filesFailed &&
        sending != null &&
        sending.deviceId == deviceId) {
      final (:code, :reason) = _failure(message);
      _arriving()?.fail(sending.file, code: code, reason: reason);
    }
    return true;
  }

  /// The error a phone's `files.failed` stands for; a desktop out of room
  /// keeps `no_space`.
  static ({String code, String reason}) _failure(Map<String, dynamic> message) {
    final reason = message['reason'];
    return (
      code: reason == linkTransferNoSpace ? linkTransferNoSpace : 'unavailable',
      reason: reason is String && reason.isNotEmpty
          ? 'The phone could not send the song: $reason'
          : 'The phone could not send the song',
    );
  }

  /// Fails the requests of phones that are no longer connected.
  void keepConnected(Set<String> deviceIds) {
    for (final pending in _deleteAnswers.values.toList()) {
      if (!deviceIds.contains(pending.deviceId) &&
          !pending.answer.isCompleted) {
        pending.answer.complete(false);
      }
    }
    for (final pending in _lyricsAnswers.values.toList()) {
      if (!deviceIds.contains(pending.deviceId) &&
          !pending.answer.isCompleted) {
        pending.answer.complete(null);
      }
    }
    for (final pending in _answers.values.toList()) {
      if (!deviceIds.contains(pending.deviceId) &&
          !pending.answer.isCompleted) {
        pending.answer.completeError(
          const LinkException('unavailable', 'The phone disconnected'),
        );
      }
    }
  }

  @override
  Future<Map<String, dynamic>> metadata(String id, String path) async {
    final name = _songName(path);
    if (name == null) return const {};
    final fileId = name.substring(0, name.indexOf('.'));
    // A song still on its way is read once whole.
    final asked = _asks[name];
    if (asked != null) {
      await asked.then<void>((_) {}, onError: (Object _) {});
    }
    final sending = _sending[name];
    if (sending != null) {
      await sending.arrival.done.then<void>((_) {}, onError: (Object _) {});
    }
    final song = await _catalogs.song(id, fileId);
    final coverKey = song?.coverKey;
    final cover = coverKey == null
        ? null
        : await _catalogs.coverPath(id, coverKey);
    final received = (await linkReceivedFiles(_receivedDir()))[fileId];
    var metadata = song == null
        ? <String, dynamic>{}
        : linkPhoneSongTags(song, coverPath: cover);
    if (received != null) {
      try {
        final tags = Map<String, dynamic>.of(await _readTags(received));
        if (tags['error']?.toString().trim().isNotEmpty != true) {
          tags.remove('cover_base64');
          if (cover != null) tags['cover_path'] = cover;
          metadata = tags;
        }
      } on Object catch (error) {
        _log.d('Could not read a received phone song: $error');
      }
    }
    if (song != null &&
        (metadata['lyrics']?.toString().trim().isEmpty ?? true)) {
      final deviceId = _connectedDevice(id);
      if (deviceId != null && !_withheld(id)) {
        final key = '$deviceId/$name';
        final lyrics = await (_lyricsReads[key] ??= _askLyrics(deviceId, name)
            .whenComplete(() {
              _lyricsReads.remove(key);
            }));
        if (lyrics != null) {
          metadata['lyrics'] = lyrics;
          _log.d('Read phone embedded lyrics: ${lyrics.length} characters');
        }
      }
    }
    return metadata;
  }

  Future<String?> _askLyrics(String deviceId, String name) async {
    if (_closed || _lyricsAnswers.length >= 4) return null;
    final requestId = NetworkStorageService.newId();
    final answer = Completer<String?>();
    _lyricsAnswers[requestId] = (
      deviceId: deviceId,
      name: name,
      answer: answer,
    );
    try {
      final delivered = await _send({
        'type': LinkMessageTypes.filesLyricsRequest,
        'requestId': requestId,
        'name': name,
      }, deviceId).timeout(lyricsTimeout, onTimeout: () => 0);
      if (delivered <= 0) return null;
      return await answer.future.timeout(
        lyricsTimeout,
        onTimeout: () {
          _log.d('The phone did not answer an embedded lyrics request');
          return null;
        },
      );
    } on Object catch (error) {
      _log.d('Could not read embedded lyrics from the phone: $error');
      return null;
    } finally {
      _lyricsAnswers.remove(requestId);
    }
  }

  /// Fails every request under way.
  void close() {
    _closed = true;
    for (final pending in _deleteAnswers.values.toList()) {
      if (!pending.answer.isCompleted) pending.answer.complete(false);
    }
    for (final pending in _lyricsAnswers.values.toList()) {
      if (!pending.answer.isCompleted) pending.answer.complete(null);
    }
    for (final pending in _answers.values.toList()) {
      if (!pending.answer.isCompleted) {
        pending.answer.completeError(
          const LinkException('unavailable', 'Mornye Link stopped'),
        );
      }
    }
  }
}
