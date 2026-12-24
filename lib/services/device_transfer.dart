import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/device_folder.dart';
import 'package:mornye/services/ffmpeg_conversion.dart';
import 'package:mornye/services/ffmpeg_metadata.dart';
import 'package:mornye/services/folder_path_template.dart';
import 'package:mornye/services/m3u_playlist_service.dart';
import 'package:mornye/services/network_library_upload.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_metadata_helper.dart';
import 'package:path/path.dart' as p;

final _log = AppLogger('DeviceTransfer');

enum DeviceFormat { original, mp3, aac, flac }

enum DevicePreset {
  rockbox,
  walkman,
  fiio,
  other;

  int get nameBytes => this == rockbox ? 60 : 120;
  String get playlistExtension => this == walkman ? 'm3u' : 'm3u8';

  String? coverName(String album) => switch (this) {
    rockbox || fiio => 'cover.jpg',
    walkman => '${p.posix.basename(album)}.jpg',
    other => null,
  };
}

bool transferablePath(String source) =>
    (isContentUri(source) || p.isAbsolute(source)) && !isCueVirtualPath(source);

typedef TransferPlaylist = ({String title, String id});

class DeviceTransferResult {
  int copied = 0;
  int skipped = 0;
  int failed = 0;
  bool cancelled = false;
  String? playlist;
  bool playlistFailed = false;
  int artworkFailed = 0;
}

/// One-way export. Only a playlist from the same collection can be refreshed.
class DeviceTransfer {
  const DeviceTransfer({
    required this.folder,
    required this.preset,
    required this.format,
    required this.artistTagMode,
    this.playlist,
  });

  final DeviceFolder folder;
  final DevicePreset preset;
  final DeviceFormat format;
  final String artistTagMode;
  final TransferPlaylist? playlist;

  String get _musicDir => folder.isMusicFolder ? '' : 'Music/';

  // FiiO reads external playlists from the selected card folder. Stay
  // within the picked tree even when the person chose Music itself.
  String get _playlistDir => preset == DevicePreset.fiio ? '' : _musicDir;

  // Keep the path short on older players and stable across FAT and SAF.
  String _name(String text) {
    final clean = FolderPathTemplate.sanitizeComponent(
      text.replaceAll(RegExp(r'[_\x7f-\x9f]+'), ' '),
    );
    final result = StringBuffer();
    var bytes = 0;
    for (final rune in clean.runes) {
      final char = String.fromCharCode(rune);
      bytes += utf8.encode(char).length;
      if (bytes > preset.nameBytes) break;
      result.write(char);
    }
    return result
        .toString()
        .replaceFirst(RegExp(r'^_'), '-')
        .replaceFirst(RegExp(r'[. ]+$'), '');
  }

  String _album(PlayableMedia song) {
    final artist = song.albumArtist?.trim() ?? '';
    return '${_name(artist.isEmpty ? song.artist : artist)}/${_name(song.album)}';
  }

  String _title(PlayableMedia song) {
    final track = song.trackNumber ?? 0;
    final disc = song.discNumber ?? 0;
    final number = track > 0 ? '${track.toString().padLeft(2, '0')} - ' : '';
    return '${disc > 1 ? '$disc-' : ''}$number${_name(song.title)}';
  }

  Future<DeviceTransferResult> run(
    List<PlayableMedia> songs, {
    required bool Function() cancelled,
    required void Function(int current, String title) progress,
  }) async {
    final result = DeviceTransferResult();
    final transferred = <String, String>{};
    final entries = <M3uExportEntry>[];
    final covers = <String>{};
    final temp = await Directory.systemTemp.createTemp('mornye-device-');
    try {
      for (final (index, song) in songs.indexed) {
        if (cancelled()) break;
        progress(index + 1, song.title);
        if (!transferablePath(song.source)) {
          result.failed++;
          continue;
        }
        try {
          var path = transferred[song.source];
          if (path == null) {
            final work = await temp.createTemp();
            try {
              path = await _send(song, work, result, covers, cancelled);
            } finally {
              await work.delete(recursive: true);
            }
            if (path == null) break;
            transferred[song.source] = path;
          } else {
            result.skipped++;
          }
          if (playlist != null) {
            entries.add(
              M3uExportEntry(
                track: Track(
                  id: '',
                  name: _line(song.title),
                  artistName: _line(song.artist),
                  albumName: '',
                  duration: song.duration?.inSeconds ?? 0,
                ),
                path: './${p.posix.relative(path, from: _playlistDir)}',
              ),
            );
          }
        } on Object catch (error) {
          _log.w('Could not transfer song ${index + 1}: $error');
          result.failed++;
        }
      }
      result.cancelled = cancelled();
      if (playlist case final list? when !result.cancelled) {
        // A partial sync must not erase entries from a previous complete one.
        if (result.failed != 0 || entries.isEmpty) {
          result.playlistFailed = true;
        } else {
          try {
            final key = sha256.convert(utf8.encode(list.id));
            final header = '#EXTM3U\n#MORNYE:$key\n';
            final content = M3uPlaylistService.buildM3u8Content(entries);
            final extension = preset.playlistExtension;
            final file = await File(
              p.join(temp.path, 'list.$extension'),
            ).writeAsString(content.replaceFirst('#EXTM3U\n', header));
            final saved = await _publish(
              file,
              '$_playlistDir${_name(list.title)}',
              extension,
              header: header,
            );
            result.playlist = p.posix.basename(saved.path);
          } on Object catch (error) {
            _log.w('Could not transfer playlist: $error');
            result.playlistFailed = true;
          }
        }
      }
      return result;
    } finally {
      await temp.delete(recursive: true);
    }
  }

  static String _line(String text) =>
      text.replaceAll(RegExp(r'[\r\n\x00]'), ' ');

  Future<({String path, DeviceWrite status})> _publish(
    File source,
    String stem,
    String extension, {
    String? header,
  }) async {
    for (var number = 1; number <= 999; number++) {
      final suffix = number == 1 ? '' : ' ($number)';
      final path = '$stem$suffix.$extension';
      final status = await folder.publish(source, path, playlistHeader: header);
      if (status != DeviceWrite.conflict) return (path: path, status: status);
    }
    throw const FileSystemException('Too many files with this name');
  }

  Future<String?> _send(
    PlayableMedia song,
    Directory work,
    DeviceTransferResult result,
    Set<String> covers,
    bool Function() cancelled,
  ) async {
    final source = await openNetworkUploadFile(song.source);
    try {
      if (cancelled()) return null;
      final album = _album(song);
      final coverName = covers.contains(album) ? null : preset.coverName(album);
      var ext = fileExtension(source.file.path);
      if (ext.isEmpty || ext == 'tmp') {
        ext = song.format?.toLowerCase() ?? '';
        if (ext == 'alac') ext = 'm4a';
      }
      final convert =
          format != DeviceFormat.original &&
          !(format == DeviceFormat.flac && ext == 'flac');
      final cover = coverName != null || convert
          ? await _cover(song, source.file, work)
          : null;
      if (!convert && !RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext)) {
        throw const FormatException('Unknown audio extension');
      }
      final audio = convert
          ? await _convert(song, source.file, cover, work)
          : source.file;
      if (cancelled()) return null;
      final saved = await _publish(
        audio,
        '$_musicDir$album/${_title(song)}',
        convert ? fileExtension(audio.path) : ext,
      );
      if (saved.status == DeviceWrite.same) {
        result.skipped++;
      } else {
        result.copied++;
      }
      if (coverName != null && cover != null && !cancelled()) {
        covers.add(album);
        try {
          final output = File(p.join(work.path, 'cover.jpg'));
          if (!await FFmpegMetadata.resizeCoverArt(
            inputPath: cover,
            outputPath: output.path,
            maxDimension: 500,
          )) {
            throw const FileSystemException('Cover conversion failed');
          }
          final status = await folder.publish(
            output,
            '$_musicDir$album/$coverName',
          );
          if (status == DeviceWrite.conflict) result.artworkFailed++;
        } on Object catch (error) {
          _log.w('Could not save album artwork: $error');
          result.artworkFailed++;
        }
      }
      return saved.path;
    } finally {
      await source.release();
    }
  }

  Future<File> _convert(
    PlayableMedia song,
    File input,
    String? cover,
    Directory work,
  ) async {
    final metadata = {
      'TITLE': song.title,
      'ARTIST': song.artist,
      'ALBUM': song.album,
      'ALBUMARTIST': ?song.albumArtist,
      'TRACKNUMBER': ?song.trackNumber?.toString(),
      'DISCNUMBER': ?song.discNumber?.toString(),
      'GENRE': ?song.genre,
      if (song.explicit) 'ITUNESADVISORY': '1',
    };
    try {
      final tags = await PlatformBridge.readFileMetadata(input.path);
      mergePlatformMetadataForTagEmbed(target: metadata, source: tags);
    } on Object catch (error) {
      _log.w('Using Library tags: $error');
    }
    // FFmpegConversion reserves its output next to its input. Keep both
    // inside the private work folder even when the Library is read-only.
    final copy = await input.copy(
      p.join(work.path, 'source${p.extension(input.path)}'),
    );
    final converted = await FFmpegConversion.convertAudioFormat(
      inputPath: copy.path,
      targetFormat: format.name,
      bitrate: format == DeviceFormat.mp3 ? '320k' : '256k',
      metadata: metadata,
      coverPath: cover,
      artistTagMode: artistTagMode,
      deleteOriginal: false,
      sourceBitDepth: song.bitDepth,
    );
    if (converted == null) throw const FileSystemException('Conversion failed');
    return File(converted);
  }

  Future<String?> _cover(PlayableMedia song, File file, Directory work) async {
    final image = File(p.join(work.path, 'embedded.jpg'));
    try {
      final response = await PlatformBridge.extractCoverToFile(
        file.path,
        image.path,
      );
      if (response['error'] == null &&
          await image.exists() &&
          await image.length() > 0) {
        return image.path;
      }
    } on Object catch (error) {
      _log.d('No embedded artwork available: $error');
    }
    const names = [
      'cover.jpg',
      'folder.jpg',
      'cover.png',
      'folder.png',
      'cover.jpeg',
      'folder.jpeg',
    ];
    try {
      final uri = Uri.tryParse(song.artUri ?? '');
      if (uri != null &&
          uri.isScheme('file') &&
          await File.fromUri(uri).exists()) {
        return File.fromUri(uri).path;
      }
      if (uri != null && uri.isScheme('content')) {
        return await _documentCover(uri.toString(), work);
      }
      if (isContentUri(song.source)) {
        final siblings = await PlatformBridge.findSafSiblings(
          song.source,
          extensions: const [],
          names: names,
        );
        for (final name in names) {
          if (siblings?.files[name] case final cover?) {
            return await _documentCover(cover.uri, work);
          }
        }
        return null;
      }
      for (final name in names) {
        final sibling = File(p.join(file.parent.path, name));
        if (await sibling.exists()) return sibling.path;
      }
    } on Object catch (error) {
      _log.w('Could not read separate artwork: $error');
    }
    return null;
  }

  Future<String> _documentCover(String uri, Directory work) async {
    final cover = await openNetworkUploadFile(uri);
    try {
      final path = p.join(work.path, 'art${p.extension(cover.file.path)}');
      return (await cover.file.copy(path)).path;
    } finally {
      await cover.release();
    }
  }
}
