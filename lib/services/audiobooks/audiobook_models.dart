import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// The first 16 hex digits of the SHA-1 of [value], the hash every
/// audiobook id is built from.
String audiobookHash(String value) =>
    sha1.convert(utf8.encode(value)).toString().substring(0, 16);

/// The id of the book whose root source is [rootSource].
String audiobookIdFor(String rootSource) => 'book:${audiobookHash(rootSource)}';

/// The stable key of a book file: 12 hex digits of the SHA-1 of its
/// [source]. Unlike its index, it stays put when files are added around it.
String audiobookPartKey(String source) =>
    sha1.convert(utf8.encode(source)).toString().substring(0, 12);

/// The queue item id of the file with [partKey] in [bookId].
String audiobookPartMediaId(String bookId, String partKey) =>
    '$bookId:$partKey';

final _partKeyPattern = RegExp(r'^[0-9a-f]{12}$');

/// The book id and part key a book queue item id names, or null when
/// [mediaId] is not one.
({String bookId, String partKey})? parseAudiobookPartMediaId(String mediaId) {
  if (!mediaId.startsWith('book:')) return null;
  final split = mediaId.lastIndexOf(':');
  if (split <= 'book:'.length) return null;
  final key = mediaId.substring(split + 1);
  if (!_partKeyPattern.hasMatch(key)) return null;
  return (bookId: mediaId.substring(0, split), partKey: key);
}

/// Where an audiobook folder lives.
enum AudiobookFolderKind {
  /// A plain file system path (desktop, iOS, Android 9 and older).
  localPath,

  /// An Android document tree (`content://` tree uri).
  documentTree,

  /// A `network://` folder of a saved network storage connection.
  network;

  static AudiobookFolderKind parse(Object? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return localPath;
  }
}

/// A folder the listener named as holding audiobooks.
@immutable
class AudiobookFolder {
  const AudiobookFolder({
    required this.id,
    required this.kind,
    required this.location,
    required this.name,
    this.bookmark,
    required this.addedAt,
  });

  /// A folder for [location], with an id that stays the same for it.
  factory AudiobookFolder.create({
    required AudiobookFolderKind kind,
    required String location,
    String? name,
    String? bookmark,
    DateTime? now,
  }) {
    final trimmed = location.trim();
    return AudiobookFolder(
      id: 'bookfolder:${audiobookHash(trimmed)}',
      kind: kind,
      location: trimmed,
      name: name?.trim().isNotEmpty == true
          ? name!.trim()
          : _lastSegment(trimmed),
      bookmark: bookmark?.trim().isNotEmpty == true ? bookmark : null,
      addedAt: now ?? DateTime.now(),
    );
  }

  final String id;
  final AudiobookFolderKind kind;

  /// The path, tree uri or `network://` folder source.
  final String location;
  final String name;

  /// The iOS security-scoped bookmark that reopens an external folder.
  final String? bookmark;
  final DateTime addedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'location': location,
    'name': name,
    if (bookmark != null) 'bookmark': bookmark,
    'addedAt': addedAt.toIso8601String(),
  };

  static AudiobookFolder? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final location = json['location'];
    if (id is! String || id.isEmpty || location is! String) return null;
    if (location.isEmpty) return null;
    return AudiobookFolder(
      id: id,
      kind: AudiobookFolderKind.parse(json['kind']),
      location: location,
      name: json['name'] as String? ?? _lastSegment(location),
      bookmark: json['bookmark'] as String?,
      addedAt: _date(json['addedAt']),
    );
  }

  static String _lastSegment(String location) {
    final decoded = Uri.decodeComponent(
      location.replaceAll(RegExp(r'[/\\]+$'), ''),
    );
    final name = decoded
        .split(RegExp(r'[/\\:]'))
        .lastWhere((part) => part.isNotEmpty, orElse: () => decoded);
    return name;
  }
}

/// One file of an audiobook.
@immutable
class AudiobookPart {
  AudiobookPart({
    required this.index,
    required this.source,
    required this.title,
    String? key,
    this.fileName = '',
    this.duration,
    this.sizeBytes,
    this.modified,
    this.probed = false,
  }) : key = key ?? audiobookPartKey(source);

  /// Its place in the book now; it moves when files are added before it.
  final int index;

  /// The file path, `content://` uri or `network://` source it plays from.
  final String source;

  /// [audiobookPartKey] of the source the file was found at. Kept when the
  /// source is only rebased (iOS moving the app folder), so progress,
  /// queue ids and bookmarks stay on this file.
  final String key;
  final String title;
  final String fileName;

  /// Null until the length pass reads it.
  final Duration? duration;
  final int? sizeBytes;
  final DateTime? modified;

  /// Whether the scan read this file's tags and length for [signature].
  final bool probed;

  /// What tells a changed file from an unchanged one between scans.
  String get signature =>
      '${sizeBytes ?? -1}:${modified?.millisecondsSinceEpoch ?? -1}';

  AudiobookPart copyWith({
    int? index,
    String? source,
    String? title,
    String? fileName,
    Duration? duration,
    int? sizeBytes,
    DateTime? modified,
    bool? probed,
  }) => AudiobookPart(
    index: index ?? this.index,
    source: source ?? this.source,
    key: key,
    title: title ?? this.title,
    fileName: fileName ?? this.fileName,
    duration: duration ?? this.duration,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    modified: modified ?? this.modified,
    probed: probed ?? this.probed,
  );

  Map<String, dynamic> toJson() => {
    'index': index,
    'source': source,
    'key': key,
    'title': title,
    if (fileName.isNotEmpty) 'fileName': fileName,
    if (duration != null) 'durationMs': duration!.inMilliseconds,
    if (sizeBytes != null) 'sizeBytes': sizeBytes,
    if (modified != null) 'modifiedMs': modified!.millisecondsSinceEpoch,
    if (probed) 'probed': true,
  };

  static AudiobookPart? fromJson(Map<String, dynamic> json) {
    final index = (json['index'] as num?)?.toInt();
    final source = json['source'];
    if (index == null || source is! String || source.isEmpty) return null;
    final durationMs = (json['durationMs'] as num?)?.toInt();
    final modifiedMs = (json['modifiedMs'] as num?)?.toInt();
    final key = json['key'];
    return AudiobookPart(
      index: index,
      source: source,
      key: key is String && _partKeyPattern.hasMatch(key) ? key : null,
      title: json['title'] as String? ?? '',
      fileName: json['fileName'] as String? ?? '',
      duration: durationMs == null || durationMs <= 0
          ? null
          : Duration(milliseconds: durationMs),
      sizeBytes: (json['sizeBytes'] as num?)?.toInt(),
      modified: modifiedMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(modifiedMs),
      probed: json['probed'] == true,
    );
  }
}

/// A book found in an audiobook folder: one file, or the files of one
/// folder (with its disc folders) in play order.
@immutable
class Audiobook {
  const Audiobook({
    required this.id,
    required this.folderId,
    required this.rootSource,
    required this.title,
    this.author = '',
    this.narrator,
    this.year,
    this.description,
    this.coverPath,
    required this.parts,
    required this.addedAt,
    this.tagged = false,
  });

  final String id;
  final String folderId;

  /// The folder or file the id is built from; stable across rescans.
  final String rootSource;
  final String title;

  /// Empty when neither the tags nor the folders name one.
  final String author;
  final String? narrator;
  final int? year;
  final String? description;

  /// The cover saved under the app's audiobook covers folder.
  final String? coverPath;
  final List<AudiobookPart> parts;
  final DateTime addedAt;

  /// Whether the first file's tags were read into the fields above.
  final bool tagged;

  /// The sum of the part lengths known so far.
  Duration get duration => parts.fold(
    Duration.zero,
    (sum, part) => sum + (part.duration ?? Duration.zero),
  );

  /// Whether every part has a known length.
  bool get durationComplete => parts.every((part) => part.duration != null);

  /// The 16 hex digits of the id, used for the cover file name.
  String get hash => id.substring('book:'.length);

  /// The queue item id of the part now at [index].
  String partMediaId(int index) => audiobookPartMediaId(id, parts[index].key);

  AudiobookPart? partAt(int index) =>
      index >= 0 && index < parts.length ? parts[index] : null;

  /// The part with the stable [key], wherever it sits now.
  AudiobookPart? partByKey(String key) {
    for (final part in parts) {
      if (part.key == key) return part;
    }
    return null;
  }

  /// The part a book queue item id names, or null when it is not this
  /// book's or its file is gone.
  AudiobookPart? partForMediaId(String mediaId) {
    final ids = parseAudiobookPartMediaId(mediaId);
    return ids == null || ids.bookId != id ? null : partByKey(ids.partKey);
  }

  Audiobook copyWith({
    String? title,
    String? author,
    ValueGetter<String?>? narrator,
    ValueGetter<int?>? year,
    ValueGetter<String?>? description,
    ValueGetter<String?>? coverPath,
    List<AudiobookPart>? parts,
    String? rootSource,
    bool? tagged,
  }) => Audiobook(
    id: id,
    folderId: folderId,
    rootSource: rootSource ?? this.rootSource,
    title: title ?? this.title,
    author: author ?? this.author,
    narrator: narrator == null ? this.narrator : narrator(),
    year: year == null ? this.year : year(),
    description: description == null ? this.description : description(),
    coverPath: coverPath == null ? this.coverPath : coverPath(),
    parts: parts ?? this.parts,
    addedAt: addedAt,
    tagged: tagged ?? this.tagged,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'folderId': folderId,
    'rootSource': rootSource,
    'title': title,
    if (author.isNotEmpty) 'author': author,
    if (narrator != null) 'narrator': narrator,
    if (year != null) 'year': year,
    if (description != null) 'description': description,
    if (coverPath != null) 'coverPath': coverPath,
    'parts': [for (final part in parts) part.toJson()],
    'addedAt': addedAt.toIso8601String(),
    if (tagged) 'tagged': true,
  };

  static Audiobook? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final folderId = json['folderId'];
    if (id is! String || !id.startsWith('book:') || folderId is! String) {
      return null;
    }
    final rawParts = json['parts'];
    final parts = <AudiobookPart>[
      if (rawParts is List)
        for (final raw in rawParts)
          if (raw is Map)
            ?AudiobookPart.fromJson(Map<String, dynamic>.from(raw)),
    ];
    return Audiobook(
      id: id,
      folderId: folderId,
      rootSource: json['rootSource'] as String? ?? '',
      title: json['title'] as String? ?? '',
      author: json['author'] as String? ?? '',
      narrator: json['narrator'] as String?,
      year: (json['year'] as num?)?.toInt(),
      description: json['description'] as String?,
      coverPath: json['coverPath'] as String?,
      parts: List.unmodifiable(parts),
      addedAt: _date(json['addedAt']),
      tagged: json['tagged'] == true,
    );
  }
}

/// A place in a book the listener marked.
@immutable
class AudiobookBookmark {
  const AudiobookBookmark({
    required this.id,
    required this.bookId,
    required this.partIndex,
    this.partKey = '',
    required this.position,
    this.note = '',
    required this.createdAt,
  });

  final String id;
  final String bookId;

  /// The part's place when shown; [resolvedIn] brings it up to date.
  final int partIndex;

  /// The [AudiobookPart.key] of the file the bookmark is in; it decides
  /// which part the bookmark follows. Empty falls back to [partIndex].
  final String partKey;
  final Duration position;
  final String note;
  final DateTime createdAt;

  AudiobookBookmark copyWith({String? note, int? partIndex}) =>
      AudiobookBookmark(
        id: id,
        bookId: bookId,
        partIndex: partIndex ?? this.partIndex,
        partKey: partKey,
        position: position,
        note: note ?? this.note,
        createdAt: createdAt,
      );

  /// This bookmark with the index its file has in [book] now, or null
  /// when that file is no longer part of it.
  AudiobookBookmark? resolvedIn(Audiobook book) {
    if (partKey.isEmpty) {
      return book.partAt(partIndex) == null ? null : this;
    }
    final part = book.partByKey(partKey);
    if (part == null) return null;
    return part.index == partIndex ? this : copyWith(partIndex: part.index);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'partIndex': partIndex,
    if (partKey.isNotEmpty) 'partKey': partKey,
    'positionMs': position.inMilliseconds,
    if (note.isNotEmpty) 'note': note,
    'createdAt': createdAt.toIso8601String(),
  };

  static AudiobookBookmark? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final bookId = json['bookId'];
    if (id is! String || id.isEmpty || bookId is! String) return null;
    return AudiobookBookmark(
      id: id,
      bookId: bookId,
      partIndex: (json['partIndex'] as num?)?.toInt() ?? 0,
      partKey: json['partKey'] as String? ?? '',
      position: Duration(
        milliseconds: (json['positionMs'] as num?)?.toInt() ?? 0,
      ),
      note: json['note'] as String? ?? '',
      createdAt: _date(json['createdAt']),
    );
  }
}

DateTime _date(Object? value) =>
    (value is String ? DateTime.tryParse(value) : null) ??
    DateTime.fromMillisecondsSinceEpoch(0);
