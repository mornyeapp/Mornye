import 'package:flutter_test/flutter_test.dart';

import 'support/music_player_automix_harness.dart';

const _player = 'music-player';

Iterable<int> get _seeks => native.calls
    .where((call) => call.$1 == _player && call.$2 == 'seek')
    .map((call) => call.$3['position']! as int);

/// Starts a song and a seek whose completion Android never reports, as for
/// an Ogg stream that is not buffered yet.
Future<void> _stallSeek() async {
  await handler.setQueueAndPlay(testTracks);
  await waitUntil(() => native.playing.contains(_player));
  native.hangingSeeks.add(_player);
  handler.seek(const Duration(seconds: 40)).ignore();
  await waitUntil(() => _seeks.contains(40000));
}

void main() {
  setUpMusicPlayerHarness();

  test('pause does not wait for a stalled seek', () async {
    await _stallSeek();
    await handler.pause().timeout(const Duration(seconds: 2));
    expect(native.playing, isEmpty);
    expect(handler.playbackState.value.playing, isFalse);
  });

  test('Next does not wait for a stalled seek', () async {
    await _stallSeek();
    await handler.skipToNext().timeout(const Duration(seconds: 2));
    await waitUntil(() => native.sources[_player] == '/two.flac');
    await waitUntil(() => native.playing.contains(_player));
  });

  test('a newer seek replaces a stalled one', () async {
    await _stallSeek();
    native.hangingSeeks.clear();
    await handler
        .seek(const Duration(seconds: 20))
        .timeout(const Duration(seconds: 2));
    expect(native.positions[_player], 20000);
    expect(
      handler.playbackState.value.position.inMilliseconds,
      inInclusiveRange(20000, 20500),
    );
  });

  test('only the last of several waiting seeks runs', () async {
    await _stallSeek();
    final skipped = handler.seek(const Duration(seconds: 10));
    native.hangingSeeks.clear();
    final last = handler.seek(const Duration(seconds: 30));
    await Future.wait([skipped, last]).timeout(const Duration(seconds: 2));
    expect(_seeks, isNot(contains(10000)));
    expect(native.positions[_player], 30000);
  });

  fakeTimeTest('a seek that times out is not an uncaught error', () async {
    await handler.setQueueAndPlay(testTracks);
    await waitUntil(() => native.playing.contains(_player));
    native.hangingSeeks.add(_player);
    await handler.seek(const Duration(seconds: 40));
    expect(handler.playbackState.value.position.inSeconds, lessThan(40));
    native.hangingSeeks.clear();
    await handler.seek(const Duration(seconds: 20));
    expect(native.positions[_player], 20000);
  });
}
