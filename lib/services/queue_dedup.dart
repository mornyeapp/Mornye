import 'package:mornye/services/playable_media.dart';

// A song's source is immutable. Keep expensive URI conversions only while
// its queue entry lives, without retaining old queues or stream addresses.
final _uriKeys = Expando<Object>();
typedef _Document = ({String authority, String id});

/// The key that makes two queue entries the same song: where it plays from,
/// not its id or tags. Ids differ for one file between the Library, the
/// download history and a plain path, while a FLAC and an MP3 copy of a
/// song share their tags and are both meant to be queued.
///
/// - A local path is compared as is; a `file://` URI counts as its path.
/// - A SAF `content://` URI is reduced to its provider and document id, so
///   the same document reached through a folder tree matches.
/// - `network://` sources (NAS, Subsonic, a paired device) and CUE tracks
///   already name one song each and are compared as is.
/// - Stream URLs are compared as is; a URL carrying a fresh token never
///   matches, which keeps a copy rather than merging two different songs.
String queueIdentityKey(PlayableMedia media) {
  final key = _key(media, null);
  if (key is _Document) {
    return 'content://${key.authority}/document/${Uri.encodeComponent(key.id)}';
  }
  return key as String;
}

Object _key(PlayableMedia media, _Folder? folder) {
  final source = media.source.trim();
  if (!source.startsWith('file://') && !source.startsWith('content://')) {
    return source;
  }
  return _uriKeys[media] ??= _uriKey(source, folder);
}

// Consecutive songs often share a folder or a document provider's tree.
// Reuse only a prefix already resolved by Uri in this batch, and decode a
// new leaf exactly once. More complex paths still go through the full parser.
class _Folder {
  String? source;
  late String parent;
  bool file = false;

  static final _reserved = RegExp(r'[/\\:*?"<>|]');

  Object? key(String path) {
    final prefix = source;
    if (prefix == null || !path.startsWith(prefix)) return null;
    final tail = path.substring(prefix.length);
    if (tail.isEmpty ||
        tail.contains('/') ||
        tail.contains('?') ||
        tail.contains('#') ||
        tail.contains(r'\')) {
      return null;
    }
    final String id;
    try {
      id = Uri.decodeComponent(tail);
    } on ArgumentError {
      // Let Uri normalize a literal percent sign or unescaped Unicode.
      return null;
    }
    if (id == '.' || id == '..') return null;
    if (file) return _reserved.hasMatch(id) ? null : '$parent$id';
    if (id == 'document') return null;
    return (authority: parent, id: id);
  }
}

Object _uriKey(String source, _Folder? folder) {
  try {
    final cached = folder?.key(source);
    if (cached != null) return cached;
    final uri = Uri.tryParse(source);
    if (uri == null) return source;
    if (uri.scheme == 'file') {
      final path = uri.toFilePath();
      final leaf = uri.pathSegments.lastOrNull;
      if (folder != null &&
          leaf != null &&
          leaf.isNotEmpty &&
          source.endsWith('/$leaf') &&
          path.endsWith(leaf)) {
        folder.source = source.substring(0, source.length - leaf.length);
        folder.parent = path.substring(0, path.length - leaf.length);
        folder.file = true;
      }
      return path;
    }
    final parts = uri.pathSegments;
    final document = parts.lastIndexOf('document');
    if (document >= 0 && document + 1 < parts.length) {
      final authority = uri.authority;
      if (folder != null &&
          !uri.hasQuery &&
          !uri.hasFragment &&
          document + 2 == parts.length) {
        const marker = '/document/';
        final start = source.lastIndexOf(marker);
        if (start > 'content://'.length) {
          folder.source = source.substring(0, start + marker.length);
          folder.parent = authority;
          folder.file = false;
        }
      }
      return (authority: authority, id: parts[document + 1]);
    }
  } on UnsupportedError {
    return source;
  } on FormatException {
    // A stored URI can parse but carry invalid UTF-8 in a path component.
    return source;
  }
  return source;
}

/// What adding [incoming] to a queue without duplicates changes: the songs
/// to insert, each once and in their order, and the indexes of upcoming
/// entries (after [current]) they replace, highest first. The song at
/// [current] and the ones before it are never touched, so a song playing
/// or already played is queued again.
({List<PlayableMedia> insert, List<int> remove}) planQueueWithoutDuplicates({
  required List<PlayableMedia> queue,
  required int current,
  required List<PlayableMedia> incoming,
}) {
  final keys = <Object>{};
  final folder = _Folder();
  final insert = [
    for (final media in incoming)
      if (keys.add(_key(media, folder))) media,
  ];
  final remove = <int>[];
  if (insert.isNotEmpty && queue.isNotEmpty) {
    // An entry from a document provider can only match another content URI.
    final documents = insert.any(
      (item) => item.source.trimLeft().startsWith('content://'),
    );
    for (var i = queue.length - 1; i > current && i >= 0; i--) {
      final item = queue[i];
      if (!documents && item.isContentUri) continue;
      if (keys.contains(_key(item, folder))) remove.add(i);
    }
  }
  return (insert: insert, remove: remove);
}
