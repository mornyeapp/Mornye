import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/cover_download_service.dart';
import 'package:mornye/services/folder_path_template.dart';
import 'package:mornye/services/link/features/link_direct_download.dart';
import 'package:mornye/services/link/features/link_download_partials.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/file_access.dart' show deleteFile;

/// A Library original from Link or network storage, which this device can save.
class LinkOfflineSong {
  const LinkOfflineSong({
    required this.item,
    required this.songId,
    this.relativeDir,
    this.fileName,
    this.directUrls = const [],
    this.directSize = 0,
  });

  /// A song the desktop offered (`transfers.offer`), named and recorded with
  /// the tags it sent.
  factory LinkOfflineSong.offered(
    LinkTransferSong song,
    LinkServerRecord server,
  ) {
    String? text(String? value) =>
        value == null || value.trim().isEmpty ? null : value.trim();
    final durationMs = song.durationMs;
    final source = linkDesktopSongSource(
      server,
      song.songId,
      format: song.suffix,
    );
    return LinkOfflineSong(
      songId: song.songId,
      item: LocalLibraryItem(
        id: 'network_${sha256.convert(utf8.encode(source))}',
        trackName: song.title,
        artistName: song.artist,
        albumName: text(song.album) ?? '',
        albumArtist: text(song.albumArtist),
        filePath: source,
        scannedAt: DateTime.fromMillisecondsSinceEpoch(0),
        isrc: text(song.isrc),
        trackNumber: song.track,
        discNumber: song.disc,
        duration: durationMs == null || durationMs <= 0
            ? null
            : (durationMs / 1000).round(),
        releaseDate: song.year?.toString(),
        bitDepth: song.bitDepth,
        sampleRate: song.sampleRate,
        bitrate: song.bitRate,
        genre: text(song.genre),
        explicit: song.explicit,
        format: song.suffix,
      ),
      directUrls: song.urls,
      directSize: song.size,
    );
  }

  final LocalLibraryItem item;

  /// The desktop catalog id or stable network source of [item].
  final String songId;
  final String? relativeDir;
  final String? fileName;

  /// Where the stored file can be fetched straight from the library's
  /// server ([LinkTransferSong.urls]), before going through the desktop.
  final List<String> directUrls;

  /// The stored file's bytes, which a direct download must match; 0 when
  /// unknown.
  final int directSize;
}

/// The history id [LinkOfflineSaver] gives the song [songId] of [serverId].
String linkOfflineHistoryId(
  String serverId,
  String songId, {
  String prefix = 'link',
}) => '${prefix}_${sha256.convert(utf8.encode('$serverId/$songId'))}';

/// The songs of [items] that stream from [server]'s Subsonic connection.
List<LinkOfflineSong> linkOfflineSongs(
  Iterable<LocalLibraryItem> items,
  LinkServerRecord server,
) => [
  for (final item in items)
    if (linkDesktopSongId(item.filePath, server) case final songId?)
      LinkOfflineSong(item: item, songId: songId),
];

/// Fetches a desktop song's original file.
abstract interface class LinkOfflineTransport {
  /// Writes the original file of [songId] to [output]. [checkpoint] throws
  /// to cancel between chunks.
  Future<void> download(
    String songId,
    File output, {
    required void Function() checkpoint,
    required void Function(int received, int? total) progress,
  });

  /// Ends any download in flight and releases the connection.
  void close();
}

/// A [LinkOfflineTransport] that keeps what a broken-off download fetched,
/// so the next [download] of the song goes on from there.
abstract interface class LinkResumingTransport implements LinkOfflineTransport {
  /// Drops what is kept of [songId], as when its save is cancelled.
  Future<void> forget(String songId);
}

/// Where a saved file landed.
class LinkOfflineStored {
  const LinkOfflineStored({
    required this.filePath,
    required this.storageMode,
    this.treeUri,
    this.relativeDir,
    this.fileName,
  });

  /// A path, or a `content://` URI under Android's storage access.
  final String filePath;

  /// `app` or `saf`, as download history records it.
  final String storageMode;
  final String? treeUri;
  final String? relativeDir;
  final String? fileName;
}

/// The phone's download folder.
abstract interface class LinkOfflineDestination {
  /// Copies [file] to [relativeDir]/[fileName] in the download folder,
  /// renaming it when the name is taken. Throws [LinkOfflineNoFolder] when
  /// the folder is unavailable.
  Future<LinkOfflineStored> store(
    File file, {
    required String relativeDir,
    required String fileName,
    required String mimeType,
  });
}

abstract interface class OfflineRollbackDestination
    implements LinkOfflineDestination {
  Future<void> discard(LinkOfflineStored stored);
}

/// The download folder is unavailable (no storage access granted), so no
/// song can be saved.
class LinkOfflineNoFolder implements Exception {
  const LinkOfflineNoFolder();

  @override
  String toString() => 'LinkOfflineNoFolder: no storage access';
}

class LinkOfflineProgress {
  const LinkOfflineProgress({
    required this.done,
    required this.total,
    required this.title,
    this.received = 0,
    this.size,
  });

  /// Songs finished (saved, skipped or failed) before the current one.
  final int done;
  final int total;

  /// The song being saved.
  final String title;
  final int received;
  final int? size;

  /// The whole job, 0 to 1.
  double get fraction {
    if (total <= 0) return 1;
    final size = this.size;
    final part = size == null || size <= 0
        ? 0.0
        : (received / size).clamp(0.0, 1.0);
    return ((done + part) / total).clamp(0.0, 1.0);
  }
}

/// How one song of a [LinkOfflineSaver.save] run ended.
enum LinkOfflineOutcome {
  saved,

  /// This phone already had it.
  skipped,
  failed,
}

class LinkOfflineResult {
  const LinkOfflineResult({
    required this.saved,
    required this.failed,
    required this.cancelled,
    this.skipped = 0,
  });

  final int saved;
  final int skipped;
  final int failed;
  final bool cancelled;
}

/// Cancels a [LinkOfflineSaver.save] run.
class LinkOfflineCancel {
  bool _cancelled = false;
  void Function()? _onCancel;
  final _done = Completer<void>();

  bool get cancelled => _cancelled;

  /// Set by [stop]: the run ended as a failure, not by the owner, so the
  /// song that failed counts as failed and what its download fetched is
  /// kept for a later try.
  bool get stopped => _stopped;
  bool _stopped = false;

  /// Completes once [cancel] or [stop] was called.
  Future<void> get whenCancelled => _done.future;

  void cancel() => _end(stopped: false);

  void stop() => _end(stopped: true);

  void _end({required bool stopped}) {
    if (_cancelled) return;
    _cancelled = true;
    _stopped = stopped;
    _done.complete();
    _onCancel?.call();
  }
}

/// Whether [error] from a song's download looks like the connection going
/// away rather than the server answering with an error.
bool isLinkConnectionError(Object error) => switch (error) {
  SocketException() || TimeoutException() || TlsException() => true,
  HttpException(:final message) =>
    message == subsonicRequestFailed || message.startsWith('Connection closed'),
  _ => false,
};

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Saves Library originals to this device as downloads: the original file goes
/// into the download folder and a history record with the song's tags makes
/// it a Library download straight away.
class LinkOfflineSaver {
  LinkOfflineSaver({
    required this.serverId,
    required this.openTransport,
    required this.destination,
    required this.record,
    required this.temporaryDirectory,
    this.exists,
    this.idPrefix = 'link',
    this.serviceName = service,
    this.prepareSong,
    this.historyIdForSong,
    this.existsOrigin,
    this.directDownload = linkDirectDownload,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// The source namespace, or the paired desktop's [LinkServerRecord.serverId].
  final String serverId;

  /// A transport for one [save] run, closed when the run ends.
  final LinkOfflineTransport Function() openTransport;
  final LinkOfflineDestination destination;

  /// Adds the history record of a saved song.
  final Future<void> Function(DownloadHistoryItem item) record;
  final Future<Directory> Function() temporaryDirectory;

  /// Whether the history record with this id exists and its file is still
  /// there; such songs are skipped. Without it every song is fetched.
  final Future<bool> Function(String historyId)? exists;
  final String idPrefix;
  final String serviceName;
  final Future<LinkOfflineSong> Function(LinkOfflineSong song)? prepareSong;
  final String Function(LinkOfflineSong song)? historyIdForSong;
  final Future<bool> Function(String origin)? existsOrigin;

  /// Fetches a song with [LinkOfflineSong.directUrls] from the library's
  /// server first; when it cannot, [openTransport]'s download is used.
  final LinkDirectDownload? directDownload;
  final DateTime Function() _now;

  static const service = 'Mornye Link';

  /// The history id of [songId] (contract section 13.2): the same song
  /// saved again replaces its record.
  String historyId(String songId) =>
      linkOfflineHistoryId(serverId, songId, prefix: idPrefix);

  /// Whether this device already has [song], the check [save] skips by.
  Future<bool> has(LinkOfflineSong song) => _has(song);

  Future<bool> _has(LinkOfflineSong song) async {
    final exists = this.exists;
    try {
      if (await existsOrigin?.call(song.item.filePath) ?? false) return true;
    } on Object {
      // Older records can still be found by their stable transfer id.
    }
    try {
      return await exists?.call(_songHistoryId(song)) ?? false;
    } on Object {
      return false;
    }
  }

  String _songHistoryId(LinkOfflineSong song) =>
      historyIdForSong?.call(song) ?? historyId(song.songId);

  static String _extension(LocalLibraryItem item) {
    final format = item.format?.trim().toLowerCase() ?? '';
    if (RegExp(r'^[a-z0-9]{1,10}$').hasMatch(format)) return format;
    final suffix = p.extension(item.filePath).replaceFirst('.', '');
    return suffix.isEmpty || suffix == 'raw' ? 'audio' : suffix.toLowerCase();
  }

  /// `Album artist/Album`, or the artist alone without an album.
  static String relativeDirFor(LocalLibraryItem item) {
    final artist = (item.albumArtist?.trim().isNotEmpty ?? false)
        ? item.albumArtist!
        : item.artistName;
    final album = item.albumName.trim();
    return [
      FolderPathTemplate.sanitizeComponent(artist),
      if (album.isNotEmpty) FolderPathTemplate.sanitizeComponent(album),
    ].join('/');
  }

  /// `Title - Artist.ext`, like the default download file name.
  static String fileNameFor(LocalLibraryItem item) {
    final stem = FolderPathTemplate.sanitizeComponent(
      item.artistName.trim().isEmpty
          ? item.trackName
          : '${item.trackName} - ${item.artistName}',
    );
    return '$stem.${_extension(item)}';
  }

  DownloadHistoryItem _history(LinkOfflineSong song, LinkOfflineStored stored) {
    final item = song.item;
    final saf = stored.storageMode == 'saf';
    return DownloadHistoryItem(
      id: _songHistoryId(song),
      trackName: item.trackName,
      artistName: item.artistName,
      albumName: item.albumName,
      albumArtist: item.albumArtist,
      coverUrl: item.coverPath,
      filePath: stored.filePath,
      originFilePath: item.filePath,
      storageMode: stored.storageMode,
      downloadTreeUri: saf ? stored.treeUri : null,
      safRelativeDir: saf ? stored.relativeDir : null,
      safFileName: saf ? stored.fileName : null,
      service: serviceName,
      downloadedAt: _now(),
      isrc: item.isrc,
      spotifyId: item.id,
      trackNumber: item.trackNumber,
      totalTracks: item.totalTracks,
      discNumber: item.discNumber,
      totalDiscs: item.totalDiscs,
      duration: item.duration,
      releaseDate: item.releaseDate,
      bitDepth: item.bitDepth,
      sampleRate: item.sampleRate,
      bitrate: item.bitrate,
      format: item.format,
      genre: item.genre,
      composer: item.composer,
      label: item.label,
      copyright: item.copyright,
      explicit: item.explicit,
      hasLyrics: item.hasLyrics,
      lyricsMetadataScanVersion: item.hasLyrics ? 1 : 0,
      hasReplayGain: item.hasReplayGain,
    );
  }

  /// Saves [songs] one by one, skipping those this phone already has
  /// ([exists]). A song that fails is counted and the run goes on; [onSong]
  /// learns how each one ended, by its index. [cancel] stops the run and
  /// discards the song in flight. [retry] hears why a song failed and may
  /// have it fetched again, for example once the connection is back.
  /// Throws [LinkOfflineNoFolder] when the download folder is unavailable.
  Future<LinkOfflineResult> save(
    List<LinkOfflineSong> songs, {
    void Function(LinkOfflineProgress progress)? onProgress,
    void Function(int index, LinkOfflineOutcome outcome)? onSong,
    LinkOfflineCancel? cancel,
    Future<bool> Function(Object error)? retry,
  }) async {
    var saved = 0;
    var skipped = 0;
    var failed = 0;
    var transport = openTransport();
    cancel?._onCancel = transport.close;
    void checkpoint() {
      if (cancel?.cancelled ?? false) throw const _Cancelled();
    }

    try {
      final temp = await temporaryDirectory();
      for (var index = 0; index < songs.length; index++) {
        if (cancel?.cancelled ?? false) break;
        final song = songs[index];
        final done = index;
        final title = song.item.trackName;
        onProgress?.call(
          LinkOfflineProgress(done: done, total: songs.length, title: title),
        );
        if (await _has(song)) {
          if (cancel?.cancelled ?? false) break;
          skipped++;
          onSong?.call(index, LinkOfflineOutcome.skipped);
          continue;
        }
        LinkOfflineOutcome? outcome;
        while (outcome == null) {
          final file = File(
            p.join(
              temp.path,
              'link_offline_${Random.secure().nextInt(1 << 32)}'
              '.${_extension(song.item)}',
            ),
          );
          LinkOfflineStored? published;
          var recorded = false;
          Object? failure;
          try {
            final prepared = await prepareSong?.call(song) ?? song;
            checkpoint();
            void progress(int received, int? size) => onProgress?.call(
              LinkOfflineProgress(
                done: done,
                total: songs.length,
                title: title,
                received: received,
                size: size,
              ),
            );
            final direct = directDownload;
            final fetched =
                direct != null &&
                song.directUrls.isNotEmpty &&
                await direct(
                  song.directUrls,
                  file,
                  checkpoint: checkpoint,
                  progress: progress,
                  expectedSize: song.directSize,
                );
            checkpoint();
            if (!fetched) {
              await transport.download(
                song.songId,
                file,
                checkpoint: checkpoint,
                progress: progress,
              );
            }
            checkpoint();
            final fileName = prepared.fileName ?? fileNameFor(song.item);
            final stored = await destination.store(
              file,
              relativeDir: prepared.relativeDir ?? relativeDirFor(song.item),
              fileName: fileName,
              mimeType: networkContentType(fileName),
            );
            published = stored;
            await record(_history(song, stored));
            recorded = true;
            saved++;
            outcome = LinkOfflineOutcome.saved;
          } on LinkOfflineNoFolder {
            rethrow;
          } on OfflineCopyAlreadySaved {
            skipped++;
            outcome = LinkOfflineOutcome.skipped;
          } on Object catch (error) {
            failure = error;
          } finally {
            if (!recorded &&
                published != null &&
                destination is OfflineRollbackDestination) {
              try {
                await (destination as OfflineRollbackDestination).discard(
                  published,
                );
              } catch (_) {
                // Cleanup must not hide the original persistence failure.
              }
            }
            try {
              if (await file.exists()) await file.delete();
            } on FileSystemException {
              // A leftover temporary file is cleaned with the cache.
            }
          }
          if (failure == null) continue;
          if (cancel?.cancelled ?? false) break;
          // Only a fetch that broke off is worth fetching again.
          if (published == null && retry != null && await retry(failure)) {
            if (cancel?.cancelled ?? false) break;
            // Fresh sockets, to the address the desktop has now.
            transport.close();
            transport = openTransport();
            cancel?._onCancel = transport.close;
            continue;
          }
          // Cancelled while it waited to try again.
          if (cancel != null && cancel.cancelled && !cancel.stopped) break;
          failed++;
          outcome = LinkOfflineOutcome.failed;
        }
        if (outcome == null) {
          // Cancelled: nothing of the song is kept for later.
          if (transport case final LinkResumingTransport resuming
              when !(cancel?.stopped ?? false)) {
            await resuming.forget(song.songId).catchError((Object _) {});
          }
          break;
        }
        onSong?.call(index, outcome);
      }
    } finally {
      cancel?._onCancel = null;
      transport.close();
    }
    onProgress?.call(
      LinkOfflineProgress(
        done: saved + skipped + failed,
        total: songs.length,
        title: '',
      ),
    );
    return LinkOfflineResult(
      saved: saved,
      skipped: skipped,
      failed: failed,
      cancelled: cancel?.cancelled ?? false,
    );
  }
}

/// [LinkOfflineTransport] over the desktop's pinned Subsonic connection
/// (`download`). With [partials], for a desktop that announces
/// [LinkTransferFeatures.downloadResume], a download that broke off is kept
/// and the next one fetches only the rest of the same version. A request
/// for kept bytes that got no answer counts against them only while
/// [session], the Link session to that desktop, stayed up through it.
class LinkSubsonicTransport implements LinkResumingTransport {
  LinkSubsonicTransport({
    required this.connectionId,
    NetworkStorageService? storage,
    this.serverId,
    this.partials,
    this.session,
  }) : _storage = storage ?? NetworkStorageService.instance;

  final String connectionId;

  /// The paired desktop the kept downloads belong to.
  final String? serverId;
  final LinkDownloadPartials? partials;

  /// The Link session to that desktop; without it nothing counts as a miss.
  final LinkSessionUptime? session;
  final NetworkStorageService _storage;
  SubsonicClient? _client;
  bool _closed = false;
  bool _pruned = false;

  @override
  Future<void> download(
    String songId,
    File output, {
    required void Function() checkpoint,
    required void Function(int received, int? total) progress,
  }) async {
    if (_closed) throw StateError('Link download closed');
    if (_client == null) {
      final connection = await _storage.connection(connectionId);
      if (_closed) throw StateError('Link download closed');
      _client ??= _storage.openSubsonic(connection);
    }
    final client = _client!;
    final partials = this.partials;
    final serverId = this.serverId;
    if (partials == null || serverId == null) {
      await client.download(
        songId,
        output,
        checkpoint: checkpoint,
        progress: progress,
      );
      return;
    }
    if (!_pruned) {
      _pruned = true;
      await partials.prune();
    }
    await partials.withPartial(serverId, songId, (partial) async {
      if (_closed) throw StateError('Link download closed');
      try {
        await client.downloadResuming(
          songId,
          partial.file,
          validator: partial.validator,
          total: partial.total,
          onStart: partial.begin,
          onRangeUnanswered: (asked) async {
            // Not an outage, a cancel or a stop: the session reached the
            // desktop from before the request to its timeout.
            final upSince = session?.upSince;
            if (_closed || upSince == null || upSince.isAfter(asked)) return;
            await partial.missed(asked, upSince: upSince);
          },
          checkpoint: checkpoint,
          progress: progress,
        );
        // The bytes on disk, old and new, make the whole file.
        final total = partial.total;
        if (total != null && await partial.file.length() != total) {
          throw const FormatException('A resumed download has the wrong size');
        }
        await partial.moveTo(output);
      } on Object catch (error) {
        // Kept only when the connection broke off and the version is known.
        if (_closed ||
            partial.validator == null ||
            !isLinkConnectionError(error)) {
          await partial.discard();
        }
        rethrow;
      }
    });
  }

  @override
  Future<void> forget(String songId) async {
    final partials = this.partials;
    final serverId = this.serverId;
    if (partials != null && serverId != null) {
      await partials.forget(serverId, songId);
    }
  }

  @override
  void close() {
    _closed = true;
    _client?.close();
    _client = null;
  }
}

/// Since when a Link session has been up without a break, for the
/// transports of one paired desktop, which come and go within a run.
class LinkSessionUptime {
  LinkSessionUptime(LinkClientApi session) {
    if (session.connectionState == LinkConnectionState.connected) {
      _upSince = DateTime.now();
    }
    _states = session.connectionStates.listen((state) {
      if (state != LinkConnectionState.connected) {
        _upSince = null;
      } else {
        _upSince ??= DateTime.now();
      }
    });
  }

  late final StreamSubscription<LinkConnectionState> _states;
  DateTime? _upSince;

  /// Null while the session is not up, and once disposed.
  DateTime? get upSince => _upSince;

  void dispose() {
    _upSince = null;
    unawaited(_states.cancel());
  }
}

/// [LinkOfflineDestination] for the download folder the settings choose:
/// Android's storage access tree in `saf` mode, else the download directory
/// (through its security-scoped bookmark on iOS), else `Documents/Mornye`.
class LinkDownloadFolderDestination implements OfflineRollbackDestination {
  const LinkDownloadFolderDestination(this.settings);

  final AppSettings settings;

  @override
  Future<void> discard(LinkOfflineStored stored) async {
    IosSecurityScopedAccess? access;
    try {
      if (Platform.isIOS && settings.downloadDirectoryBookmark.isNotEmpty) {
        access = await PlatformBridge.startAccessingIosBookmark(
          settings.downloadDirectoryBookmark,
        );
      }
      await deleteFile(stored.filePath);
    } finally {
      if (access != null) await PlatformBridge.stopAccessingIosBookmark(access);
    }
  }

  @override
  Future<LinkOfflineStored> store(
    File file, {
    required String relativeDir,
    required String fileName,
    required String mimeType,
  }) async {
    if (Platform.isAndroid && settings.storageMode == 'saf') {
      final treeUri = settings.downloadTreeUri.trim();
      if (treeUri.isEmpty) throw const LinkOfflineNoFolder();
      final result = await PlatformBridge.createUniqueSafFileFromPath(
        treeUri: treeUri,
        relativeDir: relativeDir,
        fileName: fileName,
        mimeType: mimeType,
        srcPath: file.path,
      );
      final error = result['error']?.toString().trim() ?? '';
      if (error.isNotEmpty) throw FileSystemException(error);
      final uri = result['uri']?.toString().trim() ?? '';
      final name = result['file_name']?.toString().trim() ?? '';
      if (uri.isEmpty || name.isEmpty) {
        throw const FileSystemException('Failed to write to storage');
      }
      return LinkOfflineStored(
        filePath: uri,
        storageMode: 'saf',
        treeUri: treeUri,
        relativeDir: relativeDir,
        fileName: name,
      );
    }
    IosSecurityScopedAccess? access;
    try {
      var root = settings.downloadDirectory.trim();
      if (Platform.isIOS && settings.downloadDirectoryBookmark.isNotEmpty) {
        access = await PlatformBridge.startAccessingIosBookmark(
          settings.downloadDirectoryBookmark,
        );
        final resolved = access?.path.trim() ?? '';
        if (resolved.isEmpty) throw const LinkOfflineNoFolder();
        root = resolved;
      }
      if (root.isEmpty) {
        root = p.join(
          (await getApplicationDocumentsDirectory()).path,
          'Mornye',
        );
      }
      final directory = Directory(p.joinAll([root, ...relativeDir.split('/')]));
      await directory.create(recursive: true);
      final target = await CoverDownloadService.uniqueFilePath(
        directory.path,
        fileName,
      );
      await file.copy(target);
      return LinkOfflineStored(filePath: target, storageMode: 'app');
    } finally {
      if (access != null) await PlatformBridge.stopAccessingIosBookmark(access);
    }
  }
}
