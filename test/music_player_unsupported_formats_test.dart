import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/file_access_check.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/utils/user_facing_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_mpv_engine.dart';
import 'support/music_player_automix_harness.dart';
import 'support/playback_library_rows.dart';

class _SessionStore implements AppStateDatabase {
  List<Map<String, dynamic>> songs = [];
  int? index;
  int clears = 0;

  @override
  Future<void> savePlaybackSession({
    required Uint8List mediaJson,
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {
    songs = (jsonDecode(utf8.decode(mediaJson)) as List<dynamic>)
        .cast<Map<String, dynamic>>();
    this.index = index;
  }

  @override
  Future<bool> updatePlaybackSessionState({
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {
    this.index = index;
    return songs.isNotEmpty;
  }

  @override
  Future<void> clearPlaybackSession() async {
    songs = [];
    index = null;
    clears++;
  }

  // Play with nothing queued reads the saved session back: there is none
  // before a test starts, and none after a queue was cleared.
  @override
  Future<Map<String, dynamic>?> getPlaybackSession() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A Library without songs, so play with nothing queued has nothing to
/// shuffle.
class _EmptyLibrary with PlaybackLibraryRows {
  @override
  List<Map<String, dynamic>> get songs => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A player with native source failures and an optional FFmpeg stand-in.
class _Player {
  _Player({
    required Future<bool> Function(List<String>) convert,
    required Directory copies,
    void Function()? cancel,
    bool gapless = false,
    bool avPlayer = true,
    bool android = false,
    Future<String?> Function(String)? recoverMissingFile,
    Future<FileAccessCheck> Function(String) fileAccess = checkFileAccess,
  }) : this._(
         convert,
         copies,
         cancel,
         gapless,
         avPlayer,
         android,
         recoverMissingFile,
         fileAccess,
         _SessionStore(),
         [],
       );

  _Player._(
    Future<bool> Function(List<String>) convert,
    Directory copies,
    void Function()? cancel,
    bool gapless,
    bool avPlayer,
    bool android,
    Future<String?> Function(String)? recoverMissingFile,
    Future<FileAccessCheck> Function(String) fileAccess,
    this.session,
    this.conversions,
  ) : runtime = MusicPlayerRuntime(
        settings: const AppSettings().copyWith(
          musicHaptics: false,
          autoMix: false,
          gaplessPlayback: gapless,
          pauseOnMute: false,
          autoplay: false,
        ),
        dependencies: PlaybackDependencies(
          isMacOS: avPlayer,
          isAndroid: android,
          synchronizePlaybackState: () async {},
          recoverMissingFile: recoverMissingFile ?? (_) async => null,
          fileAccess: fileAccess,
          sessionDatabase: session,
          libraryDatabase: _EmptyLibrary(),
          recoverMovedDownload: (_, _, _) async => null,
          convertAudio: (arguments) {
            conversions.add(arguments);
            return convert(arguments);
          },
          createFileDecoder: () => AudioAnalysisJobs<bool>(
            start: (arguments) async {
              conversions.add(arguments);
              return (id: 1, completed: convert(arguments));
            },
            cancel: (_) async => cancel?.call(),
          ),
          playbackCopies: copies,
        ),
      ) {
    handler = MusicPlayerHandler(
      runtime: runtime,
      autoMixAnalyzer: FakeAutoMixAnalyzer(),
      autoMixEffectRenderer: FakeEffectRenderer(),
      hapticsAnalyzer: FakeHapticsAnalyzer(),
      hapticPulse: (_, _) async {},
    );
    _subscription = runtime.unplayableSongs.listen(notices.add);
    _missingSubscription = runtime.missingSongs.listen(missing.add);
  }

  final MusicPlayerRuntime runtime;
  final _SessionStore session;
  late final MusicPlayerHandler handler;
  final List<List<String>> conversions;
  final notices = <UnplayableSong>[];
  final missing = <String>[];
  late final StreamSubscription<UnplayableSong> _subscription;
  late final StreamSubscription<String> _missingSubscription;

  Future<void> dispose() async {
    await handler.dispose();
    await _subscription.cancel();
    await _missingSubscription.cancel();
    await runtime.dispose();
  }
}

/// Writes FFmpeg's output file, the argument before the trailing `-y`.
Future<bool> _convert(List<String> arguments) async {
  await File(arguments[arguments.length - 2]).writeAsBytes([1, 2, 3]);
  return true;
}

String _output(List<String> arguments) => arguments[arguments.length - 2];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  late AudioNative native;
  late Directory folder;
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    native = AudioNative()..install();
    folder = await Directory.systemTemp.createTemp('unsupported-formats-');
    addTearDown(() => folder.delete(recursive: true));
    addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
  });

  Future<PlayableMedia> song(String name, {String? format}) async {
    final path = '${folder.path}/$name';
    await File(path).writeAsBytes([0]);
    return PlayableMedia(
      id: name,
      source: path,
      title: name,
      artist: 'Artist',
      format: format,
    );
  }

  Future<_Player> player({
    Future<bool> Function(List<String>) convert = _convert,
    void Function()? cancel,
    bool gapless = false,
    bool avPlayer = true,
    bool android = false,
    Future<String?> Function(String)? recoverMissingFile,
    Future<FileAccessCheck> Function(String) fileAccess = checkFileAccess,
  }) async {
    if (android) {
      const channel = MethodChannel(
        'com.ryanheise.audio_service.handler.methods',
      );
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    final player = _Player(
      convert: convert,
      cancel: cancel,
      copies: Directory('${folder.path}/copies'),
      gapless: gapless,
      avPlayer: avPlayer,
      android: android,
      recoverMissingFile: recoverMissingFile,
      fileAccess: fileAccess,
    );
    addTearDown(() async {
      await player.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(native.live, isEmpty);
    });
    return player;
  }

  test('an APE song plays from a FLAC copy', () async {
    final ape = await song('one.ape');
    native.sourceFailures.add(ape.source);
    final p = await player();
    await p.handler.setQueueAndPlay([ape, await song('two.flac')]);

    expect(p.conversions, hasLength(1));
    expect(p.conversions.single, containsAllInOrder(['-i', ape.source]));
    final copy = _output(p.conversions.single);
    expect(native.resumedSources, [copy]);
    expect(p.handler.playbackState.value.playing, isTrue);
    expect(p.handler.mediaItem.value?.id, 'one.ape');
    expect(p.notices, isEmpty);
  });

  test('a song AVPlayer refuses plays from a copy made after', () async {
    // AVPlayer needs an extension to open a local file.
    final odd = await song('one', format: 'flac');
    native.sourceFailures.add(odd.source);
    final p = await player();
    await p.handler.setQueueAndPlay([odd]);

    expect(p.conversions, hasLength(1));
    expect(native.resumedSources, [_output(p.conversions.single)]);
    expect(p.handler.playbackState.value.errorMessage, isNull);

    // Playing it again uses the same copy at once.
    await p.handler.skipToQueueItem(0);
    expect(p.conversions, hasLength(1));
    expect(native.resumedSources.last, _output(p.conversions.single));
  });

  test(
    'a remote ALAC song gets a lossless copy only after AVPlayer refuses it',
    () async {
      const url = 'http://127.0.0.1/music/123';
      const track = PlayableMedia(
        id: 'apple-lossless',
        source: url,
        title: 'Song',
        artist: 'Artist',
        format: 'alac',
      );
      final p = await player();
      await p.handler.setQueueAndPlay([track]);
      expect(p.conversions, isEmpty);
      expect(native.resumedSources, [url]);
      native.sourceFailures.add(url);
      await p.handler.skipToQueueItem(0);
      expect(p.conversions, hasLength(1));
      final args = p.conversions.single;
      expect(args, containsAllInOrder(['-i', url, '-c:a', 'flac']));
      expect(args, isNot(contains('-sample_fmt')));
      expect(native.resumedSources.last, _output(args));
    },
  );

  test('unplayable songs name their format and give way', () async {
    final ape = await song('one.ape');
    final wavPack = await song('two.wv');
    final flac = await song('three.flac');
    native.sourceFailures.addAll([ape.source, wavPack.source]);
    final p = await player(convert: (_) async => false);
    await p.handler.setQueueAndPlay([ape, wavPack, flac]);
    await waitUntil(() => p.handler.mediaItem.value?.id == 'three.flac');
    await waitUntil(() => native.resumedSources.isNotEmpty);

    expect(p.notices, [
      (format: 'APE', skipped: true),
      (format: 'WavPack', skipped: true),
    ]);
    expect(native.resumedSources, [flac.source]);
    expect(p.handler.playbackState.value.playing, isTrue);
    expect(p.handler.playbackState.value.errorMessage, isNull);
  });

  test('a queue of unplayable songs stops after one pass', () async {
    final songs = [
      await song('one.ape'),
      await song('two.dsf'),
      await song('three.wv'),
    ];
    native.sourceFailures.addAll(songs.map((song) => song.source));
    final p = await player(convert: (_) async => false);
    await p.handler.setRepeatMode(AudioServiceRepeatMode.all);
    await p.handler.setQueueAndPlay(songs);
    await waitUntil(
      () =>
          p.handler.playbackState.value.processingState ==
          AudioProcessingState.error,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(p.notices, [
      (format: 'APE', skipped: true),
      (format: 'DSF', skipped: true),
      (format: 'WavPack', skipped: false),
    ]);
    expect(p.handler.mediaItem.value?.id, 'three.wv');
    expect(p.handler.playbackState.value.playing, isFalse);
    expect(native.resumedSources, isEmpty);

    // Choosing a song again starts a new run.
    await p.handler.skipToQueueItem(0);
    await waitUntil(() => p.notices.length == 6);
  });

  test('the last unplayable song stops with its format named', () async {
    final ape = await song('one.ape');
    native.sourceFailures.add(ape.source);
    final p = await player(convert: (_) async => false);
    await p.handler.setQueueAndPlay([ape]);
    await waitUntil(() => p.notices.isNotEmpty);

    expect(p.notices, [(format: 'APE', skipped: false)]);
    expect(
      p.handler.playbackState.value.processingState,
      AudioProcessingState.error,
    );
  });

  test('a missing search result waits for its list before skipping', () async {
    final gone = await song('gone.flac');
    final next = await song('next.flac');
    await File(gone.source).delete();
    native.sourceFailures.add(gone.source);
    final p = await player(android: true, avPlayer: false);
    final ready = Completer<void>();
    final playing = p.handler.playWithQueue(gone, (_) async {
      await ready.future;
      return (items: [gone, next], index: 0);
    });
    await waitUntil(() => p.handler.mediaItem.value?.id == gone.id);
    await pumpEventQueue();
    expect(p.missing, isEmpty);
    ready.complete();
    await playing;
    await waitUntil(() => native.resumedSources.isNotEmpty);
    expect(native.resumedSources, [next.source]);
    expect(p.missing, [gone.title]);
    expect(p.handler.queue.value.single.id, next.id);
  });

  test('a missing file skips without an unsupported format notice', () async {
    final gone = await song('one.ape');
    await File(gone.source).delete();
    native.sourceFailures.add(gone.source);
    final p = await player(convert: (_) async => false);
    await p.handler.setQueueAndPlay([gone, await song('two.flac')]);
    await waitUntil(() => native.resumedSources.isNotEmpty);

    expect(p.notices, isEmpty);
    expect(p.missing, ['one.ape']);
    expect(p.handler.mediaItem.value?.id, 'two.flac');
    expect(p.handler.playbackState.value.errorMessage, isNull);
    expect(p.handler.queue.value.map((item) => item.id), ['two.flac']);
  });

  test(
    'Android advances past a deleted song after the previous one ends',
    () async {
      final first = await song('first.flac');
      final gone = await song('gone.flac');
      final last = await song('last.flac');
      await File(gone.source).delete();
      native.sourceFailures.add(gone.source);
      final p = await player(android: true, avPlayer: false);
      await p.handler.setQueueAndPlay([first, gone, last]);
      await native.complete('music-player');
      await waitUntil(() => native.resumedSources.length == 2);

      expect(native.resumedSources, [first.source, last.source]);
      expect(p.handler.mediaItem.value?.id, last.id);
      expect(p.handler.playbackState.value.errorMessage, isNull);
      expect(p.handler.queue.value.map((item) => item.id), [first.id, last.id]);
      expect(p.notices, isEmpty);
    },
  );

  test(
    'confirmed missing songs do not use the format conversion limit',
    () async {
      final missing = <PlayableMedia>[];
      for (var i = 0; i < 12; i++) {
        final gone = await song('gone-$i.flac');
        await File(gone.source).delete();
        missing.add(gone);
      }
      native.sourceFailures.addAll(missing.map((song) => song.source));
      final last = await song('last.flac');
      final p = await player(avPlayer: false);
      await p.handler.setQueueAndPlay([...missing, last]);
      await waitUntil(() => native.resumedSources.isNotEmpty);

      expect(native.resumedSources, [last.source]);
      expect(p.handler.playbackState.value.errorMessage, isNull);
      expect(p.handler.queue.value.map((item) => item.id), [last.id]);
    },
  );

  test(
    'an entirely missing queue stops after one pass in repeat all',
    () async {
      final missing = [await song('one.flac'), await song('two.flac')];
      for (final media in missing) {
        await File(media.source).delete();
        native.sourceFailures.add(media.source);
      }
      final p = await player(avPlayer: false);
      await p.handler.setRepeatMode(AudioServiceRepeatMode.all);
      await p.handler.setQueueAndPlay(missing, initialIndex: 1);
      await waitUntil(
        () => p.handler.mediaItem.value == null && p.session.clears > 0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final opened = native.calls
          .where((call) => call.$2 == 'setSourceUrl')
          .map((call) => call.$3['url']);
      expect(opened, [missing[1].source, missing[0].source]);
      expect(p.missing, ['two.flac', 'one.flac']);
      expect(p.handler.playbackState.value.playing, isFalse);
      expect(native.resumedSources, isEmpty);
      expect(p.handler.queue.value, isEmpty);
      expect(p.handler.playbackState.value.queueIndex, isNull);
      expect(p.handler.playbackState.value.errorMessage, isNull);
      expect(p.session.songs, isEmpty);

      // Play cannot reopen a missing song from the cleared session.
      await p.handler.play();
      expect(native.resumedSources, isEmpty);
    },
  );

  test('repeat one removes a missing song and advances once', () async {
    final gone = await song('gone.flac');
    await File(gone.source).delete();
    native.sourceFailures.add(gone.source);
    final p = await player(avPlayer: false);
    await p.handler.setRepeatMode(AudioServiceRepeatMode.one);
    await p.handler.setQueueAndPlay([gone, await song('next.flac')]);
    await waitUntil(() => native.resumedSources.isNotEmpty);

    expect(p.handler.mediaItem.value?.id, 'next.flac');
    expect(p.handler.queue.value.map((item) => item.id), ['next.flac']);
    expect(p.handler.playbackState.value.errorMessage, isNull);
    expect(
      p.handler.playbackState.value.repeatMode,
      AudioServiceRepeatMode.one,
    );
  });

  test(
    'a missing current file removes duplicates and saves the successor',
    () async {
      final gone = await song('gone.flac');
      final first = await song('first.flac');
      final next = await song('next.flac');
      final p = await player(avPlayer: false);
      await p.handler.setQueueAndPlay([
        gone,
        first,
        gone,
        next,
      ], initialIndex: 2);
      await File(gone.source).delete();
      await native.error('music-player');
      await waitUntil(
        () => p.session.songs.length == 2 && p.session.index == 1,
      );

      expect(native.resumedSources, [gone.source, next.source]);
      expect(p.handler.queue.value.map((item) => item.id), [first.id, next.id]);
      expect(p.handler.playbackState.value.queueIndex, 1);
      expect(p.handler.mediaItem.value?.id, next.id);
      expect(p.session.songs.map((item) => item['id']), [first.id, next.id]);
    },
  );

  test(
    'a missing current file preserves shuffle and its original order',
    () async {
      final first = await song('first.flac');
      final gone = await song('gone.flac');
      final last = await song('last.flac');
      final p = await player(avPlayer: false);
      await p.handler.restoreSession(
        items: [gone, last, first],
        index: 0,
        position: Duration.zero,
        shuffle: true,
        originalOrder: [1, 2, 0],
      );
      await p.handler.play();
      await File(gone.source).delete();
      await native.error('music-player');
      await waitUntil(() => p.session.songs.length == 2);

      expect(p.handler.queue.value.map((item) => item.id), [last.id, first.id]);
      expect(p.handler.mediaItem.value?.id, last.id);
      expect(p.handler.playbackState.value.queueIndex, 0);
      expect(
        p.handler.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );
      expect(p.session.songs.map((item) => item['queueOriginalIndex']), [1, 0]);
      await p.handler.setShuffleMode(AudioServiceShuffleMode.none);
      expect(p.handler.queue.value.map((item) => item.id), [first.id, last.id]);
      expect(p.handler.mediaItem.value?.id, last.id);
      expect(p.handler.playbackState.value.queueIndex, 1);
    },
  );

  for (final onlySong in [false, true]) {
    test(
      'a missing final song stops and clears the current item ($onlySong)',
      () async {
        final gone = await song('gone.flac');
        final first = await song('first.flac');
        final p = await player(avPlayer: false);
        await p.handler.setQueueAndPlay([
          if (!onlySong) first,
          gone,
        ], initialIndex: onlySong ? 0 : 1);
        await File(gone.source).delete();
        await native.error('music-player');
        await waitUntil(() => p.handler.mediaItem.value == null);

        expect(p.handler.queue.value.map((item) => item.id), [
          if (!onlySong) first.id,
        ]);
        expect(p.handler.playbackState.value.playing, isFalse);
        expect(p.handler.playbackState.value.queueIndex, isNull);
        expect(p.handler.playbackState.value.errorMessage, isNull);
        expect(p.session.songs, isEmpty);
        expect(native.resumedSources, [gone.source]);
      },
    );
  }

  test('Previous in shuffle keeps the surviving playback history', () async {
    final first = await song('first.flac');
    final gone = await song('gone.flac');
    final next = await song('next.flac');
    final p = await player(avPlayer: false);
    await p.handler.restoreSession(
      items: [first, gone, next],
      index: 0,
      position: Duration.zero,
      shuffle: true,
    );
    await p.handler.skipToQueueItem(0);
    await p.handler.skipToNext();
    await File(gone.source).delete();
    await native.error('music-player');
    await waitUntil(() => native.resumedSources.length == 3);
    await p.handler.skipToPrevious();

    expect(p.handler.mediaItem.value?.id, first.id);
    expect(p.handler.playbackState.value.queueIndex, 0);
    expect(native.resumedSources, [
      first.source,
      gone.source,
      next.source,
      first.source,
    ]);
  });

  for (final runtimeError in [false, true]) {
    test(
      'permission errors retain the queue and current song ($runtimeError)',
      () async {
        final denied = await song('denied.flac');
        final next = await song('next.flac');
        final p = await player(
          avPlayer: false,
          fileAccess: (_) async => FileAccessUnavailable(
            FileSystemException(
              'Permission denied',
              denied.source,
              const OSError('', 13),
            ),
            StackTrace.current,
          ),
        );
        if (!runtimeError) native.sourceFailures.add(denied.source);
        await p.handler.setQueueAndPlay([denied, next]);
        if (runtimeError) await native.error('music-player');
        await waitUntil(
          () => p.handler.playbackState.value.errorMessage != null,
        );

        expect(p.handler.mediaItem.value?.id, denied.id);
        expect(p.handler.queue.value.map((item) => item.id), [
          denied.id,
          next.id,
        ]);
        expect(native.resumedSources, [if (runtimeError) denied.source]);
      },
    );
  }

  test(
    'a runtime error on a network stream never probes or removes it',
    () async {
      const source = 'https://example.com/song.flac';
      final p = await player(
        avPlayer: false,
        fileAccess: (_) async => throw StateError('Must not probe a stream'),
      );
      await p.handler.setQueueAndPlay([
        PlayableMedia(
          id: 'stream',
          source: source,
          title: 'Song',
          artist: 'Artist',
        ),
        await song('next.flac'),
      ]);
      await native.error('music-player');
      await waitUntil(() => p.handler.playbackState.value.errorMessage != null);
      expect(p.handler.mediaItem.value?.id, 'stream');
      expect(p.handler.queue.value, hasLength(2));
    },
  );

  test(
    'a failed temporary playback copy does not remove the original song',
    () async {
      final ape = await song('one.ape');
      native.sourceFailures.add(ape.source);
      final p = await player();
      await p.handler.setQueueAndPlay([ape, await song('next.flac')]);
      await File(native.resumedSources.single).delete();
      await native.error('music-player');
      await waitUntil(() => p.handler.playbackState.value.errorMessage != null);

      expect(p.handler.mediaItem.value?.id, ape.id);
      expect(p.handler.queue.value, hasLength(2));
      expect(await File(ape.source).exists(), isTrue);
    },
  );

  test(
    'a late missing-file probe cannot remove a newer playback request',
    () async {
      final probing = Completer<void>();
      final result = Completer<FileAccessCheck>();
      final p = await player(
        avPlayer: false,
        fileAccess: (_) {
          probing.complete();
          return result.future;
        },
      );
      final first = await song('first.flac');
      final next = await song('next.flac');
      await p.handler.setQueueAndPlay([first, next]);
      await native.error('music-player');
      await probing.future;
      // Completion after the decoder error must wait for the existence check.
      await native.complete('music-player');
      expect(p.handler.mediaItem.value?.id, first.id);
      await p.handler.skipToNext();
      result.complete(const FileAccessMissing());
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(p.handler.mediaItem.value?.id, next.id);
      expect(p.handler.queue.value, hasLength(2));
      expect(native.resumedSources, [first.source, next.source]);
    },
  );

  test(
    'a recovered local file plays before considering a missing skip',
    () async {
      final gone = await song('gone.flac');
      final recovered = await song('recovered.flac');
      await File(gone.source).delete();
      native.sourceFailures.add(gone.source);
      final p = await player(
        avPlayer: false,
        recoverMissingFile: (path) async =>
            path == gone.source ? recovered.source : null,
      );
      await p.handler.setQueueAndPlay([gone, await song('next.flac')]);

      expect(p.handler.mediaItem.value?.id, gone.id);
      expect(native.resumedSources, [recovered.source]);
      expect(p.handler.playbackState.value.errorMessage, isNull);
      await native.error('music-player');
      await waitUntil(() => p.handler.playbackState.value.errorMessage != null);
      expect(p.handler.mediaItem.value?.id, gone.id);
      expect(p.handler.queue.value, hasLength(2));
    },
  );

  for (final status in [
    'missing',
    'found',
    'permission_denied',
    'provider_unavailable',
  ]) {
    test('Android SAF skips only confirmed absence: $status', () async {
      const source = 'content://example.documents/document/track.flac';
      final probes = <String>[];
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method != 'safStat') return null;
        final arguments = call.arguments as Map<Object?, Object?>;
        probes.add(arguments['uri']! as String);
        if (status == 'missing') return '{"exists":false}';
        if (status == 'found') return '{"exists":true}';
        throw PlatformException(code: status);
      });
      final p = await player(android: true, avPlayer: false);
      final next = await song('next.flac');
      await p.handler.setQueueAndPlay([
        PlayableMedia(
          id: 'saf-song',
          source: source,
          title: 'Song',
          artist: 'Artist',
        ),
        next,
      ]);
      if (status == 'missing') {
        await waitUntil(() => native.resumedSources.isNotEmpty);
        expect(native.resumedSources, [next.source]);
        expect(p.handler.playbackState.value.errorMessage, isNull);
      } else {
        expect(native.resumedSources, isEmpty);
        expect(p.handler.mediaItem.value?.id, 'saf-song');
        expect(
          p.handler.playbackState.value.processingState,
          AudioProcessingState.error,
        );
      }
      expect(probes, contains(source));
    });
  }

  test(
    'pausing during a missing-file check cancels automatic advancement',
    () async {
      final probing = Completer<void>();
      final result = Completer<String>();
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method != 'safStat') return null;
        if (!probing.isCompleted) probing.complete();
        return result.future;
      });
      final p = await player(android: true, avPlayer: false);
      final next = await song('next.flac');
      final opening = p.handler.setQueueAndPlay([
        PlayableMedia(
          id: 'saf-song',
          source: 'content://example.documents/document/gone.flac',
          title: 'Song',
          artist: 'Artist',
        ),
        next,
      ]);
      await probing.future;
      final pausing = p.handler.pause();
      result.complete('{"exists":false}');
      await Future.wait([opening, pausing]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(p.handler.mediaItem.value?.id, 'saf-song');
      expect(p.handler.playbackState.value.playing, isFalse);
      expect(p.handler.playbackState.value.errorMessage, isNull);
      expect(native.resumedSources, isEmpty);
    },
  );

  test(
    'mixed missing and unplayable songs share one failing repeat pass',
    () async {
      final songs = [
        await song('one.ape'),
        await song('missing.flac'),
        await song('three.wv'),
      ];
      await File(songs[1].source).delete();
      native.sourceFailures.addAll(songs.map((song) => song.source));
      final p = await player(convert: (_) async => false);
      await p.handler.setRepeatMode(AudioServiceRepeatMode.all);
      await p.handler.setQueueAndPlay(songs);
      await waitUntil(
        () =>
            p.handler.playbackState.value.processingState ==
            AudioProcessingState.error,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(p.notices, [
        (format: 'APE', skipped: true),
        (format: 'WavPack', skipped: false),
      ]);
      expect(p.handler.mediaItem.value?.id, 'three.wv');
      expect(native.resumedSources, isEmpty);
    },
  );

  test(
    'other engines do not copy or skip an existing unplayable file',
    () async {
      final ape = await song('one.ape');
      native.sourceFailures.add(ape.source);
      final p = await player(avPlayer: false);
      await p.handler.setQueueAndPlay([ape, await song('two.flac')]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(p.conversions, isEmpty);
      expect(p.notices, isEmpty);
      expect(p.handler.mediaItem.value?.id, 'one.ape');
      expect(
        p.handler.playbackState.value.processingState,
        AudioProcessingState.error,
      );
    },
  );

  group('Windows local playback', () {
    late FakeMpvEngine engine;
    const unsupported = (
      prefix: 'cplayer',
      text: 'Failed to recognize file format.',
    );

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      debugPlaybackEngineOverride = PlaybackEngine.mediaKit;
      MediaKitPlaybackDeck.debugAvailableOverride = true;
      engine = FakeMpvEngine()..openSampleRate = 48000;
      MediaKitPlaybackDeck.debugEngineFactory = () => engine;
    });

    tearDown(() {
      MediaKitPlaybackDeck.debugEngineFactory = null;
      MediaKitPlaybackDeck.debugAvailableOverride = null;
      debugPlaybackEngineOverride = null;
      debugDefaultTargetPlatformOverride = null;
    });

    Future<bool> decode(List<String> args) async {
      final header = Uint8List(42)..setRange(0, 4, 'fLaC'.codeUnits);
      header[24] = 1;
      await File(_output(args)).writeAsBytes(header);
      engine.openError = null;
      return true;
    }

    test(
      'a copied song keeps its original source and retries only once',
      () async {
        final track = await song('コピー #1 100%.aac');
        engine.openError = unsupported;
        final p = await player(avPlayer: false, convert: decode);
        await p.handler.setQueueAndPlay([track]);
        final args = p.conversions.single;
        expect(
          args,
          containsAllInOrder([
            '-protocol_whitelist',
            'file',
            '-i',
            track.source,
          ]),
        );
        final copy = _output(args);
        expect(engine.calls.where((c) => c.first == 'open'), [
          ['open', track.source],
          ['open', copy],
        ]);
        expect(p.handler.mediaItem.value?.extras?['source'], track.source);
        expect(p.handler.playbackState.value.playing, isTrue);
        expect(await File(track.source).readAsBytes(), [0]);
        expect(p.missing, isEmpty);
        expect(p.notices, isEmpty);
      },
    );

    test('a replay reuses the copy only until the song changes', () async {
      final track = await song('song.aac');
      final next = await song('next.mp3');
      final p = await player(avPlayer: false, convert: decode);
      engine.openError = unsupported;
      await p.handler.setQueueAndPlay([track, next]);
      final copy = _output(p.conversions.single);
      await p.handler.skipToNext();
      await p.handler.skipToPrevious();
      expect(engine.calls.where((c) => c.first == 'open').last, ['open', copy]);
      expect(p.conversions, hasLength(1));

      await p.handler.skipToNext();
      await File(track.source).writeAsBytes([1, 2]);
      await p.handler.skipToPrevious();
      expect(engine.calls.where((c) => c.first == 'open').last, [
        'open',
        track.source,
      ]);
      expect(await File(copy).exists(), isFalse);
      expect(p.handler.playbackState.value.playing, isTrue);
    });

    test(
      'a rejected temporary copy is discarded without a retry loop',
      () async {
        final track = await song('bad.aac');
        engine.openError = unsupported;
        final p = await player(
          avPlayer: false,
          convert: (args) async {
            await decode(args);
            engine.openError = unsupported;
            return true;
          },
        );
        await p.handler.setQueueAndPlay([track]);
        expect(engine.calls.where((c) => c.first == 'open'), hasLength(2));
        expect(await File(_output(p.conversions.single)).exists(), isFalse);
        expect(p.handler.mediaItem.value?.id, track.id);
        expect(
          p.handler.playbackState.value.errorMessage,
          noPlayableAudioMessage,
        );
        expect(p.missing, isEmpty);
      },
    );

    test(
      'a header-only file can be replaced and played without rescanning',
      () async {
        final track = await song('incomplete.m4a');
        engine.openSampleRate = null;
        engine.properties['eof-reached'] = 'yes';
        final p = await player(
          avPlayer: false,
          convert: (args) async {
            final empty = Uint8List(42)..setRange(0, 4, 'fLaC'.codeUnits);
            await File(_output(args)).writeAsBytes(empty);
            return true;
          },
        );
        await p.handler.setQueueAndPlay([track]);
        expect(
          p.handler.playbackState.value.errorMessage,
          noPlayableAudioMessage,
        );
        expect(p.missing, isEmpty);
        expect(await File(_output(p.conversions.single)).exists(), isFalse);
        expect(engine.calls.where((c) => c.first == 'play'), isEmpty);
        engine.openSampleRate = 48000;
        engine.properties['eof-reached'] = 'no';
        await File(track.source).writeAsBytes([1, 2]);
        await p.handler.play();
        expect(p.handler.playbackState.value.playing, isTrue);
        expect(p.handler.playbackState.value.errorMessage, isNull);
        expect(p.conversions, hasLength(1));
      },
    );

    test('an empty file and an output failure never start FFmpeg', () async {
      final empty = await song('empty.mp3');
      await File(empty.source).writeAsBytes([]);
      final p = await player(avPlayer: false);
      engine.openError = unsupported;
      await p.handler.setQueueAndPlay([empty]);
      expect(
        p.handler.playbackState.value.errorMessage,
        noPlayableAudioMessage,
      );
      engine.openError = (prefix: 'ao', text: 'Audio output failed');
      await p.handler.setQueueAndPlay([await song('valid.flac')]);
      expect(
        p.handler.playbackState.value.errorMessage,
        contains('Audio output'),
      );
      expect(p.conversions, isEmpty);
    });

    test('a stream with an unsupported format is never copied', () async {
      const track = PlayableMedia(
        id: 'remote',
        source: 'https://example.org/song.aac',
        title: 'Song',
        artist: 'Artist',
      );
      engine.openError = unsupported;
      final p = await player(avPlayer: false);
      await p.handler.setQueueAndPlay([track]);
      expect(engine.calls.where((c) => c.first == 'open').single, [
        'open',
        track.source,
      ]);
      expect(
        p.handler.playbackState.value.errorMessage,
        isNot(noPlayableAudioMessage),
      );
      expect(p.conversions, isEmpty);
    });

    test('gapless recovers a rejected song without skipping it', () async {
      engine.openDuration = const Duration(seconds: 10);
      final track = await song('second.aac');
      final p = await player(avPlayer: false, gapless: true, convert: decode);
      await p.handler.setQueueAndPlay([await song('first.flac'), track]);
      engine.position = const Duration(seconds: 2);
      await waitUntil(() => engine.queuedSource == track.source);
      engine.openError = unsupported;
      await engine.advance(started: false);
      engine.errorEvents.add(unsupported);
      await waitUntil(
        () => engine.calls.where((c) => c.first == 'play').length == 2,
      );
      expect(p.handler.mediaItem.value?.id, track.id);
      expect(engine.calls.where((c) => c.first == 'open').last, [
        'open',
        _output(p.conversions.single),
      ]);
      expect(p.handler.playbackState.value.errorMessage, isNull);
    });

    test('Next cancels the decoder before the next song starts', () async {
      final blocked = Completer<bool>();
      final p = await player(
        avPlayer: false,
        convert: (_) => blocked.future,
        cancel: () {
          engine.openError = null;
          blocked.complete(false);
        },
      );
      engine.openError = unsupported;
      final next = await song('next.flac');
      final first = p.handler.setQueueAndPlay([await song('copied.aac'), next]);
      await waitUntil(() => p.conversions.isNotEmpty);
      await p.handler.skipToNext();
      await first;
      expect(blocked.isCompleted, isTrue);
      expect(p.handler.mediaItem.value?.id, next.id);
      expect(p.handler.playbackState.value.playing, isTrue);
      expect(engine.calls.where((c) => c.first == 'play'), hasLength(1));
    }, timeout: const Timeout(Duration(seconds: 5)));
  });

  test('gapless playback prepares the next song from its copy', () async {
    final flac = await song('one.flac');
    final ape = await song('two.ape');
    native.sourceFailures.add(ape.source);
    final p = await player(gapless: true);
    await p.handler.setQueueAndPlay([flac, ape]);
    await waitUntil(() => p.handler.mediaItem.value?.duration != null);
    await p.handler.seek(const Duration(seconds: 45));
    await waitUntil(() => p.conversions.length == 1);
    final copy = _output(p.conversions.single);
    await waitUntil(
      () => native.live.any(
        (id) => id.startsWith('music-gapless-') && native.sources[id] == copy,
      ),
    );

    await native.complete('music-player');
    await waitUntil(() => p.handler.mediaItem.value?.id == 'two.ape');
    expect(native.resumedSources, [flac.source, copy]);
    expect(await File(copy).exists(), isTrue);
  });
}
