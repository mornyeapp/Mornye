import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/dolby_audio_file.dart' show isMedia3AudioFile;
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/windows_media_playback_deck.dart';

class _Deck implements PlaybackDeck, QueuedPlaybackDeck {
  _Deck(this.name);

  final String name;
  final calls = <String>[];
  final states = StreamController<PlaybackDeckState>.broadcast();
  final durations = StreamController<Duration>.broadcast();
  final positions = StreamController<Duration>.broadcast();
  final completions = StreamController<void>.broadcast();
  bool disposed = false;

  /// Thrown by [configureOutput] or by loading a source.
  Object? configureError;
  Object? loadError;

  @override
  bool get canQueueNextSource => name == 'mpv';

  @override
  Future<bool> queueNextSource(
    String source, {
    required double volume,
    required void Function() onStarted,
  }) async {
    calls.add('queue $source');
    return true;
  }

  @override
  Future<void> clearNextSource() async => calls.add('clear next');

  @override
  PlaybackDeckState state = PlaybackDeckState.stopped;
  @override
  bool get isDirect => false;
  @override
  PlaybackTempoSupport get tempoSupport =>
      name == 'mpv' ? PlaybackTempoSupport.full : PlaybackTempoSupport.none;
  @override
  bool get needsSourceReload => false;
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => states.stream;
  @override
  Stream<Duration> get onDurationChanged => durations.stream;
  @override
  Stream<Duration> get onPositionChanged => positions.stream;
  @override
  Stream<void> get onPlayerComplete => completions.stream;

  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {}

  @override
  Future<void> configureOutput() async {
    calls.add('configure');
    final error = configureError;
    if (error != null) throw error;
  }

  @override
  Future<void> setVolume(double volume) async => calls.add('volume $volume');
  @override
  Future<void> setPlaybackRate(double rate) async {}
  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) async {
    calls.add('url $url');
    final error = loadError;
    if (error != null) throw error;
  }

  @override
  Future<void> setFileSource(
    String path, {
    bool preferBitPerfect = false,
    bool directUsb = false,
    bool allowDop = false,
    bool requiresDsd = false,
    bool allowFixedVolume = false,
    bool dapExclusive = false,
    int usbMaxSampleRate = 0,
    bool usbDitherHighPass = false,
  }) async {
    calls.add('file $path');
    final error = loadError;
    if (error != null) throw error;
  }

  @override
  Future<void> cancelPreparation() async {}
  @override
  Future<void> resume() async {
    calls.add('resume');
    state = PlaybackDeckState.playing;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    state = PlaybackDeckState.paused;
  }

  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> stop() async {
    calls.add('stop');
    state = PlaybackDeckState.stopped;
  }

  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;
  @override
  Future<Duration?> getCurrentPosition() async => Duration.zero;
  @override
  Future<Duration?> getDuration() async => const Duration(minutes: 3);
  @override
  Future<void> dispose() async {
    disposed = true;
    await states.close();
    await durations.close();
    await positions.close();
    await completions.close();
  }
}

/// An MP4 box: big-endian size, type, body.
List<int> _box(String type, List<int> body) {
  final size = 8 + body.length;
  return [
    (size >> 24) & 0xff,
    (size >> 16) & 0xff,
    (size >> 8) & 0xff,
    size & 0xff,
    ...type.codeUnits,
    ...body,
  ];
}

/// An MP4 file whose audio track uses [sampleEntry], with the media data
/// ahead of the index as many encoders write it. [tags] go into the file's
/// metadata, beside the track.
List<int> _mp4(String sampleEntry, {String tags = ''}) => [
  ..._box('ftyp', 'M4A \u0000\u0000\u0000\u0000'.codeUnits),
  ..._box('mdat', List.filled(4096, 0)),
  ..._box('moov', [
    ..._box('mvhd', List.filled(100, 0)),
    ..._box(
      'udta',
      _box('meta', [0, 0, 0, 0, ..._box('ilst', tags.codeUnits)]),
    ),
    ..._box('trak', [
      ..._box('tkhd', List.filled(84, 0)),
      ..._box(
        'mdia',
        _box(
          'minf',
          _box(
            'stbl',
            _box('stsd', [
              // Version and flags, then one entry.
              0, 0, 0, 0, 0, 0, 0, 1,
              ..._box(sampleEntry, List.filled(28, 0)),
            ]),
          ),
        ),
      ),
    ]),
  ]),
];

class _PartsDeck extends _Deck implements SongPartsDeck {
  _PartsDeck() : super('mpv');

  @override
  bool get takesSongsApart => true;
  @override
  Future<SongPartsReading> readSongParts() async =>
      const SongPartsReading(SongPartsState.ready, vocals: 0.2);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isDolbyAudioFile', () {
    late Directory directory;

    setUp(() => directory = Directory.systemTemp.createTempSync('dolby'));
    tearDown(() => directory.deleteSync(recursive: true));

    String write(String name, List<int> bytes) {
      final file = File('${directory.path}/$name')..writeAsBytesSync(bytes);
      return file.path;
    }

    test('finds E-AC-3 and AC-4 tracks in MP4 files', () async {
      expect(await isDolbyAudioFile(write('atmos.m4a', _mp4('ec-3'))), isTrue);
      expect(await isDolbyAudioFile(write('atmos.mp4', _mp4('ac-4'))), isTrue);
      expect(
        await isDolbyAudioFile(write('stereo.m4a', _mp4('mp4a'))),
        isFalse,
      );
      expect(
        await isDolbyAudioFile(write('lossless.m4a', _mp4('alac'))),
        isFalse,
      );
      expect(
        await isMedia3AudioFile(write('lossless.m4a', _mp4('alac'))),
        isTrue,
      );
      expect(
        await isMedia3AudioFile(write('stereo.m4a', _mp4('mp4a'))),
        isFalse,
      );
    });

    test('reads the track, not the tags or the cover', () async {
      // The codec's name in a title or inside a cover is not a Dolby track.
      expect(
        await isDolbyAudioFile(
          write('tagged.m4a', _mp4('mp4a', tags: 'Live ec-3 and ac-4 mix')),
        ),
        isFalse,
      );
      expect(
        await isDolbyAudioFile(
          write('tagged-atmos.m4a', _mp4('ec-3', tags: 'mp4a')),
        ),
        isTrue,
      );
      // A file cut short inside its index answers no and does not throw.
      final whole = _mp4('ec-3');
      expect(
        await isDolbyAudioFile(
          write('cut.m4a', whole.sublist(0, whole.length - 20)),
        ),
        isFalse,
      );
    });

    test('a "#" in a file or folder name does not hide the song', () async {
      Directory('${directory.path}/Vol. #2').createSync();
      expect(
        await isDolbyAudioFile(write('Vol. #2/Song #1.m4a', _mp4('ec-3'))),
        isTrue,
      );
      expect(await isDolbyAudioFile('${directory.path}/Take #3.ec3'), isTrue);
    });

    test('finds Dolby codec IDs in Matroska files', () async {
      final header = [0x1a, 0x45, 0xdf, 0xa3, ...List.filled(64, 0)];
      final alac = write('lossless.mka', [...header, ...'A_ALAC'.codeUnits]);
      expect(await isDolbyAudioFile(alac), isFalse);
      expect(await isMedia3AudioFile(alac), isTrue);
      expect(
        await isDolbyAudioFile(
          write('atmos.mka', [...header, ...'A_EAC3'.codeUnits]),
        ),
        isTrue,
      );
      expect(
        await isDolbyAudioFile(
          write('ac4.mkv', [...header, ...'A_AC4'.codeUnits]),
        ),
        isTrue,
      );
      expect(
        await isDolbyAudioFile(
          write('flac.mka', [...header, ...'A_FLAC'.codeUnits]),
        ),
        isFalse,
      );
    });

    test('tells E-AC-3 from AC-4', () async {
      expect(
        await dolbyCodecOf(write('atmos.m4a', _mp4('ec-3'))),
        DolbyCodec.eac3,
      );
      expect(
        await dolbyCodecOf(write('atmos.mp4', _mp4('ac-4'))),
        DolbyCodec.ac4,
      );
      expect(await dolbyCodecOf('${directory.path}/song.EC3'), DolbyCodec.eac3);
      expect(await dolbyCodecOf('${directory.path}/song.ac4'), DolbyCodec.ac4);
      expect(await dolbyCodecOf(write('stereo.m4a', _mp4('mp4a'))), isNull);
    });

    test('trusts raw Dolby extensions and refuses everything else', () async {
      for (final name in ['song.ec3', 'song.EAC3', 'song.ac4']) {
        expect(await isDolbyAudioFile('${directory.path}/$name'), isTrue);
      }
      expect(await isDolbyAudioFile(write('song.flac', _mp4('ec-3'))), isFalse);
      // A file that cannot be read stays on libmpv.
      expect(await isDolbyAudioFile('${directory.path}/missing.m4a'), isFalse);
    });
  });

  group('WindowsDolbyEngineDeck', () {
    late _Deck mpv;
    late List<_Deck> windows;
    late WindowsDolbyEngineDeck deck;
    Object? windowsConfigureError;
    Object? windowsLoadError;
    WindowsDolbySupport? support;
    var supportAsked = 0;

    Future<DolbyCodec?> codec(String path) async => path.endsWith('.m4a')
        ? DolbyCodec.eac3
        : path.endsWith('.ac4')
        ? DolbyCodec.ac4
        : null;

    setUp(() {
      mpv = _Deck('mpv');
      windows = [];
      windowsConfigureError = null;
      windowsLoadError = null;
      support = const WindowsDolbySupport(
        dolbyDigitalPlus: true,
        ac4: true,
        spatialSound: true,
      );
      supportAsked = 0;
      deck = WindowsDolbyEngineDeck(
        mpv: mpv,
        dolbyCodec: codec,
        loadSupport: () async {
          supportAsked++;
          return support;
        },
        createWindowsMedia: () {
          final created = _Deck('windows')
            ..configureError = windowsConfigureError
            ..loadError = windowsLoadError;
          windows.add(created);
          return created;
        },
      );
    });

    test('the parts of a song are those of the engine that plays', () async {
      final parts = WindowsDolbyEngineDeck(
        mpv: _PartsDeck(),
        dolbyCodec: codec,
        loadSupport: () async => support,
        createWindowsMedia: () => _Deck('windows'),
      );
      addTearDown(parts.dispose);
      expect(parts.takesSongsApart, isTrue);
      expect((await parts.readSongParts()).vocals, 0.2);
      expect(deck.takesSongsApart, isFalse);
      expect((await deck.readSongParts()).state, SongPartsState.off);
    });

    tearDown(() async {
      await deck.dispose();
      playbackWindowsDolbyEngine.value = true;
      playbackExclusiveOutput.value = false;
      WindowsMediaPlaybackDeck.debugResetAvailability();
    });

    test(
      'Dolby songs play through Windows and the rest through libmpv',
      () async {
        await deck.setVolume(0.5);
        await deck.configureOutput();
        await deck.setFileSource('/atmos.m4a');
        await deck.resume();
        expect(deck.activeDeck, same(windows.single));
        expect(windows.single.calls, [
          'volume 0.5',
          'configure',
          'file /atmos.m4a',
          'resume',
        ]);
        expect(deck.tempoSupport, PlaybackTempoSupport.none);

        await deck.setFileSource('/song.flac');
        expect(deck.activeDeck, same(mpv));
        expect(mpv.calls.last, 'file /song.flac');
        // Leaving the Windows engine releases its player.
        expect(windows.single.disposed, isTrue);
        expect(deck.tempoSupport, PlaybackTempoSupport.full);
      },
    );

    test('the setting keeps Dolby songs on libmpv', () async {
      playbackWindowsDolbyEngine.value = false;
      await deck.setFileSource('/atmos.m4a');
      expect(deck.activeDeck, same(mpv));
      expect(windows, isEmpty);
      expect(mpv.calls.last, 'file /atmos.m4a');
    });

    test(
      'with exclusive output Dolby songs still play through Windows',
      () async {
        playbackExclusiveOutput.value = true;
        await deck.setFileSource('/song.flac');
        expect(deck.activeDeck, same(mpv));

        await deck.setFileSource('/atmos.m4a');
        expect(deck.activeDeck, same(windows.single));
        expect(windows.single.calls, contains('file /atmos.m4a'));
        // libmpv stopped, so it lets go of the exclusive device.
        expect(mpv.calls, contains('stop'));

        await deck.setFileSource('/song.flac');
        expect(deck.activeDeck, same(mpv));
        expect(windows.single.disposed, isTrue);
      },
    );

    test(
      'a device libmpv still holds plays that song through libmpv once',
      () async {
        playbackExclusiveOutput.value = true;
        windowsLoadError = const WindowsOutputBusy();
        await deck.setFileSource('/atmos.m4a');
        expect(deck.activeDeck, same(mpv));
        expect(mpv.calls.last, 'file /atmos.m4a');
        expect(windows.single.disposed, isTrue);

        // Windows gets the song again next time.
        windowsLoadError = null;
        await deck.setFileSource('/atmos.m4a');
        expect(deck.activeDeck, same(windows.last));
        expect(windows, hasLength(2));
      },
    );

    test('a song Windows cannot open plays through libmpv', () async {
      windowsLoadError = PlatformException(code: 'unsupported');
      await deck.setFileSource('/atmos.m4a');
      expect(deck.activeDeck, same(mpv));
      expect(mpv.calls.last, 'file /atmos.m4a');
      expect(windows.single.disposed, isTrue);

      // The song is not offered to Windows again.
      await deck.setFileSource('/atmos.m4a');
      expect(windows, hasLength(1));
      expect(deck.activeDeck, same(mpv));
    });

    test('any other failure to open it also plays through libmpv', () async {
      for (final (index, code) in ['failed', 'network', 'missing'].indexed) {
        final song = '/atmos-$code.m4a';
        windowsLoadError = PlatformException(code: code);
        await deck.setFileSource(song);
        expect(deck.activeDeck, same(mpv), reason: code);
        expect(mpv.calls.last, 'file $song', reason: code);
        expect(windows, hasLength(index + 1), reason: code);
        expect(windows.last.disposed, isTrue, reason: code);
      }
      // The engine itself is still there for the next Dolby song.
      windowsLoadError = null;
      await deck.setFileSource('/atmos.m4a');
      expect(deck.activeDeck, same(windows.last));
    });

    test('a missing Windows engine is not tried again', () async {
      windowsConfigureError = MissingPluginException();
      await deck.setFileSource('/atmos.m4a');
      expect(deck.activeDeck, same(mpv));
      expect(WindowsMediaPlaybackDeck.isAvailable, isFalse);

      await deck.setFileSource('/other.ac4');
      expect(windows, hasLength(1));
      expect(mpv.calls.last, 'file /other.ac4');
    });

    test('E-AC-3 without the Windows decoder plays through libmpv', () async {
      support = const WindowsDolbySupport(
        dolbyDigitalPlus: false,
        ac4: true,
        spatialSound: true,
      );
      await deck.setFileSource('/atmos.m4a');
      expect(deck.activeDeck, same(mpv));
      expect(windows, isEmpty);
      expect(mpv.calls.last, 'file /atmos.m4a');
    });

    test('AC-4 without a decoder fails with the reason', () async {
      support = const WindowsDolbySupport(
        dolbyDigitalPlus: true,
        ac4: false,
        spatialSound: true,
      );
      for (var index = 0; index < 512; index++) {
        await deck.queueNextSource(
          '/track-$index.flac',
          volume: 1,
          onStarted: () {},
        );
      }
      await expectLater(
        deck.setFileSource('/song.ac4'),
        throwsA(isA<DolbyDecoderMissing>()),
      );
      expect(windows, isEmpty);
      expect(mpv.calls, isNot(contains('file /song.ac4')));
      expect(
        await deck.queueNextSource('/song.ac4', volume: 1, onStarted: () {}),
        isFalse,
      );

      // E-AC-3 still plays through Windows, and the decoders were asked
      // once.
      await deck.setFileSource('/atmos.m4a');
      expect(deck.activeDeck, same(windows.single));
      expect(supportAsked, 1);
    });

    test('unknown decoders still offer Dolby songs to Windows', () async {
      support = null;
      await deck.setFileSource('/song.ac4');
      expect(deck.activeDeck, same(windows.single));
      expect(windows.single.calls, contains('file /song.ac4'));
    });

    test('Dolby songs are not queued on libmpv', () async {
      await deck.setFileSource('/song.flac');
      var started = 0;
      expect(
        await deck.queueNextSource(
          '/atmos.m4a',
          volume: 1,
          onStarted: () => started++,
        ),
        isFalse,
      );
      expect(
        await deck.queueNextSource(
          '/next.flac',
          volume: 1,
          onStarted: () => started++,
        ),
        isTrue,
      );
      expect(mpv.calls.where((call) => call.startsWith('queue')), [
        'queue /next.flac',
      ]);
      expect(started, 0);
    });
  });

  group('WindowsMediaPlaybackDeck output', () {
    const channel = MethodChannel('com.zarz.mornye/windows_media_player');
    final events = EventChannel('${channel.name}/events/test');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late MockStreamHandlerEventSink sink;
    late List<String> calls;
    late int waits;
    late bool closed;
    Completer<void>? pendingStop;
    late WindowsMediaPlaybackDeck deck;

    setUp(() {
      calls = [];
      waits = 0;
      closed = true;
      pendingStop = null;
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(onListen: (_, value) => sink = value),
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'setSource') return {'durationMs': 22000};
        if (call.method == 'stop') await pendingStop?.future;
        return null;
      });
      deck = WindowsMediaPlaybackDeck(
        playerId: 'test',
        beforeOutput: () async {
          waits++;
          return closed;
        },
      );
    });

    tearDown(() async {
      await deck.dispose();
      playbackExclusiveOutput.value = false;
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockStreamHandler(events, null);
    });

    test(
      'only a loaded source accepts playback and completion events',
      () async {
        var completions = 0;
        deck.onPlayerComplete.listen((_) => completions++);
        await deck.configureOutput();
        await Future<void>.delayed(Duration.zero);
        sink.success({'event': 'state', 'state': 'playing'});
        sink.success({'event': 'completed'});
        await Future<void>.delayed(Duration.zero);
        expect(deck.state, PlaybackDeckState.stopped);
        expect(completions, 0);

        await deck.setFileSource('/example.m4a');
        expect(calls, ['create', 'stop', 'setSource', 'setVolume']);
        expect(await deck.getDuration(), const Duration(seconds: 22));
        sink.success({'event': 'state', 'state': 'playing'});
        await Future<void>.delayed(Duration.zero);
        expect(deck.state, PlaybackDeckState.playing);
        sink.success({'event': 'completed'});
        await Future<void>.delayed(Duration.zero);
        expect(deck.state, PlaybackDeckState.completed);
        expect(completions, 1);
      },
    );

    test(
      'cancel during stop leaves the transport stopped without a native event',
      () async {
        await deck.setFileSource('/one.m4a');
        await deck.resume();
        final stop = pendingStop = Completer<void>();
        final loading = deck.setFileSource('/two.m4a');
        await Future<void>.delayed(Duration.zero);
        expect(calls.last, 'stop');
        await deck.cancelPreparation();
        stop.complete();
        await loading;
        await Future<void>.delayed(Duration.zero);
        expect(deck.state, PlaybackDeckState.stopped);
        expect(calls.last, 'clearSource');
      },
    );

    test('runtime errors block resume until another source loads', () async {
      final errors = <Object>[];
      deck.onPlayerStateChanged.listen((_) {}, onError: errors.add);
      await deck.setNetworkSource('https://example.invalid/song.m4a');
      await deck.resume();
      sink.success({'event': 'error', 'errorCode': 'decoder_failed'});
      await Future<void>.delayed(Duration.zero);
      expect(deck.state, PlaybackDeckState.paused);
      expect(errors.single, isA<WindowsMediaPlaybackException>());
      await expectLater(deck.resume(), throwsA(same(errors.single)));
      await deck.setFileSource('/next.m4a');
      await deck.resume();
      expect(deck.state, PlaybackDeckState.playing);
    });

    test('waits for libmpv only with exclusive output on', () async {
      await deck.configureOutput();
      expect(waits, 0);
      expect(calls, contains('create'));

      playbackExclusiveOutput.value = true;
      await deck.configureOutput();
      expect(waits, 1);
    });

    test('a device libmpv still holds fails the next song', () async {
      playbackExclusiveOutput.value = true;
      closed = false;
      await deck.configureOutput();
      expect(calls, isEmpty);
      await expectLater(
        deck.setFileSource('/atmos.m4a'),
        throwsA(isA<WindowsOutputBusy>()),
      );
      expect(calls, isNot(contains('setSource')));
    });
  });
}
