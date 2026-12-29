import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/sqlite_helpers.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

class _Modules extends Fake implements DatabaseExecutor {
  _Modules(this.names, {this.missingTokenizer = false});

  final List<String> names;
  final bool missingTokenizer;
  final statements = <String>[];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    expect(sql, 'PRAGMA module_list');
    return [
      for (final name in names) {'name': name},
    ];
  }

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    statements.add(sql.trim());
    if (missingTokenizer && sql.contains('CREATE VIRTUAL TABLE')) {
      throw Exception('no such tokenizer: trigram');
    }
  }
}

void main() {
  group('SingleFlightInitializer', () {
    test('coalesces concurrent initialization and caches the result', () async {
      final initializer = SingleFlightInitializer<int>();
      final gate = Completer<void>();
      var calls = 0;

      Future<int> create() async {
        calls++;
        await gate.future;
        return 42;
      }

      final first = initializer.getOrCreate(create);
      final second = initializer.getOrCreate(create);

      expect(identical(first, second), isTrue);
      expect(calls, 1);

      gate.complete();
      expect(await Future.wait([first, second]), [42, 42]);
      expect(await initializer.getOrCreate(create), 42);
      expect(calls, 1);
    });

    test('allows retry after initialization fails', () async {
      final initializer = SingleFlightInitializer<int>();
      var calls = 0;

      Future<int> create() {
        calls++;
        if (calls == 1) throw StateError('first attempt failed');
        return Future<int>.value(7);
      }

      await expectLater(initializer.getOrCreate(create), throwsStateError);
      expect(await initializer.getOrCreate(create), 7);
      expect(calls, 2);
    });

    test('reset permits a fresh initialization', () async {
      final initializer = SingleFlightInitializer<int>();
      var value = 1;

      expect(await initializer.getOrCreate(() async => value), 1);
      value = 2;
      expect(await initializer.getOrCreate(() async => value), 1);

      initializer.reset();
      expect(await initializer.getOrCreate(() async => value), 2);
    });
  });

  group('SQLite startup configuration', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUp(() async {
      final root = await Directory.systemTemp.createTemp('sqlite-config-');
      final previous = databaseFactoryOrNull;
      ensureAppDatabaseFactory();
      messenger.setMockMethodCallHandler(paths, (_) async => root.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(paths, null);
        databaseFactory = previous;
        await root.delete(recursive: true);
      });
    });

    Future<Database> open({bool vacuum = true}) => openAppDatabase(
      'probe.db',
      version: 1,
      foreignKeys: true,
      incrementalAutoVacuum: vacuum,
      onCreate: (db, _) => db.execute('CREATE TABLE rows_test(id INTEGER)'),
      onUpgrade: (_, _, _) async {},
    );

    test(
      'batches startup outside transactions and sets busy timeout first',
      () async {
        const sqlite = MethodChannel('com.tekartik.sqflite');
        final calls = <List<String>>[];
        databaseFactory = databaseFactorySqflitePlugin;
        messenger.setMockMethodCallHandler(sqlite, (call) async {
          if (call.method == 'openDatabase') return {'id': 1};
          if (call.method == 'closeDatabase') return null;
          final args = call.arguments as Map<Object?, Object?>;
          final sql = args['sql'] as String? ?? '';
          if (sql.toLowerCase().contains('pragma user_version')) {
            return {
              'columns': ['user_version'],
              'rows': [
                [1],
              ],
            };
          }
          final operations = args['operations'] as List<Object?>?;
          calls.add(
            operations == null
                ? [sql]
                : [
                    for (final op in operations)
                      (op as Map<Object?, Object?>)['sql']! as String,
                  ],
          );
          return call.method == 'query'
              ? {'columns': <String>[], 'rows': <Object?>[]}
              : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(sqlite, null));
        await (await open()).close();
        expect(calls, hasLength(3));
        expect(calls.first.first, 'PRAGMA busy_timeout = 5000');
        expect(calls[1].single, contains('FROM sqlite_master'));
        expect(calls.last.first, 'PRAGMA auto_vacuum = INCREMENTAL');
        expect(
          calls.expand((c) => c).any((s) => s.startsWith('BEGIN')),
          isFalse,
        );
        calls.clear();
        await (await open(vacuum: false)).close();
        expect(calls, hasLength(1));
      },
    );

    test(
      'new databases use WAL, foreign keys and recursive delete triggers',
      () async {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        final db = await open();
        addTearDown(db.close);
        for (final entry in {
          'busy_timeout': 5000,
          'journal_mode': 'wal',
          'auto_vacuum': 2,
          'foreign_keys': 1,
          'recursive_triggers': 1,
          'synchronous': 1,
          'temp_store': 2,
        }.entries) {
          expect(
            (await db.rawQuery('PRAGMA ${entry.key}')).single.values.single,
            entry.value,
            reason: entry.key,
          );
        }
      },
    );

    test('opening an existing database leaves its vacuum mode alone', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final db = await open(vacuum: false);
      final mode = await db.rawQuery('PRAGMA auto_vacuum');
      await db.execute('INSERT INTO rows_test VALUES (42)');
      await db.close();
      final reopened = await open();
      addTearDown(reopened.close);
      expect(await reopened.rawQuery('PRAGMA auto_vacuum'), mode);
      expect((await reopened.query('rows_test')).single['id'], 42);
    });
  });

  group('FTS5 search query', () {
    test(
      'quotes literal input and leaves unsupported short terms to fallback',
      () {
        expect(ftsPhraseSearchQuery('ab'), isNull);
        expect(ftsPhraseSearchQuery('beat'), '"beat"');
        expect(ftsPhraseSearchQuery('foo"bar'), '"foo""bar"');
        expect(ftsPhraseSearchQuery('a\u0000b'), isNull);
      },
    );

    test('recognizes missing FTS5 and trigram capability errors', () {
      expect(
        isTrigramFts5UnavailableError(
          Exception('DatabaseException(no such module: fts5)'),
        ),
        isTrue,
      );
      expect(
        isTrigramFts5UnavailableError(
          Exception('DatabaseException(no such tokenizer: trigram)'),
        ),
        isTrue,
      );
      expect(
        isTrigramFts5UnavailableError(Exception('database is locked')),
        isFalse,
      );
    });

    test(
      'a known missing module skips both virtual table statements',
      () async {
        final db = _Modules(['fts3', 'fts4']);
        expect(await probeTrigramFts5(db, checkModules: true), isFalse);
        expect(db.statements, isEmpty);
      },
    );

    test(
      'a present or unreported module still needs the trigram probe',
      () async {
        for (final names in [
          <String>[],
          ['fts4', 'fts5'],
        ]) {
          final db = _Modules(names);
          expect(await probeTrigramFts5(db, checkModules: true), isTrue);
          expect(db.statements.first, startsWith('CREATE VIRTUAL TABLE temp.'));
          expect(db.statements.first, contains("tokenize='trigram'"));
          expect(db.statements.last, startsWith('DROP TABLE IF EXISTS temp.'));
        }
      },
    );

    test('history and library share one failed tokenizer probe', () async {
      final db = _Modules(['fts5'], missingTokenizer: true);
      final enabled = await Future.wait([
        for (final table in ['history', 'library'])
          createTrigramFtsIndex(
            db,
            ftsTable: '${table}_search_fts',
            contentTable: table,
            triggerPrefix: table,
          ),
      ]);
      expect(enabled, [false, false]);
      expect(db.statements, hasLength(2));
      expect(db.statements.last, startsWith('DROP TABLE IF EXISTS temp.'));
    });
  });
}
