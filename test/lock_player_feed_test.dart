import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/services/lock_player_feed.dart';
import 'package:mornye/services/lock_player_service.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Handler extends BaseAudioHandler {
  final asked = <String>[];

  @override
  Future<void> play() async => asked.add('play');
  @override
  Future<void> pause() async => asked.add('pause');
  @override
  Future<void> seek(Duration position) async =>
      asked.add('seek ${position.inSeconds}');
  @override
  Future<void> skipToNext() async => asked.add('next');
  @override
  Future<void> skipToPrevious() async => asked.add('previous');
  @override
  Future<void> skipToQueueItem(int index) async => asked.add('to $index');
  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode mode) async =>
      asked.add('shuffle ${mode.name}');
  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode mode) async =>
      asked.add('repeat ${mode.name}');

  void at(int index, {bool playing = true, int seconds = 0, DateTime? time}) =>
      playbackState.add(
        PlaybackState(
          playing: playing,
          processingState: AudioProcessingState.ready,
          updatePosition: Duration(seconds: seconds),
          updateTime: time,
          queueIndex: index,
        ),
      );
}

/// Lyrics that are there at once, or once [file] is read.
class _Metadata extends PlayerMetadataController {
  _Metadata(this.words, [this.file]);

  final Map<String, String> words;
  final Future<void>? file;
  ParsedLyrics _lyrics = ParsedLyrics.empty;
  bool _reads = false;

  @override
  ParsedLyrics get lyrics => _lyrics;
  @override
  bool get loading => _reads;

  @override
  Future<void> load(
    MediaItem? item, {
    bool inspectUnresolvedContentUri = false,
  }) async {
    if (file != null) {
      _lyrics = ParsedLyrics.empty;
      notifyListeners();
      _reads = true;
      notifyListeners();
      await file;
      _reads = false;
    }
    _lyrics = LyricsParser.parse(words[item?.id] ?? '');
    notifyListeners();
  }
}

MediaItem _song(String id, {Uri? cover}) => MediaItem(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  duration: const Duration(seconds: 200),
  artUri: cover,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  LockPlayerFeed feed([Map<String, String> words = const {}]) => LockPlayerFeed(
    metadata: () => _Metadata(words),
    extractCover: (_) async => null,
    lyricsOffset: (_) async => Duration.zero,
  );

  test('the page learns the song, the ones beside it and its cover', () async {
    final folder = await Directory.systemTemp.createTemp('lock_player');
    addTearDown(() => folder.delete(recursive: true));
    final cover = File('${folder.path}/cover.jpg')..writeAsBytesSync([1]);
    final handler = _Handler();
    final player = feed()..bind(handler);
    handler.queue.add([_song('a'), _song('b', cover: cover.uri), _song('c')]);
    handler.mediaItem.add(handler.queue.value[1]);
    handler.at(1, seconds: 12, time: DateTime(2026));
    await pumpEventQueue();
    // Nothing is followed until somebody wants the page.
    expect(player.state.value.song, isNull);

    player.active = true;
    await pumpEventQueue();
    final state = player.state.value;
    expect(state.song?.title, 'Song b');
    expect(state.song?.cover, cover.path);
    expect(state.previous?.id, 'a');
    expect(state.next?.id, 'c');
    expect(state.playing, isTrue);
    expect(state.canLove, isTrue);
    final start = DateTime(2026).millisecondsSinceEpoch;
    expect(state.secondsAt(start + 3000), closeTo(15, .01));

    player.active = false;
    expect(player.state.value.song, isNull);
  });

  test('a position on its way tells nothing, a seek does', () async {
    final handler = _Handler();
    final player = feed()
      ..bind(handler)
      ..active = true;
    handler.queue.add([_song('a')]);
    handler.mediaItem.add(handler.queue.value.first);
    handler.at(0, seconds: 10, time: DateTime(2026));
    await pumpEventQueue();
    var told = 0;
    player.state.addListener(() => told++);
    handler.at(0, seconds: 20, time: DateTime(2026, 1, 1, 0, 0, 10));
    await pumpEventQueue();
    expect(told, 0);
    handler.at(0, seconds: 90, time: DateTime(2026, 1, 1, 0, 0, 11));
    await pumpEventQueue();
    expect(told, 1);
    expect(player.state.value.position, const Duration(seconds: 90));
  });

  test('timed lyrics come with their words, plain ones not', () async {
    final handler = _Handler();
    final player =
        feed({
            'a':
                '[00:01.00]<00:01.00>Paper <00:01.50>boats\n'
                '[00:05.00]Carry my name',
            'b': 'No time\nin these',
          })
          ..bind(handler)
          ..active = true;
    handler.queue.add([_song('a'), _song('b')]);
    handler.mediaItem.add(handler.queue.value.first);
    await pumpEventQueue();
    final lyrics = player.lyrics.value;
    expect(lyrics.id, 'a');
    expect(
      [for (final line in lyrics.lines) line.text],
      ['Paper boats', 'Carry my name'],
    );
    expect(lyrics.lines.first.words, [(1.0, 0), (1.5, 6)]);

    handler.mediaItem.add(handler.queue.value.last);
    await pumpEventQueue();
    expect(player.lyrics.value.id, 'b');
    expect(player.lyrics.value.lines, isEmpty);
  });

  test('lyrics still being read are not told as none', () async {
    final file = Completer<void>();
    final handler = _Handler();
    final player =
        LockPlayerFeed(
            metadata: () =>
                _Metadata({'a': '[00:01.00]Paper boats'}, file.future),
            extractCover: (_) async => null,
            lyricsOffset: (_) async => Duration.zero,
          )
          ..bind(handler)
          ..active = true;
    final told = <LockPlayerLyrics>[];
    player.lyrics.addListener(() => told.add(player.lyrics.value));
    handler.queue.add([_song('a')]);
    handler.mediaItem.add(handler.queue.value.first);
    await pumpEventQueue();
    expect(told.where((lyrics) => lyrics.id == 'a'), isEmpty);

    file.complete();
    await pumpEventQueue();
    expect([for (final line in told.last.lines) line.text], ['Paper boats']);
  });

  test('the page moves the player', () async {
    final handler = _Handler();
    final player = feed()
      ..bind(handler)
      ..active = true;
    handler.queue.add([_song('a'), _song('b')]);
    handler.mediaItem.add(handler.queue.value.first);
    handler.at(0);
    await player.command('toggle');
    handler.at(0, playing: false);
    await player.command('toggle');
    await player.command('skip', 1);
    // Past the end the player decides, as with its own buttons.
    await player.command('skip', -1);
    await player.command('seek', 42000);
    await player.command('shuffle', 1);
    await player.command('shuffle', 0);
    await player.command('repeat', AudioServiceRepeatMode.one.index);
    await player.command('repeat', 90);
    expect(handler.asked, [
      'pause',
      'play',
      'to 1',
      'previous',
      'seek 42',
      'shuffle all',
      'shuffle none',
      'repeat one',
    ]);
  });

  test('two fast skips can arrive before the queue has caught up', () async {
    final handler = _Handler();
    final player = feed()
      ..bind(handler)
      ..active = true;
    handler.queue.add([for (final id in 'abcde'.split('')) _song(id)]);
    handler.mediaItem.add(handler.queue.value[1]);
    handler.at(1);
    await pumpEventQueue();
    player.listFor(null, quickSkip: true);
    expect(player.state.value.later.single.id, 'd');
    await player.command('skip', 1, (index: 2, id: 'c'));
    await player.command('skip', 1, (index: 3, id: 'd'));
    expect(handler.asked, ['to 2', 'to 3']);

    // An old request must never jump to a replacement in the same slot.
    handler.queue.add([_song('a'), _song('b'), _song('e')]);
    await player.command('skip', 1, (index: 2, id: 'c'));
    await player.command('skip', 1, (index: 3, id: 'd'));
    expect(handler.asked, ['to 2', 'to 3']);
    player.active = false;
  });

  test('a page with a list learns the songs it has room for', () async {
    final handler = _Handler();
    final player = feed()
      ..bind(handler)
      ..active = true;
    handler.queue.add([for (final id in 'abcdefgh'.split('')) _song(id)]);
    handler.mediaItem.add(handler.queue.value[1]);
    handler.at(1);
    await pumpEventQueue();
    expect(player.state.value.index, 1);
    expect(player.state.value.next?.id, 'c');
    expect(player.state.value.later, isEmpty);

    final record = readyLockLooks.firstWhere((look) => look.id == 'record');
    final page = record.page(LookForm.phone);
    final list = record.withPage(
      LookForm.phone,
      page.copyWith(
        parts: {...page.parts, LookPart.nextSong},
        items: {
          ...page.items,
          LookSlot.next: const LookItem.box(24, 500, 364, 186),
        },
      ),
    );
    player.listFor(list);
    String later() =>
        [for (final song in player.state.value.later) song.id].join();
    expect(later(), 'de');
    handler.mediaItem.add(handler.queue.value[5]);
    handler.at(5);
    await pumpEventQueue();
    expect(later(), 'h');
    player.listFor(record);
    expect(later(), isEmpty);
  });

  test('a skip goes to a known song before the player answers', () {
    LockPlayerSong song(String id) =>
        LockPlayerSong(id: id, title: id, artist: '');
    final state = LockPlayerState(
      song: song('b'),
      previous: song('a'),
      next: song('c'),
      later: [song('d'), song('e')],
      index: 4,
      playing: true,
      speed: 1,
    );
    final on = state.skipped(2, at: 9)!;
    expect((on.previous?.id, on.song?.id, on.next?.id), ('c', 'd', 'e'));
    expect((on.index, on.at, on.position), (6, 9, Duration.zero));
    expect(on.later, isEmpty);
    final back = state.skipped(-1, at: 9)!;
    expect((back.previous, back.song?.id, back.index), (null, 'a', 3));
    expect([for (final song in back.later) song.id], ['c', 'd', 'e']);
    expect(state.skipped(-2, at: 9), isNull);
    expect(state.skipped(4, at: 9), isNull);
  });

  test('state and lyrics survive the way to the other engine', () {
    const state = LockPlayerState(
      song: LockPlayerSong(
        id: 'a',
        title: 'Song',
        artist: 'Artist',
        cover: '/cover',
        length: Duration(seconds: 200),
      ),
      later: [
        LockPlayerSong(id: 'c', title: 'Later', artist: 'Artist', cover: '/c'),
      ],
      index: 3,
      playing: true,
      position: Duration(seconds: 7),
      at: 5,
      speed: 1.25,
      loved: true,
      canLove: true,
      shuffled: true,
      repeat: AudioServiceRepeatMode.all,
    );
    final back = LockPlayerState.fromMap(state.toMap());
    expect(back.toMap(), state.toMap());
    expect(back.song, state.song);
    expect(back.next, isNull);
    const lyrics = LockPlayerLyrics('a', [
      LockPlayerLine(1.5, 'Paper boats', [(1.5, 0), (2, 6)]),
    ]);
    expect(LockPlayerLyrics.fromMap(lyrics.toMap()).toMap(), lyrics.toMap());
  });

  test('a look survives the settings file, and so do odd ones', () {
    const look = LockPlayerLook(
      enabled: true,
      style: LockPlayerStyle.lyrics,
      whilePaused: true,
      movingCovers: false,
      swipeSkips: false,
      idleMinutes: 10,
      design: OutsideStyle.mornye,
    );
    expect(LockPlayerLook.fromJson(look.toJson()), look);
    expect(
      LockPlayerLook.fromJson(const {'style': 'star', 'idleMinutes': 7}),
      const LockPlayerLook(),
    );
    final settings = AppSettings.fromJson(
      const AppSettings(lockPlayer: look).toJson(),
    );
    expect(settings.lockPlayer, look);
    expect(AppSettings.fromJson(const {}).lockPlayer, const LockPlayerLook());
  });

  test('Android hears of a lock screen people made', () async {
    final made = readyLockLooks
        .firstWhere((look) => look.id == 'bedside')
        .copyWith(id: 'bedside-1', base: 'bedside');
    SharedPreferences.setMockInitialValues({
      LookKind.lock.prefsKey: jsonEncode({
        'chosen': made.id,
        'own': [made.toJson()],
      }),
      'custom_font_id': 'mine',
      kAccentPaletteKey: 'vibrant',
    });
    const channel = MethodChannel('test/lock_player');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var look = <Object?, Object?>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'look') look = call.arguments as Map<Object?, Object?>;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = LockPlayerService(
      channel: channel,
      feed: feed(),
      android: true,
      desktop: false,
      files: () async => '/files',
    );
    PlayerLook? own() => switch (look['own']) {
      final String own => lockLookFrom(jsonDecode(own)),
      _ => null,
    };

    // The app itself is closed, so what it saved counts.
    service.configure(
      const AppSettings(lockPlayer: LockPlayerLook(enabled: true)),
    );
    await pumpEventQueue();
    expect(own(), made);
    expect((look['files'], look['customize']), ('/files', true));
    expect(look['palette'], 'vibrant');

    service
      ..setTheme(
        'dark',
        AppThemeStyle.material,
        color: 7,
        palette: AccentPalette.faithful,
        font: 'system',
      )
      ..setLook(readyLockLooks[5]);
    await pumpEventQueue();
    expect(own(), readyLockLooks[5]);
    expect(
      (look['color'], look['palette'], look['font']),
      (7, 'faithful', 'system'),
    );

    // The app's own three need nothing of it, and neither does its other
    // style.
    service.setLook(readyLockLooks.first);
    await pumpEventQueue();
    expect(own(), isNull);
    service
      ..setLook(made)
      ..setTheme('dark', AppThemeStyle.mornye, color: 7, font: 'system');
    await pumpEventQueue();
    expect(own(), isNull);
    expect((look['mornye'], look['customize']), (true, false));
    service.configure(const AppSettings());
    await pumpEventQueue();
  });

  test('Android hears of the page only once it is wanted', () async {
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('test/lock_player');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final told = <String, Object?>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      told[call.method] = call.arguments;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final handler = _Handler();
    final service = LockPlayerService(
      channel: channel,
      feed: feed(),
      android: true,
      desktop: false,
    )..feed.bind(handler);
    handler.queue.add([_song('a')]);
    handler.mediaItem.add(handler.queue.value.first);
    handler.at(0);

    service.configure(const AppSettings());
    await pumpEventQueue();
    expect(told, isEmpty);

    service.configure(
      const AppSettings(lockPlayer: LockPlayerLook(enabled: true)),
    );
    await pumpEventQueue();
    expect((told['look']! as Map)['style'], 'clock');
    expect(((told['state']! as Map)['song'] as Map)['title'], 'Song a');

    // The page's button comes back through the same channel.
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        const MethodCall('command', {'name': 'toggle', 'value': 0}),
      ),
      (_) {},
    );
    expect(handler.asked, ['pause']);

    service.configure(const AppSettings());
    await pumpEventQueue();
    expect((told['look']! as Map)['enabled'], isFalse);
    expect(service.feed.active, isFalse);
  });
}
