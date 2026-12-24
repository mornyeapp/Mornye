import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/remote_playback.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(playerMode: 'internal');
}

class _ExternalSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(playerMode: 'external');
}

class _Handler extends Fake implements MusicPlayerHandler {}

class _Remote extends Fake implements RemotePlayback {
  final calls = <(String, int)>[];

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
  }) async {
    calls.add((items.map((item) => item.id).join(' '), initialIndex));
  }
}

class _Player extends MusicPlayerController {
  final calls = <(String, int)>[];

  /// A chosen device takes the songs before it plays in this one's place,
  /// so [remote] stays null.
  @override
  RemotePlayback? pickTarget;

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

  const LibrarySongListRequest list = (
    filterMode: 'all',
    sortMode: 'latest',
    source: null,
    quality: null,
    format: null,
    metadata: null,
    includeLocal: true,
  );

  UnifiedLibraryItem song(String id, {String? path}) =>
      UnifiedLibraryItem.fromLocalLibrary(
        LocalLibraryItem(
          id: id,
          trackName: id,
          artistName: 'Artist',
          albumName: 'Album',
          filePath: path ?? _paths[id]!,
          scannedAt: DateTime(2026),
        ),
      );

  test(
    'concurrent search reads release the list only after the last cancellation',
    () async {
      final ready = Completer<List<LibraryPlaybackSong>>();
      var reads = 0;
      var disposed = 0;
      final session = ProviderContainer(
        overrides: [
          librarySongListProvider.overrideWith((ref, request) {
            reads++;
            ref.onDispose(() => disposed++);
            return ready.future;
          }),
        ],
      );
      addTearDown(session.dispose);
      final cancelA = Completer<void>();
      final cancelB = Completer<void>();
      final first = readLibrarySongList(
        session,
        list,
        cancelled: cancelA.future,
      );
      final second = readLibrarySongList(
        session,
        list,
        cancelled: cancelB.future,
      );
      expect(reads, 1);
      cancelA.complete();
      expect(await first, isNull);
      await session.pump();
      expect(disposed, 0);
      cancelB.complete();
      expect(await second, isNull);
      await session.pump();
      expect(disposed, 1);
      ready.complete([libraryPlaybackSong(song('a'))]);
    },
  );

  test(
    'a remote search sends one complete queue and matches by file',
    () async {
      final remote = _Remote();
      player.pickTarget = remote;
      final ready = Completer<List<LibraryPlaybackSong>>();
      final session = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          musicPlayerControllerProvider.overrideWithValue(player),
          librarySongListProvider.overrideWith((ref, request) => ready.future),
        ],
      );
      addTearDown(session.dispose);
      final controller = session.read(playbackProvider.notifier);
      final first = controller.playLibrarySong(song('a'), list: list);
      await pumpEventQueue();
      final last = controller.playLibrarySong(song('b'), list: list);
      await first;
      expect(remote.calls, isEmpty);
      ready.complete([
        libraryPlaybackSong(song('blank')),
        libraryPlaybackSong(song('a')),
        libraryPlaybackSong(song('other', path: _paths['b'])),
        libraryPlaybackSong(song('c')),
      ]);
      await last;
      expect(remote.calls, [('a b c', 1)]);
      expect(player.calls, isEmpty);
    },
  );

  test(
    'a failed list lookup keeps the visible matches around the song',
    () async {
      final remote = _Remote();
      player.pickTarget = remote;
      final session = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          musicPlayerControllerProvider.overrideWithValue(player),
          librarySongListProvider.overrideWith(
            (ref, request) async => throw StateError('unavailable'),
          ),
        ],
        retry: (_, _) => null,
      );
      addTearDown(session.dispose);
      await session
          .read(playbackProvider.notifier)
          .playLibrarySong(
            song('b'),
            list: list,
            fallback: [song('a'), song('blank'), song('b')],
          );
      expect(remote.calls, [('a b', 1)]);
    },
  );

  test(
    'an external search opens only the selected file without a list read',
    () async {
      final opened = <String>[];
      var reads = 0;
      final session = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(_ExternalSettings.new),
          playbackProvider.overrideWith(
            () => PlaybackController(
              openExternal: (path) async => opened.add(path),
            ),
          ),
          librarySongListProvider.overrideWith((ref, request) async {
            reads++;
            return [];
          }),
        ],
      );
      addTearDown(session.dispose);
      final controller = session.read(playbackProvider.notifier);
      await controller.playLibrarySong(song('c'), list: list);
      await expectLater(
        controller.playLibrarySong(song('cue'), list: list),
        throwsException,
      );
      expect(opened, [_paths['c']]);
      expect(reads, 0);
    },
  );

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
