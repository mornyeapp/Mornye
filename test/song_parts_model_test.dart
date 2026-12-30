import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/song_parts_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/song_parts_fakes.dart';

/// The model that tells the parts of a song apart: how it comes, how it is
/// tried, and what the players are given.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSongPartsStore store;
  late FakeSongPartsBench bench;
  late ProviderContainer container;

  Future<void> prepare({
    String? here,
    bool builtIn = false,
    bool fast = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    store = FakeSongPartsStore(path: here);
    bench = FakeSongPartsBench(fast: fast);
    container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        songPartsModelStoreProvider.overrideWithValue(store),
        songPartsBenchProvider.overrideWithValue(bench),
        songPartsHttpClientProvider.overrideWithValue(ClosableClient.new),
        songPartsBuiltInProvider.overrideWithValue(builtIn),
      ],
    );
    addTearDown(container.dispose);
    container
      ..listen(songPartsModelProvider, (_, _) {})
      ..listen(songMixerSplitProvider, (_, _) {});
    await pumpEventQueue();
  }

  tearDown(() {
    playbackSongPartsModel.value = null;
    playbackSongLevels.value = SongLevels.whole;
  });

  SongPartsModelState state() => container.read(songPartsModelProvider);
  SongPartsModel model() => container.read(songPartsModelProvider.notifier);
  SettingsNotifier settings() => container.read(settingsProvider.notifier);

  test('it is downloaded, tried and handed to the players', () async {
    await prepare();
    expect(state().fits, isTrue);
    expect(container.read(songPartsSupportedProvider), isTrue);
    expect(playbackSongPartsModel.value, isNull);

    final done = model().download();
    expect(model().download(), same(done));
    await pumpEventQueue();
    store.progress!(songPartsModelFile.size ~/ 2);
    expect(state().progress, closeTo(0.5, 0.01));
    expect(playbackSongPartsModel.value, isNull);

    bench.trying = Completer();
    store.arriving!.complete();
    await pumpEventQueue();
    expect(state().checking, isTrue);
    expect(state().isHere, isFalse);
    bench.trying!.complete();
    expect(await done, isTrue);
    expect(state().isOnItsWay, isFalse);
    expect(playbackSongPartsModel.value, '/model');
    expect(container.read(songMixerSplitProvider), isTrue);
    expect(store.downloads, 1);
  });

  test('a download can be cancelled or fail, and be asked for again', () async {
    await prepare();
    final cancelled = model().download();
    await pumpEventQueue();
    model().cancel();
    expect(await cancelled, isFalse);
    expect(state().isOnItsWay, isFalse);

    final failed = expectLater(model().download(), throwsStateError);
    await pumpEventQueue();
    store.arriving!.completeError(StateError('no connection'));
    await failed;
    expect(state().fits, isTrue);

    // Nor does one stay that could not be tried.
    bench.trying = Completer();
    final untried = expectLater(model().download(), throwsStateError);
    await pumpEventQueue();
    store.arriving!.complete();
    await pumpEventQueue();
    bench.trying!.completeError(StateError('no memory'));
    await untried;
    expect(store.path, isNull);
    expect(playbackSongPartsModel.value, isNull);

    bench.trying = null;
    final done = model().download();
    await pumpEventQueue();
    store.arriving!.complete();
    expect(await done, isTrue);
  });

  test('a device that is too slow keeps nothing', () async {
    await prepare();
    bench.passing = false;
    final done = expectLater(
      model().download(),
      throwsA(isA<SongPartsTooSlow>()),
    );
    await pumpEventQueue();
    store.arriving!.complete();
    await done;
    expect(store.path, isNull);
    expect(state().fits, isFalse);
    expect(container.read(songPartsSupportedProvider), isFalse);
    expect(playbackSongPartsModel.value, isNull);
  });

  test('a busy moment does not make a device slow for good', () async {
    SharedPreferences.setMockInitialValues({});
    var speeds = [0.8, 0.9, 3.2];
    Future<bool> fits() => SongPartsBench(
      guess: () async => speeds.isEmpty ? 0.8 : speeds.removeAt(0),
      memory: () async => 8000,
    ).fits();
    expect(await fits(), isTrue);
    speeds = [];
    expect(await fits(), isTrue, reason: 'It was fast before.');

    // Busy for a whole start of the app.
    SharedPreferences.setMockInitialValues({});
    expect(await fits(), isFalse);
    speeds = [3.2];
    expect(await fits(), isTrue);

    // Slow every time: not asked any more.
    SharedPreferences.setMockInitialValues({});
    speeds = [];
    for (var start = 0; start < 5; start++) {
      expect(await fits(), isFalse);
    }
    speeds = [3.2];
    expect(await fits(), isFalse);
    expect(speeds, hasLength(1));
  });

  test('it is not offered to a slow device', () async {
    await prepare(fast: false);
    expect(state().fits, isFalse);
    expect(container.read(songPartsSupportedProvider), isFalse);
    // What the system can do does not depend on it.
    await prepare(fast: false, builtIn: true);
    expect(container.read(songPartsSupportedProvider), isTrue);
  });

  test('the system can take over from the model', () async {
    await prepare(here: '/model', builtIn: true);
    expect(playbackSongPartsModel.value, '/model');
    playbackSongLevels.value = const SongLevels(vocals: 0.4, drums: 0.4);

    settings().setSongMixerModel(false);
    await pumpEventQueue();
    expect(playbackSongPartsModel.value, isNull);
    expect(container.read(songMixerSplitProvider), isFalse);
    final levels = playbackSongLevels.value;
    expect(levels.isJoined, isTrue);
    expect(levels.vocals, 0.4);
    expect(levels.music, closeTo(0.8, 0.001));

    settings().setSongMixerModel(true);
    await pumpEventQueue();
    expect(playbackSongPartsModel.value, '/model');
  });

  test('without it the whole song plays again', () async {
    await prepare(here: '/model');
    playbackSongLevels.value = SongLevels.musicOnly;
    await model().remove();
    expect(store.path, isNull);
    expect(playbackSongPartsModel.value, isNull);
    expect(playbackSongLevels.value, SongLevels.whole);
    expect(state().fits, isTrue);
  });

  test('one slider for the music gives its parts one level', () async {
    await prepare(here: '/model');
    playbackSongLevels.value = const SongLevels(drums: 0.4, bass: 0.1);
    settings().setSongMixerSplit(false);
    await pumpEventQueue();
    expect(container.read(songMixerSplitProvider), isFalse);
    expect(playbackSongLevels.value, const SongLevels.joined(music: 0.5));
  });
}
