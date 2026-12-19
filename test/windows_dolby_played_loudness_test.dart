import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/windows_dolby_loudness.dart';
import 'package:mornye/services/windows_media_playback_deck.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// E-AC-3 for .m4a files and AC-4 for .mp4 files; nothing else is Dolby.
Future<DolbyCodec?> _codec(String path) async => path.endsWith('.m4a')
    ? DolbyCodec.eac3
    : path.endsWith('.mp4')
    ? DolbyCodec.ac4
    : null;

/// A PC with Windows' E-AC-3 decoder, whose level Mornye sets, and without
/// an AC-4 one.
Future<WindowsDolbySupport?> _support() async => const WindowsDolbySupport(
  dolbyDigitalPlus: true,
  ac4: false,
  spatialSound: true,
  dolbyDigitalPlusLoudness: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late String song;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    directory = Directory.systemTemp.createTempSync('dolby-loudness');
    song = (File('${directory.path}/atmos.m4a')..writeAsBytesSync([1, 2])).path;
  });

  tearDown(() {
    directory.deleteSync(recursive: true);
    playbackWindowsDolbyEngine.value = true;
    playbackWindowsDolbyLoudness.value = 'match';
  });

  test('counts at the decoders level until Windows measured it', () async {
    final answer = Completer<double?>();
    var measurements = 0;
    final measured = <String>[];
    final loudness = WindowsDolbyLoudness(
      measure: (path, codec) {
        measurements++;
        expect(path, song);
        expect(codec, DolbyCodec.eac3);
        return answer.future;
      },
      codec: _codec,
      support: _support,
      onMeasured: measured.add,
    );
    expect(await loudness.playedLoudness(song), -14);
    expect(await loudness.playedLoudness(song), -14);
    answer.complete(-15.25);
    await pumpEventQueue();
    expect(measurements, 1);
    expect(measured, [song]);
    expect(await loudness.playedLoudness(song), -15.25);

    // Kept for the next run.
    final again = WindowsDolbyLoudness(
      measure: (_, _) async => fail('measured again'),
      codec: _codec,
      support: _support,
    );
    expect(await again.playedLoudness(song), -15.25);
  });

  test('songs that do not play through Windows have no say', () async {
    final loudness = WindowsDolbyLoudness(
      measure: (_, _) async => fail('measured'),
      codec: _codec,
      support: _support,
    );
    final flac = File('${directory.path}/song.flac')..writeAsBytesSync([1]);
    expect(await loudness.playedLoudness(flac.path), isNull);
    // AC-4 without a decoder on this PC.
    final ac4 = File('${directory.path}/ac4.mp4')..writeAsBytesSync([1]);
    expect(await loudness.playedLoudness(ac4.path), isNull);
    playbackWindowsDolbyEngine.value = false;
    expect(await loudness.playedLoudness(song), isNull);
  });

  test(
    'a format whose level Mornye does not set leaves it to the tags',
    () async {
      for (final support in [
        null,
        const WindowsDolbySupport(
          dolbyDigitalPlus: true,
          ac4: true,
          spatialSound: true,
          ac4Loudness: true,
        ),
      ]) {
        final loudness = WindowsDolbyLoudness(
          measure: (_, _) async => fail('measured'),
          codec: _codec,
          support: () async => support,
        );
        expect(await loudness.playedLoudness(song), isNull);
      }
    },
  );

  test('each Dolby loudness has its own measurement', () async {
    final loudness = WindowsDolbyLoudness(
      measure: (_, _) async =>
          playbackWindowsDolbyLoudness.value == 'homeTheater' ? -31.5 : -14.5,
      codec: _codec,
      support: _support,
    );
    playbackWindowsDolbyLoudness.value = 'homeTheater';
    expect(await loudness.playedLoudness(song), -31);
    await pumpEventQueue();
    expect(await loudness.playedLoudness(song), -31.5);

    playbackWindowsDolbyLoudness.value = 'match';
    expect(await loudness.playedLoudness(song), -14);
    await pumpEventQueue();
    expect(await loudness.playedLoudness(song), -14.5);
  });

  test('a measurement that outlives its Dolby loudness is dropped', () async {
    final answer = Completer<double?>();
    final loudness = WindowsDolbyLoudness(
      measure: (_, _) => answer.future,
      codec: _codec,
      support: _support,
    );
    expect(await loudness.playedLoudness(song), -14);
    playbackWindowsDolbyLoudness.value = 'homeTheater';
    answer.complete(-15.0);
    await pumpEventQueue();
    playbackWindowsDolbyLoudness.value = 'match';
    expect(await loudness.playedLoudness(song), -14);
  });

  test('a song Windows cannot measure is not tried again', () async {
    var measurements = 0;
    final loudness = WindowsDolbyLoudness(
      measure: (_, _) async {
        measurements++;
        return null;
      },
      codec: _codec,
      support: _support,
    );
    expect(await loudness.playedLoudness(song), -14);
    await pumpEventQueue();
    expect(await loudness.playedLoudness(song), -14);
    await pumpEventQueue();
    expect(measurements, 1);
  });

  test('a changed file is measured again', () async {
    var next = -15.0;
    final loudness = WindowsDolbyLoudness(
      measure: (_, _) async => next,
      codec: _codec,
      support: _support,
    );
    expect(await loudness.playedLoudness(song), -14);
    await pumpEventQueue();
    expect(await loudness.playedLoudness(song), -15);

    next = -16.0;
    File(song).writeAsBytesSync([1, 2, 3, 4]);
    expect(await loudness.playedLoudness(song), -14);
    await pumpEventQueue();
    expect(await loudness.playedLoudness(song), -16);
  });
}
