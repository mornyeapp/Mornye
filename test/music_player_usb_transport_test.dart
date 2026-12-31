import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/services/direct_usb_handover.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/utils/logger.dart';

import 'support/music_player_automix_harness.dart';

const _until = waitUntil;

void main() {
  setUpMusicPlayerHarness();

  group('USB playback transport', () {
    const methods = MethodChannel('com.zarz.mornye/usb_pcm');
    const events = MethodChannel('com.zarz.mornye/usb_pcm/events');
    late AudioplayersPlaybackDeck deck;
    late List<String> usbCalls;
    late int token;
    late String? fallbackReason;
    late bool failResume;
    ({String command, String reason})? outputFailure;
    late bool fatal;
    late bool volumeBlocked;
    Map<String, dynamic>? statusReply;
    Completer<Map<String, dynamic>>? pendingStatus;
    Completer<Map<String, dynamic>>? pendingVolume;
    Map<String, dynamic>? hardwareVolume;
    const softwareLevel = {
      'deviceId': 34,
      'software': true,
      'available': true,
      'blocked': false,
      'minDb': -96.0,
      'maxDb': 0.0,
      'stepDb': 0.5,
      'currentDb': -48.0,
    };
    late String transport;
    late Map<dynamic, dynamic> prepareArguments;
    Completer<void>? pauseReply;
    Completer<Map<String, dynamic>>? prepareReply;
    var position = 0;

    Future<void> event(
      String name, {
      int? withToken,
      String? reason,
      int? count,
      int? queueDrains,
      Map<String, Object> more = const {},
    }) => native.messenger.handlePlatformMessage(
      events.name,
      const StandardMethodCodec().encodeSuccessEnvelope({
        'event': name,
        'token': withToken ?? token,
        'reason': ?reason,
        'count': ?count,
        'queueDrains': ?queueDrains,
        ...more,
      }),
      (_) {},
    );

    setUp(() {
      usbCalls = [];
      token = 0;
      fallbackReason = null;
      failResume = false;
      outputFailure = null;
      fatal = false;
      volumeBlocked = false;
      statusReply = null;
      pendingStatus = null;
      pendingVolume = null;
      hardwareVolume = null;
      transport = 'pcm';
      prepareArguments = {};
      pauseReply = null;
      prepareReply = null;
      position = 0;
      directUsbHandover.reset();
      native.messenger.setMockMethodCallHandler(events, (_) async => null);
      native.messenger.setMockMethodCallHandler(methods, (call) async {
        usbCalls.add(call.method);
        if (outputFailure case final failure?
            when failure.command == call.method) {
          throw PlatformException(
            code: 'aaudio_exclusive',
            details: failure.reason,
          );
        }
        switch (call.method) {
          case 'prepare':
            prepareArguments = call.arguments as Map;
            token = (call.arguments as Map)['token'] as int;
            if (prepareReply != null) return prepareReply!.future;
            if (fallbackReason != null) {
              return {'reason': fallbackReason, 'fatal': fatal};
            }
            return {
              'ready': true,
              'duration': 60000,
              'device': 'Test DAC',
              'sampleRate': 96000,
              'bitDepth': 24,
              'transport': transport,
              'driver': prepareArguments['direct'] == true
                  ? 'usb_direct'
                  : prepareArguments['dapExclusive'] == true
                  ? 'aaudio_shared'
                  : 'android',
              'volumeBlocked': volumeBlocked,
              if (hardwareVolume != null)
                'volume': {...hardwareVolume!, 'token': token},
            };
          case 'setSoftwareVolume':
            final args = call.arguments as Map;
            expect(args['deviceId'], 34);
            expect(args['token'], token);
            final on = args['enabled'] == true;
            hardwareVolume = on
                ? {...softwareLevel}
                : {
                    'deviceId': 34,
                    'software': false,
                    'available': false,
                    'blocked': true,
                  };
            return {
              'deviceId': 34,
              'software': on,
              'volume': {...hardwareVolume!, 'token': token},
            };
          case 'volume':
            expect((call.arguments as Map)['token'], token);
            expect(
              (call.arguments as Map)['software'] == true,
              hardwareVolume?['software'] == true,
            );
            if (pendingVolume != null) return pendingVolume!.future;
            return {
              ...hardwareVolume!,
              'token': token,
              'currentDb': (call.arguments as Map)['db'],
            };
          case 'position':
            return position;
          case 'status':
            return pendingStatus?.future ??
                statusReply ??
                {'token': token, 'reason': 'active'};
          case 'seek':
            position = (call.arguments as Map)['position'] as int;
          case 'resume':
            if (failResume) throw PlatformException(code: 'route_changed');
          case 'pause':
            await pauseReply?.future;
          case 'stop':
            if (prepareReply != null && !prepareReply!.isCompleted) {
              prepareReply!.complete({'reason': 'cancelled'});
            }
        }
        return null;
      });
      deck = AudioplayersPlaybackDeck(
        playerId: 'usb-test',
        nativeAvailable: true,
      );
    });

    test(
      'native status restores a stale display without restarting audio',
      () async {
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();
        usbAudioStatus.value = const UsbAudioStatus();
        final before = List<String>.of(usbCalls);
        await deck.refreshNativeStatus();
        expect(usbAudioStatus.value.reason, 'active');
        expect(usbAudioStatus.value.driver, 'usb_direct');
        expect(usbCalls, [...before, 'status']);
        expect(deck.state, PlaybackDeckState.playing);
      },
    );

    test(
      'native readiness does not claim active bit-perfect playback',
      () async {
        await deck.setFileSource('/one.flac', preferBitPerfect: true);
        statusReply = {'token': token, 'reason': 'ready'};
        await deck.refreshNativeStatus();
        expect(usbAudioStatus.value.reason, 'ready');
        expect(usbCalls, isNot(contains('resume')));
      },
    );

    test('a late status reply cannot change the new track status', () async {
      await deck.setFileSource('/one.flac', preferBitPerfect: true);
      final oldToken = token;
      pendingStatus = Completer<Map<String, dynamic>>();
      final refreshing = deck.refreshNativeStatus();
      await _until(() => usbCalls.contains('status'));
      await deck.setFileSource('/two.flac', preferBitPerfect: true);
      pendingStatus!.complete({'token': oldToken, 'reason': 'active'});
      await refreshing;
      expect(usbAudioStatus.value.reason, 'ready');
    });

    test('direct driver and DoP are explicit and passed to native', () async {
      await deck.setFileSource(
        '/one.dsf',
        preferBitPerfect: true,
        directUsb: true,
        allowDop: true,
      );
      expect(prepareArguments['direct'], isTrue);
      expect(prepareArguments['allowDop'], isTrue);
      expect(prepareArguments['maxSampleRate'], 0);
      expect(prepareArguments['ditherHighPass'], isFalse);
    });

    test('values set by hand reach the native output', () async {
      addTearDown(() => playbackOutputTuning.value = const OutputTuning());
      const tuning = OutputTuning(
        usbBits: 32,
        usbQueueMs: 5000,
        aaudioSharing: AAudioSharing.shared,
      );
      playbackOutputTuning.value = tuning;
      await deck.setFileSource('/one.flac', preferBitPerfect: true);
      expect(OutputTuning.fromJson(prepareArguments['tuning']), tuning);
    });

    test('the highest sample rate reaches the direct driver', () async {
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        directUsb: true,
        usbMaxSampleRate: 48000,
      );
      expect(prepareArguments['maxSampleRate'], 48000);
    });

    test('the dither type reaches the direct driver', () async {
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        directUsb: true,
        usbDitherHighPass: true,
      );
      expect(prepareArguments['ditherHighPass'], isTrue);
    });

    test('hardware volume changes the DAC, never PCM gain', () async {
      hardwareVolume = {
        'available': true,
        'minDb': -90.0,
        'maxDb': 0.0,
        'currentDb': -40.0,
      };
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        directUsb: true,
      );
      expect(usbHardwareVolume.value?.currentDb, -40);
      await setUsbHardwareVolume(0.5);
      expect(usbHardwareVolume.value?.currentDb, -45);
      expect(usbCalls, ['prepare', 'volume']);
      expect(native.calls.where((call) => call.$2 == 'setVolume'), isEmpty);
      await deck.stop();
      expect(usbHardwareVolume.value, isNull);
    });

    test('software volume can unblock a prepared fixed DAC safely', () async {
      volumeBlocked = true;
      hardwareVolume = {'deviceId': 34, 'available': false};
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        directUsb: true,
      );
      await expectLater(deck.resume(), throwsA(isA<UsbOutputUnavailable>()));
      final profile = UsbVolumeProfile(
        deviceId: 34,
        access: true,
        software: false,
        token: token,
      );
      expect(await profile.select(true), isNull);
      expect(usbAudioStatus.value.reason, 'ready');
      expect(usbHardwareVolume.value?.currentDb, -48);
      await deck.resume();
      expect(usbAudioStatus.value.reason, 'active');
      await setUsbHardwareVolume(0.504);
      expect(usbHardwareVolume.value?.currentDb, -47.5);
      await adjustUsbHardwareVolume(-1);
      expect(usbHardwareVolume.value?.currentDb, -48);
      expect(native.calls.where((call) => call.$2 == 'setVolume'), isEmpty);
      await deck.pause();
      expect(await profile.select(false), isNull);
      await expectLater(deck.resume(), throwsA(isA<UsbOutputUnavailable>()));
      expect(usbAudioStatus.value.reason, 'volume_unavailable');
      expect(usbCalls.where((name) => name == 'resume'), hasLength(1));
      await deck.stop();
      expect(await profile.select(true), 'route_changed');
    });

    test('a late hardware reply cannot undo software volume', () async {
      hardwareVolume = {'deviceId': 34, 'available': true, 'currentDb': -40.0};
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        directUsb: true,
      );
      final old = {...hardwareVolume!, 'token': token, 'currentDb': -30};
      pendingVolume = Completer<Map<String, dynamic>>();
      final setting = setUsbHardwareVolume(0.66);
      await _until(() => usbCalls.contains('volume'));
      final profile = UsbVolumeProfile(
        deviceId: 34,
        access: true,
        software: false,
        token: token,
      );
      expect(await profile.select(true), isNull);
      pendingVolume!.complete(old);
      await setting;
      expect(usbHardwareVolume.value?.software, isTrue);
      expect(usbHardwareVolume.value?.currentDb, -48);
      await deck.stop();
    });

    for (final (reason, path) in [
      ('software_volume_dsd', '/one.dsf'),
      ('software_volume_failed', '/one.flac'),
    ]) {
      test('$reason cannot start unattenuated playback', () async {
        fallbackReason = reason;
        fatal = true;
        await expectLater(
          deck.setFileSource(
            path,
            preferBitPerfect: true,
            directUsb: true,
            allowDop: true,
            allowFixedVolume: true,
          ),
          throwsA(isA<UsbOutputUnavailable>()),
        );
        expect(usbAudioStatus.value.reason, reason);
        expect(native.sources['usb-test'], isNull);
        expect(usbCalls, ['prepare']);
      });
    }

    test(
      'a volume reply arriving after unplug cannot take over a new DAC',
      () async {
        hardwareVolume = {
          'available': true,
          'minDb': -80,
          'maxDb': 0,
          'currentDb': -60,
        };
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        final oldToken = token;
        await deck.resume();
        pendingVolume = Completer<Map<String, dynamic>>();
        final adjusting = adjustUsbHardwareVolume(1);
        await _until(() => usbCalls.contains('volume'));
        await event('paused', reason: 'route_changed');
        await _until(() => deck.state == PlaybackDeckState.paused);
        expect(usbHardwareVolume.value, isNull);
        await adjustUsbHardwareVolume(1);
        expect(usbCalls.where((call) => call == 'volume'), hasLength(1));

        hardwareVolume = {...hardwareVolume!, 'currentDb': -20};
        await deck.setFileSource(
          '/two.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        expect(token, isNot(oldToken));
        pendingVolume!.complete({
          ...hardwareVolume!,
          'token': oldToken,
          'currentDb': -58,
        });
        await adjusting;
        expect(usbHardwareVolume.value?.token, token);
        expect(usbHardwareVolume.value?.currentDb, -20);
        pendingVolume = null;
        await adjustUsbHardwareVolume(-1);
        expect(usbHardwareVolume.value?.currentDb, -22);
        await deck.stop();
      },
    );

    test(
      'uncontrolled DAC is blocked without ordinary full-volume fallback',
      () async {
        volumeBlocked = true;
        hardwareVolume = {'available': false};
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await expectLater(deck.resume(), throwsA(isA<UsbOutputUnavailable>()));
        expect(usbCalls, ['prepare']);
        expect(usbAudioStatus.value.reason, 'volume_unavailable');
        expect(native.sources['usb-test'], isNull);
        await setUsbHardwareVolume(1);
        expect(usbCalls, ['prepare']);
      },
    );

    test(
      'AAudio exclusive and fixed volume require explicit options',
      () async {
        await deck.setFileSource(
          '/one.wav',
          preferBitPerfect: true,
          dapExclusive: true,
        );
        expect(prepareArguments['dapExclusive'], isTrue);
        expect(prepareArguments['allowFixedVolume'], isFalse);
        expect(prepareArguments['direct'], isFalse);
        fallbackReason = 'exclusive_unavailable';
        await deck.setFileSource(
          '/one.wav',
          preferBitPerfect: true,
          dapExclusive: true,
        );
        expect(usbAudioStatus.value.reason, 'exclusive_unavailable');
        expect(deck.isDirect, isFalse);
        expect(native.sources['usb-test'], '/one.wav');
      },
    );

    test(
      'changing tracks cancels a pending USB permission without fallback',
      () async {
        prepareReply = Completer<Map<String, dynamic>>();
        final preparing = deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await _until(() => usbCalls.contains('prepare'));
        await deck.cancelPreparation();
        await preparing;
        expect(usbCalls, ['prepare', 'stop']);
        expect(native.sources['usb-test'], isNull);
        expect(deck.isDirect, isFalse);
      },
    );

    test(
      'unsupported DSD never falls back through ordinary PCM output',
      () async {
        fallbackReason = 'dsd_unsupported';
        fatal = true;
        await expectLater(
          deck.setFileSource(
            '/one.dsf',
            preferBitPerfect: true,
            directUsb: true,
          ),
          throwsStateError,
        );
        expect(native.sources['usb-test'], isNull);
        expect(usbAudioStatus.value.reason, 'dsd_unsupported');
      },
    );

    test('failed first DSD start does not switch to normal playback', () async {
      transport = 'dop';
      await deck.setFileSource(
        '/one.dsf',
        preferBitPerfect: true,
        directUsb: true,
      );
      failResume = true;
      await expectLater(deck.resume(), throwsA(isA<UsbOutputUnavailable>()));
      expect(native.sources['usb-test'], isNull);
      expect(deck.needsSourceReload, isTrue);
    });

    test('failed first DoP start pauses without normal playback', () async {
      transport = 'dop';
      failResume = true;
      await deck.setFileSource(
        '/one.dsf',
        preferBitPerfect: true,
        allowDop: true,
      );
      await expectLater(deck.resume(), throwsA(isA<UsbDsdUnavailable>()));
      expect(deck.state, PlaybackDeckState.paused);
      expect(deck.needsSourceReload, isTrue);
      expect(usbAudioStatus.value.reason, 'dsd_unsupported');
      expect(native.sources['usb-test'], isNull);
      expect(native.playing, isEmpty);
      expect(usbCalls, ['prepare', 'resume']);
    });

    test('DSD without a DAC never loads a normal audio source', () async {
      fallbackReason = 'no_usb';
      await expectLater(
        deck.setFileSource(
          '/one.dsf',
          preferBitPerfect: true,
          directUsb: true,
          requiresDsd: true,
        ),
        throwsA(isA<UsbDsdUnavailable>()),
      );
      expect(native.sources['usb-test'], isNull);
    });

    group('an idle Direct USB DAC', () {
      const wait = Duration(milliseconds: 150);

      setUp(() {
        final usual = AudioplayersPlaybackDeck.usbIdleRelease;
        AudioplayersPlaybackDeck.usbIdleRelease = const Duration(
          milliseconds: 30,
        );
        addTearDown(() => AudioplayersPlaybackDeck.usbIdleRelease = usual);
      });

      test('is let go while paused, and play reloads the song', () async {
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();
        position = 42000;
        await deck.pause();
        expect(deck.needsSourceReload, isFalse);

        await _until(() => usbCalls.contains('endSession'));

        expect(deck.needsSourceReload, isTrue);
        expect(deck.state, PlaybackDeckState.paused);
        expect(usbAudioStatus.value.reason, 'ready');
        expect(directUsbHandover.holds, isFalse);
        expect(directUsbHandover.active, isTrue);
        // The song keeps its place without asking the closed output.
        position = 0;
        final calls = usbCalls.length;
        expect(await deck.getCurrentPosition(), const Duration(seconds: 42));
        await deck.seek(const Duration(seconds: 50));
        expect(await deck.getCurrentPosition(), const Duration(seconds: 50));
        expect(usbCalls, hasLength(calls));
        await expectLater(deck.resume(), throwsA(isA<UsbOutputUnavailable>()));
        expect(usbCalls, isNot(contains('seek')));
      });

      test('is kept by a song that plays on within the delay', () async {
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();
        await deck.pause();
        await deck.resume();

        await Future<void>.delayed(wait);

        expect(usbCalls, isNot(contains('endSession')));
        expect(deck.needsSourceReload, isFalse);
        expect(deck.state, PlaybackDeckState.playing);
      });

      test('is let go by a song prepared and never started', () async {
        position = 7000;
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );

        await _until(() => usbCalls.contains('endSession'));

        expect(deck.needsSourceReload, isTrue);
        expect(await deck.getCurrentPosition(), const Duration(seconds: 7));
      });

      test('is let go after the last song, which then restarts', () async {
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();
        position = 60000;
        await event('complete');

        await _until(() => usbCalls.contains('endSession'));

        expect(await deck.getCurrentPosition(), Duration.zero);
      });

      test('a new song ends the wait', () async {
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();
        await deck.pause();
        await deck.setFileSource(
          '/two.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();

        await Future<void>.delayed(wait);

        expect(usbCalls, isNot(contains('endSession')));
      });

      test('the Android mixer output is never let go', () async {
        await deck.setFileSource('/one.flac', preferBitPerfect: true);
        await deck.resume();
        await deck.pause();

        await Future<void>.delayed(wait);

        expect(usbCalls, isNot(contains('endSession')));
        expect(deck.needsSourceReload, isFalse);
      });
    });

    tearDown(() async {
      await deck.dispose();
      native.messenger.setMockMethodCallHandler(methods, null);
      native.messenger.setMockMethodCallHandler(events, null);
    });

    test(
      'verified route plays, pauses and seeks without software gain or rate changes',
      () async {
        await deck.setFileSource('/one.flac', preferBitPerfect: true);
        expect(usbAudioStatus.value.reason, 'ready');
        await deck.resume();
        await deck.setVolume(0.4);
        await deck.setPlaybackRate(1.1);
        expect(native.playing, isEmpty);
        expect(usbAudioStatus.value.reason, 'active');
        expect(usbAudioStatus.value.sampleRate, 96000);
        await deck.seek(const Duration(seconds: 21));
        expect(await deck.getCurrentPosition(), const Duration(seconds: 21));
        await deck.pause();
        expect(deck.state, PlaybackDeckState.paused);
        expect(usbCalls, ['prepare', 'resume', 'seek', 'position', 'pause']);
        expect(
          native.calls.where(
            (c) =>
                c.$1 == 'usb-test' &&
                ['setVolume', 'setPlaybackRate'].contains(c.$2),
          ),
          isEmpty,
        );
      },
    );

    test('direct playback asks for a position only on wanted ticks', () async {
      var wanted = false;
      deck.startPositionUpdates(
        const Duration(milliseconds: 10),
        wanted: () => wanted,
      );
      await deck.setFileSource('/one.flac', preferBitPerfect: true);
      await deck.resume();
      int reads() => usbCalls.where((call) => call == 'position').length;
      // Longer than the 200 ms the direct path once polled on regardless.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(reads(), 0);
      wanted = true;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      // Only the 10 ms interval reads this often.
      expect(reads(), greaterThanOrEqualTo(3));
      await deck.pause();
    });

    test('late pause reply does not pause a newly prepared source', () async {
      await deck.setFileSource('/one.flac', preferBitPerfect: true);
      await deck.resume();
      pauseReply = Completer<void>();
      final pausing = deck.pause();
      await _until(() => usbCalls.contains('pause'));
      await deck.setFileSource('/two.flac', preferBitPerfect: true);
      await deck.resume();
      pauseReply!.complete();
      await pausing;
      expect(deck.state, PlaybackDeckState.playing);
      expect(usbAudioStatus.value.reason, 'active');
    });

    test('missing support falls back without reporting bit-perfect', () async {
      fallbackReason = 'no_usb';
      await deck.setFileSource('/one.flac', preferBitPerfect: true);
      await deck.resume();
      expect(deck.isDirect, isFalse);
      expect(native.playing, {'usb-test'});
      expect(usbAudioStatus.value.reason, 'no_usb');
    });

    test('a specific native failure keeps its reason and format', () async {
      prepareReply = Completer()
        ..complete({
          'reason': 'format_unsupported',
          'detail': 'ALAC 32-bit 96000 Hz 2ch: cannot be decoded exactly',
          'codec': 'ALAC',
          'lossy': false,
          'sampleRate': 96000,
          'sourceBitDepth': 32,
          'channels': 2,
        });
      await deck.setFileSource(
        '/one.m4a',
        preferBitPerfect: true,
        directUsb: true,
      );
      await deck.resume();
      expect(deck.isDirect, isFalse);
      expect(native.playing, {'usb-test'});
      final status = usbAudioStatus.value;
      expect(status.reason, 'format_unsupported');
      expect(status.codec, 'ALAC');
      expect(status.sourceBitDepth, 32);
      expect(status.sampleRate, 96000);
      expect(status.channels, 2);
      expect(status.lossy, isFalse);
    });

    test('a decoded lossy source stays marked lossy while active', () async {
      prepareReply = Completer()
        ..complete({
          'ready': true,
          'duration': 60000,
          'device': 'Test DAC',
          'sampleRate': 44100,
          'bitDepth': 24,
          'sourceBitDepth': 0,
          'codec': 'AAC',
          'lossy': true,
          'transport': 'pcm',
          'driver': 'usb_direct',
          'volumeBlocked': false,
        });
      await deck.setFileSource(
        '/one.m4a',
        preferBitPerfect: true,
        directUsb: true,
      );
      await deck.resume();
      expect(usbAudioStatus.value.reason, 'active');
      expect(usbAudioStatus.value.codec, 'AAC');
      expect(usbAudioStatus.value.lossy, isTrue);
    });

    test('a decode failure pauses with its own reason', () async {
      await deck.setFileSource(
        '/one.m4a',
        preferBitPerfect: true,
        directUsb: true,
      );
      await deck.resume();
      await event('paused', reason: 'decode_failed');
      await _until(() => deck.state == PlaybackDeckState.paused);
      expect(native.playing, isEmpty);
      expect(usbAudioStatus.value.reason, 'decode_failed');
    });

    test(
      'AAudio decoder failures reach the handler for safe reopening',
      () async {
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          dapExclusive: true,
        );
        await deck.resume();
        final failure = expectLater(
          deck.onPlayerStateChanged,
          emitsError(isA<HiResPlaybackFailure>()),
        );
        await event('paused', reason: 'decode_failed');
        await failure;
        expect(deck.state, PlaybackDeckState.paused);
        final before = List<String>.of(usbCalls);
        usbAudioStatus.value = const UsbAudioStatus();
        statusReply = {'token': token, 'reason': 'decode_failed'};
        await deck.refreshNativeStatus();
        expect(usbCalls, [...before, 'status']);
        expect(usbAudioStatus.value.reason, 'decode_failed');
        expect(native.sources['usb-test'], isNull);
      },
    );

    for (final command in ['seek', 'resume']) {
      test(
        'a failed AAudio decoder during $command allows reopening',
        () async {
          await deck.setFileSource(
            '/one.flac',
            preferBitPerfect: true,
            dapExclusive: true,
          );
          await deck.resume();
          if (command == 'resume') await deck.pause();
          outputFailure = (command: command, reason: 'decode_failed');
          await expectLater(
            command == 'resume'
                ? deck.resume()
                : deck.seek(const Duration(seconds: 56)),
            throwsA(isA<HiResPlaybackFailure>()),
          );
          expect(deck.needsSourceReload, isFalse);
          expect(usbAudioStatus.value.reason, 'decode_failed');
          expect(native.sources['usb-test'], isNull);
        },
      );
    }

    test('a rejected AAudio start never reuses a released lease', () async {
      await deck.setFileSource(
        '/proc/self/fd/42',
        preferBitPerfect: true,
        dapExclusive: true,
      );
      failResume = true;
      await expectLater(deck.resume(), throwsA(isA<HiResPlaybackFailure>()));
      expect(native.sources['usb-test'], isNull);
    });

    test('an AAudio route loss never switches to the speaker', () async {
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        dapExclusive: true,
      );
      await event('paused', reason: 'route_changed');
      await _until(() => deck.needsSourceReload);
      await expectLater(deck.resume(), throwsA(isA<PlatformException>()));
      expect(deck.state, PlaybackDeckState.paused);
      expect(usbAudioStatus.value.reason, 'route_changed');
      expect(native.sources['usb-test'], isNull);
    });

    test('AAudio can report unplugging before the first route event', () async {
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        dapExclusive: true,
      );
      outputFailure = (command: 'resume', reason: 'route_changed');
      await expectLater(deck.resume(), throwsA(isA<PlatformException>()));
      expect(deck.needsSourceReload, isTrue);
      expect(deck.state, PlaybackDeckState.paused);
      expect(usbAudioStatus.value.reason, 'route_changed');
      expect(native.playing, isEmpty);
      expect(native.sources['usb-test'], isNull);
    });

    group('the Direct USB hold on the DAC', () {
      test('starts with the load, and a refusal ends it', () async {
        prepareReply = Completer();
        final loading = deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await _until(() => usbCalls.contains('prepare'));
        expect(directUsbHandover.holds, isTrue);
        prepareReply!.complete({'reason': 'unsupported'});
        await loading;
        expect(directUsbHandover.holds, isFalse);
        expect(directUsbHandover.active, isTrue);
      });

      test('ends when a pause cancels the load', () async {
        prepareReply = Completer();
        final loading = deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await _until(() => usbCalls.contains('prepare'));
        await deck.cancelPreparation();
        await loading;
        expect(directUsbHandover.holds, isFalse);
      });

      test('lasts while the song plays and ends when it stops', () async {
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();
        expect(directUsbHandover.holds, isTrue);
        await deck.stop();
        expect(directUsbHandover.holds, isFalse);
        expect(directUsbHandover.active, isTrue);
        final later = DateTime.now().add(DirectUsbHandover.settle);
        directUsbHandover.now = () => later;
        expect(directUsbHandover.active, isFalse);
      });

      test('ends when the output fails', () async {
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();
        await event('paused', reason: 'route_changed');
        await _until(() => deck.state == PlaybackDeckState.paused);
        expect(directUsbHandover.holds, isFalse);
      });

      test('never starts on the Android mixer', () async {
        await deck.setFileSource('/one.flac', preferBitPerfect: true);
        await deck.resume();
        expect(directUsbHandover.holds, isFalse);
        expect(directUsbHandover.active, isFalse);
      });
    });

    test('lost transfers are short gaps, so the song keeps playing', () async {
      await deck.setFileSource('/one.flac', preferBitPerfect: true);
      await deck.resume();
      final status = usbAudioStatus.value;
      await event('dropouts', count: 1);
      await pumpEventQueue();
      expect(deck.state, PlaybackDeckState.playing);
      expect(deck.needsSourceReload, isFalse);
      expect(usbAudioStatus.value, same(status));
    });

    test(
      'a late USB refill is logged even if every transfer succeeded',
      () async {
        final logging = LogBuffer.loggingEnabled;
        LogBuffer.loggingEnabled = true;
        addTearDown(() => LogBuffer.loggingEnabled = logging);
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await deck.resume();
        await event('dropouts', count: 0, queueDrains: 2);
        await pumpEventQueue();
        final entry = LogBuffer().entries.lastWhere(
          (e) => e.tag == 'AudioOutput',
        );
        expect(entry.message, contains('0 USB transfers lost'));
        expect(entry.message, contains('USB queue drains=2'));
        expect(deck.state, PlaybackDeckState.playing);
        expect(directUsbHandover.holds, isTrue);
      },
    );

    test('a restarted USB queue is logged and the song plays on', () async {
      final logging = LogBuffer.loggingEnabled;
      LogBuffer.loggingEnabled = true;
      addTearDown(() => LogBuffer.loggingEnabled = logging);
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        directUsb: true,
      );
      await deck.resume();
      await event(
        'dropouts',
        count: 8,
        queueDrains: 0,
        more: {'restarts': 1, 'queueMs': 28, 'trouble': 'transfers stopped'},
      );
      await pumpEventQueue();
      final entry = LogBuffer().entries.lastWhere(
        (e) => e.tag == 'AudioOutput',
      );
      expect(
        entry.message,
        contains('restarts=1, queue=28 ms (transfers stopped)'),
      );
      expect(deck.state, PlaybackDeckState.playing);
    });

    test('a pause of the USB driver says why and keeps saying it', () async {
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        directUsb: true,
      );
      await deck.resume();
      await event(
        'paused',
        reason: 'route_changed',
        more: {'detail': 'USB device disconnected'},
      );
      await _until(() => deck.state == PlaybackDeckState.paused);
      final status = usbAudioStatus.value;
      expect(status.detail, 'USB device disconnected');
      await event('paused', reason: 'route_changed');
      await pumpEventQueue();
      expect(usbAudioStatus.value, same(status));
    });

    test('unverified route falls back before starting USB audio', () async {
      failResume = true;
      await deck.setFileSource('/one.flac', preferBitPerfect: true);
      await deck.resume();
      expect(deck.isDirect, isFalse);
      expect(native.sources['usb-test'], '/one.flac');
      expect(native.playing, {'usb-test'});
      expect(usbAudioStatus.value.reason, 'unsupported');
    });

    test('AAudio first start fallback keeps the gain and position', () async {
      failResume = true;
      await deck.setVolume(0.25);
      await deck.setFileSource(
        '/one.flac',
        preferBitPerfect: true,
        dapExclusive: true,
      );
      await deck.seek(const Duration(seconds: 56));
      await deck.resume();
      expect(native.sources['usb-test'], '/one.flac');
      expect(native.lastVolume('usb-test'), closeTo(0.25, 0.001));
      expect(native.positions['usb-test'], 56000);
      expect(native.playing, {'usb-test'});
      expect(deck.isDirect, isFalse);
      expect(usbAudioStatus.value.reason, 'unsupported');
    });

    test(
      'direct USB failure before first sound never redirects to speaker',
      () async {
        failResume = true;
        await deck.setFileSource(
          '/one.flac',
          preferBitPerfect: true,
          directUsb: true,
        );
        await expectLater(deck.resume(), throwsA(isA<UsbOutputUnavailable>()));
        expect(native.sources['usb-test'], isNull);
        expect(native.playing, isEmpty);
        expect(deck.state, PlaybackDeckState.paused);
        expect(deck.needsSourceReload, isTrue);
        expect(usbAudioStatus.value.reason, 'route_changed');
      },
    );

    test(
      'route loss pauses and never starts the speaker automatically',
      () async {
        await deck.setFileSource('/one.flac', preferBitPerfect: true);
        await deck.resume();
        var statusChanges = 0;
        void onStatusChanged() => statusChanges++;
        usbAudioStatus.addListener(onStatusChanged);
        addTearDown(() => usbAudioStatus.removeListener(onStatusChanged));
        await event('paused');
        await _until(() => deck.state == PlaybackDeckState.paused);
        expect(native.playing, isEmpty);
        expect(usbAudioStatus.value.reason, 'route_changed');
        expect(statusChanges, 1);
        position = 19000;
        expect(deck.needsSourceReload, isTrue);
        await expectLater(deck.resume(), throwsA(isA<PlatformException>()));
        expect(native.playing, isEmpty);
        expect(deck.state, PlaybackDeckState.paused);
        expect(statusChanges, 1);
        expect(await deck.getCurrentPosition(), const Duration(seconds: 19));
      },
    );

    test(
      'events from an old song cannot pause or complete the new song',
      () async {
        await deck.setFileSource('/one.flac', preferBitPerfect: true);
        final oldToken = token;
        await deck.setFileSource('/two.flac', preferBitPerfect: true);
        await deck.resume();
        var completed = 0;
        final subscription = deck.onPlayerComplete.listen((_) => completed++);
        await event('complete', withToken: oldToken);
        await event('paused', withToken: oldToken);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(deck.state, PlaybackDeckState.playing);
        expect(completed, 0);
        await event('complete');
        await _until(() => completed == 1);
        expect(deck.state, PlaybackDeckState.completed);
        await subscription.cancel();
      },
    );
  });

  test('the ordinary output reads a position on wanted ticks and after '
      'a seek', () async {
    final deck = AudioplayersPlaybackDeck(playerId: 'ticks');
    try {
      var wanted = false;
      deck.startPositionUpdates(
        const Duration(milliseconds: 10),
        wanted: () => wanted,
      );
      int reads() => native.calls
          .where(
            (call) => call.$1 == 'ticks' && call.$2 == 'getCurrentPosition',
          )
          .length;
      await deck.setFileSource('/ticks.flac');
      await deck.resume();
      final loaded = reads();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(reads(), loaded);
      await deck.seek(const Duration(seconds: 5));
      expect(reads(), loaded + 1);
      wanted = true;
      await _until(() => reads() > loaded + 2);
      await deck.pause();
    } finally {
      await deck.dispose();
    }
  });

  test('slow ordinary position queries do not overlap timer ticks', () async {
    final deck = AudioplayersPlaybackDeck(playerId: 'slow-ticks');
    final reply = Completer<int?>();
    try {
      deck.startPositionUpdates(const Duration(milliseconds: 10));
      await deck.setFileSource('/ticks.flac');
      await deck.resume();
      await Future<void>.delayed(Duration.zero);
      native.calls.clear();
      native.positionReplies['slow-ticks'] = reply;
      int reads() => native.calls
          .where(
            (call) =>
                call.$1 == 'slow-ticks' && call.$2 == 'getCurrentPosition',
          )
          .length;
      await _until(() => reads() != 0);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(reads(), 1);
      native.positionReplies.remove('slow-ticks');
      reply.complete(1000);
      await _until(() => reads() > 1);
      await deck.pause();
    } finally {
      native.positionReplies.remove('slow-ticks');
      if (!reply.isCompleted) reply.complete(null);
      await deck.dispose();
    }
  });

  for (final dispose in [false, true]) {
    test('a late position reply is ignored after the updater is '
        '${dispose ? 'disposed' : 'replaced'}', () async {
      const id = 'retired-ticks';
      final deck = AudioplayersPlaybackDeck(playerId: id);
      final reply = Completer<int?>();
      var disposed = false;
      final positions = <Duration>[];
      final subscription = deck.onPositionChanged.listen(positions.add);
      try {
        deck.startPositionUpdates(const Duration(milliseconds: 10));
        await deck.setFileSource('/ticks.flac');
        await deck.resume();
        await Future<void>.delayed(Duration.zero);
        native.calls.clear();
        native.positionReplies[id] = reply;
        await _until(
          () => native.calls.any(
            (call) => call.$1 == id && call.$2 == 'getCurrentPosition',
          ),
        );
        native.positionReplies.remove(id);
        if (dispose) {
          await deck.dispose();
          disposed = true;
        } else {
          deck.startPositionUpdates(
            const Duration(milliseconds: 10),
            wanted: () => false,
          );
        }
        positions.clear();
        reply.complete(1000);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(positions, isEmpty);
      } finally {
        native.positionReplies.remove(id);
        if (!reply.isCompleted) reply.complete(null);
        if (!disposed) await deck.dispose();
        await subscription.cancel();
      }
    });
  }
}
