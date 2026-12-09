import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/ffmpeg_models.dart';
import 'package:mornye/services/ffmpeg_probe.dart';
import 'package:mornye/services/link/features/link_upload_transcode.dart';
import 'package:mornye/services/link/link_protocol.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('link_upload_transcode_');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  group('which songs are converted', () {
    test('lossless formats are, lossy ones go as they are', () {
      for (final extension in ['flac', 'wav', 'aif', 'aiff']) {
        expect(
          linkUploadIsLossless(extension, null),
          isTrue,
          reason: extension,
        );
      }
      for (final extension in ['mp3', 'aac', 'opus']) {
        expect(linkUploadIsLossless(extension, null), isFalse);
      }
    });

    test('a container that holds either is told apart by codec', () {
      expect(linkUploadIsLossless('m4a', 'alac'), isTrue);
      expect(linkUploadIsLossless('m4a', 'aac'), isFalse);
      expect(linkUploadIsLossless('m4a', null), isFalse);
      expect(linkUploadIsLossless('ogg', 'flac'), isTrue);
      expect(linkUploadIsLossless('ogg', 'vorbis'), isFalse);
    });

    test('high sample rates come down to what AAC carries', () {
      expect(linkUploadSampleRate(null), isNull);
      expect(linkUploadSampleRate(44100), isNull);
      expect(linkUploadSampleRate(48000), isNull);
      expect(linkUploadSampleRate(88200), 44100);
      expect(linkUploadSampleRate(176400), 44100);
      expect(linkUploadSampleRate(96000), 48000);
      expect(linkUploadSampleRate(192000), 48000);
    });
  });

  test('the arguments make an AAC copy with its index first', () {
    final arguments = linkUploadArguments('in.flac', 'out.m4a');
    String after(String flag) => arguments[arguments.indexOf(flag) + 1];
    expect(after('-i'), 'in.flac');
    expect(after('-c:a'), 'aac');
    expect(after('-b:a'), linkUploadCopyBitrate);
    expect(after('-movflags'), '+faststart');
    expect(after('-f'), 'mp4');
    expect(after('-map_metadata'), '0');
    expect(arguments, contains('0:v?'));
    expect(arguments, isNot(contains('-ar')));
    expect(arguments[arguments.length - 2], 'out.m4a');

    final plain = linkUploadArguments(
      'in.flac',
      'out.m4a',
      sampleRate: 96000,
      cover: false,
    );
    expect(plain, isNot(contains('0:v?')));
    expect(plain[plain.indexOf('-ar') + 1], '48000');
  });

  group('FFmpegLinkUploadTranscoder', () {
    Future<File> source(String name) async =>
        File('${dir.path}/$name')..writeAsBytesSync([1, 2, 3, 4]);

    FFmpegLinkUploadTranscoder transcoder({
      String? codec,
      int? sampleRate,
      required List<List<String>> runs,
      bool Function(List<String> arguments)? succeeds,
    }) => FFmpegLinkUploadTranscoder(
      temporary: dir,
      probe: (_) async =>
          PrimaryAudioProperties(codec: codec, sampleRate: sampleRate),
      run: (arguments) async {
        runs.add(arguments);
        final ok = succeeds?.call(arguments) ?? true;
        if (ok) await File(arguments[arguments.length - 2]).writeAsBytes([7]);
        return FFmpegResult(
          success: ok,
          returnCode: ok ? 0 : 1,
          output: ok ? '' : 'failed',
        );
      },
    );

    test('converts a lossless song to a temporary MP4', () async {
      final runs = <List<String>>[];
      final copy = await transcoder(
        codec: 'flac',
        sampleRate: 96000,
        runs: runs,
      ).convert(await source('a.flac'), 'flac');
      expect(copy!.extension, linkUploadCopyExtension);
      expect(copy.file.path, startsWith(dir.path));
      expect(copy.file.path, endsWith('.$linkUploadCopyExtension'));
      expect(await copy.file.readAsBytes(), [7]);
      expect(runs.single, contains('0:v?'));
      expect(runs.single[runs.single.indexOf('-ar') + 1], '48000');
    });

    test('an MP3 or an MP4 song is not even probed', () async {
      final runs = <List<String>>[];
      var probes = 0;
      final transcoder = FFmpegLinkUploadTranscoder(
        temporary: dir,
        probe: (_) async {
          probes++;
          return const PrimaryAudioProperties(codec: 'alac');
        },
        run: (arguments) async {
          runs.add(arguments);
          return FFmpegResult(success: true, returnCode: 0, output: '');
        },
      );
      // An ALAC song in .mp4 stays lossless: its copy would take its name.
      expect(await transcoder.convert(await source('a.mp4'), 'mp4'), isNull);
      expect(await transcoder.convert(await source('a.mp3'), 'mp3'), isNull);
      expect(probes, 0);
      expect(runs, isEmpty);
    });

    test('leaves a lossy song alone without running FFmpeg', () async {
      final runs = <List<String>>[];
      final copy = await transcoder(
        codec: 'aac',
        runs: runs,
      ).convert(await source('a.m4a'), 'm4a');
      expect(copy, isNull);
      expect(runs, isEmpty);
    });

    test('drops artwork MP4 cannot hold and tries again', () async {
      final runs = <List<String>>[];
      final copy = await transcoder(
        codec: 'flac',
        runs: runs,
        succeeds: (arguments) => !arguments.contains('0:v?'),
      ).convert(await source('a.flac'), 'flac');
      expect(copy, isNotNull);
      expect(runs, hasLength(2));
      expect(runs.last, isNot(contains('0:v?')));
    });

    test('gives up and leaves no file when FFmpeg fails', () async {
      final runs = <List<String>>[];
      final copy = await transcoder(
        codec: 'flac',
        runs: runs,
        succeeds: (_) => false,
      ).convert(await source('a.flac'), 'flac');
      expect(copy, isNull);
      expect(runs, hasLength(2));
      expect(dir.listSync().map((entry) => entry.path.split('/').last), [
        'a.flac',
      ]);
    });
  });
}
