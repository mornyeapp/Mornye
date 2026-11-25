import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/music_player_service.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(playerMode: 'internal');
}

class _ExternalSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(playerMode: 'external');
}

class _Handler extends Fake implements MusicPlayerHandler {}

class _Player extends MusicPlayerController {
  final calls = <(String, int)>[];

  @override
  Future<MusicPlayerHandler?> ensureInitialized() async => _Handler();

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async => calls.add((items.map((item) => item.id).join(' '), initialIndex));
}

const _paths = {
  'blank': '  ',
  'a': '/music/a.flac',
  'cue': '/music/album.cue#track02',
  'b': '/music/b.flac',
  'c': '/music/c.flac',
};

void main() {
  late _Player player;
  late ProviderContainer container;

  setUp(() {
    player = _Player();
    container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        musicPlayerControllerProvider.overrideWithValue(player),
      ],
    );
  });
  tearDown(() => container.dispose());

  // Blank paths are skipped and the start item keeps its place among the
  // playable rows. The built-in player plays CUE tracks.
  for (final (start, index) in [('b', 2), ('c', 3), ('cue', 1)]) {
    test('local queue starting at $start', () async {
      final items = [
        for (final MapEntry(:key, :value) in _paths.entries)
          LocalLibraryItem(
            id: key,
            trackName: key,
            artistName: 'Artist',
            albumName: 'Album',
            filePath: value,
            scannedAt: DateTime(2026),
          ),
      ];
      await container
          .read(playbackProvider.notifier)
          .playLocalLibraryQueue(
            items,
            startItem: items.firstWhere((item) => item.id == start),
          );
      expect(player.calls, [('a cue b c', index)]);
    });

    test('history queue starting at $start', () async {
      final items = [
        for (final MapEntry(:key, :value) in _paths.entries)
          DownloadHistoryItem(
            id: key,
            trackName: key,
            artistName: 'Artist',
            albumName: 'Album',
            filePath: value,
            service: 'example',
            downloadedAt: DateTime(2026),
          ),
      ];
      await container
          .read(playbackProvider.notifier)
          .playHistoryQueue(
            items,
            startItem: items.firstWhere((item) => item.id == start),
          );
      expect(player.calls, [('a cue b c', index)]);
    });
  }

  LocalLibraryItem cueItem() => LocalLibraryItem(
    id: 'cue',
    trackName: 'cue',
    artistName: 'Artist',
    albumName: 'Album',
    filePath: _paths['cue']!,
    scannedAt: DateTime(2026),
  );

  test('a CUE track plays in the built-in player', () async {
    final item = cueItem();
    await container.read(playbackProvider.notifier).playLocalLibraryQueue([
      item,
    ], startItem: item);
    expect(player.calls, [('cue', 0)]);
  });

  test('another app is never handed a CUE track', () async {
    final opened = <String>[];
    final external = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(_ExternalSettings.new),
        musicPlayerControllerProvider.overrideWithValue(player),
        playbackProvider.overrideWith(
          () => PlaybackController(
            openExternal: (path) async => opened.add(path),
          ),
        ),
      ],
    );
    addTearDown(external.dispose);
    final notifier = external.read(playbackProvider.notifier);
    final item = cueItem();
    await notifier.playLocalLibraryQueue([item], startItem: item);
    await expectLater(
      notifier.playLocalPath(
        path: _paths['cue']!,
        title: 'cue',
        artist: 'Artist',
      ),
      throwsA(isA<Exception>()),
    );
    expect(opened, isEmpty);
    expect(player.calls, isEmpty);
  });
}
