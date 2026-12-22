import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/home_pins_provider.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _album = (album: 'Example album', artist: 'Example artist');
const _playPause = DesktopCommand.playPause;

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

Future<void> _choose(ProviderContainer container) async {
  container.read(homePinsProvider.notifier).add(HomePin.loved);
  container
      .read(albumTrackChoicesProvider.notifier)
      .setSort(_album, AlbumTrackSort.mostPlayed);
  container
      .read(collectionTrackSortsProvider.notifier)
      .setSort('playlist:mix', CollectionTrackSort.artist);
  await desktopBindings.assign(
    _playPause,
    const SingleActivator(LogicalKeyboardKey.f7),
  );
  await pumpEventQueue();
}

void _expectChosen(ProviderContainer container) {
  expect(container.read(homePinsProvider), [HomePin.loved]);
  expect(
    container.read(albumTrackChoicesProvider.notifier).of(_album).sort,
    AlbumTrackSort.mostPlayed,
  );
  expect(container.read(collectionTrackSortsProvider), {
    'playlist:mix': CollectionTrackSort.artist,
  });
  expect(desktopCommandShortcut(_playPause)?.trigger, LogicalKeyboardKey.f7);
}

Future<BackupBundle> _roundTrip(Map<String, dynamic> choices) async {
  final root = await Directory.systemTemp.createTemp('choices-backup-');
  addTearDown(() => root.delete(recursive: true));
  final file = await BackupService.writeBackupArchive(
    settings: const {'theme': 'dark'},
    includeHistory: false,
    loadHistoryPage: (_, _) async => const [],
    collections: const {},
    playlistCoverFiles: const {},
    extensions: const {},
    choices: choices,
    outputDirectory: root,
    temporaryDirectory: root,
  );
  return (await BackupService.parseFile(file.path, temporaryDirectory: root))!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    desktopBindings.restore(await SharedPreferences.getInstance());
  });

  test('pins, shortcuts and song orders return in the running app', () async {
    await _choose(_container());
    final bundle = await _roundTrip(
      await exportChoicesBackup(settings: true, collections: true),
    );

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    desktopBindings.restore(prefs);
    final container = _container();
    container
        .read(collectionTrackSortsProvider.notifier)
        .setSort('playlist:other', CollectionTrackSort.title);
    expect(container.read(homePinsProvider), isEmpty);
    await restoreChoicesBackup(container.read, bundle);
    _expectChosen(container);

    // And after a restart.
    desktopBindings.restore(prefs);
    final restarted = _container();
    restarted
      ..read(homePinsProvider)
      ..read(albumTrackChoicesProvider)
      ..read(collectionTrackSortsProvider);
    await pumpEventQueue();
    _expectChosen(restarted);
  });

  test('a backup without them leaves the device alone', () async {
    final container = _container();
    await _choose(container);
    await restoreChoicesBackup(container.read, await _roundTrip(const {}));
    _expectChosen(container);
  });

  test('damaged choices leave the stored pins and song orders alone', () async {
    final container = _container();
    await _choose(container);
    final before = await exportChoicesBackup(settings: true, collections: true);
    await restoreChoicesBackup(
      container.read,
      await _roundTrip(const {
        HomePinsNotifier.prefsKey: 'not json',
        AlbumTrackChoices.prefsKey: '{"example":{"sort":"custom","custom":42}}',
        CollectionTrackSorts.prefsKey: '[]',
      }),
    );
    expect(
      await exportChoicesBackup(settings: true, collections: true),
      before,
    );
    _expectChosen(container);
  });

  test(
    'valid empty choices can clear the saved pins and song orders',
    () async {
      final container = _container();
      await _choose(container);
      await restoreChoicesBackup(
        container.read,
        await _roundTrip(const {
          HomePinsNotifier.prefsKey: '[]',
          AlbumTrackChoices.prefsKey: '{}',
          CollectionTrackSorts.prefsKey: '{}',
        }),
      );
      expect(container.read(homePinsProvider), isEmpty);
      expect(container.read(albumTrackChoicesProvider), isEmpty);
      expect(container.read(collectionTrackSortsProvider), isEmpty);
    },
  );

  test('shortcuts of another system leave the own ones alone', () async {
    final container = _container();
    await _choose(container);
    await restoreChoicesBackup(
      container.read,
      await _roundTrip(const {
        DesktopBindings.prefsKey: '{"platform":"elsewhere","playPause":[]}',
      }),
    );
    _expectChosen(container);
  });

  test('each category carries only its own choices', () async {
    await _choose(_container());
    Future<Set<String>> keys({
      bool settings = false,
      bool collections = false,
    }) async => (await exportChoicesBackup(
      settings: settings,
      collections: collections,
    )).keys.toSet();
    expect(await keys(), isEmpty);
    expect(await keys(settings: true), {
      HomePinsNotifier.prefsKey,
      DesktopBindings.prefsKey,
    });
    expect(await keys(collections: true), {
      AlbumTrackChoices.prefsKey,
      CollectionTrackSorts.prefsKey,
    });
  });
}
