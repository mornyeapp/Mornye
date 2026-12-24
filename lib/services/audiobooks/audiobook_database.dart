import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:sqflite/sqflite.dart';

/// Audiobook folders, the books found in them, the chapters read from
/// their files and the listener's bookmarks, in `audiobooks.db`. Kept
/// apart from the music Library so books never reach Shuffle or mixes.
class AudiobookDatabase {
  AudiobookDatabase._() : _given = null;

  @visibleForTesting
  AudiobookDatabase.withDatabase(Database database) : _given = database;

  static final instance = AudiobookDatabase._();

  static const _version = 1;
  final Database? _given;
  final _database = sqlite.SingleFlightInitializer<Database>();

  Future<Database> _open() async =>
      _given ??
      await _database.getOrCreate(
        () => sqlite.openAppDatabase(
          'audiobooks.db',
          version: _version,
          onCreate: _create,
          onUpgrade: _upgrade,
        ),
      );

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS folders (
        id TEXT PRIMARY KEY,
        folder_json TEXT NOT NULL,
        added_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS books (
        id TEXT PRIMARY KEY,
        folder_id TEXT NOT NULL,
        title TEXT NOT NULL,
        author TEXT NOT NULL DEFAULT '',
        added_at TEXT NOT NULL,
        book_json TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_books_folder ON books(folder_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_books_title ON books(title COLLATE NOCASE)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_books_author '
      'ON books(author COLLATE NOCASE, title COLLATE NOCASE)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_books_added ON books(added_at DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chapters (
        source TEXT NOT NULL,
        signature TEXT NOT NULL,
        chapters_json TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (source, signature)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS bookmarks (
        id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        bookmark_json TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_bookmarks_book '
      'ON bookmarks(book_id, created_at)',
    );
  }

  static Future<void> _upgrade(Database db, int oldVersion, int _) =>
      _create(db, _version);

  /// Opens [path] with this schema through [factory], for host tests.
  @visibleForTesting
  static Future<Database> openWithFactory(
    DatabaseFactory factory,
    String path,
  ) => factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: _version,
      onCreate: _create,
      onUpgrade: _upgrade,
    ),
  );

  static Map<String, dynamic>? _decode(Object? raw) {
    if (raw is! String) return null;
    try {
      final value = jsonDecode(raw);
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } on FormatException {
      return null;
    }
  }

  Future<List<AudiobookFolder>> folders() async {
    final db = await _open();
    final rows = await db.query('folders', orderBy: 'added_at');
    return [
      for (final row in rows)
        ?AudiobookFolder.fromJson(_decode(row['folder_json']) ?? const {}),
    ];
  }

  Future<void> upsertFolder(AudiobookFolder folder) async {
    final db = await _open();
    await db.insert(
      'folders',
      _folderRow(folder),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Map<String, Object?> _folderRow(AudiobookFolder folder) => {
    'id': folder.id,
    'folder_json': jsonEncode(folder.toJson()),
    'added_at': folder.addedAt.toIso8601String(),
  };

  /// Removes folder [id] with its books and their bookmarks; returns the
  /// books it held.
  Future<List<Audiobook>> removeFolder(String id) async {
    final db = await _open();
    return db.transaction((txn) async {
      final removed = await _booksWhere(txn, 'folder_id = ?', [id]);
      await txn.delete('folders', where: 'id = ?', whereArgs: [id]);
      await txn.delete('books', where: 'folder_id = ?', whereArgs: [id]);
      await _deleteBookmarksOf(txn, [for (final book in removed) book.id]);
      return removed;
    });
  }

  /// Puts [folders] in place of every folder; returns the books of the
  /// folders that are gone, which are removed with their bookmarks.
  Future<List<Audiobook>> replaceFolders(List<AudiobookFolder> folders) async {
    final db = await _open();
    return db.transaction((txn) async {
      final keep = {for (final folder in folders) folder.id};
      final rows = await txn.query('folders', columns: ['id']);
      final goneFolderIds = <String>[
        for (final row in rows)
          if (!keep.contains(row['id']! as String)) row['id']! as String,
      ];
      final removed = <Audiobook>[];
      if (goneFolderIds.isNotEmpty) {
        for (final id in goneFolderIds) {
          removed.addAll(await _booksWhere(txn, 'folder_id = ?', [id]));
        }
        final batch = txn.batch();
        for (final id in goneFolderIds) {
          batch.delete('folders', where: 'id = ?', whereArgs: [id]);
          batch.delete('books', where: 'folder_id = ?', whereArgs: [id]);
        }
        await batch.commit(noResult: true);
      }
      await _deleteBookmarksOf(txn, [for (final book in removed) book.id]);
      if (folders.isNotEmpty) {
        final batch = txn.batch();
        for (final folder in folders) {
          batch.insert(
            'folders',
            _folderRow(folder),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      }
      return removed;
    });
  }

  Future<List<Audiobook>> books({String? folderId}) async {
    final db = await _open();
    return folderId == null
        ? _booksWhere(db, null, null)
        : _booksWhere(db, 'folder_id = ?', [folderId]);
  }

  Future<Audiobook?> book(String id) async {
    final db = await _open();
    final found = await _booksWhere(db, 'id = ?', [id]);
    return found.firstOrNull;
  }

  static Future<List<Audiobook>> _booksWhere(
    DatabaseExecutor db,
    String? where,
    List<Object?>? args,
  ) async {
    final rows = await db.query(
      'books',
      columns: ['book_json'],
      where: where,
      whereArgs: args,
      orderBy: 'title COLLATE NOCASE',
    );
    return [
      for (final row in rows)
        ?Audiobook.fromJson(_decode(row['book_json']) ?? const {}),
    ];
  }

  static Map<String, Object?> _bookRow(Audiobook book) => {
    'id': book.id,
    'folder_id': book.folderId,
    'title': book.title,
    'author': book.author,
    'added_at': book.addedAt.toIso8601String(),
    'book_json': jsonEncode(book.toJson()),
  };

  Future<void> upsertBooks(List<Audiobook> books) async {
    if (books.isEmpty) return;
    final db = await _open();
    final batch = db.batch();
    for (final book in books) {
      batch.insert(
        'books',
        _bookRow(book),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Makes [books] the books of [folderId]; returns the ones that went,
  /// whose bookmarks go with them.
  Future<List<Audiobook>> replaceBooks(
    String folderId,
    List<Audiobook> books,
  ) async {
    final db = await _open();
    return db.transaction((txn) async {
      final keep = {for (final book in books) book.id};
      final before = await _booksWhere(txn, 'folder_id = ?', [folderId]);
      final removed = [
        for (final book in before)
          if (!keep.contains(book.id)) book,
      ];
      if (removed.isNotEmpty) {
        final batch = txn.batch();
        for (final book in removed) {
          batch.delete('books', where: 'id = ?', whereArgs: [book.id]);
        }
        await batch.commit(noResult: true);
      }
      await _deleteBookmarksOf(txn, [for (final book in removed) book.id]);
      if (books.isNotEmpty) {
        final batch = txn.batch();
        for (final book in books) {
          batch.insert(
            'books',
            _bookRow(book),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      }
      return removed;
    });
  }

  /// The chapters cached for the file [source] as it was at [signature];
  /// null when it was not read yet. An empty list is a file without any.
  Future<List<MediaChapter>?> chapters(String source, String signature) async {
    final db = await _open();
    final rows = await db.query(
      'chapters',
      columns: ['chapters_json'],
      where: 'source = ? AND signature = ?',
      whereArgs: [source, signature],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['chapters_json'];
    try {
      final list = jsonDecode(raw! as String);
      if (list is! List) return null;
      return [
        for (final entry in list.whereType<Map<dynamic, dynamic>>())
          MediaChapter(
            title: entry['title'] as String? ?? '',
            start: Duration(
              milliseconds: (entry['startMs'] as num?)?.toInt() ?? 0,
            ),
            end: switch (entry['endMs']) {
              final num end => Duration(milliseconds: end.toInt()),
              _ => null,
            },
          ),
      ];
    } on FormatException {
      return null;
    }
  }

  /// Caches [chapters] for [source] at [signature], replacing what was
  /// cached for an older version of the file.
  Future<void> saveChapters(
    String source,
    String signature,
    List<MediaChapter> chapters, {
    DateTime? now,
  }) async {
    final db = await _open();
    final encoded = jsonEncode([
      for (final chapter in chapters)
        {
          'title': chapter.title,
          'startMs': chapter.start.inMilliseconds,
          if (chapter.end != null) 'endMs': chapter.end!.inMilliseconds,
        },
    ]);
    await db.transaction((txn) async {
      await txn.delete('chapters', where: 'source = ?', whereArgs: [source]);
      await txn.insert('chapters', {
        'source': source,
        'signature': signature,
        'chapters_json': encoded,
        'updated_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
      });
    });
  }

  /// Forgets the chapters cached for [sources].
  Future<void> removeChapters(Iterable<String> sources) async {
    final list = sources.toList();
    if (list.isEmpty) return;
    final db = await _open();
    final batch = db.batch();
    for (final source in list) {
      batch.delete('chapters', where: 'source = ?', whereArgs: [source]);
    }
    await batch.commit(noResult: true);
  }

  Future<List<AudiobookBookmark>> bookmarks(String bookId) async {
    final db = await _open();
    final rows = await db.query(
      'bookmarks',
      columns: ['bookmark_json'],
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'created_at',
    );
    final found = [
      for (final row in rows)
        ?AudiobookBookmark.fromJson(_decode(row['bookmark_json']) ?? const {}),
    ];
    // Listening order: by part, then by place in it.
    found.sort((a, b) {
      final byPart = a.partIndex.compareTo(b.partIndex);
      return byPart != 0 ? byPart : a.position.compareTo(b.position);
    });
    return found;
  }

  Future<AudiobookBookmark?> bookmark(String id) async {
    final db = await _open();
    final rows = await db.query(
      'bookmarks',
      columns: ['bookmark_json'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AudiobookBookmark.fromJson(
      _decode(rows.first['bookmark_json']) ?? const {},
    );
  }

  static Map<String, Object?> _bookmarkRow(AudiobookBookmark bookmark) => {
    'id': bookmark.id,
    'book_id': bookmark.bookId,
    'created_at': bookmark.createdAt.toIso8601String(),
    'bookmark_json': jsonEncode(bookmark.toJson()),
  };

  Future<void> upsertBookmark(AudiobookBookmark bookmark) async {
    final db = await _open();
    await db.insert(
      'bookmarks',
      _bookmarkRow(bookmark),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// The bookmarks of every book, for the app's backup.
  Future<List<AudiobookBookmark>> allBookmarks() async {
    final db = await _open();
    final rows = await db.query(
      'bookmarks',
      columns: ['bookmark_json'],
      orderBy: 'created_at',
    );
    return [
      for (final row in rows)
        ?AudiobookBookmark.fromJson(_decode(row['bookmark_json']) ?? const {}),
    ];
  }

  /// Adds [bookmarks] of a backup; one that is still here stays as it is.
  Future<void> addMissingBookmarks(List<AudiobookBookmark> bookmarks) async {
    if (bookmarks.isEmpty) return;
    final db = await _open();
    final batch = db.batch();
    for (final bookmark in bookmarks) {
      batch.insert(
        'bookmarks',
        _bookmarkRow(bookmark),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> removeBookmark(String id) async {
    final db = await _open();
    await db.delete('bookmarks', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> _deleteBookmarksOf(
    DatabaseExecutor db,
    List<String> bookIds,
  ) async {
    const chunkSize = 400;
    for (var start = 0; start < bookIds.length; start += chunkSize) {
      final end = start + chunkSize > bookIds.length
          ? bookIds.length
          : start + chunkSize;
      final chunk = bookIds.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(',');
      await db.delete(
        'bookmarks',
        where: 'book_id IN ($placeholders)',
        whereArgs: chunk,
      );
    }
  }
}
