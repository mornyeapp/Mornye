import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/reveal_in_file_manager.dart';

void main() {
  late List<String> calls;

  Future<ProcessResult> run(String executable, List<String> arguments) async {
    calls.add('$executable ${arguments.join('|')}');
    return ProcessResult(0, 0, '', '');
  }

  setUp(() {
    calls = [];
    debugDesktopPlatformOverride = true;
  });
  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDefaultTargetPlatformOverride = null;
  });

  test('only paths on this computer can be shown', () {
    expect(canRevealInFileManager('/music/Album/song.flac'), isTrue);
    expect(canRevealInFileManager(r'C:\Music\Album\song.flac'), isTrue);
    expect(canRevealInFileManager(null), isFalse);
    expect(canRevealInFileManager(' '), isFalse);
    expect(canRevealInFileManager('network://server/song/1'), isFalse);
    expect(canRevealInFileManager('content://media/audio/7'), isFalse);
    expect(canRevealInFileManager('https://example.test/a.flac'), isFalse);
    debugDesktopPlatformOverride = false;
    expect(canRevealInFileManager('/music/Album/song.flac'), isFalse);
  });

  test('macOS selects a file and opens a folder', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(
      await revealInFileManager(
        '/music/Album/song.flac',
        runProcess: run,
        isDirectory: false,
      ),
      isTrue,
    );
    await revealInFileManager(
      '/music/Album',
      runProcess: run,
      isDirectory: true,
    );
    expect(calls, ['open -R|/music/Album/song.flac', 'open /music/Album']);
  });

  test('Windows selects a file, and its exit code does not count', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    Future<ProcessResult> one(String executable, List<String> arguments) async {
      calls.add('$executable ${arguments.join('|')}');
      return ProcessResult(0, 1, '', '');
    }

    expect(
      await revealInFileManager(
        r'C:\Music\My Album\song.flac',
        runProcess: one,
        isDirectory: false,
      ),
      isTrue,
    );
    await revealInFileManager(
      r'C:\Music\My Album',
      runProcess: one,
      isDirectory: true,
    );
    expect(calls, [
      r'explorer.exe /select,|C:\Music\My Album\song.flac',
      r'explorer.exe C:\Music\My Album',
    ]);
  });

  test('Linux opens the folder a file is in', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await revealInFileManager(
      '/music/Album/song.flac',
      runProcess: run,
      isDirectory: false,
    );
    await revealInFileManager(
      '/music/Album',
      runProcess: run,
      isDirectory: true,
    );
    expect(calls, ['xdg-open /music/Album', 'xdg-open /music/Album']);
  });

  test('a failed or missing command answers false', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(
      await revealInFileManager(
        '/music/gone.flac',
        runProcess: (_, _) async => ProcessResult(0, 1, '', ''),
        isDirectory: false,
      ),
      isFalse,
    );
    expect(
      await revealInFileManager(
        '/music/gone.flac',
        runProcess: (_, _) => throw const ProcessException('open', []),
        isDirectory: false,
      ),
      isFalse,
    );
    expect(
      await revealInFileManager('network://server/song/1', runProcess: run),
      isFalse,
    );
    expect(calls, isEmpty);
  });
}
