import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/up_next/up_next_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A player that really moves, removes and skips the songs of its queue.
class QueuePlayer extends MusicPlayerController {
  QueuePlayer(this.songs, {this.current = 0, this.position = Duration.zero});

  List<MediaItem> songs;
  int current;
  Duration position;
  bool playing = true;

  /// What it was asked to do.
  final log = <String>[];

  final _queues = StreamController<List<MediaItem>>.broadcast();
  final _items = StreamController<MediaItem?>.broadcast();
  final _states = StreamController<PlaybackState>.broadcast();

  PlaybackState get _state => PlaybackState(
    playing: playing,
    processingState: AudioProcessingState.ready,
    queueIndex: current,
    updatePosition: position,
  );

  static Stream<T> _from<T>(T Function() now, Stream<T> then) =>
      Stream.multi((controller) {
        controller.add(now());
        final listening = then.listen(controller.add);
        controller.onCancel = listening.cancel;
      });

  Stream<List<MediaItem>> get queue =>
      _from(() => List.of(songs), _queues.stream);
  Stream<MediaItem?> get item => _from(() => songs[current], _items.stream);
  Stream<PlaybackState> get state => _from(() => _state, _states.stream);

  void send() {
    _queues.add(List.of(songs));
    _items.add(songs[current]);
    _states.add(_state);
  }

  /// A position update leaves both the current item and the queue alone.
  void report(Duration at) {
    position = at;
    _states.add(_state);
  }

  List<String> get titles => [for (final song in songs) song.title];

  @override
  Future<void> jumpTo(int index) async {
    log.add('play $index');
    current = index;
    position = Duration.zero;
    send();
  }

  @override
  Future<void> togglePlayPause(bool isPlaying) async {
    log.add(isPlaying ? 'pause' : 'resume');
    playing = !isPlaying;
    send();
  }

  @override
  Future<void> seek(Duration to) async {
    log.add('seek ${to.inSeconds}');
    position = to;
    send();
  }

  @override
  void moveQueueItem(int oldIndex, int newIndex, {bool chosen = false}) {
    log.add('move $oldIndex $newIndex${chosen ? ' chosen' : ''}');
    var song = songs.removeAt(oldIndex);
    if (chosen) {
      song = song.copyWith(extras: {...?song.extras}..remove('autoplay'));
    }
    songs.insert(newIndex, song);
    send();
  }

  @override
  void Function()? takeQueuedItem(MediaItem item) {
    final at = songs.indexWhere((song) => song.id == item.id);
    log.add('remove $at');
    final song = songs.removeAt(at);
    send();
    return () {
      songs.insert(at, song);
      send();
    };
  }
}

/// Settings that stay in memory.
class MemorySettings extends SettingsNotifier {
  MemorySettings(this.start);

  final AppSettings start;

  @override
  AppSettings build() => start;

  @override
  void setAutoplay(bool enabled) => state = state.copyWith(autoplay: enabled);

  @override
  void setQueueLocked(bool locked) =>
      state = state.copyWith(queueLocked: locked);
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState();
}

MediaItem queueSong(
  String title, {
  String artist = 'Artist',
  int seconds = 200,
  bool suggested = false,
  Uri? cover,
  String? kind,
}) => MediaItem(
  id: title,
  title: title,
  artist: artist,
  album: 'Album',
  duration: Duration(seconds: seconds),
  artUri: cover,
  extras: {
    'source': 'https://example.com/$title.flac',
    'kind': ?kind,
    if (suggested) 'autoplay': true,
  },
);

/// Shows the phone's player on [player]. Sizes are in logical pixels.
Future<void> pumpQueuePlayer(
  WidgetTester tester,
  QueuePlayer player, {
  AppSettings settings = const AppSettings(),
  Size size = const Size(412, 915),
  double pixelRatio = 1,
  double textScale = 1,
  bool still = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  bool dark = false,
  Locale locale = const Locale('en'),
  TextDirection? direction,
  DateTime? sleepAt,
  SleepTimerMode sleep = SleepTimerMode.off,
}) async {
  SharedPreferences.setMockInitialValues({});
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (_) async => null);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  final padding = FakeViewPadding(
    top: 36 * pixelRatio,
    bottom: 24 * pixelRatio,
  );
  tester.view
    ..devicePixelRatio = pixelRatio
    ..physicalSize = size * pixelRatio
    ..padding = padding
    ..viewPadding = padding;
  addTearDown(tester.view.reset);
  tester.platformDispatcher
    ..textScaleFactorTestValue = textScale
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
      disableAnimations: still,
    );
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => MemorySettings(settings)),
        initialSettingsProvider.overrideWithValue(settings),
        musicPlayerControllerProvider.overrideWithValue(player),
        currentMediaItemProvider.overrideWithBuild((_, _) => player.item),
        playQueueProvider.overrideWith((_) => player.queue),
        playbackStateProvider.overrideWith((_) => player.state),
        playerSleepEndProvider.overrideWithValue(sleepAt),
        playerSleepModeProvider.overrideWithValue(sleep),
        playerCollectionTrackProvider.overrideWith(
          (_, item) async => Track(
            id: item.id,
            name: item.title,
            artistName: item.artist ?? '',
            albumName: item.album ?? '',
            duration: item.duration?.inSeconds ?? 0,
            source: 'local',
          ),
        ),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        systemVolumeProvider.overrideWith((_) => Stream.value(.5)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        builder: (context, child) => Directionality(
          textDirection: direction ?? Directionality.of(context),
          child: MaterialMotionScope(tier: tier, child: child!),
        ),
        supportedLocales: AppLocalizations.supportedLocales,
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        home: const NowPlayingScreen(),
      ),
    ),
  );
  await queueFrames(tester, 20);
}

/// Runs [count] frames of a 60 Hz screen; the wave never lets a playing
/// song settle.
Future<void> queueFrames(WidgetTester tester, [int count = 90]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

UpNextHostState upNextHost(WidgetTester tester) =>
    tester.state(find.byType(UpNextHost));

/// Folds the player into its queue and waits until it lies still.
Future<void> openUpNext(WidgetTester tester) async {
  expect(upNextHost(tester).open(), isTrue);
  await queueFrames(tester);
}
