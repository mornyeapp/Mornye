import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mornye/services/dolby_audio_file.dart';
import 'package:mornye/services/ffmpeg_models.dart';
import 'package:mornye/services/ffmpeg_support.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('FFmpeg');

/// Extension descriptor interpretation and MOV-key container fallbacks.
abstract final class FFmpegDecryption {
  static Future<String?> decrypt({
    required String inputPath,
    required DownloadDecryptionDescriptor descriptor,
    bool deleteOriginal = true,
    Future<FFmpegResult> Function(List<String>)? execute,
    Future<void> Function(String)? prepareOutput,
  }) async {
    if (descriptor.normalizedStrategy != 'ffmpeg.mov_key') {
      _log.e(
        'Unsupported download decryption strategy: ${descriptor.strategy}',
      );
      return null;
    }
    final key = descriptor.key.trim();
    if (key.isEmpty) return inputPath;
    return _decryptMovKeyFile(
      inputPath: inputPath,
      decryptionKey: key,
      outputExtension: descriptor.normalizedOutputExtension,
      deleteOriginal: deleteOriginal,
      execute: execute ?? FFmpegExecution.arguments,
      prepareOutput: prepareOutput,
    );
  }

  static List<String> _keyCandidates(String rawKey) {
    final candidates = <String>[];
    void add(String key) {
      final normalized = key.trim();
      if (normalized.isNotEmpty && !candidates.contains(normalized)) {
        candidates.add(normalized);
      }
    }

    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) return candidates;
    add(trimmed);
    final noPrefix = trimmed.startsWith(RegExp(r'0x', caseSensitive: false))
        ? trimmed.substring(2)
        : trimmed;
    add(noPrefix);
    final compactHex = noPrefix.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (compactHex.isNotEmpty && compactHex.length.isEven) add(compactHex);
    try {
      final decoded = base64Decode(noPrefix.replaceAll(RegExp(r'\s+'), ''));
      if (decoded.isNotEmpty) {
        add(decoded.map((b) => b.toRadixString(16).padLeft(2, '0')).join());
      }
    } catch (_) {}
    return candidates;
  }

  /// What an extension may ask for; anything else falls back to the input.
  static const _outputExtensions = {
    '.flac',
    '.m4a',
    '.mp4',
    '.mp3',
    '.opus',
    '.ogg',
    '.aac',
    '.ac3',
    '.eac3',
    '.wav',
  };

  static String _preferredExtension(String inputPath, String? requested) {
    if (_outputExtensions.contains(requested)) return requested!;
    for (final ext in ['.mp3', '.opus', '.mp4']) {
      if (inputPath.toLowerCase().endsWith(ext)) return ext;
    }
    return '.flac';
  }

  static Future<bool> _writeAc4Mp4(
    String input,
    String key,
    Uint8List entry,
    String output,
  ) async {
    final work = await File(output).parent.createTemp('mornye-ac4-');
    try {
      final result = await FFmpegExecution.arguments([
        '-v',
        'error',
        '-xerror',
        '-decryption_key',
        key,
        '-i',
        input,
        for (final (muxer, name) in [
          ('data', 'packets.bin'),
          ('framecrc', 'packets.crc'),
        ]) ...[
          '-map',
          '0:a:0',
          '-c:a',
          'copy',
          '-f',
          muxer,
          '${work.path}/$name',
        ],
      ]);
      if (!result.success) return false;
      final muxed = await PlatformBridge.runNativeDataJob({
        'operation': 'mux_ac4_mp4',
        'directory': work.path,
      }, bytes: entry);
      if (muxed['written'] != true) return false;
      await File('${work.path}/audio.partial.mp4').rename(output);
      return true;
    } catch (error) {
      _log.w('Could not package AC-4 packets as MP4: $error');
      return false;
    } finally {
      try {
        await work.delete(recursive: true);
      } on FileSystemException catch (error) {
        _log.w('Could not clean AC-4 staging files: $error');
      }
    }
  }

  static Future<String?> _decryptMovKeyFile({
    required String inputPath,
    required String decryptionKey,
    String? outputExtension,
    required bool deleteOriginal,
    required Future<FFmpegResult> Function(List<String>) execute,
    Future<void> Function(String)? prepareOutput,
  }) async {
    final preferredExt = _preferredExtension(inputPath, outputExtension);
    // The key and paths come from an extension: arguments, never one string.
    List<String> arguments(
      String outputPath, {
      required bool mapAudioOnly,
      required String key,
      bool forceMov = false,
    }) {
      // Encrypted MOV may have a FLAC suffix; override input detection. Native
      // FLAC output also needs an explicit muxer. MOV permits codecs such as
      // AC-4 that the MP4 muxer rejects while keeping the .mp4 filename.
      final muxer = forceMov
          ? 'mov'
          : outputPath.toLowerCase().endsWith('.flac')
          ? 'flac'
          : outputPath.toLowerCase().endsWith('.m4a')
          // FFmpeg infers the iPod muxer from .m4a. Its codec list rejects
          // E-AC-3, which the standard ISO MP4 muxer can copy unchanged.
          ? 'mp4'
          : null;
      return [
        ...['-v', 'error', '-xerror', '-abort_on', 'empty_output'],
        ...['-protocol_whitelist', 'file', '-decryption_key', key],
        ...['-f', 'mov', '-i', inputPath],
        if (mapAudioOnly) ...['-map', '0:a'],
        ...['-c', 'copy'],
        if (muxer != null) ...['-f', muxer],
        ...[outputPath, '-y'],
      ];
    }

    final candidates = _keyCandidates(decryptionKey);
    if (candidates.isEmpty) {
      _log.e('No usable decryption key candidates');
      return null;
    }
    FFmpegResult? lastResult;
    FFmpegOutputPlan? plan;
    var published = false;
    Future<bool> attempt(
      String extension,
      String key, {
      bool forceMov = false,
    }) async {
      if (plan != null) await FFmpegOutput.cleanup(plan!.workingPath);
      final output = await FFmpegOutput.plan(
        inputPath,
        extension,
        deleteOriginal: deleteOriginal,
      );
      plan = output;
      final result = await execute(
        arguments(
          output.workingPath,
          mapAudioOnly: extension == '.flac',
          key: key,
          forceMov: forceMov,
        ),
      );
      lastResult = result;
      final file = File(output.workingPath);
      return result.success && await file.exists() && await file.length() > 0;
    }

    try {
      final ac4 = await clearAc4SampleEntry(inputPath);
      for (final key in candidates) {
        _log.d('Executing FFmpeg decrypt command (key length: ${key.length})');
        var packaged = false;
        if (ac4 != null) {
          if (plan != null) await FFmpegOutput.cleanup(plan!.workingPath);
          plan = await FFmpegOutput.plan(
            inputPath,
            '.mp4',
            deleteOriginal: deleteOriginal,
          );
          packaged = await _writeAc4Mp4(inputPath, key, ac4, plan!.workingPath);
        }
        if (packaged ||
            await attempt(preferredExt, key) ||
            (preferredExt == '.flac' && await attempt('.m4a', key)) ||
            ((preferredExt == '.flac' || preferredExt == '.m4a') &&
                await attempt('.mp4', key)) ||
            await attempt('.mp4', key, forceMov: true)) {
          await prepareOutput?.call(plan!.workingPath);
          final path = await FFmpegOutput.finalize(
            plan: plan!,
            inputPath: inputPath,
            deleteOriginal: deleteOriginal,
          );
          published = path != null;
          return path;
        }
      }
      _log.e('FFmpeg decrypt failed: ${lastResult?.output ?? 'unknown error'}');
      return null;
    } catch (e) {
      _log.e('Failed to finalize decrypted file: $e');
      return null;
    } finally {
      if (!published && plan != null) {
        await FFmpegOutput.cleanup(plan!.workingPath);
      }
    }
  }
}
