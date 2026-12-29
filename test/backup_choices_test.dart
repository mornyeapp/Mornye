import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/home_pins_provider.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/playlist_order_provider.dart';
import 'package:mornye/providers/podcast_episode_sort_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/song_tempo_store.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _album = (album: 'Example album', artist: 'Example artist');
const _playPause = DesktopCommand.playPause;
const _podcast = PodcastShow(
  id: 'podcast:example',
  feedUrl: 'https://example.com/feed.xml',
  title: 'Example show',
);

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
  container
      .read(podcastEpisodeSortsProvider.notifier)
      .setSort(_podcast, PodcastEpisodeSort.oldest);
  await container
      .read(playlistOrderProvider.notifier)
      .setSort(PlaylistSort.custom, shown: ['mix', 'other']);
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
  expect(container.read(podcastEpisodeSortsProvider), {
    _podcast.id: PodcastEpisodeSort.oldest,
  });
  expect(container.read(playlistOrderProvider).sort, PlaylistSort.custom);
  expect(container.read(playlistOrderProvider).ids, ['mix', 'other']);
  expect(desktopCommandShortcut(_playPause)?.trigger, LogicalKeyboardKey.f7);
}

Future<Map<String, dynamic>> _exportAll() =>
    exportChoicesBackup(settings: true, collections: true, listening: true);

Future<BackupBundle> _roundTrip(
  Map<String, dynamic> choices, {
  Map<String, String> playerPictures = const {},
}) async {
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
    playerPictures: playerPictures,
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
    final bundle = await _roundTrip(await _exportAll());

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
      ..read(collectionTrackSortsProvider)
      ..read(podcastEpisodeSortsProvider)
      ..read(playlistOrderProvider);
    await pumpEventQueue();
    _expectChosen(restarted);
  });

  test('a player people made returns with its own pictures', () async {
    final before = LookPictures.instance;
    addTearDown(() => LookPictures.instance = before);
    Future<LookPictures> pictures() async {
      final root = await Directory.systemTemp.createTemp('player-pictures-');
      addTearDown(() => root.delete(recursive: true));
      return LookPictures.instance = LookPictures(
        directory: () async => Directory('${root.path}/pictures'),
      );
    }

    final asset = await rootBundle.load('assets/player/rain.webp');
    final bytes = asset.buffer.asUint8List(
      asset.offsetInBytes,
      asset.lengthInBytes,
    );
    final first = await pictures();
    final shown = await first.add(bytes);
    final spare = await first.add(bytes);
    final container = _container();
    final looks = container.read(playerLooksProvider.notifier);
    await pumpEventQueue();
    final own = looks
        .copyOf(container.read(playerLooksProvider).all[1])
        .copyWith(background: () => LookBackground(picture: shown));
    looks
      ..keep(own)
      ..choose(own.id);
    await pumpEventQueue();

    final files = await exportPlayerPictures(container.read);
    expect(files.keys, [shown, spare]);
    final bundle = await _roundTrip(await _exportAll(), playerPictures: files);

    SharedPreferences.setMockInitialValues({});
    final second = await pictures();
    final restored = _container();
    expect(restored.read(playerLooksProvider).look.isClassic, isTrue);
    await restoreChoicesBackup(restored.read, bundle);
    expect(restored.read(playerLooksProvider).look, own);
    expect(await second.added(), [spare, shown]);
    expect((await second.load(shown))!.image.width, greaterThan(0));

    // A picture that is here already is not written again.
    final kept = (await second.files())[shown]!;
    final stamp = DateTime(2020);
    await File(kept).setLastModified(stamp);
    await restoreChoicesBackup(restored.read, bundle);
    expect(await File(kept).lastModified(), stamp);
    await bundle.cleanup();
  });

  test('the look, equalizer and lyrics timing return', () async {
    const output = LyricsOutput('a2dp', 'Car');
    const songKey = 'example song|example artist';
    const curve = EqualizerSettings(enabled: true, bass: 4);
    final first = _container();
    final theme = first.read(themeProvider.notifier);
    await theme.setStyle(AppThemeStyle.mornye);
    await theme.setMornyeAccent(MornyeAccent.pink);
    await theme.setLyricsOffsetMs(150);
    await theme.setCustomFont('font-a', 'Example font');
    first.read(equalizerProvider.notifier)
      ..update(curve)
      ..savePreset('Evening');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await first
        .read(songLyricsOffsetsProvider.notifier)
        .setOffsetMs(songKey, 300);
    await first
        .read(lyricsOutputOffsetsProvider.notifier)
        .setOffsetMs(output, 500);
    final saved = await _exportAll();
    expect(saved[themeBackupKey], isNot(contains('font')));
    final bundle = await _roundTrip(saved);

    SharedPreferences.setMockInitialValues({kUseAmoledKey: true});
    final container = _container();
    await container
        .read(themeProvider.notifier)
        .setCustomFont('font-b', 'Own font');
    container.read(equalizerProvider.notifier).savePreset('Morning');
    await restoreChoicesBackup(container.read, bundle);

    final restored = container.read(themeProvider);
    expect(restored.style, AppThemeStyle.mornye);
    expect(restored.mornyeAccent, MornyeAccent.pink);
    expect(restored.lyricsOffsetMs, 150);
    // What the backup does not hold stays this device's own.
    expect(restored.useAmoled, isTrue);
    expect(restored.customFontName, 'Own font');
    final equalizer = container.read(equalizerProvider);
    expect(equalizer.settings.enabled, isTrue);
    expect(equalizer.settings.bass, 4);
    expect(equalizer.presets.map((preset) => preset.name), [
      'Evening',
      'Morning',
    ]);
    expect(container.read(songLyricsOffsetsProvider)[songKey]?.offsetMs, 300);
    expect(
      container.read(lyricsOutputOffsetsProvider)[output.key]?.offsetMs,
      500,
    );
  });

  test('a damaged look, equalizer or timing changes nothing', () async {
    final container = _container();
    await container
        .read(themeProvider.notifier)
        .setMornyeAccent(MornyeAccent.pink);
    container
        .read(equalizerProvider.notifier)
        .update(const EqualizerSettings(bass: 4));
    await restoreChoicesBackup(
      container.read,
      await _roundTrip(const {
        themeBackupKey: '{"mornye_accent":7,"use_amoled":"yes"}',
        EqualizerController.storageKey: '{"settings":{"gains":[1]}}',
        EqualizerController.outputsStorageKey: '{"speaker":7}',
        kSongLyricsOffsetsKey: 'not json',
        kLyricsOutputOffsetsKey: '[]',
        SongTempoStore.backupKey: '[]',
      }),
    );
    expect(container.read(themeProvider).mornyeAccent, MornyeAccent.pink);
    expect(container.read(themeProvider).useAmoled, isFalse);
    expect(container.read(equalizerProvider).settings.bass, 4);
    expect(container.read(equalizerProvider).outputs, isEmpty);
    expect(container.read(songLyricsOffsetsProvider), isEmpty);
    expect(container.read(lyricsOutputOffsetsProvider), isEmpty);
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
    final before = await _exportAll();
    await restoreChoicesBackup(
      container.read,
      await _roundTrip(const {
        HomePinsNotifier.prefsKey: 'not json',
        AlbumTrackChoices.prefsKey: '{"example":{"sort":"custom","custom":42}}',
        CollectionTrackSorts.prefsKey: '[]',
        PlaylistOrderNotifier.prefsKey: '{"sort":"elsewhere","ids":[]}',
      }),
    );
    expect(await _exportAll(), before);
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
          PlaylistOrderNotifier.prefsKey: '{"ids":[]}',
        }),
      );
      expect(container.read(homePinsProvider), isEmpty);
      expect(container.read(albumTrackChoicesProvider), isEmpty);
      expect(container.read(collectionTrackSortsProvider), isEmpty);
      expect(container.read(playlistOrderProvider).sort, isNull);
      expect(container.read(playlistOrderProvider).ids, isEmpty);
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
      bool listening = false,
    }) async => (await exportChoicesBackup(
      settings: settings,
      collections: collections,
      listening: listening,
    )).keys.toSet();
    expect(await keys(), isEmpty);
    expect(await keys(listening: true), {PodcastEpisodeSorts.prefsKey});
    expect(await keys(settings: true), {
      HomePinsNotifier.prefsKey,
      DesktopBindings.prefsKey,
    });
    expect(await keys(collections: true), {
      AlbumTrackChoices.prefsKey,
      CollectionTrackSorts.prefsKey,
      PlaylistOrderNotifier.prefsKey,
    });
  });
}
