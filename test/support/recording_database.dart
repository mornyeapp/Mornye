import 'package:sqflite/sqflite.dart';

/// Record SQL and its bindings without executing queries. The write stamp
/// probe uses a separate batch and gets the same empty result as a query.
class RecordingDatabase<T> implements Database {
  RecordingDatabase(this._describe);

  final T Function(String sql, List<Object?>? arguments) _describe;
  final queries = <T>[];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    queries.add(_describe(sql, arguments));
    return const [];
  }

  @override
  Batch batch() => EmptyQueryBatch();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmptyQueryBatch implements Batch {
  @override
  void rawQuery(String sql, [List<Object?>? arguments]) {}

  @override
  Future<List<Object?>> apply({bool? noResult, bool? continueOnError}) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
