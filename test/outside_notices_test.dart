import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Colors;
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_run_songs.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/version_watch_provider.dart';
import 'package:mornye/services/notification_link.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/outside/notice.dart';
import 'package:mornye/services/outside/notice_details.dart';
import 'package:mornye/services/outside/notice_pictures.dart';
import 'package:mornye/services/outside/outside_bridge.dart';
import 'package:mornye/services/version_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps what the systems other than Android are asked to show.
class _Plugin extends Fake implements FlutterLocalNotificationsPlugin {
  final shown =
      <int, ({String? title, String? body, NotificationDetails? of})>{};
  late DidReceiveNotificationResponseCallback onResponse;
  InitializationSettings? settings;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    this.settings = settings;
    onResponse = onDidReceiveNotificationResponse!;
    return true;
  }

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async => null;

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() => null;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async => shown[id] = (title: title, body: body, of: notificationDetails);
}

Future<String> _cover(Directory folder, String name, ui.Color color) async {
  final png = await drawOutsidePng(
    const ui.Size(40, 30),
    1,
    (canvas) => canvas.drawColor(color, ui.BlendMode.src),
  );
  final file = File('${folder.path}/$name.png');
  await file.writeAsBytes(png);
  return file.path;
}

Future<ui.Color> _pixel(String path, int x, int y) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  final image = (await codec.getNextFrame()).image;
  final data = (await image.toByteData())!;
  final at = (y * image.width + x) * 4;
  final color = ui.Color.fromARGB(
    data.getUint8(at + 3),
    data.getUint8(at),
    data.getUint8(at + 1),
    data.getUint8(at + 2),
  );
  image.dispose();
  codec.dispose();
  return color;
}

DownloadItem _item(String id, DownloadStatus status) => DownloadItem(
  id: id,
  track: _track(id),
  service: 'example-provider',
  createdAt: DateTime(2026),
  status: status,
);

Track _track(String id) => Track(
  id: id,
  name: 'Song $id',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
);

RunSong _song(String name, {String cover = ''}) => (
  title: name,
  artist: 'Artist',
  album: 'Album',
  cover: cover,
  state: RunSongState.done,
);

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Directory folder;
  late _Plugin plugin;
  late NotificationService service;

  void on(TargetPlatform platform) {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
  }

  /// Android's own side: keeps the calls and answers as [answer] says.
  List<MethodCall> native([Object? Function(MethodCall call)? answer]) {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(OutsideBridge.channel, (call) async {
      calls.add(call);
      return answer?.call(call);
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(OutsideBridge.channel, null),
    );
    return calls;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    folder = await Directory.systemTemp.createTemp('mornye_notices_');
    addTearDown(() => folder.delete(recursive: true));
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    plugin = _Plugin();
    service = NotificationService.forTesting(plugin)
      ..updateStrings(AppLocalizationsEn());
  });

  group('a run of downloads', () {
    test('keeps its order and what became of each song', () {
      final run = DownloadRunSongs()
        ..end('a', _track('a'), failed: false)
        ..end('b', _track('b'), failed: true);
      final items = [
        _item('c', DownloadStatus.downloading),
        _item('d', DownloadStatus.queued),
        _item('a', DownloadStatus.completed),
      ];
      List<String> states(List<RunSong> songs) => [
        for (final song in songs) '${song.title} ${song.state.name}',
      ];
      expect(states(run.around(items, limit: 9)), [
        'Song a done',
        'Song b failed',
        'Song c now',
        'Song d waiting',
      ]);
      expect(run.done.single.title, 'Song a');
      expect(run.lost.single.title, 'Song b');

      // Tried again, a song leaves its old place and ends anew.
      expect(
        states(
          run.around([_item('b', DownloadStatus.queued), ...items], limit: 9),
        ),
        ['Song a done', 'Song c now', 'Song b waiting', 'Song d waiting'],
      );
      run.end('b', _track('b'), failed: false);
      expect(run.lost, isEmpty);
    });

    test('shows the songs around the current one when it is long', () {
      final run = DownloadRunSongs();
      for (var i = 0; i < 20; i++) {
        run.end('$i', _track('$i'), failed: false);
      }
      final items = [
        _item('20', DownloadStatus.downloading),
        for (var i = 21; i < 40; i++) _item('$i', DownloadStatus.queued),
      ];
      final songs = run.around(items, limit: 12);
      expect(songs, hasLength(12));
      expect(songs.first.title, 'Song 14');
      expect(songs[6].state, RunSongState.now);
      // Near the end the list stays full.
      expect(run.around(items.take(2), limit: 12), hasLength(12));
    });

    test('is sent again only when a song changed', () {
      final run = DownloadRunSongs();
      final items = [_item('a', DownloadStatus.downloading)];
      expect(run.changed(items, limit: 12), hasLength(1));
      expect(run.changed(items, limit: 12), isNull);
      run.end('a', _track('a'), failed: false);
      expect(run.changed(const [], limit: 12)?.single.state, RunSongState.done);
      run.reset();
      expect(run.done, isEmpty);
    });
  });

  test('Android draws a notice itself, with its buttons and link', () async {
    on(TargetPlatform.android);
    final calls = native();
    await service.showNewEpisodes(
      [(showTitle: 'Example Show', episodeTitle: 'Episode 1')],
      feedUrl: 'https://example.com/feed.xml',
      episode: 'one',
      covers: ['https://example.com/show.jpg'],
    );
    final call = calls.singleWhere((call) => call.method == 'show');
    final values = call.arguments as Map;
    expect(values['title'], 'Example Show');
    expect(values['text'], 'Episode 1');
    expect(values['channel'], 'new_episodes');
    expect(values['square'], isTrue);
    expect(values['covers'], ['https://example.com/show.jpg']);
    expect(values['buttons'], [
      {'id': 'play', 'title': 'Play', 'opens': true},
      {'id': 'download', 'title': 'Download', 'opens': true},
    ]);
    expect(NotificationLink.parse(values['link'] as String)?.episode, 'one');
    expect(plugin.shown, isEmpty);
  });

  test('a notice still comes when Android cannot draw it', () async {
    on(TargetPlatform.android);
    native((_) => throw PlatformException(code: 'draw'));
    await service.showLibraryScanComplete(totalTracks: 12, newSongs: 3);
    expect(plugin.shown[NotificationService.libraryScanId]?.title, isNotNull);
  });

  test('finished downloads go to Android with every song', () async {
    on(TargetPlatform.android);
    final calls = native();
    await service.showQueueComplete(
      completedCount: 1,
      failedCount: 1,
      done: [_song('One')],
      lost: [_song('Two')],
    );
    final values = calls.last.arguments as Map;
    expect(calls.last.method, 'downloadsDone');
    expect((values['done'] as List).single, containsPair('title', 'One'));
    expect((values['lost'] as List).single, containsPair('title', 'Two'));
    // Songs the queue has forgotten are only counted.
    await service.showQueueComplete(
      completedCount: 3,
      failedCount: 0,
      done: [_song('One')],
    );
    expect(calls.last.method, 'show');
  });

  test('one song has its own notice, a song of a run has none', () async {
    on(TargetPlatform.linux);
    Future<void> finish(int done, int total) => service.showDownloadComplete(
      trackName: 'One',
      artistName: 'Artist',
      completedCount: done,
      totalCount: total,
    );
    await finish(1, 4);
    expect(plugin.shown, isEmpty);
    await finish(1, 1);
    expect(plugin.shown, hasLength(1));
  });

  test('a notice that is switched off stays away', () async {
    on(TargetPlatform.linux);
    service.updateLook(const OutsideLook(downloads: false, library: false));
    await service.showQueueComplete(completedCount: 2, failedCount: 0);
    await service.showDownloadComplete(trackName: 'One', artistName: 'Artist');
    await service.showQueueCanceled(canceledCount: 2);
    await service.showLibraryScanComplete(totalTracks: 12);
    await service.showLibraryScanCancelled();
    expect(plugin.shown, isEmpty);
    // A scan that failed is said all the same.
    await service.showLibraryScanFailed('unreadable');
    expect(plugin.shown, hasLength(1));
  });

  test('Windows and Linux get the drawn pictures and the buttons', () async {
    final covers = [
      await _cover(folder, 'red', Colors.red),
      await _cover(folder, 'blue', Colors.blue),
    ];
    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      on(platform);
      await service.showQueueComplete(
        completedCount: 2,
        failedCount: 1,
        done: [
          _song('One', cover: covers[0]),
          _song('Two', cover: covers[1]),
        ],
      );
      final shown = plugin.shown[NotificationService.downloadProgressId]!;
      final windows = shown.of!.windows!;
      expect(windows.images.map((image) => image.placement), [
        WindowsImagePlacement.appLogoOverride,
        WindowsImagePlacement.hero,
      ]);
      final retry = NotificationLink.parse(windows.actions.first.arguments);
      expect(retry?.button, 'retry');
      expect(retry?.count, 2);
      expect(shown.of!.linux!.actions.map((action) => action.key), [
        'retry',
        'play',
      ]);
    }
  });

  test('a button that was pressed comes with the link', () async {
    on(TargetPlatform.linux);
    await service.showNewVersion(version: '9.1.0', changes: ['One', 'Two']);
    final opened = <NotificationLink>[];
    service.onOpen = opened.add;
    void press(String? button) => plugin.onResponse(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        actionId: button,
        payload: const NotificationLink(
          NotificationPage.update,
          version: '9.1.0',
        ).encode(),
      ),
    );
    press('download');
    expect(opened.single.button, 'download');
    expect(opened.single.version, '9.1.0');
    // Windows repeats the whole payload as the button.
    press('{"kind":"page"}');
    expect(opened.last.button, '');
    // "Later" only takes the notice away.
    press('later');
    expect(opened, hasLength(2));
  });

  test('Apple knows every row of buttons a notice can have', () async {
    on(TargetPlatform.macOS);
    final known = {
      for (final category in noticeCategories((button) => button.name))
        category.identifier: category.actions.length,
    };
    const link = NotificationLink(NotificationPage.downloads);
    for (final row in [
      [NoticeButton.play, NoticeButton.open],
      [NoticeButton.play, NoticeButton.download],
      [NoticeButton.retry, NoticeButton.play],
      [NoticeButton.retry],
      [NoticeButton.download, NoticeButton.skip],
      [NoticeButton.install, NoticeButton.later],
    ]) {
      final details = noticeDetails(
        Notice(
          id: 1,
          channel: NoticeChannel.alerts,
          title: 'Title',
          link: link.encode(),
          buttons: {for (final button in row) button: button.name},
        ),
      );
      expect(known[details.macOS!.categoryIdentifier], row.length);
    }
  });

  test('pictures are drawn from the covers', () async {
    on(TargetPlatform.linux);
    final red = await _cover(folder, 'red', const ui.Color(0xffff0000));
    Notice notice({List<String> covers = const [], bool picture = true}) =>
        Notice(
          id: 7,
          channel: NoticeChannel.downloads,
          title: 'Title',
          covers: covers,
          picture: picture,
          mark: NoticeMark.done,
        );
    final (:badge, :poster) = await NoticePictures.draw(
      notice(covers: [red]),
      const OutsideLook(),
    );
    // Three pixels for each point; the cover is in the middle.
    expect(await _pixel(badge!, 96, 96), const ui.Color(0xffff0000));
    expect((await _pixel(badge, 0, 0)).a, 0);
    expect(await _pixel(poster!, 178 * 3, 92 * 3), const ui.Color(0xffff0000));
    // A picture never has holes: it is a full card.
    expect((await _pixel(poster, 0, 0)).a, 1);

    // The files of the notice before it are gone.
    final again = await NoticePictures.draw(
      notice(covers: [red]),
      const OutsideLook(pictures: false),
    );
    expect(again.poster, isNull);
    expect(File(badge).existsSync(), isFalse);
    expect(File(again.badge!).existsSync(), isTrue);

    // A cover that cannot be read leaves a tile in its place.
    final lost = await NoticePictures.draw(
      notice(covers: ['${folder.path}/none.png']),
      const OutsideLook(),
    );
    expect((await _pixel(lost.badge!, 96, 40)).a, 1);

    final plain = await NoticePictures.draw(
      const Notice(id: 8, channel: NoticeChannel.alerts, title: 'Title'),
      const OutsideLook(),
    );
    expect(plain, (badge: null, poster: null));
  });

  test('a gray cover keeps a gray card', () {
    final gray = outsideTones(const ui.Color(0xff808080));
    expect(gray.card.r, gray.card.b);
    expect(gray.accent.r, gray.accent.b);
    final red = outsideTones(const ui.Color(0xffc04040));
    expect(red.accent.r, greaterThan(red.accent.b));
  });

  group('new versions', () {
    test('a release says its first points in short', () {
      expect(
        releaseHighlights(
          '# 9.1.0\n\n### Added\n\n'
          '- **Shapes** for `covers` in [notices](https://example.com). '
          'More of it.\n'
          '* A second point.\nPlain text\n- \n'
          '- **A new heading**: What it means, at length.\n- Fourth',
        ),
        ['Shapes for covers in notices', 'A second point', 'A new heading'],
      );
      expect(releaseHighlights('- **A heading:** More of it.'), ['A heading']);
      expect(releaseHighlights('Nothing listed'), isEmpty);
    });

    test('are told once, and never when skipped', () async {
      on(TargetPlatform.linux);
      expect(await VersionMemory.told('9.1.0'), isFalse);
      await VersionMemory.tell('9.1.0');
      expect(await VersionMemory.told('9.1.0'), isTrue);
      expect(await VersionMemory.told('9.2.0'), isFalse);
      await VersionMemory.skip('9.2.0');
      expect(await VersionMemory.skipped('9.2.0'), isTrue);
      expect(await VersionMemory.skipped('9.1.0'), isFalse);
    });

    test('Android looks by itself as the settings say', () async {
      on(TargetPlatform.android);
      final calls = native(
        (call) => call.method == 'skippedVersion' ? '9.3.0' : null,
      );
      expect(await VersionMemory.skipped('9.3.0'), isTrue);
      ProviderContainer container(AppSettings settings) {
        final container = ProviderContainer(
          overrides: [initialSettingsProvider.overrideWithValue(settings)],
        );
        addTearDown(container.dispose);
        return container;
      }

      container(const AppSettings()).read(versionWatchProvider).refresh();
      await Future<void>.delayed(Duration.zero);
      final values = calls.last.arguments as Map;
      expect(calls.last.method, 'versionCheck');
      expect(values['channel'], 'stable');
      expect(values['title'], contains('{version}'));
      expect(Uri.parse(values['url'] as String).scheme, 'https');

      container(
        const AppSettings(outsideLook: OutsideLook(versions: false)),
      ).read(versionWatchProvider).refresh();
      await Future<void>.delayed(Duration.zero);
      expect(calls.last.method, 'versionCheck');
      expect(calls.last.arguments, isNull);
    });
  });
}
