import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/song_sound_check.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/audio_analysis_models.dart';
import 'package:mornye/services/audio_analysis_runner.dart';
import 'package:mornye/services/hires_check_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/song_details/fact_tile.dart';
import 'package:mornye/widgets/song_details/song_sound.dart';
import 'package:mornye/widgets/song_details/song_verdict.dart';
import 'package:mornye/widgets/song_details/song_words.dart';
import 'package:mornye/widgets/song_details/sound_picture.dart';

AudioAnalysisData _data({double? cutoff}) => AudioAnalysisData(
  filePath: '/music/song.flac',
  fileSize: 10,
  sampleRate: 44100,
  channels: 2,
  bitsPerSample: 16,
  duration: 200,
  bitrate: 900,
  bitDepth: '16',
  dynamicRange: 9,
  peakAmplitude: -0.3,
  rmsLevel: -13,
  spectralCutoffHz: cutoff,
  totalSamples: 1,
);

Future<ui.Image> _image() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawPaint(ui.Paint()..color = const ui.Color(0xffffffff));
  return recorder.endRecording().toImage(8, 4);
}

/// Hands out each asked-for analysis when the test says so.
class _Runner extends AudioAnalysisRunner {
  final asked = <String, Completer<void>>{};

  @override
  Future<AudioAnalysisRunResult> runAnalysis(
    String filePath,
    bool Function() isCancelled, {
    String? sourcePath,
    void Function(ui.Image image)? onSpectrogram,
  }) async {
    final done = asked[filePath] = Completer<void>();
    await done.future;
    return AudioAnalysisRunResult(
      data: _data(cutoff: 20000),
      spectrogramImage: await _image(),
    );
  }
}

/// A check that is where the test says.
class _Shown extends SongSoundCheck {
  SoundMap? _map;
  AudioAnalysisData? _data;
  bool _working = false;

  void show({SoundMap? map, AudioAnalysisData? data, bool working = false}) {
    _map = map;
    _data = data;
    _working = working;
    notifyListeners();
  }

  @override
  SoundMap? get map => _map;
  @override
  AudioAnalysisData? get data => _data;
  @override
  bool get working => _working;
  @override
  bool get isDone => !_working && _data != null;
  @override
  bool get canCheck => true;
  @override
  bool get watched => true;
}

Future<void> _pump(WidgetTester tester, double width, Widget child) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('lyrics keep their times, or their plain lines without any', () {
    final timed = SongLyrics.parse('[00:01.00]One\n[00:03.50]Two', 'One\nTwo');
    expect(timed!.synced, isTrue);
    expect(timed.lines.last.time, const Duration(milliseconds: 3500));

    final plain = SongLyrics.parse('One\nTwo', 'One\nTwo');
    expect(plain!.synced, isFalse);
    expect([for (final line in plain.lines) line.text], ['One', 'Two']);
    expect(SongLyrics.parse(null, ' '), isNull);
  });

  testWidgets('a loud and a quiet song are both drawn mostly faint', (
    tester,
  ) async {
    for (final loudest in [255, 130]) {
      late SoundMap map;
      await tester.runAsync(() async {
        // Louder towards the low tones, at the foot of the picture.
        const width = 160, height = 100;
        final pixels = Uint8List(width * height * 4);
        for (var i = 0; i < width * height; i++) {
          final down = (i ~/ width + 1) / height;
          final shade = (loudest * down * down).round();
          pixels.setAll(i * 4, [shade, shade, shade, 255]);
        }
        final decoded = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          pixels,
          width,
          height,
          ui.PixelFormat.rgba8888,
          decoded.complete,
        );
        final image = await decoded.future;
        map = (await SoundMap.of(image))!;
        image.dispose();
      });

      final heard = map.levels.where((level) => level > 0).toList()..sort();
      expect(heard[heard.length ~/ 2], closeTo(0.11, 0.02));
      expect(heard.last, 1);
      expect(map.levels.first, 1, reason: 'the lowest tone is the loudest');
    }
  });

  test('a drawing with fewer dots averages the sound', () {
    final map = SoundMap(4, 2, Float32List.fromList([1, 0, 0, 0, 1, 1, 1, 1]));

    expect(map.levelsIn(2, 1), [0.25, 1]);
    expect(map.levelsIn(4, 2), map.levels);
  });

  test('a frequency is said without needless digits', () {
    expect(SongVerdict.frequency(20000), '20 kHz');
    expect(SongVerdict.frequency(17430), '17.4 kHz');
    expect(SongVerdict.reachOf(_data(), null), 22050);
    expect(SongVerdict.reachOf(_data(cutoff: 16000), null), 16000);
    expect(
      SongVerdict.reachOf(
        _data(cutoff: 16000),
        const HiResCheckResult(supported: true, cutoffFrequencyHz: 21000),
      ),
      21000,
    );
  });

  test('a compressed file is said to leave out only what it could hold', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    SongVerdict verdict(double? cutoff) => SongVerdict.of(
      l10n,
      data: _data(cutoff: cutoff),
      result: null,
      format: 'MP3',
      lossy: true,
    );

    expect(verdict(17000).title, 'Normal for MP3');
    expect(verdict(17000).body, 'MP3 leaves out what lies above 17 kHz.');
    // The file cannot hold more than this at 44.1 kHz.
    expect(verdict(null).title, 'Normal for MP3');
    expect(verdict(null).body, isNull);
    expect(verdict(9000).title, 'Nothing above 9 kHz');
  });

  testWidgets('buttons share a line while their words fit on it', (
    tester,
  ) async {
    const buttons = [
      RunButton(label: 'All of the numbers', onPressed: null),
      RunButton(label: 'Save', onPressed: null),
    ];
    double top(String label) => tester.getTopLeft(find.text(label)).dy;

    // The longer one takes more than its half.
    await _pump(tester, 380, const RunButtons(buttons: buttons));
    expect(top('Save'), top('All of the numbers'));
    await _pump(tester, 180, const RunButtons(buttons: buttons));
    expect(top('Save'), greaterThan(top('All of the numbers')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pill that goes quiet does so in steps', (tester) async {
    Future<Color> fill({required bool quiet}) async {
      await _pump(
        tester,
        300,
        Center(
          child: SongPill(
            label: quiet ? 'Checking' : 'Check',
            quiet: quiet,
            onPressed: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 40));
      return tester
          .widget<ExpressivePressable>(find.byType(ExpressivePressable))
          .color!;
    }

    final loud = await fill(quiet: false);
    final first = await fill(quiet: true);
    await tester.pumpAndSettle();
    final last = await fill(quiet: true);
    expect(first, isNot(loud));
    expect(first, isNot(last));
  });

  testWidgets('one drawing lasts from a check to the next', (tester) async {
    final check = _Shown();
    addTearDown(check.dispose);
    await _pump(
      tester,
      380,
      SingleChildScrollView(
        child: SongSoundSection(
          check: check,
          facts: const SongSoundFacts(
            title: '16-bit, 44.1 kHz',
            details: 'FLAC, 3:20',
            format: 'FLAC',
            length: '3:20',
            kiloHertz: 44.1,
            bitDepth: 16,
            lossy: false,
            path: '/music/song.flac',
            codecHint: null,
            exportName: 'song',
            songName: 'Song',
          ),
          actions: FactActions(copy: (_) {}, menu: (_, _, _) {}),
        ),
      ),
    );
    final drawing = tester.state(find.byType(SoundPicture));

    // The drawing comes before the numbers, and must not start over for them.
    check.show(map: SoundMap(1, 1, Float32List.fromList([1])), working: true);
    await tester.pump(const Duration(milliseconds: 40));
    check.show(map: check.map, data: _data(cutoff: 20000));
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.state(find.byType(SoundPicture)), same(drawing));
    await tester.pumpAndSettle();

    // It leaves the way it came.
    check.show(working: true);
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.state(find.byType(SoundPicture)), same(drawing));
    expect(tester.hasRunningAnimations, isTrue);
    check.show();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('the check of a song', () {
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    late Directory support;
    late _Runner runner;
    late SongSoundCheck check;

    setUp(() async {
      support = await Directory.systemTemp.createTemp('song-check-');
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        paths,
        (_) async => support.path,
      );
      runner = _Runner();
      check = SongSoundCheck(runner: runner);
    });
    tearDown(() async {
      check.dispose();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null);
      await support.delete(recursive: true);
    });

    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 200 && !ready(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('is kept for the next visit', () async {
      final song = File('${support.path}/song.flac')
        ..writeAsBytesSync(List.filled(10, 1));
      check.open(song.path);
      final running = check.check();
      await until(() => runner.asked.isNotEmpty);
      expect(check.working, isTrue);
      runner.asked[song.path]!.complete();
      await running;
      expect(check.isDone, isTrue);
      expect(check.watched, isTrue);

      final next = SongSoundCheck(runner: _Runner())..open(song.path);
      await until(() => next.isDone);
      expect(next.data!.spectralCutoffHz, 20000);
      expect(next.map, isNotNull);
      expect(next.watched, isFalse);
      next.dispose();
    });

    test('is offered at once and read back when the page stands', () async {
      final song = File('${support.path}/song.flac')
        ..writeAsBytesSync(List.filled(10, 1));
      check.open(song.path);
      final running = check.check();
      await until(() => runner.asked.isNotEmpty);
      runner.asked[song.path]!.complete();
      await running;

      final next = SongSoundCheck(runner: _Runner())
        ..open(song.path, ready: false);
      addTearDown(next.dispose);
      expect(next.canCheck, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(next.isDone, isFalse);

      next.open(song.path);
      await until(() => next.isDone);
      expect(next.data, isNotNull);
    });

    test('does not land on the song turned to meanwhile', () async {
      check.open('/music/first.flac');
      final running = check.check();
      await until(() => runner.asked.isNotEmpty);
      check.open('/music/second.flac');
      runner.asked['/music/first.flac']!.complete();
      await running;
      expect(check.data, isNull);
      expect(check.working, isFalse);
      expect(check.canCheck, isTrue);
    });

    test('is not offered for a file nobody can read', () {
      check.open('/music/album.cue#track01');
      expect(check.canCheck, isFalse);
      check.open(null);
      expect(check.canCheck, isFalse);
    });
  });
}
