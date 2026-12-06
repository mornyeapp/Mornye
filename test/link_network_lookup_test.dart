import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/library_schema.dart';
import 'package:mornye/services/link/features/link_library_lookup.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database database;
  late LibraryDatabase library;
  late bool includeLibrary;

  Future<void> add(String id, String path, {String? isrc}) => database.insert(
    'library',
    LibraryRowMapper.encode(
      LocalLibraryItem(
        id: id,
        sourceId: LibraryDatabase.legacySourceId,
        trackName: 'Shared Song',
        artistName: 'Shared Artist',
        albumName: 'Album',
        isrc: isrc,
        filePath: path,
        scannedAt: DateTime.utc(2026, 12, 1),
      ).toJson(),
    ),
  );

  setUp(() async {
    sqfliteFfiInit();
    database = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: LibraryDatabase.schemaVersion,
        onCreate: (db, version) => LibrarySchema.create(db, version),
      ),
    );
    library = LibraryDatabase.withDatabase(database);
    includeLibrary = true;
  });

  tearDown(() => database.close());

  LinkNetworkLookup lookup() =>
      LinkNetworkLookup(library: library, includeLibrary: () => includeLibrary);

  final key = HistoryDatabase.matchKeyFor('Shared Song', 'Shared Artist');

  test('finds a network source song by its match key', () async {
    await add('n1', 'network://nas/Music/shared.flac');
    final found = await lookup().byMatchKey(key);
    expect(found.single.media.source, 'network://nas/Music/shared.flac');
    expect(found.single.isNetwork, isTrue);
  });

  test('leaves songs on this computer to the catalog', () async {
    await add('l1', '/music/shared.flac');
    expect(await lookup().byMatchKey(key), isEmpty);
  });

  test('keeps only the network rows of a shared title', () async {
    await add('l1', '/music/shared.flac');
    await add('n1', 'network://nas/Music/shared.flac');
    final found = await lookup().byMatchKey(key);
    expect(found.map((track) => track.media.id), ['n1']);
  });

  test('finds a network source song by its ISRC', () async {
    await add('n1', 'network://nas/Music/shared.flac', isrc: 'USRC17607839');
    final found = await lookup().byIsrc('us-rc1-76-07839');
    expect(found.single.media.id, 'n1');
    expect(found.single.isrc, 'USRC17607839');
    expect(await lookup().byIsrc('USRC00000000'), isEmpty);
  });

  test('a song on this computer is not found by ISRC', () async {
    await add('l1', '/music/shared.flac', isrc: 'USRC17607839');
    expect(await lookup().byIsrc('USRC17607839'), isEmpty);
  });

  test('finds nothing while the Library is off', () async {
    await add('n1', 'network://nas/Music/shared.flac', isrc: 'USRC17607839');
    includeLibrary = false;
    expect(await lookup().byMatchKey(key), isEmpty);
    expect(await lookup().byIsrc('USRC17607839'), isEmpty);
  });

  test('has no record of a queue item', () async {
    expect(await lookup().recordFor(id: 'n1', source: 'x'), isNull);
  });
}
