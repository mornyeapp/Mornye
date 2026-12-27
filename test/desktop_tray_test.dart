import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_tray.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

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
    expect(idle.keys, unorderedEquals(['show', 'hide', 'downloads', 'quit']));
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
  });
}
