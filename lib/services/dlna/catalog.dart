import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:path/path.dart' as p;

const dlnaFormats = {
  'flac': 'audio/flac',
  'm4a': 'audio/mp4',
  'wav': 'audio/wav',
  'mp3': 'audio/mpeg',
  'aac': 'audio/aac',
  'ogg': 'audio/ogg',
  'opus': 'audio/ogg',
  'aiff': 'audio/aiff',
  'aif': 'audio/aiff',
};

String xmlText(String value) => const HtmlEscape(
  HtmlEscapeMode.element,
).convert(value.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'), ''));

String _key(String value) => sha256.convert(utf8.encode(value)).toString();

class DlnaSong {
  DlnaSong._(this.source, this.extension, Map<String, Object?> row)
    : id = _key(source),
      title = row['track_name'] as String,
      artist = row['artist_name'] as String,
      album = row['album_name'] as String,
      albumArtist = row['album_artist'] as String? ?? '',
      number = row['track_number'] as int? ?? 0,
      disc = row['disc_number'] as int? ?? 1,
      seconds = row['duration'] as int? ?? 0;

  final String id, source, extension, title, artist, album, albumArtist;
  final int number, disc, seconds;
  String get mime => dlnaFormats[extension]!;
  String get resource => '$id.$extension';

  static DlnaSong? fromHistory(Map<String, Object?> row) {
    final path = row['file_path'] as String?;
    if (path == null || isCueVirtualPath(path)) return null;
    final document = isContentUri(path);
    if (!document && !p.isAbsolute(path)) return null;
    var ext = fileExtension(path);
    if (document) {
      final name = row['saf_file_name'] as String?;
      ext = fileExtension(
        name == null || name.isEmpty
            ? Uri.tryParse(path)?.pathSegments.lastOrNull
            : name,
      );
      if (ext.isEmpty) ext = (row['format'] as String? ?? '').toLowerCase();
    }
    if (ext == 'alac') ext = 'm4a';
    if (ext == 'wave') ext = 'wav';
    if (!dlnaFormats.containsKey(ext)) return null;
    return DlnaSong._(path, ext, row);
  }

  String item(String parent, String base) {
    final time = Duration(seconds: seconds);
    final duration = seconds > 0
        ? ' duration="${time.toString().split('.').first}.000"'
        : '';
    return '<item id="$parent:$id" parentID="$parent" restricted="1">'
        '<dc:title>${xmlText(title)}</dc:title>'
        '<upnp:class>object.item.audioItem.musicTrack</upnp:class>'
        '<dc:creator>${xmlText(artist)}</dc:creator>'
        '<upnp:artist>${xmlText(artist)}</upnp:artist>'
        '<upnp:album>${xmlText(album)}</upnp:album>'
        '${number > 0 ? "<upnp:originalTrackNumber>$number</upnp:originalTrackNumber>" : ""}'
        '<res protocolInfo="http-get:*:$mime:*"$duration>$base/audio/$resource</res></item>';
  }
}

class _Folder {
  _Folder(this.id, this.parent, this.title);
  final String id, parent, title;
  final children = <_Folder>[];
  final songs = <DlnaSong>[];
  int get count => children.length + songs.length;

  String get metadata =>
      '<container id="$id" parentID="$parent" restricted="1" childCount="$count">'
      '<dc:title>${xmlText(title)}</dc:title>'
      '<upnp:class>object.container.storageFolder</upnp:class></container>';
}

typedef BrowsePage = ({String didl, int returned, int total});

/// Only resource IDs from the current download index can resolve to files.
class DlnaCatalog {
  DlnaCatalog(
    Iterable<DlnaSong> songs, {
    String all = 'Songs',
    String albums = 'Albums',
    String artists = 'Artists',
  }) {
    final root = _Folder('0', '-1', 'Mornye');
    _folders[root.id] = root;
    _Folder child(_Folder parent, String id, String name) =>
        _folders.putIfAbsent(id, () {
          final folder = _Folder(id, parent.id, name);
          parent.children.add(folder);
          return folder;
        });
    final tracks = child(root, 'songs', all);
    final records = child(root, 'albums', albums);
    final performers = child(root, 'artists', artists);
    for (final song in songs) {
      if (resources.containsKey(song.resource)) continue;
      resources[song.resource] = song;
      tracks.songs.add(song);
      if (song.album.isNotEmpty) {
        final artist = song.albumArtist.isEmpty
            ? song.artist
            : song.albumArtist;
        final title = artist.isEmpty ? song.album : '${song.album} · $artist';
        child(records, 'a${_key(title)}', title).songs.add(song);
      }
      if (song.artist.isNotEmpty) {
        child(performers, 'p${_key(song.artist)}', song.artist).songs.add(song);
      }
    }
    for (final parent in [records, performers]) {
      parent.children.sort((a, b) => a.title.compareTo(b.title));
    }
    for (final album in records.children) {
      album.songs.sort((a, b) {
        final disc = a.disc.compareTo(b.disc);
        return disc == 0 ? a.number.compareTo(b.number) : disc;
      });
    }
  }

  final resources = <String, DlnaSong>{};
  final _folders = <String, _Folder>{};

  BrowsePage? browse(
    String id,
    String base, {
    required bool metadata,
    required int start,
    required int count,
  }) {
    final folder = _folders[id];
    final data = StringBuffer(
      '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">',
    );
    int total, returned;
    if (metadata) {
      total = returned = 1;
      if (folder != null) {
        data.write(folder.metadata);
      } else {
        final parts = id.split(':');
        if (parts.length != 2) return null;
        final song = _folders[parts[0]]?.songs
            .where((s) => s.id == parts[1])
            .firstOrNull;
        if (song == null) return null;
        data.write(song.item(parts[0], base));
      }
    } else {
      if (folder == null) return null;
      total = folder.count;
      final offset = start.clamp(0, total);
      returned = count == 0 ? total - offset : count.clamp(0, total - offset);
      for (var i = offset; i < offset + returned; i++) {
        data.write(
          i < folder.children.length
              ? folder.children[i].metadata
              : folder.songs[i - folder.children.length].item(id, base),
        );
      }
    }
    data.write('</DIDL-Lite>');
    return (didl: data.toString(), returned: returned, total: total);
  }
}
