import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/headphone_correction.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/services/headphones/autoeq_directory.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/media_kit_audio_filters.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _list = '''
# Index
This is a list of all equalization profiles.

- [Acme HP-1](./Third/over-ear/Acme%20HP-1) by Third
- [Acme HP-1](./crinacle/711%20in-ear/Acme%20HP-1) by crinacle on 711
- [Acme HP-1](./oratory1990/over-ear/Acme%20HP-1) by oratory1990
- [Acme HP-1](./crinacle/GRAS%2043AG-7%20over-ear/Acme%20HP-1) by crinacle on GRAS 43AG-7
- [Acme HP-1 Pro (noise off)](./oratory1990/over-ear/x) by oratory1990
- [ACME Pods 2](./oratory1990/in-ear/ACME%20Pods%202) by oratory1990
- [Zeta HP-1](./oratory1990/over-ear/Zeta%20HP-1) by oratory1990
- [Bad](./../../secret) by nobody
''';

const _profile = '''
Preamp: -6.2 dB
Filter 1: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.70
Filter 2: ON PK Fc 3200 Hz Gain -4.4 dB Q 2.60
Filter 3: ON HSC Fc 10000 Hz Gain 3 dB Q 0.70
''';

const _filters = [
  EqualizerFilter(
    type: EqualizerFilterType.lowShelf,
    frequency: 105,
    gain: 5.5,
    q: .7,
  ),
  EqualizerFilter(frequency: 3200, gain: -4.4, q: 2.6),
  EqualizerFilter(
    type: EqualizerFilterType.highShelf,
    frequency: 10000,
    gain: 3,
    q: .7,
  ),
];

const _pair = HeadphoneCorrection(
  model: 'Acme HP-1',
  path: 'oratory1990/over-ear/Acme%20HP-1',
  source: 'oratory1990',
  filters: _filters,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sound', () {
    const own = EqualizerSettings(
      enabled: true,
      gains: [6, 5, 3, 1, 0, 0, 0, 0, 0, 0],
    );
    final both = own.copyWith(correction: _filters);

    test('stays out of what is saved and shared', () {
      expect(both.toJson(), own.toJson());
      expect(EqualizerSettings.fromJson(both.toJson()).correction, isEmpty);
    });

    test('gets room for the two curves together', () {
      expect(own.headroom, 6);
      // Both boosts lie in the bass and add up.
      expect(both.headroom, greaterThan(10.5));
      expect(both.headroom, lessThan(12));
      // Without automatic headroom the correction still makes its own room.
      final manual = both.copyWith(autoHeadroom: false);
      expect(manual.headroom, closeTo(5.5, .3));
      expect(own.copyWith(autoHeadroom: false).headroom, 0);
    });

    test('plays beside the bands, or after the filters', () {
      final graphic = both.toNative();
      expect(graphic['gains'], own.effectiveGains);
      expect(graphic['filters'], hasLength(3));
      expect(
        (graphic['filters']! as List).first,
        containsPair('type', 'lowshelf'),
      );
      final parametric = both
          .copyWith(parametric: true, filters: const [EqualizerFilter(gain: 2)])
          .toNative();
      expect(parametric['gains'], everyElement(0));
      expect(parametric['filters'], hasLength(4));
      expect((parametric['filters']! as List).first, containsPair('gain', 2));
    });

    test('becomes part of 31 bands for an engine without filters', () {
      final native = both.toNative(bandsOnly: true);
      final gains = native['gains'] as List<double>;
      final centers = native['frequencies'] as List<double>;
      expect(native['filters'], isNull);
      expect(gains, hasLength(31));
      expect(native['inputGain'], both.inputGain);
      for (final (i, hz) in centers.indexed) {
        expect(
          gains[i],
          closeTo(both.responseAt(hz) + both.correctionAt(hz), .7),
          reason: '$hz Hz',
        );
      }
      // Nothing changes for such an engine without a correction.
      expect(own.toNative(bandsOnly: true), own.toNative());
    });

    test('keeps its shape as peaks alone', () {
      final peaks = EqualizerSettings.asPeaks(_filters);
      expect(
        peaks.every((filter) => filter.type == EqualizerFilterType.peak),
        isTrue,
      );
      final hz = [
        for (var i = 0; i < 90; i++) 25.0 * math.pow(2, i / 10).toDouble(),
      ];
      final wanted = EqualizerSettings.sampleFilters(_filters, hz);
      final got = EqualizerSettings.sampleFilters(peaks, hz);
      for (var i = 0; i < hz.length; i++) {
        expect(got[i], closeTo(wanted[i], .4), reason: '${hz[i]} Hz');
      }
    });

    test('is in the libmpv graph, with peaks where shelves are missing', () {
      final chain = MpvAudioFilterChain.fromEqualizer(both);
      expect(chain.spec, contains('lowshelf@headphones0=f=105:t=q:w=0.7'));
      expect(chain.spec, contains('equalizer@headphones1=f=3200'));
      expect(chain.spec, contains('equalizer@band9'));
      final reduced = MpvAudioFilterChain.fromEqualizer(
        both,
        unavailable: MpvAudioFilterChain.optionalFilters,
      );
      expect(reduced.spec, isNot(contains('shelf')));
      expect(reduced.spec, contains('equalizer@headphones0=f=3200'));
      expect(reduced.spec, contains('equalizer@headphones8'));
    });

    test('a comparison plays flat at about the same loudness', () {
      final without = both.bypassed;
      expect(without.enabled, isTrue);
      expect(without.responseAt(60), 0);
      expect(without.correctionAt(60), 0);
      expect(without.toNative()['filters'], hasLength(3));
      expect(without.inputGain, lessThanOrEqualTo(0));
      expect(without.inputGain, closeTo(both.inputGain + .4, 1.5));
    });
  });

  group('directory', () {
    late Directory folder;
    setUp(() async => folder = await Directory.systemTemp.createTemp('heads'));
    tearDown(() => folder.delete(recursive: true));

    test('lists every model once, the most trusted measurement first', () {
      final index = HeadphoneIndex.parse(_list);
      expect(
        [for (final model in index.models) model.name],
        ['Acme HP-1', 'Acme HP-1 Pro (noise off)', 'ACME Pods 2', 'Zeta HP-1'],
      );
      final model = index.models.first;
      expect(
        [for (final profile in model.profiles) profile.source],
        ['oratory1990', 'crinacle', 'Third'],
      );
      // The better of two rigs of one person stands for both.
      expect(model.profiles[1].path, contains('GRAS'));
      expect(model.overEar, isTrue);
      expect(index.models[2].overEar, isFalse);
    });

    test('finds a model by any of its words', () {
      final index = HeadphoneIndex.parse(_list);
      List<String> search(String query) => [
        for (final model in index.search(query)) model.name,
      ];
      expect(search('hp1 acme'), ['Acme HP-1', 'Acme HP-1 Pro (noise off)']);
      expect(search('hp-1'), hasLength(3));
      expect(search('zeta hp1'), ['Zeta HP-1']);
      expect(search('nothing'), isEmpty);
      expect(search('  '), hasLength(4));
    });

    test('knows a device by the name it gives itself', () {
      final index = HeadphoneIndex.parse(_list);
      expect(index.matching('Acme HP-1')?.name, 'Acme HP-1');
      expect(index.matching('Pods 2')?.name, 'ACME Pods 2');
      expect(index.matching("Sam's Pods 2"), isNull);
      expect(index.matching('HP-1 Pro')?.name, 'Acme HP-1 Pro (noise off)');
      expect(index.matching('Headphones'), isNull);
      expect(index.matching('Car'), isNull);
      expect(index.matching('Living room'), isNull);
    });

    test(
      'keeps the list for the next start and a profile for the visit',
      () async {
        final asked = <Uri>[];
        final client = MockClient((request) async {
          asked.add(request.url);
          expect(request.url.query, isEmpty);
          return http.Response(
            request.url.path.endsWith('INDEX.md') ? _list : _profile,
            200,
          );
        });
        final first = AutoEqDirectory(
          client: client,
          directory: () async => folder,
        );
        final index = await first.index();
        final model = index.models.first;
        final correction = await first.correction(model, model.profiles.first);
        expect(correction.model, 'Acme HP-1');
        expect(correction.filters, _filters);
        await first.correction(model, model.profiles.first);
        expect(asked, hasLength(2));
        expect(
          asked.last.path,
          endsWith(
            'results/oratory1990/over-ear/Acme%20HP-1/'
            'Acme%20HP-1%20ParametricEQ.txt',
          ),
        );

        final offline = AutoEqDirectory(
          client: MockClient((_) async => throw const SocketException('none')),
          directory: () async => folder,
        );
        expect((await offline.index()).models, hasLength(4));
        await expectLater(
          offline.correction(model, model.profiles.first),
          throwsA(
            isA<AutoEqException>().having(
              (error) => error.failure,
              'failure',
              AutoEqFailure.offline,
            ),
          ),
        );
      },
    );

    test('says what went wrong and can be asked again', () async {
      var answer = http.Response('gone', 404);
      final directory = AutoEqDirectory(
        client: MockClient((_) async => answer),
        directory: () async => folder,
      );
      final failed = throwsA(
        isA<AutoEqException>().having(
          (error) => error.failure,
          'failure',
          AutoEqFailure.unavailable,
        ),
      );
      await expectLater(directory.index(), failed);
      answer = http.Response('no list here', 200);
      await expectLater(directory.index(), failed);
      answer = http.Response(_list, 200);
      expect((await directory.index()).models, hasLength(4));
    });
  });

  group('kept with the output', () {
    late ValueNotifier<LyricsOutput?> source;
    late ProviderContainer container;

    Future<EqualizerController> start({
      Map<String, Object> saved = const {},
      LyricsOutput? output = const LyricsOutput('bluetooth', 'HP-1'),
    }) async {
      SharedPreferences.setMockInitialValues(saved);
      source = ValueNotifier(output);
      container = ProviderContainer(
        overrides: [lyricsOutputSourceProvider.overrideWithValue(source)],
      );
      addTearDown(container.dispose);
      final controller = container.read(equalizerProvider.notifier);
      await controller.ensureLoaded();
      return controller;
    }

    test('comes and goes with the headphones and turns the sound on', () async {
      final controller = await start();
      expect(playbackEqualizer.value.enabled, isFalse);
      controller.setHeadphones(_pair);
      final playing = playbackEqualizer.value;
      expect(playing.enabled, isTrue);
      expect(playing.correction, _filters);
      expect(container.read(equalizerProvider).settings.correction, isEmpty);

      source.value = const LyricsOutput('speaker');
      expect(playbackEqualizer.value.correction, isEmpty);
      expect(container.read(equalizerProvider).headphonesKey, isNull);
      controller.setHeadphones(_pair);
      expect(playbackEqualizer.value.correction, isEmpty);

      source.value = const LyricsOutput('bluetooth_le', 'HP-1');
      expect(playbackEqualizer.value.correction, _filters);
    });

    test('rests while switched off and is saved', () async {
      final controller = await start();
      controller
        ..setHeadphones(_pair)
        ..setHeadphonesEnabled(false);
      expect(playbackEqualizer.value.correction, isEmpty);
      expect(container.read(equalizerProvider).correction?.enabled, isFalse);
      controller.setHeadphonesEnabled(true);
      await Future<void>.delayed(const Duration(milliseconds: 420));
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(EqualizerController.headphonesStorageKey);
      expect(decodeHeadphoneCorrections(stored).keys, ['bluetooth:hp-1']);
      container.dispose();

      await start(saved: {EqualizerController.headphonesStorageKey: stored!});
      final correction = container.read(equalizerProvider).correction!;
      expect(correction.model, 'Acme HP-1');
      expect(correction.filters, _filters);
      expect(playbackEqualizer.value.correction, _filters);
    });

    test('is one for all outputs of a computer', () async {
      final controller = await start(output: null);
      controller.setHeadphones(_pair);
      expect(playbackEqualizer.value.correction, _filters);
      controller.setHeadphones(null);
      expect(playbackEqualizer.value.correction, isEmpty);
    });

    test('is not in a preset, and a comparison changes nothing', () async {
      final controller = await start();
      controller
        ..setHeadphones(_pair)
        ..savePreset('Mine');
      expect(
        container.read(equalizerProvider).presets.single.settings.correction,
        isEmpty,
      );
      final before = playbackEqualizer.value;
      controller.compare(true);
      expect(playbackEqualizer.value.correctionAt(105), 0);
      controller.compare(false);
      expect(playbackEqualizer.value.correction, _filters);
      expect(playbackEqualizer.value.toJson(), before.toJson());
    });

    test('a damaged entry is left out', () {
      final both = encodeHeadphoneCorrections({'a': _pair});
      expect(decodeHeadphoneCorrections(both).keys, ['a']);
      expect(decodeHeadphoneCorrections('{"a":{"model":"x"}}'), isEmpty);
      expect(decodeHeadphoneCorrections('nonsense'), isEmpty);
      expect(decodeHeadphoneCorrections(null), isEmpty);
    });
  });
}
