import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/outside/notice.dart';
import 'package:mornye/services/outside/notice_pictures.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_tray.dart';
import 'package:mornye/widgets/desktop/desktop_tray_card.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => const DownloadQueueState();

  void update({bool processing = true, bool paused = false}) {
    state = state.copyWith(isProcessing: processing, isPaused: paused);
  }
}

class _Player implements MusicPlayerController {
  final calls = <String>[];

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> stopForResume() async => calls.add('stop');

  @override
  Future<void> setShuffle(bool enabled) async => calls.add('shuffle $enabled');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Playing extends Notifier<bool?> {
  @override
  bool? build() => null;

  void set(bool? playing) => state = playing;
}

DesktopTrayState _state({
  DesktopCloseBehavior behavior = DesktopCloseBehavior.whileActive,
  bool playing = false,
  bool downloading = false,
  bool remote = false,
  String title = '',
}) => (
  behavior: behavior,
  playing: playing,
  downloading: downloading,
  remote: remote,
  title: title,
  artist: 'Artist',
);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  test('the default tray and Dock do not start the queue or player', () {
    final container = ProviderContainer.test(
      overrides: [settingsProvider.overrideWith(() => FixedSettingsNotifier())],
    );
    final menu = desktopTrayMenu(container.read(desktopTrayProvider), l10n);
    expect(menu['show'], l10n.desktopShowMornye);
    expect(menu['downloads'], l10n.libraryDownloads);
    expect(menu['quit'], l10n.updateQuitApp);
    expect(menu['hide'], isFalse);
    expect(menu.containsKey('playPause'), isFalse);
    expect(container.read(desktopDockPlayingProvider), isNull);
    expect(container.read(downloadQueueProvider.exists), isFalse);
    expect(container.read(currentMediaItemProvider.exists), isFalse);
    expect(container.read(playbackPlayingProvider.exists), isFalse);
  });

  test(
    'the tray follows a later song without changing Quit on close',
    () async {
      final container = ProviderContainer.test(
        overrides: [
          settingsProvider.overrideWith(() => FixedSettingsNotifier()),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) =>
                Stream.value(const MediaItem(id: '1', title: 'Song')),
          ),
          playbackPlayingProvider.overrideWithValue(true),
        ],
      );
      final tray = container.listen(desktopTrayProvider, (_, _) {});
      final dock = container.listen(desktopDockPlayingProvider, (_, _) {});
      expect(tray.read()?.title, isEmpty);
      expect(dock.read(), isNull);
      await container.read(currentMediaItemProvider.future);
      await container.pump();
      final menu = desktopTrayMenu(tray.read(), l10n);
      expect(menu['title'], 'Song');
      expect(menu['playPause'], l10n.actionPause);
      expect(menu['hide'], isFalse);
      expect(dock.read(), isTrue);
      expect(container.read(downloadQueueProvider.exists), isFalse);
    },
  );

  test(
    'the close policy follows active and paused downloads without a song',
    () async {
      final queue = _Queue();
      final container = ProviderContainer.test(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              const AppSettings(
                desktopCloseBehavior: DesktopCloseBehavior.whileActive,
              ),
            ),
          ),
          downloadQueueProvider.overrideWith(() => queue),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(null),
          ),
          playbackPlayingProvider.overrideWithValue(false),
        ],
      );
      final hidden = <bool>[];
      container.listen(desktopTrayProvider, (_, state) {
        hidden.add(desktopTrayMenu(state, l10n)['hide'] as bool);
      }, fireImmediately: true);
      queue.update();
      await container.pump();
      queue.update(paused: true);
      await container.pump();
      queue.update();
      await container.pump();
      queue.update(processing: false);
      await container.pump();
      expect(hidden, [false, true, false, true, false]);
    },
  );

  test('close only hides when allowed and leaves a way back when idle', () {
    Map<String, Object> menu(DesktopTrayState state) =>
        desktopTrayMenu(state, l10n);
    expect(desktopTrayMenu(null, l10n), isEmpty);
    final quit = menu(
      _state(behavior: DesktopCloseBehavior.quit, playing: true),
    );
    expect(quit['hide'], isFalse);
    expect(quit['show'], l10n.desktopShowMornye);
    expect(menu(_state(behavior: DesktopCloseBehavior.always))['hide'], isTrue);
    expect(menu(_state(playing: true))['hide'], isTrue);
    expect(menu(_state(downloading: true))['hide'], isTrue);
    final idle = menu(_state());
    expect(idle['hide'], isFalse);
    expect(
      idle.keys,
      unorderedEquals(['show', 'hide', 'downloads', 'recognize', 'quit']),
    );
  });

  test('the card tells of the song and has a place for each command', () {
    const item = MediaItem(
      id: '1',
      title: 'Song',
      artist: 'Artist',
      duration: Duration(minutes: 4),
    );
    final state = PlaybackState(
      playing: false,
      updatePosition: const Duration(minutes: 1),
      shuffleMode: AudioServiceShuffleMode.all,
    );
    expect(desktopTraySong(null, state), isNull);
    final song = desktopTraySong(item, state, loved: true)!;
    expect((song.title, song.artist), ('Song', 'Artist'));
    expect((song.playing, song.shuffled, song.loved), (false, true, true));
    expect(song.part, .25);
    // A station has no order to shuffle and no end to come nearer to.
    final station = desktopTraySong(
      const MediaItem(id: '2', title: 'Station', extras: {'kind': 'radio'}),
      state,
    )!;
    expect((station.shuffled, station.loved, station.part), (null, null, null));

    Iterable<String> commands(TraySong? song, TargetPlatform platform) {
      final card = TrayCard(song: song, run: _run(), platform: platform);
      final areas = card.areas;
      for (final (index, area) in areas.values.indexed) {
        expect((Offset.zero & card.size).contains(area.topLeft), isTrue);
        expect(area.right <= card.size.width, isTrue);
        expect(area.bottom <= card.size.height, isTrue);
        for (final other in areas.values.skip(index + 1)) {
          expect(area.overlaps(other), isFalse);
        }
      }
      return areas.keys;
    }

    const transport = ['previous', 'playPause', 'next'];
    expect(commands(song, TargetPlatform.macOS), [
      'shuffle',
      ...transport,
      'favorite',
      'downloads',
    ]);
    expect(commands(station, TargetPlatform.macOS), [
      ...transport,
      'downloads',
    ]);
    expect(
      commands(song, TargetPlatform.windows),
      unorderedEquals([...transport, 'downloads']),
    );
    expect(commands(null, TargetPlatform.windows), ['downloads']);
  });

  test('a run on the card counts the song it is at', () {
    ({String count, String title}) words(
      int done,
      int total, {
      bool paused = false,
    }) => desktopTrayRunWords(
      (done: done, total: total, percent: 40),
      l10n,
      paused: paused,
      left: const Duration(seconds: 25),
    );
    expect(words(3, 9), (title: 'Downloading', count: '4 of 9 • 0:25 left'));
    expect(words(9, 9).count, startsWith('9 of 9'));
    expect(words(0, 1).count, '40% • 0:25 left');
    expect(words(3, 9, paused: true), (
      title: l10n.homeDownloadsPaused,
      count: '4 of 9',
    ));
  });

  test('each song of a run fills its own part of the bar', () {
    RunSong song(RunSongState state) =>
        (title: '', artist: '', album: '', cover: '', state: state);
    final (:parts, :current) = trayParts(
      [
        song(RunSongState.done),
        song(RunSongState.failed),
        song(RunSongState.now),
        song(RunSongState.waiting),
      ],
      [null, null, (image: null, color: const Color(0xff336699)), null],
      62,
    );
    expect(current, 2);
    expect([for (final part in parts) part.lost], [false, true, false, false]);
    expect(parts[0].fill, 1);
    expect(parts[1].fill, 0);
    // 62% of four songs is two and a half of them.
    expect(parts[2].fill, closeTo(.48, .001));
    expect(parts[2].color, const Color(0xff336699));
    expect(parts[3].fill, 0);
    // Between two songs the bar waits at the next one.
    expect(
      trayParts(
        [song(RunSongState.done), song(RunSongState.waiting)],
        [null, null],
        50,
      ).current,
      1,
    );
  });

  test('covers are kept for the next card and let go of in turn', () async {
    final loaded = <String>[];
    final slow = Completer<OutsideCover?>();
    final covers = TrayCovers(
      load: (source) {
        loaded.add(source);
        return source == 'slow'
            ? slow.future
            : Future.value((image: null, color: const Color(0xff112233)));
      },
    );
    expect(await covers.cover(''), isNull);
    expect(await covers.cover('a'), isNotNull);
    expect(await covers.cover('a'), isNotNull);
    expect(loaded, ['a']);
    // The menu opens without a cover that takes long, and has it later.
    expect(await covers.cover('slow'), isNull);
    slow.complete((image: null, color: const Color(0xff445566)));
    expect((await covers.cover('slow'))?.color, const Color(0xff445566));
    for (var i = 0; i < 14; i++) {
      await covers.cover('$i');
    }
    await covers.cover('a');
    expect(loaded.where((source) => source == 'a'), hasLength(2));
    covers.clear();
  });

  test('remote playback keeps the transport but omits local stop', () {
    final menu = desktopTrayMenu(_state(title: 'A\nB', remote: true), l10n);
    expect(menu['title'], 'A B • Artist');
    expect(menu['playPause'], l10n.tooltipPlay);
    expect(menu.containsKey('stop'), isFalse);
    final long = desktopTrayMenu(_state(title: '🎵' * 150), l10n);
    expect(long['title'], '🎵' * 120);
  });

  testWidgets('the Dock menu controls the player without the menu bar item', (
    tester,
  ) async {
    const channel = MethodChannel('com.zarz.mornye/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    final sent = <MethodCall>[];
    final player = _Player();
    debugDesktopPlatformOverride = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
      debugDesktopPlatformOverride = null;
    });
    listenDesktopWindowFullScreen();
    final playing = NotifierProvider<_Playing, bool?>(_Playing.new);
    final container = ProviderContainer(
      overrides: [
        desktopTrayProvider.overrideWithValue(null),
        desktopDockPlayingProvider.overrideWith((ref) => ref.watch(playing)),
        musicPlayerControllerProvider.overrideWithValue(player),
        playbackPlayingProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DesktopTray(child: SizedBox()),
        ),
      ),
    );
    Iterable<Object?> menus() => sent
        .where((call) => call.method == 'setDockMenu')
        .map((call) => call.arguments);
    Future<void> press(String action) => messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('trayAction', action),
      ),
      null,
    );

    // With nothing loaded there is nothing to control.
    await press('next');
    expect(menus(), isEmpty);
    expect(player.calls, isEmpty);

    container.read(playing.notifier).set(true);
    await tester.pump();
    expect(menus().last, {
      'previous': l10n.nowPlayingPreviousTrack,
      'playPause': l10n.actionPause,
      'next': l10n.nowPlayingNextTrack,
    });
    for (final action in ['previous', 'playPause', 'next', 'stop']) {
      await press(action);
    }
    expect(player.calls, ['previous', 'pause', 'next']);

    container.read(playing.notifier).set(null);
    await tester.pump();
    expect(menus().last, isEmpty);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('native menu controls the current player and opens Downloads', (
    tester,
  ) async {
    const channel = MethodChannel('com.zarz.mornye/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    final menus = <Map<Object?, Object?>>[];
    final player = _Player();
    final pages = <String>[];
    debugDesktopPlatformOverride = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setTrayMenu') {
        menus.add(call.arguments as Map<Object?, Object?>);
      }
      return null;
    });
    listenDesktopWindowFullScreen();
    ShellNavigationService.registerTabSelectionHandler(
      owner: player,
      handler: (_) => fail('Expected the Downloads page'),
      libraryLinkHandler: (id) {
        pages.add(id);
        return true;
      },
    );
    addTearDown(() {
      ShellNavigationService.unregisterTabSelectionHandler(player);
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
      debugDesktopPlatformOverride = null;
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          desktopTrayProvider.overrideWithValue(
            _state(title: 'Song', playing: true),
          ),
          musicPlayerControllerProvider.overrideWithValue(player),
          playbackPlayingProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DesktopTray(child: SizedBox()),
        ),
      ),
    );
    await tester.pump();
    expect(menus.single['playPause'], l10n.actionPause);
    expect(menus.single['title'], 'Song • Artist');
    for (final action in [
      'previous',
      'playPause',
      'next',
      'stop',
      'downloads',
      'unknown',
    ]) {
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('trayAction', action),
        ),
        null,
      );
    }
    expect(player.calls, ['previous', 'pause', 'next', 'stop']);
    expect(pages, ['downloads']);
    await tester.pumpWidget(const SizedBox());
    expect(menus, hasLength(2));
    expect(menus.last, isEmpty);
    expect(onDesktopTrayAction, isNull);
    expect(onDesktopTrayCard, isNull);
  });

  testWidgets('the menu gets a drawn card, whose buttons reach the player', (
    tester,
  ) async {
    const channel = MethodChannel('com.zarz.mornye/window');
    const codec = StandardMethodCodec();
    final messenger = tester.binding.defaultBinaryMessenger;
    SharedPreferences.setMockInitialValues({});
    final player = _Player();
    final collections = _Collections();
    debugDesktopPlatformOverride = true;
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
      debugDesktopPlatformOverride = null;
    });
    listenDesktopWindowFullScreen();
    MediaItem? item = const MediaItem(id: '1', title: 'Song', artist: 'Artist');
    final track = Track(
      id: '1',
      name: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 180,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => FixedSettingsNotifier()),
          desktopTrayProvider.overrideWithValue(_state(title: 'Song')),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(item),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState(playing: true)),
          ),
          playerCollectionTrackProvider.overrideWith((ref, item) => track),
          libraryCollectionsProvider.overrideWith(() => collections),
          downloadQueueProvider.overrideWith(_Queue.new),
          musicPlayerControllerProvider.overrideWithValue(player),
        ],
        child: Consumer(
          // The player's own bars listen to these in the app.
          builder: (context, ref, child) {
            ref.watch(currentMediaItemProvider);
            ref.watch(playbackStateProvider);
            return child!;
          },
          child: const MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DesktopTray(child: SizedBox()),
          ),
        ),
      ),
    );
    await tester.pump();

    Future<Object?> call(String method, Object argument) async {
      Object? answer;
      await tester.runAsync(
        () => messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(MethodCall(method, argument)),
          (reply) => answer = codec.decodeEnvelope(reply!),
        ),
      );
      return answer;
    }

    final card = (await call('trayCard', 1.5))! as Map<Object?, Object?>;
    final size = TrayCard(song: desktopTraySong(item, null)).size;
    expect((card['width'], card['height']), (size.width, size.height));
    expect(card['pixelWidth'], (size.width * 1.5).round());
    expect(
      card['pixels'],
      isA<Uint8List>().having(
        (pixels) => pixels.length,
        'length',
        (card['pixelWidth']! as int) * (card['pixelHeight']! as int) * 4,
      ),
    );
    final labels = {
      for (final area in (card['areas']! as List).cast<Map<Object?, Object?>>())
        area['action']: area['label'],
    };
    expect(labels['playPause'], l10n.actionPause);
    expect(labels['favorite'], l10n.trackOptionAddToLoved);
    expect(labels['shuffle'], l10n.nowPlayingShuffleOn);

    await call('trayAction', 'shuffle');
    await call('trayAction', 'favorite');
    expect(player.calls, ['shuffle true']);
    expect(collections.toggled, ['1']);

    item = null;
    ProviderScope.containerOf(
      tester.element(find.byType(DesktopTray)),
    ).invalidate(currentMediaItemProvider);
    await tester.pump();
    await tester.pump();
    expect(await call('trayCard', 1), isNull);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}

TrayRun _run() => (
  title: 'Downloading',
  count: '4 of 9',
  part: .4,
  parts: const [],
  current: 0,
  cover: null,
);

class _Collections extends LibraryCollectionsNotifier {
  final toggled = <String>[];

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  @override
  Future<bool> toggleLoved(Track track) async {
    toggled.add(track.id);
    return true;
  }
}
