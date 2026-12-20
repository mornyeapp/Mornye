import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/backend/ffi_backend_transport.dart';
import 'package:mornye/services/backend/rust_ffi_backend.dart';
import 'package:mornye/services/ffmpeg_decryption.dart';
import 'package:mornye/services/ffmpeg_models.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_romanization.dart';
import 'package:mornye/services/native_file_hash.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/romanization/japanese.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';

import 'support/native_media_worker_fixture.dart';

Map<String, Object?> _lines(Map<int, LyricsAiLine> lines) => {
  for (final entry in lines.entries)
    '${entry.key}': {
      'text': entry.value.text,
      'romanization': entry.value.romanization,
      'alignment': entry.value.alignment
          .map((chunk) => chunk.toJson())
          .toList(),
      'romanizationAlignment': entry.value.romanizationAlignment
          .map((chunk) => chunk.toJson())
          .toList(),
    },
};

/// Run against a freshly built desktop library with MORNYE_DESKTOP_LIB set.
/// Unlike mock channel tests, these cases cross the actual Dart C ABI worker.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final enabled =
      Platform.environment[desktopBackendLibraryEnvironmentKey]?.isNotEmpty ??
      false;

  group('actual Rust backend migration', () {
    late Directory root;

    // An externally supplied AC-4 fixture avoids redistributing Dolby's
    // reference audio. The clear reference and its encrypted copy must match.
    final encrypted = Platform.environment['MORNYE_TEST_AC4_ENCRYPTED'];
    final clear = Platform.environment['MORNYE_TEST_AC4_CLEAR'];
    final key = Platform.environment['MORNYE_TEST_AC4_KEY'];
    test('AC-4 goes directly from encrypted packets to ISO MP4', () async {
      final input = await File(encrypted!).copy('${root.path}/protected.mp4');
      final result = await FFmpegDecryption.decrypt(
        inputPath: input.path,
        descriptor: DownloadDecryptionDescriptor(
          strategy: 'ffmpeg.mov_key',
          key: key!,
        ),
        // A direct AC-4 copy must never enter the legacy muxer attempts.
        execute: (_) => throw StateError('unexpected container fallback'),
      );
      expect(result, input.path);
      final data = await input.readAsBytes();
      expect(ascii.decode(data.sublist(4, 12)), 'ftypmp42');
      expect(latin1.decode(data), contains('dac4'));
      Future<String> packetHash(String path) async {
        final hash = await Process.run('ffmpeg', [
          '-v',
          'error',
          '-i',
          path,
          '-map',
          '0:a:0',
          '-c',
          'copy',
          '-f',
          'hash',
          '-',
        ]);
        expect(hash.exitCode, 0, reason: hash.stderr.toString());
        return hash.stdout.toString().trim();
      }

      expect(await packetHash(result!), await packetHash(clear!));
    }, skip: encrypted == null || clear == null || key == null);

    setUpAll(() async {
      root = await Directory.systemTemp.createTemp('mornye-migration-ffi-');
      debugDesktopPlatformOverride = true;
      RustFfiBackend.debugShared = RustFfiBackend(
        openTransport: FfiBackendTransport.open,
        loadConfig: () async => DesktopBackendConfig(
          appSupportDir: root.path,
          documentsDir: root.path,
          tempDir: root.path,
        ),
      );
    });

    tearDownAll(() async {
      RustFfiBackend.debugShared = null;
      debugDesktopPlatformOverride = null;
      await root.delete(recursive: true);
    });

    test(
      'music haptics match the Dart analyzer through the player worker',
      () async {
        final file = await createHapticsFixture(root, 12);
        final expected = await dartHapticFields(file);
        expect(expected['times'], isNotEmpty);
        final raw = await PlatformBridge.runNativeDataJob({
          'operation': 'analyze_music_haptics',
          'path': file.path,
        });
        expect(raw, expected);
        final actual = await analyzePreparedHaptics(file);
        expect(hapticFields(actual!), expected);
      },
    );

    test('supplementary readings retain word timing and skip AI', () async {
      // Windows cannot delete IPADIC files while the backend has them mapped.
      addTearDown(
        () => PlatformBridge.releaseNativeMemory(underPressure: true),
      );
      final lyrics = LyricsParser.parse(
        '[00:01.000]<00:01.000>胸が<00:02.000>騒めく<00:03.000>よ<00:04.000>',
      );
      final parts = await loadJapaneseReadings(
        JapaneseReadingLoader(cacheDirectory: root),
        lyrics,
        const {},
      );
      final line = lyricsWithOfflineRomanization(
        lyrics,
        japanese: parts!,
      ).lines.single;
      expect(Directory('${root.path}/mornye-ipadic').existsSync(), isTrue);
      expect(line.romanizationWords[1].text.trim(), 'zawameku');
      expect(
        line.romanizationWords.map((word) => (word.time, word.end)),
        lyrics.lines.single.words.map((word) => (word.time, word.end)),
      );
      expect(segmentsNeedingAiRomanization(lyrics, japanese: parts), isEmpty);
    });

    test('font validation and SHA-256 match the Dart font ID', () async {
      final bytes = await File('assets/fonts/InterVariable.ttf').readAsBytes();
      expect(await nativeFontId(bytes), await dartFontId(bytes));
      bytes[0] = 0xff;
      expect(
        await PlatformBridge.runNativeDataJob({
          'operation': 'validate_custom_font',
        }, bytes: bytes),
        {'invalid': 'Expected a TTF or OTF font'},
      );
    });

    test('translation reply matches Dart compatibility semantics', () async {
      final replies = <String>[
        '[{"id":1,"text":"First"},{"id":2,"translation":"Second"}]',
        '<think>discard reasoning</think>\n```json\n'
            '{"lines":[{"id":1,"text":"  Hello  "}]}\n```',
        'Here is the result: [{"id":1,"text":"Hello"}] Done.',
        '{"z":[{"id":1,"text":"First list"}],'
            '"a":[{"id":1,"text":"Wrong list"}]}',
        '{"lines":null,"translations":[{"id":1,"text":"Fallback"}]}',
        '[{"id":"0x1","text":"Hex"},{"id":2.9,"text":"Fraction"},'
            '{"id":"3","text":"Third"},{"id":3,"text":"Duplicate"},'
            '{"id":999,"text":"Unknown"},{"id":1,"text":"Later"}]',
        '[{"id":1,"text":"   "},{"id":1,"text":"Usable"}]',
        jsonEncode({
          'lines': [
            {
              'id': 1,
              'text': 'Hello world',
              'alignment': [
                [0, 'Hello '],
                [1, 'world'],
              ],
              'romanization': 'Konnichiwa',
              'romanizationAlignment': [
                {'source': 0, 'text': 'Konnichiwa'},
              ],
            },
            {
              'id': 2,
              'text': 'Still usable',
              'alignment': [
                [0, 'Does not match'],
              ],
            },
          ],
        }),
        jsonEncode([
          {
            'id': 1,
            'text': '😀' * 2001,
            'alignment': [
              [0, '😀' * 2001],
            ],
          },
          {'id': 2, 'text': '\uFEFF hello \uFEFF'},
        ]),
        '[]',
      ];
      for (final reply in replies) {
        // This direct call makes a missing/stale native job fail instead of
        // allowing the compatibility parser to make the test pass.
        final native = await PlatformBridge.runNativeDataJob({
          'operation': 'parse_lyrics_translation_reply',
          'ids': [1, 2, 3],
        }, bytes: utf8.encode(reply));
        expect(native['lines'], isA<List<dynamic>>(), reason: reply);
        final expected = parseLyricsTranslationReply(reply, {1, 2, 3});
        final actual = await parseLyricsTranslationReplyInBackground(reply, {
          1,
          2,
          3,
        });
        expect(_lines(actual), _lines(expected), reason: reply);
        expect(actual.keys.toList(), expected.keys.toList(), reason: reply);
      }
    });

    test('invalid reply remains a typed error', () async {
      for (final reply in ['not JSON', '{}', 'null', '{"lines":false}']) {
        await expectLater(
          parseLyricsTranslationReplyInBackground(reply, {1}),
          throwsA(
            isA<LyricsAiException>().having(
              (error) => error.kind,
              'kind',
              LyricsAiErrorKind.badResponse,
            ),
          ),
        );
      }
    });

    test('native file hashes preserve streamed digest', () async {
      final bytes = List<int>.generate(200000, (index) => index % 251);
      final file = await File('${root.path}/hash.bin').writeAsBytes(bytes);
      final native = await PlatformBridge.runNativeDataJob({
        'operation': 'hash_file',
        'path': file.path,
      });
      expect(native['sha256'], sha256.convert(bytes).toString());
      expect(await hashFileSha256(file.path), native['sha256']);
    });
  }, skip: !enabled);
}
