import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/backend/rust_ffi_backend.dart';
import 'package:mornye/services/device_folder.dart';
import 'package:mornye/services/device_transfer.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const backend = MethodChannel('com.zarz.mornye/backend');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late Directory root;
  late Directory player;
  late DeviceFolder folder;
  late PlayableMedia first;
  late PlayableMedia second;

  PlayableMedia song(String path, {String title = 'Day', int track = 1}) =>
      PlayableMedia(
        id: path,
        source: path,
        title: title,
        artist: 'Band',
        album: 'Album',
        trackNumber: track,
      );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('device-transfer-test-');
    player = await Directory(p.join(root.path, 'player')).create();
    folder = DeviceFolder(player.path, player.path);
    first = song(
      (await File(p.join(root.path, 'a.flac')).writeAsString('1234')).path,
    );
    second = song(
      (await File(p.join(root.path, 'b.flac')).writeAsString('4321')).path,
    );
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
  });

  tearDown(() async {
    debugDesktopPlatformOverride = null;
    messenger.setMockMethodCallHandler(backend, null);
    messenger.setMockMethodCallHandler(paths, null);
    await root.delete(recursive: true);
  });

  File onPlayer(String relative) =>
      File(p.join(player.path, 'Music', relative));

  Future<DeviceTransferResult> send(
    List<PlayableMedia> songs, {
    DevicePreset preset = DevicePreset.other,
    DeviceFormat format = DeviceFormat.original,
    bool Function()? cancelled,
    void Function(int, String)? progress,
  }) =>
      DeviceTransfer(
        folder: folder,
        preset: preset,
        format: format,
        artistTagMode: 'joined',
        playlist: (title: 'Mix', id: 'playlist:1'),
      ).run(
        songs,
        cancelled: cancelled ?? () => false,
        progress: progress ?? (_, _) {},
      );

  test(
    'copies once, compares bytes on collisions and keeps playlist order',
    () async {
      final result = await send([first, second, first]);
      expect((result.copied, result.skipped, result.failed), (2, 1, 0));
      expect(await onPlayer('Band/Album/01 - Day.flac').readAsString(), '1234');
      expect(
        await onPlayer('Band/Album/01 - Day (2).flac').readAsString(),
        '4321',
      );
      final mix = onPlayer('Mix.m3u8');
      expect((await mix.readAsLines()).where((line) => !line.startsWith('#')), [
        './Band/Album/01 - Day.flac',
        './Band/Album/01 - Day (2).flac',
        './Band/Album/01 - Day.flac',
      ]);
      final again = await send([second]);
      expect((again.copied, again.skipped), (0, 1));
      expect((await mix.readAsLines()).last, './Band/Album/01 - Day (2).flac');
      expect(await mix.readAsString(), isNot(contains('Day.flac')));
      expect(await File(first.source).readAsString(), '1234');
      expect(await onPlayer('Band/Album/01 - Day.flac').exists(), isTrue);
    },
  );

  test(
    'keeps foreign playlists and leaves the last complete export on failure or cancel',
    () async {
      await onPlayer('Mix.m3u8').create(recursive: true);
      await onPlayer('Mix.m3u8').writeAsString('my playlist');
      final initial = await send([first]);
      expect(initial.playlist, 'Mix (2).m3u8');
      final original = await onPlayer('Mix (2).m3u8').readAsString();
      final partial = await send([
        second,
        song('network://host/file.mp3'),
        song('/missing/file.mp3'),
      ]);
      expect(partial.failed, 2);
      expect(partial.playlistFailed, isTrue);
      var stopped = false;
      final cancelled = await send(
        [second, first],
        cancelled: () => stopped,
        progress: (n, _) => stopped = n == 2,
      );
      expect(cancelled.cancelled, isTrue);
      expect(await onPlayer('Mix (2).m3u8').readAsString(), original);
      expect(await onPlayer('Mix.m3u8').readAsString(), 'my playlist');
    },
  );

  test('sanitizes tags, keeps UTF-8 intact and avoids Music/Music', () async {
    final music = await Directory(onPlayer('').path).create();
    folder = DeviceFolder(music.path, music.path);
    final result = await send([
      song(first.source, title: '../bad\\name\n#EXTINF: ${'音' * 70}'),
    ], preset: DevicePreset.rockbox);
    expect(result.copied, 1);
    final lines = await onPlayer('Mix.m3u8').readAsLines();
    expect(lines, hasLength(4));
    expect(lines.last, startsWith('./Band/Album/01 - bad name'));
    expect(utf8.encode(lines.last).length, lessThan(100));
    expect(await onPlayer(lines.last).exists(), isTrue);
    expect(await Directory(onPlayer('Music').path).exists(), isFalse);
    if (Platform.isMacOS || Platform.isLinux) {
      expect(await folder.freeBytes(), greaterThan(0));
    }
  });

  test(
    'Walkman keeps foreign M3U files and updates only its own playlist',
    () async {
      final foreign = await onPlayer('Mix.m3u').create(recursive: true);
      await foreign.writeAsString('existing playlist');
      final result = await send([first, second], preset: DevicePreset.walkman);
      expect(result.playlist, 'Mix (2).m3u');
      final saved = onPlayer(result.playlist!);
      expect(
        (await saved.readAsLines()).last,
        './Band/Album/01 - Day (2).flac',
      );
      final repeated = await send([first], preset: DevicePreset.walkman);
      expect(repeated.playlist, result.playlist);
      expect((await saved.readAsLines()).last, './Band/Album/01 - Day.flac');
      expect(await foreign.readAsString(), 'existing playlist');
      expect(await onPlayer('Mix.m3u8').exists(), isFalse);
    },
  );

  test(
    'FiiO playlist paths start at the chosen folder, even inside Music',
    () async {
      for (final folderName in ['', 'Music']) {
        final directory = p.join(player.path, folderName);
        folder = DeviceFolder(directory, directory);
        final result = await send([first], preset: DevicePreset.fiio);
        expect(result.playlist, 'Mix.m3u8');
        final playlist = File(p.join(directory, result.playlist!));
        final path = (await playlist.readAsLines()).last;
        expect(
          path,
          folderName.isEmpty
              ? './Music/Band/Album/01 - Day.flac'
              : './Band/Album/01 - Day.flac',
        );
        expect(await File(p.join(directory, path)).readAsString(), '1234');
      }
    },
  );

  test('refuses traversal, symlinks and a disconnected mount', () async {
    final source = File(first.source);
    final config = await Directory(p.join(player.path, '.rockbox')).create();
    await expectLater(
      DeviceFolder(config.path, config.path).publish(source, 'Music/song.flac'),
      throwsFormatException,
    );
    expect(
      const DeviceFolder(
        'content://provider/tree/card%3A.rockbox%2Ffonts',
        'fonts',
      ).isFirmwareFolder,
      isTrue,
    );
    await expectLater(
      folder.publish(source, '../escape'),
      throwsFormatException,
    );
    if (!Platform.isWindows) {
      await Link(p.join(player.path, 'Music')).create(root.path);
      expect((await send([first])).failed, 1);
      expect(await Directory(p.join(root.path, 'Band')).exists(), isFalse);
    }
    await player.delete(recursive: true);
    expect((await send([first])).failed, 1);
    expect(await player.exists(), isFalse);
  });

  test(
    'Android uses the picked tree and releases the input document copy',
    () async {
      const tree = 'content://provider/tree/card%3AMusic';
      folder = const DeviceFolder(tree, 'SD Card/Music');
      final copy = await File(
        first.source,
      ).copy(p.join(root.path, 'temp.flac'));
      final writes = <String, String>{};
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method == 'safCopyToTemp') return copy.path;
        final args = call.arguments as Map<Object?, Object?>;
        expect(args['tree_uri'], tree);
        if (call.method == 'safFreeBytes') return 12345;
        expect(call.method, 'safTransferFile');
        final name = [
          args['relative_dir'],
          args['file_name'],
        ].where((v) => v != '').join('/');
        writes[name] = await File(args['src_path']! as String).readAsString();
        return 'copied';
      });
      expect(await folder.freeBytes(), 12345);
      final result = await send([song('content://provider/document/123')]);
      expect(result.copied, 1);
      expect(writes['Band/Album/01 - Day.flac'], '1234');
      expect(writes['Mix.m3u8'], contains('./Band/Album/01 - Day.flac'));
      expect(await copy.exists(), isFalse);
    },
  );

  test('an unnamed Android Music tree does not nest Music twice', () async {
    final writes = <String>[];
    messenger.setMockMethodCallHandler(backend, (call) async {
      expect(call.method, 'safTransferFile');
      final args = call.arguments as Map<Object?, Object?>;
      writes.add(args['relative_dir']! as String);
      return 'copied';
    });
    for (final id in [
      'primary:Music',
      '1234-ABCD:Player/MUSIC',
      'primary:Mix:Music',
      'opaque:Music',
    ]) {
      final tree = 'content://provider/tree/${Uri.encodeComponent(id)}';
      folder = DeviceFolder(tree, tree);
      expect((await send([first])).copied, 1);
    }
    expect(writes, [
      'Band/Album',
      '',
      'Band/Album',
      '',
      'Music/Band/Album',
      'Music',
      'Music/Band/Album',
      'Music',
    ]);
  });

  test(
    'FFmpeg copies tags and artwork to the player in all three formats',
    () async {
      debugDesktopPlatformOverride = true;
      RustFfiBackend.debugShared = RustFfiBackend(
        loadConfig: () async => DesktopBackendConfig(
          appSupportDir: root.path,
          documentsDir: root.path,
          tempDir: root.path,
        ),
      );
      addTearDown(() => RustFfiBackend.debugShared = null);
      final music = await Directory(p.join(root.path, 'music')).create();
      await PlatformBridge.initExtensionSystem(
        p.join(root.path, 'extensions'),
        p.join(root.path, 'data'),
        masterKey: base64Encode(List.filled(32, 0)),
        lyricsProviders: const [],
        lyricsFetchOptions: const {},
        allowedDirectories: [music.path],
      );
      final audio = File(p.join(music.path, 'track.wav'));
      final cover = File(p.join(music.path, 'folder.jpg'));
      for (final args in [
        [
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:duration=1',
          '-metadata',
          'title=Day',
          audio.path,
        ],
        [
          '-f',
          'lavfi',
          '-i',
          'color=blue:size=96x96',
          '-frames:v',
          '1',
          cover.path,
        ],
      ]) {
        final command = await Process.run('ffmpeg', args);
        expect(command.exitCode, 0, reason: command.stderr.toString());
      }
      final original = await audio.readAsBytes();
      for (final format in [
        DeviceFormat.mp3,
        DeviceFormat.aac,
        DeviceFormat.flac,
      ]) {
        final result = await send(
          [song(audio.path)],
          format: format,
          preset: DevicePreset.rockbox,
        );
        expect(result.copied, 1, reason: format.name);
        expect(result.artworkFailed, 0);
        expect(await onPlayer('Band/Album/cover.jpg').length(), greaterThan(0));
        final ext = format == DeviceFormat.aac ? 'm4a' : format.name;
        final file = onPlayer('Band/Album/01 - Day.$ext');
        final probe = await Process.run('ffprobe', [
          '-v',
          'error',
          '-show_streams',
          '-show_format',
          '-of',
          'json',
          file.path,
        ]);
        expect(probe.exitCode, 0, reason: probe.stderr.toString());
        final info = jsonDecode(probe.stdout as String) as Map<String, dynamic>;
        final streams = (info['streams'] as List).cast<Map<String, dynamic>>();
        expect(streams.first['codec_name'], format.name);
        expect(
          streams.any((stream) => stream['codec_type'] == 'video'),
          isTrue,
        );
        final tags =
            (info['format'] as Map<String, dynamic>)['tags']
                as Map<String, dynamic>;
        expect(tags['title'] ?? tags['TITLE'], 'Day');
        expect(await audio.readAsBytes(), original);
        final repeated = await send(
          [song(audio.path)],
          format: format,
          preset: DevicePreset.rockbox,
        );
        expect(repeated.skipped, 1, reason: format.name);
      }
      await cover.delete();
      await onPlayer('Band/Album/cover.jpg').delete();
      final embedded = await onPlayer(
        'Band/Album/01 - Day.flac',
      ).copy(p.join(music.path, 'embedded.flac'));
      final result = await send([
        song(embedded.path),
      ], preset: DevicePreset.fiio);
      expect(result.skipped, 1);
      expect(await onPlayer('Band/Album/cover.jpg').length(), greaterThan(0));

      final existing = onPlayer('Band/Album/cover.jpg');
      await existing.writeAsString('custom artwork');
      final conflict = await send([
        song(embedded.path),
      ], preset: DevicePreset.rockbox);
      expect(conflict.skipped, 1);
      expect(conflict.artworkFailed, 1);
      expect(await existing.readAsString(), 'custom artwork');
      final walkman = await send([
        song(embedded.path),
      ], preset: DevicePreset.walkman);
      expect(walkman.artworkFailed, 0);
      expect(await onPlayer('Band/Album/Album.jpg').length(), greaterThan(0));
      expect(await existing.readAsString(), 'custom artwork');
    },
    skip: Platform.environment['MORNYE_DESKTOP_LIB'] == null,
  );
}
