import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:mornye/services/link/features/link_upload_transcode.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkPhoneFiles');

/// A song file on the phone that the desktop can receive.
class LinkPhoneFile {
  const LinkPhoneFile({
    required this.fileId,
    required this.source,
    this.extension,
  });

  /// The [TrackRef.fileId] the desktop knows it by.
  final String fileId;

  /// A path or a content URI.
  final String source;

  /// The lowercase extension of a path; null for a content URI, whose copy
  /// names it.
  final String? extension;
}

/// An upload as it starts: the name the desktop stores it under, its size,
/// whether a player can start it before all of it arrives, and whether it
/// goes as a resumable upload (contract 13.10).
typedef LinkUploadStart = ({
  String name,
  int size,
  bool streamable,
  bool resumable,
});

/// The base64 SHA-256 of all of the file at [path]; run off the UI isolate.
Future<String> _sha256Of(String path) async =>
    base64.encode((await sha256.bind(File(path).openRead()).first).bytes);

/// Whether a player can start [file] before all of it arrives. MP4 files
/// keep their index (`moov`) at either end; one after the audio (`mdat`)
/// arrives last.
Future<bool> _startsBeforeWhole(File file, String extension) async {
  if (!const {'m4a', 'mp4'}.contains(extension)) return true;
  final input = await file.open();
  try {
    final length = await input.length();
    var offset = 0;
    for (var boxes = 0; boxes < 64 && offset + 8 <= length; boxes++) {
      await input.setPosition(offset);
      final header = await input.read(16);
      if (header.length < 8) return false;
      final type = String.fromCharCodes(header.sublist(4, 8));
      if (type == 'moov') return true;
      if (type == 'mdat') return false;
      var size = header.take(4).fold(0, (value, byte) => value << 8 | byte);
      if (size == 1 && header.length == 16) {
        size = header.skip(8).fold(0, (value, byte) => value << 8 | byte);
      }
      if (size < 8) return false;
      offset += size;
    }
    return false;
  } finally {
    await input.close();
  }
}

/// The lowercase extension of [path] when the desktop accepts it.
String? linkUploadExtensionOf(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return null;
  final extension = name.substring(dot + 1).toLowerCase();
  return linkUploadExtensions.contains(extension) ? extension : null;
}

/// Sends the phone's own song files to the paired desktop, so it can play
/// songs only the phone has. While [compress] says so, a lossless song goes
/// as the smaller copy [transcoder] makes; the rest go as they are.
class LinkPhoneFiles {
  LinkPhoneFiles({
    Future<String?> Function(String uri)? copyContentUri,
    Future<Future<void> Function()> Function(String desktopName)?
    acquireTransfer,
    LinkUploadTranscoder? transcoder,
    bool Function()? compress,
    Future<FileAccessStat?> Function(String source)? stat,
    this.preparingInterval = linkFilesPreparingInterval,
    this.preparingLimit = linkTransferProofTimeout,
  }) : _copyContentUri = copyContentUri ?? PlatformBridge.copyContentUriToTemp,
       _acquireTransfer = acquireTransfer,
       _transcoder = transcoder,
       _compress = compress,
       _stat = stat ?? fileStat;

  final Future<String?> Function(String uri) _copyContentUri;
  final Future<FileAccessStat?> Function(String source) _stat;
  final Future<Future<void> Function()> Function(String)? _acquireTransfer;
  final LinkUploadTranscoder? _transcoder;
  final bool Function()? _compress;

  /// How often a resumable upload says it is still getting ready, and for
  /// how long at most: the computer gives the song up then.
  final Duration preparingInterval;
  final Duration preparingLimit;
  int _run = 0;

  /// Starts sending another queue; the uploads of the one before stop.
  int begin() => ++_run;

  /// Whether [run] is still the queue being sent.
  bool isCurrent(int run) => run == _run;

  /// Whether lossless songs go as smaller copies now.
  bool get compresses => _transcoder != null && (_compress?.call() ?? false);

  /// The phone's file behind [item], or null when it streams or the desktop
  /// does not take its format.
  Future<LinkPhoneFile?> fileFor(MediaItem item) async {
    final source = item.extras?['source']?.toString() ?? '';
    if (isContentUri(source)) {
      return LinkPhoneFile(fileId: linkFileIdFor(source, 0), source: source);
    }
    if (!source.startsWith('/')) return null;
    final extension = linkUploadExtensionOf(source);
    if (extension == null) return null;
    try {
      final size = await File(source).length();
      return LinkPhoneFile(
        fileId: linkFileIdFor(source, size),
        source: source,
        extension: extension,
      );
    } on FileSystemException {
      return null;
    }
  }

  /// Uploads [file] through [client]. [onStart] learns its name and size
  /// before the first byte goes; [onProgress] gets the bytes sent and the
  /// file's size. A content URI is copied to a temporary file first. A
  /// compressed song is converted whole before its first byte goes, so
  /// [onStart] and [onProgress] tell of the copy: its extension, size and
  /// whether it can start before it is whole. Without [compress] the song
  /// goes as it is, as a transfer to keep on the computer needs. [purpose]
  /// is what the computer must allow: its player or copying songs. With
  /// [resumable] a song sent as it is goes on from the bytes the computer
  /// kept of an earlier try, when it supports that (contract 13.10), and
  /// [onPreparing] comes every [preparingInterval] until [onStart], for
  /// [preparingLimit] at most.
  Future<void> upload(
    LinkClientApi client,
    LinkPhoneFile file, {
    LinkPermission? purpose,
    void Function(LinkUploadStart start)? onStart,
    void Function(int sent, int total)? onProgress,
    void Function()? onPreparing,
    bool compress = true,
    bool resumable = false,
  }) async {
    final resuming = resumable ? _resumingOf(client) : null;
    final since = Stopwatch()..start();
    final preparing = resuming == null || onPreparing == null
        ? null
        : Timer.periodic(preparingInterval, (timer) {
            if (since.elapsed >= preparingLimit) return timer.cancel();
            onPreparing();
          });
    final release = await _acquireTransfer?.call(client.server.name);
    try {
      await _upload(
        client,
        file,
        purpose: purpose,
        onStart: (start) {
          preparing?.cancel();
          onStart?.call(start);
        },
        onProgress: onProgress,
        compress: compress,
        resuming: resuming,
      );
    } finally {
      preparing?.cancel();
      await release?.call();
    }
  }

  /// [client] when its desktop keeps the bytes of a broken-off upload.
  static LinkResumableUploads? _resumingOf(LinkClientApi client) =>
      client is LinkResumableUploads &&
          linkHostHasTransferFeature(
            client.server.features,
            LinkTransferFeatures.uploadResume,
          )
      ? client as LinkResumableUploads
      : null;

  Future<void> _upload(
    LinkClientApi client,
    LinkPhoneFile file, {
    required LinkPermission? purpose,
    void Function(LinkUploadStart start)? onStart,
    void Function(int sent, int total)? onProgress,
    required bool compress,
    required LinkResumableUploads? resuming,
  }) async {
    if (file.extension case final extension?) {
      await _send(
        client,
        file.fileId,
        extension,
        File(file.source),
        onStart,
        onProgress,
        purpose: purpose,
        compress: compress,
        resuming: resuming,
        version: resuming == null ? null : await _versionOf(file.source),
      );
      return;
    }
    final before = resuming == null ? null : await _versionOf(file.source);
    final copy = await _copyContentUri(file.source);
    if (copy == null) {
      throw const LinkException('unavailable', 'The song file is unreadable');
    }
    final temporary = File(copy);
    try {
      final extension = linkUploadExtensionOf(copy);
      if (extension == null) {
        throw const LinkException('invalid', 'The computer cannot play it');
      }
      // A song that changed while it was copied has no version to go on.
      final after = before == null ? null : await _versionOf(file.source);
      await _send(
        client,
        file.fileId,
        extension,
        temporary,
        onStart,
        onProgress,
        purpose: purpose,
        compress: compress,
        resuming: resuming,
        version: before == after ? before : null,
      );
    } finally {
      await deleteFileQuietly(temporary);
    }
  }

  /// The version of [source] a resumable upload names, its size and when it
  /// changed; null when either is unknown, or the time is 0 as some
  /// document providers report it, as then every version reads the same.
  Future<String?> _versionOf(String source) async {
    try {
      final stat = await _stat(source);
      final (size, modified) = (stat?.size, stat?.modified);
      if (size == null ||
          modified == null ||
          modified.microsecondsSinceEpoch <= 0) {
        return null;
      }
      return '${size.toRadixString(16)}-'
          '${modified.microsecondsSinceEpoch.toRadixString(16)}';
    } on Object catch (error) {
      _log.d('No version for a resumable upload: $error');
      return null;
    }
  }

  Future<void> _send(
    LinkClientApi client,
    String fileId,
    String extension,
    File local,
    void Function(LinkUploadStart start)? onStart,
    void Function(int sent, int total)? onProgress, {
    required LinkPermission? purpose,
    required bool compress,
    LinkResumableUploads? resuming,
    String? version,
  }) async {
    final copy = compress ? await _copyOf(local, extension) : null;
    try {
      final outgoing = copy ?? (file: local, extension: extension);
      final total = await outgoing.file.length();
      final name = '$fileId.${outgoing.extension}';
      // A fresh encode is never joined to the bytes of another.
      final resume = copy == null && version != null ? resuming : null;
      // Asked before the desktop hears of it, which drops other versions.
      var held = resume == null
          ? 0
          : await resume.heldBytes(
              name,
              version: version!,
              size: total,
              purpose: purpose?.wire,
            );
      // The desktop proves a file joined to what it held. Hashed before it
      // hears of the song, so its wait for growth never counts this.
      Future<String>? digest;
      Future<String> digestOf() =>
          digest ??= compute(_sha256Of, outgoing.file.path);
      if (held > 0) await digestOf();
      onStart?.call((
        name: name,
        size: total,
        streamable: await _startsBeforeWhole(outgoing.file, outgoing.extension),
        resumable: resume != null,
      ));
      final progress = onProgress == null
          ? null
          : (int sent) => onProgress(sent, total);
      if (resume == null) {
        await client.upload(
          name,
          outgoing.file,
          onProgress: progress,
          purpose: purpose?.wire,
        );
        return;
      }
      var conflicts = 0;
      var mismatches = 0;
      while (true) {
        try {
          await resume.uploadFrom(
            name,
            outgoing.file,
            version: version!,
            offset: held,
            sha256: held > 0 ? await digestOf() : null,
            onProgress: progress,
            purpose: purpose?.wire,
          );
          return;
        } on LinkException catch (error) {
          if (error.code == 'conflict' && conflicts++ == 0) {
            // Bytes came in between: asked once more.
            held = await resume.heldBytes(
              name,
              version: version!,
              size: total,
              purpose: purpose?.wire,
            );
          } else if (error.code == 'mismatch' && mismatches++ == 0) {
            // What it held was another file, now gone: sent whole once.
            held = 0;
          } else {
            rethrow;
          }
        }
      }
    } finally {
      if (copy != null) await deleteFileQuietly(copy.file);
    }
  }

  /// The smaller copy of [local] to send instead, or null to send it.
  Future<LinkUploadCopy?> _copyOf(File local, String extension) async {
    final transcoder = _transcoder;
    if (transcoder == null || !compresses) return null;
    try {
      return await transcoder.convert(local, extension);
    } on Object catch (error) {
      _log.w('Sending a song uncompressed, it could not be converted: $error');
      return null;
    }
  }
}
