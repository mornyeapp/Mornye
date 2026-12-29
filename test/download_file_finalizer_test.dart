import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_result.dart';
import 'package:mornye/services/download_file_finalizer.dart';
import 'package:mornye/services/download_saf_file_replacer.dart';
import 'package:mornye/services/ffmpeg_probe.dart';
import 'package:mornye/utils/audio_conversion_utils.dart';

void main() {
  late Directory directory;
  late List<String> warnings;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('download-finalization-');
    warnings = [];
  });
  tearDown(() async => directory.delete(recursive: true));

  DownloadFileFinalizer finalizer({
    DecryptDownloadFile? decrypt,
    ConvertDownloadAudio? convert,
    ReplaceSafDownloadFile? replaceSaf,
    Future<String?> Function(String)? probe,
    Future<PrimaryAudioProperties> Function(String)? properties,
    Future<void> Function(String, String)? repair,
    Future<Map<String, dynamic>> Function(String)? documentStat,
  }) => DownloadFileFinalizer(
    decryptFile:
        decrypt ??
        ({
          required inputPath,
          required descriptor,
          required deleteOriginal,
          prepareOutput,
        }) async => throw StateError('Unexpected decrypt'),
    convertAudio:
        convert ??
        ({
          required inputPath,
          required targetFormat,
          required bitrate,
          required deleteOriginal,
          required losslessQuality,
          required losslessProcessing,
        }) async => throw StateError('Unexpected conversion'),
    replaceSafFile:
        replaceSaf ??
        ({
          required uri,
          required treeUri,
          required relativeDir,
          required op,
          avoidOverwrite = false,
          onPublishedFileName,
        }) async => throw StateError('Unexpected SAF access'),
    probeCodec: probe ?? (_) async => throw StateError('Unexpected probe'),
    probeProperties:
        properties ?? (_) async => throw StateError('Unexpected properties'),
    repairAc4: repair ?? (_, _) async => throw StateError('Unexpected repair'),
    warn: warnings.add,
    info: (_) {},
    readDocumentStat: documentStat ?? (_) async => {},
  );

  DownloadResult encrypted({bool existing = false}) => DownloadResult.fromMap({
    'already_exists': existing,
    'decryption_key': 'abcd',
    'extension_context': {'provider': 'example'},
  });

  Future<DownloadDecryptionOutcome> decrypt(
    DownloadFileFinalizer stage,
    DownloadResult result,
    String path, {
    bool saf = false,
    String? treeUri = 'content://tree',
    bool repair = false,
  }) => stage.decrypt(
    result: result,
    filePath: path,
    useSaf: saf,
    treeUri: treeUri,
    relativeDir: 'Artist/Album',
    baseName: 'Song',
    extensionFallback: '.flac',
    repairContainer: repair,
  );

  test(
    'existing or unencrypted files never enter the transform stages',
    () async {
      for (final result in [
        encrypted(existing: true),
        DownloadResult.fromMap({}),
      ]) {
        final outcome = await decrypt(
          finalizer(),
          result,
          'content://source',
          saf: true,
        );
        expect(outcome.path, 'content://source');
        expect(outcome.failure, isNull);
      }
    },
  );

  test(
    'local AC-4 repair completes before source promotion and stays MP4',
    () async {
      final source = await File(
        '${directory.path}/Song.mp4',
      ).writeAsString('encrypted');
      final output = File('${directory.path}/work.mp4');
      final stage = finalizer(
        decrypt:
            ({
              required inputPath,
              required descriptor,
              required deleteOriginal,
              prepareOutput,
            }) async {
              expect(deleteOriginal, isTrue);
              await output.writeAsString('decrypted');
              await prepareOutput!(output.path);
              await source.delete();
              return (await output.rename(source.path)).path;
            },
        repair: (path, encryptedPath) async {
          expect(await File(encryptedPath).readAsString(), 'encrypted');
          await File(path).writeAsString('repaired');
        },
        probe: (_) async => 'ac4',
      );
      final outcome = await decrypt(
        stage,
        encrypted(),
        source.path,
        repair: true,
      );
      expect(outcome.path, source.path);
      expect(await source.readAsString(), 'repaired');
      expect(await directory.list().length, 1);
    },
  );

  test('normalizes audio-only MP4 without overwriting a sibling', () async {
    final output = await File(
      '${directory.path}/Song.mp4',
    ).writeAsString('audio');
    final stage = finalizer(
      decrypt:
          ({
            required inputPath,
            required descriptor,
            required deleteOriginal,
            prepareOutput,
          }) async => output.path,
      probe: (_) async => 'aac',
    );
    final outcome = await decrypt(stage, encrypted(), output.path);
    expect(outcome.path, '${directory.path}/Song.m4a');
    expect(await File(outcome.path!).readAsString(), 'audio');
    await output.writeAsString('second');
    final collision = await decrypt(stage, encrypted(), output.path);
    expect(collision.path, output.path);
    expect(await File(outcome.path!).readAsString(), 'audio');
    expect(warnings.single, contains('target already exists'));
  });

  test(
    'SAF access, decrypt and publish failures retain distinct outcomes',
    () async {
      for (final failure in DownloadDecryptionFailure.values) {
        final temp = File('${directory.path}/encrypted.flac');
        final output = File('${directory.path}/decrypted.flac');
        final replacer = DownloadSafFileReplacer(
          copyToTemp: (_) async =>
              failure == DownloadDecryptionFailure.safAccess
              ? null
              : (await temp.writeAsString('encrypted')).path,
          publish:
              ({
                required treeUri,
                required relativeDir,
                required fileName,
                required srcPath,
                required avoidOverwrite,
                required preservedSuffix,
                collisionCleanFileName,
                collisionVariantFileName,
              }) async => null,
          deleteSource: (_) async => fail('Source was deleted after failure'),
        );
        final stage = finalizer(
          replaceSaf: replacer.replace,
          decrypt:
              ({
                required inputPath,
                required descriptor,
                required deleteOriginal,
                prepareOutput,
              }) async {
                expect(deleteOriginal, isFalse);
                return failure == DownloadDecryptionFailure.decrypt
                    ? null
                    : (await output.writeAsString('decrypted')).path;
              },
        );
        final outcome = await decrypt(
          stage,
          encrypted(),
          'content://source',
          saf: true,
        );
        expect(outcome.path, isNull);
        expect(outcome.failure, failure);
        expect(await directory.list().length, 0);
      }
      final missingTree = await decrypt(
        finalizer(),
        encrypted(),
        'content://source',
        saf: true,
        treeUri: '',
      );
      expect(missingTree.failure, DownloadDecryptionFailure.safAccess);
    },
  );

  Future<DownloadConversionOutcome> convert(
    DownloadFileFinalizer stage,
    DownloadResult result, {
    String path = '/source.flac',
    String? name,
    bool saf = false,
    bool enabled = true,
    String format = 'opus',
    Future<void> Function(String, String)? embed,
    void Function()? start,
  }) => stage.autoConvert(
    result: result,
    filePath: path,
    fileName: name,
    quality: '24-bit/96kHz',
    enabled: enabled,
    targetFormat: format,
    targetBitrate: '192k',
    useSaf: saf,
    treeUri: 'content://tree',
    embedMetadata: embed,
    onStart: start,
  );

  test(
    'disabled and already satisfied conversions leave the file alone',
    () async {
      final result = DownloadResult.fromMap({'bitrate': 192});
      for (final enabled in [false, true]) {
        final outcome = await convert(
          finalizer(),
          result,
          path: '/Song.opus',
          enabled: enabled,
          start: () => fail('Unexpected finalizing progress'),
        );
        expect(outcome.converted, isFalse);
        expect(outcome.filePath, '/Song.opus');
      }
    },
  );

  test(
    'optional conversion failure preserves source, quality and extension data',
    () async {
      final result = encrypted();
      final stage = finalizer(
        convert:
            ({
              required inputPath,
              required targetFormat,
              required bitrate,
              required deleteOriginal,
              required losslessQuality,
              required losslessProcessing,
            }) async => null,
      );
      final outcome = await convert(stage, result, name: 'Song.flac');
      expect(outcome.converted, isFalse);
      expect(outcome.filePath, '/source.flac');
      expect(outcome.fileName, 'Song.flac');
      expect(outcome.quality, '24-bit/96kHz');
      expect(result['extension_context'], {'provider': 'example'});
      expect(
        result['auto_conversion_warning'],
        contains('no automatic conversion output'),
      );
      expect(result.filePath, isNull);
    },
  );

  for (final rate in [44100, 96000]) {
    test('FLAC auto conversion caps 24-bit/$rate without upsampling', () async {
      final result = DownloadResult.fromMap({
        'actual_bit_depth': 24,
        'actual_sample_rate': rate,
        'bitrate': 4000,
        'extension_context': {'example': true},
      });
      final expectedRate = rate > 48000 ? 48000 : rate;
      final stage = finalizer(
        properties: (path) async {
          if (rate == 96000 && path != '/source.flac') {
            throw StateError('Output probe unavailable after conversion');
          }
          return PrimaryAudioProperties(
            codec: 'flac',
            bitDepth: path == '/source.flac' ? 24 : 16,
            sampleRate: path == '/source.flac' ? rate : expectedRate,
          );
        },
        convert:
            ({
              required inputPath,
              required targetFormat,
              required bitrate,
              required deleteOriginal,
              required losslessQuality,
              required losslessProcessing,
            }) async {
              expect(targetFormat, 'flac');
              expect(losslessQuality.maxBitDepth, 16);
              expect(losslessQuality.maxSampleRate, 48000);
              expect(losslessProcessing.normalizedDither, 'auto');
              return '/converted.flac';
            },
      );
      final outcome = await convert(
        stage,
        result,
        format: 'flac',
        embed: (_, format) async => expect(format, 'flac'),
      );
      expect(outcome.converted, isTrue);
      expect(result.actualBitDepth, 16);
      expect(result.actualSampleRate, expectedRate);
      expect(result.bitrateKbps, isNull);
      expect(result.audioCodec, 'flac');
      expect(result['extension_context'], {'example': true});
      expect(outcome.quality, contains(rate == 44100 ? '44.1' : '48'));
      expect(warnings, isEmpty);
    });
  }

  test(
    'automatic FLAC conversion forwards the disabled Smart setting',
    () async {
      final stage = finalizer(
        properties: (_) async => const PrimaryAudioProperties(
          codec: 'flac',
          bitDepth: 24,
          sampleRate: 48000,
        ),
        convert:
            ({
              required inputPath,
              required targetFormat,
              required bitrate,
              required deleteOriginal,
              required losslessQuality,
              required losslessProcessing,
            }) async {
              expect(losslessProcessing.normalizedDither, 'none');
              return '/converted.flac';
            },
      );
      final outcome = await stage.autoConvert(
        result: DownloadResult.fromMap({}),
        filePath: '/source.flac',
        fileName: 'source.flac',
        quality: '24-bit/48kHz',
        enabled: true,
        targetFormat: 'flac',
        targetBitrate: '',
        useSaf: false,
        losslessProcessing: const LosslessConversionProcessing(dither: 'none'),
      );
      expect(outcome.converted, isTrue);
    },
  );

  test('fallback ALAC follows the user FLAC auto conversion setting', () async {
    final stage = finalizer(
      properties: (path) async => PrimaryAudioProperties(
        codec: path.endsWith('.m4a') ? 'alac' : 'flac',
        bitDepth: 16,
        sampleRate: 44100,
      ),
      convert:
          ({
            required inputPath,
            required targetFormat,
            required bitrate,
            required deleteOriginal,
            required losslessQuality,
            required losslessProcessing,
          }) async {
            expect(inputPath, '/Song.m4a');
            expect(targetFormat, 'flac');
            return '/Song.flac';
          },
    );
    for (final enabled in [false, true]) {
      final result = DownloadResult.fromMap({
        'service': 'alternate',
        'audio_codec': 'alac',
        'actual_extension': '.m4a',
      });
      final outcome = await convert(
        stage,
        result,
        path: '/Song.m4a',
        enabled: enabled,
        format: 'flac',
      );
      expect(outcome.converted, enabled);
      expect(outcome.filePath, enabled ? '/Song.flac' : '/Song.m4a');
      expect(result.audioCodec, enabled ? 'flac' : 'alac');
      expect(warnings, isEmpty);
    }
  });

  test('FLAC auto conversion preserves compliant and lossy sources', () async {
    for (final codec in ['flac', 'aac']) {
      final result = DownloadResult.fromMap({});
      final outcome = await convert(
        finalizer(
          properties: (_) async => PrimaryAudioProperties(
            codec: codec,
            bitDepth: codec == 'flac' ? 16 : null,
            sampleRate: 44100,
          ),
        ),
        result,
        format: 'flac',
      );
      expect(outcome.converted, isFalse);
      expect(outcome.filePath, '/source.flac');
      expect(warnings, isEmpty);
    }
  });

  test('ALAC auto conversion writes a capped ALAC M4A', () async {
    final result = DownloadResult.fromMap({
      'actual_bit_depth': 24,
      'actual_sample_rate': 96000,
      'bitrate': 4000,
    });
    final embedded = <String>[];
    final stage = finalizer(
      properties: (path) async => path == '/source.flac'
          ? const PrimaryAudioProperties(
              codec: 'flac',
              bitDepth: 24,
              sampleRate: 96000,
            )
          : const PrimaryAudioProperties(
              codec: 'alac',
              bitDepth: 16,
              sampleRate: 48000,
            ),
      convert:
          ({
            required inputPath,
            required targetFormat,
            required bitrate,
            required deleteOriginal,
            required losslessQuality,
            required losslessProcessing,
          }) async {
            expect(inputPath, '/source.flac');
            expect(targetFormat, 'alac');
            expect(losslessQuality.maxBitDepth, 16);
            expect(losslessQuality.maxSampleRate, 48000);
            expect(losslessProcessing.normalizedDither, 'auto');
            return '/source.m4a';
          },
    );
    final outcome = await convert(
      stage,
      result,
      name: 'Song.flac',
      format: 'ALAC',
      embed: (_, format) async => embedded.add(format),
    );
    expect(outcome.converted, isTrue);
    expect(outcome.filePath, '/source.m4a');
    expect(outcome.fileName, 'source.m4a');
    expect(outcome.quality, '16-bit/48kHz');
    expect(embedded, ['m4a']);
    expect(result.audioCodec, 'alac');
    expect(result['format'], 'alac');
    expect(result.actualBitDepth, 16);
    expect(result.actualSampleRate, 48000);
    expect(result.bitrateKbps, isNull);
    expect(warnings, isEmpty);
  });

  test('ALAC auto conversion keeps lossy, DSD and compliant ALAC', () async {
    for (final (path, properties) in [
      // AAC and ALAC share the .m4a name; only the codec tells them apart.
      (
        '/source.m4a',
        const PrimaryAudioProperties(codec: 'aac', sampleRate: 44100),
      ),
      ('/source.mp3', const PrimaryAudioProperties(codec: 'mp3')),
      ('/source.opus', const PrimaryAudioProperties(codec: 'opus')),
      ('/source.dsf', const PrimaryAudioProperties(codec: 'dsd_lsbf')),
      (
        '/source.m4a',
        const PrimaryAudioProperties(
          codec: 'alac',
          bitDepth: 16,
          sampleRate: 44100,
        ),
      ),
    ]) {
      final result = DownloadResult.fromMap({});
      final outcome = await convert(
        finalizer(properties: (_) async => properties),
        result,
        path: path,
        format: 'alac',
        embed: (_, _) async => fail('Unexpected metadata embed'),
      );
      expect(outcome.converted, isFalse, reason: properties.codec);
      expect(outcome.filePath, path);
      expect(result.audioCodec, isNull);
    }
    expect(warnings, isEmpty);
  });

  test('ALAC above the caps is re-encoded in place', () async {
    var converted = false;
    final outcome = await convert(
      finalizer(
        properties: (path) async => PrimaryAudioProperties(
          codec: 'alac',
          bitDepth: converted ? 16 : 24,
          sampleRate: converted ? 48000 : 96000,
        ),
        convert:
            ({
              required inputPath,
              required targetFormat,
              required bitrate,
              required deleteOriginal,
              required losslessQuality,
              required losslessProcessing,
            }) async {
              converted = true;
              return inputPath;
            },
      ),
      DownloadResult.fromMap({}),
      path: '/Song.m4a',
      name: 'Song.m4a',
      format: 'alac',
    );
    expect(outcome.converted, isTrue);
    expect(outcome.filePath, '/Song.m4a');
    expect(outcome.fileName, 'Song.m4a');
  });

  test('unknown FLAC quality preserves the original with a warning', () async {
    final result = DownloadResult.fromMap({});
    final outcome = await convert(
      finalizer(
        properties: (_) async => const PrimaryAudioProperties(codec: 'flac'),
      ),
      result,
      format: 'flac',
    );
    expect(outcome.converted, isFalse);
    expect(result['auto_conversion_warning'], contains('Cannot inspect'));
  });

  test(
    'deferred SAF conversion retains its logical filename despite tag failure',
    () async {
      final result = DownloadResult.fromMap({
        'actual_bit_depth': 24,
        'actual_sample_rate': 96000,
        'unknown': 'kept',
      });
      final stage = finalizer(
        convert:
            ({
              required inputPath,
              required targetFormat,
              required bitrate,
              required deleteOriginal,
              required losslessQuality,
              required losslessProcessing,
            }) async {
              expect(deleteOriginal, isTrue);
              expect(targetFormat, 'opus');
              expect(bitrate, '192k');
              return '/cache/native_saf_work_123.opus';
            },
      );
      final outcome = await convert(
        stage,
        result,
        path: '/cache/native_saf_work_123.flac',
        name: 'Artist - Song.flac',
        saf: true,
        embed: (_, _) async => throw StateError('Tags failed'),
      );
      expect(outcome.converted, isTrue);
      expect(outcome.fileName, 'Artist - Song.opus');
      expect(outcome.quality, 'OPUS 192kbps');
      expect(result.fileName, outcome.fileName);
      expect(result.actualBitDepth, isNull);
      expect(result.actualSampleRate, isNull);
      expect(result.audioCodec, 'opus');
      expect(result['unknown'], 'kept');
      expect(
        result['auto_conversion_metadata_warning'],
        contains('Tags failed'),
      );
    },
  );

  test('SAF filenames come from metadata, with a path-based fallback', () async {
    const opaque =
        'content://com.android.providers.downloads.documents/document/msf%3A1234';
    expect(
      await downloadSourceFileName(
        opaque,
        readDocumentStat: (_) async => {
          'exists': true,
          'display_name': 'Song: Live 100%.flac',
        },
      ),
      'Song: Live 100%.flac',
    );
    expect(
      await downloadSourceFileName(
        'content://com.android.externalstorage.documents/tree/primary%3AMusic/document/primary%3AMusic%2FSong%3A%20Live.flac',
        readDocumentStat: (_) async => {},
      ),
      'Song: Live.flac',
    );
    for (final invalid in [null, '../escape.flac', 'dir/song.flac']) {
      await expectLater(
        downloadSourceFileName(
          opaque,
          readDocumentStat: (_) async => {'display_name': invalid},
        ),
        throwsFormatException,
      );
    }
    expect(await downloadSourceFileName('/music/Song.flac'), 'Song.flac');
  });

  test(
    'SAF conversion uses the document name when history has no filename',
    () async {
      String? published;
      final output = File('${directory.path}/cache.opus');
      final stage = finalizer(
        documentStat: (_) async => {
          'exists': true,
          'display_name': 'Song.flac',
        },
        replaceSaf:
            ({
              required uri,
              required treeUri,
              required relativeDir,
              required op,
              avoidOverwrite = false,
              onPublishedFileName,
            }) async {
              published = (await op(
                '${directory.path}/cache.flac',
                (_) {},
              ))?.$2;
              return 'content://converted';
            },
        convert:
            ({
              required inputPath,
              required targetFormat,
              required bitrate,
              required deleteOriginal,
              required losslessQuality,
              required losslessProcessing,
            }) async => (await output.writeAsString('converted')).path,
      );
      final result = await convert(
        stage,
        encrypted(),
        path: 'content://downloads/document/msf%3A1234',
        name: null,
        saf: true,
      );
      expect(result.converted, isTrue);
      expect(published, 'Song.opus');
    },
  );

  test('unknown SAF filename keeps the source and skips conversion', () async {
    final result = encrypted();
    final outcome = await convert(
      finalizer(),
      result,
      path: 'content://downloads/document/msf%3A1234',
      name: null,
      saf: true,
    );
    expect(outcome.converted, isFalse);
    expect(outcome.filePath, 'content://downloads/document/msf%3A1234');
    expect(result['auto_conversion_warning'], isNotNull);
  });

  for (final format in ['opus', 'flac']) {
    test(
      'SAF $format conversion adopts the published name and cleans temps',
      () async {
        final temp = File('${directory.path}/cache.flac');
        final output = File('${directory.path}/converted.$format');
        final events = <String>[];
        final replacer = DownloadSafFileReplacer(
          copyToTemp: (_) async => (await temp.writeAsString('source')).path,
          publish:
              ({
                required treeUri,
                required relativeDir,
                required fileName,
                required srcPath,
                required avoidOverwrite,
                required preservedSuffix,
                collisionCleanFileName,
                collisionVariantFileName,
              }) async {
                expect(avoidOverwrite, format != 'flac');
                expect(fileName, 'Song.$format');
                expect(
                  await File(srcPath).readAsString(),
                  'converted and tagged',
                );
                events.add('published');
                return (
                  uri: 'content://converted',
                  fileName: 'Song (2).$format',
                );
              },
          deleteSource: (_) async => events.add('deleted'),
        );
        final stage = finalizer(
          replaceSaf: replacer.replace,
          properties: (path) async => PrimaryAudioProperties(
            codec: 'flac',
            bitDepth: path == temp.path ? 24 : 16,
            sampleRate: path == temp.path ? 96000 : 48000,
          ),
          convert:
              ({
                required inputPath,
                required targetFormat,
                required bitrate,
                required deleteOriginal,
                required losslessQuality,
                required losslessProcessing,
              }) async {
                expect(deleteOriginal, isFalse);
                return (await output.writeAsString('converted')).path;
              },
        );
        final result = encrypted();
        final outcome = await convert(
          stage,
          result,
          path: 'content://source',
          name: 'Song.flac',
          format: format,
          saf: true,
          embed: (path, metadataFormat) async {
            expect(metadataFormat, format);
            await File(path).writeAsString('converted and tagged');
          },
        );
        expect(outcome.filePath, 'content://converted');
        expect(outcome.fileName, 'Song (2).$format');
        expect(result.fileName, 'Song (2).$format');
        expect(events, ['published', 'deleted']);
        expect(await directory.list().length, 0);
      },
    );
  }
}
