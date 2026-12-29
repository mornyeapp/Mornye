import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/services/lock_screen_lyrics.dart';
import 'package:mornye/services/player_widget_service.dart';
import 'package:mornye/services/playback_notification.dart';

class _Player extends BaseAudioHandler {
  final actions = <String>[];

  @override
  Future<void> play() async {
    actions.add('play');
    playbackState.add(playbackState.value.copyWith(playing: true));
  }

  @override
  Future<void> pause() async {
    actions.add('pause');
    playbackState.add(playbackState.value.copyWith(playing: false));
  }

  @override
  Future<void> skipToNext() async => actions.add('next');

  @override
  Future<void> skipToPrevious() async => actions.add('previous');

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    actions.add('shuffle ${shuffleMode.name}');
    playbackState.add(playbackState.value.copyWith(shuffleMode: shuffleMode));
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    actions.add('repeat ${repeatMode.name}');
    playbackState.add(playbackState.value.copyWith(repeatMode: repeatMode));
  }

  @override
  Future<void> skipToQueueItem(int index) async => actions.add('to $index');

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async => actions.add('media $mediaId');

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async => actions.add(name);
}

class _WidgetService extends PlayerWidgetService {
  _WidgetService({
    required super.channel,
    required super.loadArtwork,
    required super.extractCover,
    super.lyricLine,
    super.onWidgetPresent,
    super.coverPatience = Duration.zero,
  });

  int publishes = 0;

  @override
  Future<void> publish({bool force = false}) {
    publishes++;
    return super.publish(force: force);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/player_widget');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _WidgetService service;
  late _Player player;
  late List<Map<Object?, Object?>> updates;
  late Map<String, Completer<PlayerWidgetArtwork?>> images;
  late int installedWidgets;
  late ValueNotifier<PlacedLyricLine?> lyricLine;
  late List<bool> widgetPresent;
  late Map<String, String> fileCovers;

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  MediaItem item(String id) => MediaItem(
    id: id,
    title: 'Track $id',
    artist: 'Example Artist',
    album: 'Example Album',
    artUri: Uri.file('/artwork/$id.png'),
    extras: const {'source': '/private/music.flac'},
  );

  Future<Object?> nativeEvent(String method, Object? arguments) {
    final result = Completer<Object?>();
    messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, arguments)),
      (data) {
        try {
          result.complete(channel.codec.decodeEnvelope(data!));
        } catch (error) {
          result.completeError(error);
        }
      },
    );
    return result.future;
  }

  Future<Object?> command(String action) => nativeEvent('command', action);

  _WidgetService serve([
    Duration coverPatience = Duration.zero,
  ]) => _WidgetService(
    channel: channel,
    loadArtwork: (uri) async => uri == null
        ? null
        : (images[uri.toString()] ??= Completer<PlayerWidgetArtwork?>()).future,
    extractCover: (source) async => fileCovers[source],
    lyricLine: lyricLine,
    onWidgetPresent: widgetPresent.add,
    coverPatience: coverPatience,
  )..bind(player);

  setUp(() {
    updates = [];
    images = {};
    fileCovers = {};
    installedWidgets = 1;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getInstalledWidgetCount') return installedWidgets;
      if (call.method == 'update') {
        updates.add(Map<Object?, Object?>.from(call.arguments as Map));
      }
      return null;
    });
    player = _Player();
    lyricLine = ValueNotifier(null);
    widgetPresent = [];
    service = serve();
  });

  tearDown(() async {
    await service.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'no widgets skips artwork and first installed widget loads current cover',
    () async {
      installedWidgets = 0;
      await service.initialize((_) async {});
      player.mediaItem.add(item('one'));
      await settle();
      expect(images, isEmpty);
      expect(updates.last['title'], 'Track one');
      final added = nativeEvent('installedWidgetCountChanged', 1);
      await settle();
      images[item('one').artUri.toString()]!.complete(
        PlayerWidgetArtwork(Uint8List.fromList([1]), 0xff223344),
      );
      await added;
      expect(updates.any((update) => update['artwork'] != null), isTrue);
      final artworkWrites = updates
          .where((update) => update['artwork'] != null)
          .length;
      await player.play();
      await settle();
      expect(
        updates.where((update) => update['artwork'] != null).length,
        artworkWrites,
      );
      await nativeEvent('installedWidgetCountChanged', 0);
      player.mediaItem.add(item('two'));
      await settle();
      expect(images.containsKey(item('two').artUri.toString()), isFalse);
    },
  );

  test(
    'publishes track and transport changes without position tick writes',
    () async {
      player.mediaItem.add(item('one'));
      player.playbackState.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
          controls: const [
            MediaControl.skipToPrevious,
            MediaControl.pause,
            MediaControl.skipToNext,
          ],
        ),
      );
      await settle();
      final count = updates.length;
      final publishes = service.publishes;
      // Ticks that keep pace with the clock: the widget moves on alone.
      final started = player.playbackState.value;
      for (var second = 1; second < 20; second++) {
        player.playbackState.add(
          PlaybackState(
            playing: true,
            processingState: AudioProcessingState.ready,
            controls: [...started.controls],
            updatePosition: Duration(seconds: second),
            updateTime: started.updateTime.add(Duration(seconds: second)),
          ),
        );
      }
      await settle();
      expect(updates.length, count);
      expect(service.publishes, publishes);
      expect(updates.last['title'], 'Track one');
      expect(updates.last['canNext'], isTrue);
      expect(updates.last.toString(), isNot(contains('/private/music.flac')));
      await player.pause();
      await settle();
      expect(updates.last['playing'], isFalse);
      expect(updates.last['canPlay'], isTrue);
      player.playbackState.add(
        player.playbackState.value.copyWith(
          controls: const [MediaControl.play],
        ),
      );
      await settle();
      expect(updates.last['canPrevious'], isFalse);
      expect(updates.last['canNext'], isFalse);
      for (final control in [
        MediaControl.skipToPrevious,
        MediaControl.skipToNext,
      ]) {
        player.playbackState.add(
          player.playbackState.value.copyWith(controls: [control]),
        );
        await settle();
        expect(
          updates.last['canPrevious'],
          control == MediaControl.skipToPrevious,
        );
        expect(updates.last['canNext'], control == MediaControl.skipToNext);
      }
    },
  );

  test(
    'missing widget group backs off and recovers with the latest item',
    () async {
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'update') return null;
        if (++attempts == 1) {
          throw PlatformException(code: 'widget_group_unavailable');
        }
        updates.add(Map<Object?, Object?>.from(call.arguments as Map));
        return null;
      });
      player.mediaItem.add(item('one'));
      await player.play();
      await settle();
      player.mediaItem.add(item('two'));
      await player.pause();
      await settle();
      expect(attempts, 1);
      await service.publish(force: true);
      expect(attempts, 2);
      expect(updates.last['id'], 'two');
      expect(updates.last['playing'], isFalse);
      await player.play();
      await settle();
      expect(updates.last['playing'], isTrue);
    },
  );

  test('widget group retries on the next event after a minute', () async {
    await settle();
    fakeAsync((time) {
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'update' && ++attempts == 1) {
          throw PlatformException(code: 'widget_group_unavailable');
        }
        return null;
      });
      final timed = PlayerWidgetService(channel: channel)..bind(_Player());
      time.flushMicrotasks();
      expect(attempts, 1);
      time.elapse(const Duration(seconds: 59));
      unawaited(timed.publish());
      time.flushMicrotasks();
      expect(attempts, 1);
      time.elapse(const Duration(seconds: 1));
      expect(attempts, 1);
      unawaited(timed.publish());
      time.flushMicrotasks();
      expect(attempts, 2);
      unawaited(timed.dispose());
      time.flushMicrotasks();
    });
  });

  for (final code in ['widget_group_unavailable', 'widget_update']) {
    test('an installed widget recovers a paused song after $code', () async {
      await settle();
      fakeAsync((time) {
        final handler = _Player();
        final timed = PlayerWidgetService(channel: channel)..bind(handler);
        unawaited(timed.initialize((_) async {}));
        time.flushMicrotasks();
        var attempts = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'update') return null;
          if (++attempts == 1) throw PlatformException(code: code);
          updates.add(Map<Object?, Object?>.from(call.arguments as Map));
          return null;
        });
        handler.mediaItem.add(const MediaItem(id: 'one', title: 'First'));
        time.flushMicrotasks();
        handler.mediaItem.add(const MediaItem(id: 'two', title: 'Second'));
        time.flushMicrotasks();
        expect(attempts, 1);
        time.elapse(const Duration(seconds: 6));
        expect(attempts, 2);
        expect(updates.last['id'], 'two');
        expect(updates.last['playing'], isFalse);
        time.elapse(const Duration(minutes: 3));
        expect(attempts, 2);
        unawaited(timed.dispose());
        time.flushMicrotasks();
      });
    });
  }

  test('a denied widget write does not start a repeating timer', () async {
    await settle();
    fakeAsync((time) {
      final handler = _Player();
      final timed = PlayerWidgetService(channel: channel)..bind(handler);
      unawaited(timed.initialize((_) async {}));
      time.flushMicrotasks();
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'update') {
          attempts++;
          throw PlatformException(code: 'widget_group_unavailable');
        }
        return null;
      });
      handler.mediaItem.add(const MediaItem(id: 'one', title: 'First'));
      time.flushMicrotasks();
      time.elapse(const Duration(minutes: 3));
      expect(attempts, 2);
      expect(time.nonPeriodicTimerCount, 0);
      unawaited(timed.dispose());
      time.flushMicrotasks();
    });
  });

  test('failed updates retry even when transport is unchanged', () async {
    player.mediaItem.add(item('one'));
    await settle();
    var attempts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'update' && ++attempts == 1) {
        throw PlatformException(code: 'unavailable');
      }
      if (call.method == 'update') {
        updates.add(Map<Object?, Object?>.from(call.arguments as Map));
      }
      return null;
    });
    await player.play();
    await settle();
    expect(attempts, 1);
    player.playbackState.add(
      player.playbackState.value.copyWith(
        updatePosition: const Duration(seconds: 1),
      ),
    );
    await settle();
    expect(attempts, 2);
    expect(updates.last['playing'], isTrue);
  });

  test('rebinding listens to the new handler transport', () async {
    player.mediaItem.add(item('one'));
    await player.play();
    await settle();
    final replacement = _Player();
    replacement.mediaItem.add(item('two'));
    service.bind(replacement);
    await settle();
    expect(updates.last['id'], 'two');
    expect(updates.last['playing'], isFalse);
    await replacement.play();
    await settle();
    expect(updates.last['playing'], isTrue);
    final publishes = service.publishes;
    await player.pause();
    await settle();
    expect(service.publishes, publishes);
  });

  test(
    'late artwork from a previous track cannot replace current artwork',
    () async {
      player.mediaItem.add(item('one'));
      await settle();
      player.mediaItem.add(item('two'));
      await settle();
      images[item('two').artUri.toString()]!.complete(
        PlayerWidgetArtwork(Uint8List.fromList([2]), 0xff223344),
      );
      await settle();
      images[item('one').artUri.toString()]!.complete(
        PlayerWidgetArtwork(Uint8List.fromList([1]), 0xff443322),
      );
      await settle();
      expect(updates.last['id'], 'two');
      expect(updates.last['artwork'], orderedEquals([2]));
      expect(updates.last['background'], 0xff223344);
      expect(
        updates.any(
          (update) =>
              update['id'] == 'two' && update['background'] == 0xff443322,
        ),
        isFalse,
      );
    },
  );

  test('Mornye notification icons do not disable widget transport', () async {
    final media = item('one');
    player.mediaItem.add(media);
    player.playbackState.add(
      PlaybackState(
        controls: const PlaybackNotification(
          mornye: true,
        ).controls(playing: true, item: media),
      ),
    );
    await settle();
    expect(updates.last['canPrevious'], isTrue);
    expect(updates.last['canNext'], isTrue);
  });

  test(
    'clearing playback also removes artwork and disables the player',
    () async {
      player.mediaItem.add(item('one'));
      await settle();
      images[item('one').artUri.toString()]!.complete(
        PlayerWidgetArtwork(Uint8List.fromList([1]), 0xff223344),
      );
      await settle();
      player.mediaItem.add(null);
      await settle();
      expect(updates.last['canPlay'], isFalse);
      expect(updates.last['title'], isEmpty);
      expect(updates.last['artworkKey'], isEmpty);
      expect(updates.last['artwork'], isNull);
    },
  );

  test(
    'a lyric line takes the title, or the artist with the title kept',
    () async {
      player.mediaItem.add(item('one'));
      await settle();
      expect(updates.last['title'], 'Track one');
      expect(updates.last['lyric'], isFalse);

      lyricLine.value = (text: 'A line being sung', keepTitle: false);
      await settle();
      expect(updates.last['title'], 'A line being sung');
      expect(updates.last['artist'], 'Example Artist');
      expect(updates.last['lyric'], isTrue);

      lyricLine.value = (text: 'A line being sung', keepTitle: true);
      await settle();
      expect(updates.last['title'], 'Track one');
      expect(updates.last['artist'], 'A line being sung');

      lyricLine.value = null;
      await settle();
      expect(updates.last['title'], 'Track one');
      expect(updates.last['artist'], 'Example Artist');
      expect(updates.last['lyric'], isFalse);

      // With nothing loaded there is no song for a line to belong to.
      player.mediaItem.add(null);
      lyricLine.value = (text: 'A stale line', keepTitle: false);
      await settle();
      expect(updates.last['title'], isEmpty);
    },
  );

  test('says whether a widget is there to show the lyric line', () async {
    installedWidgets = 0;
    await service.initialize((_) async {});
    expect(widgetPresent, [false]);
    await nativeEvent('installedWidgetCountChanged', 2);
    expect(widgetPresent, [false, true]);
  });

  test(
    'commands use the existing handler and finish after publishing state',
    () async {
      player.mediaItem.add(item('one'));
      await service.initialize(
        (action) => PlayerWidgetService.control(player, action),
      );
      expect(await command('toggle'), isTrue);
      expect(updates.last['playing'], isTrue);
      expect(await command('toggle'), isTrue);
      expect(updates.last['playing'], isFalse);
      final beforeSkips = updates.length;
      await command('next');
      await command('previous');
      expect(updates.length, beforeSkips + 2);
      expect(player.actions, ['play', 'pause', 'next', 'previous']);
      expect(await command('delete'), isFalse);
      expect(player.actions.length, 4);
    },
  );

  test(
    'rapid widget commands remain in order during player initialization',
    () async {
      final startup = Completer<void>();
      await service.initialize((action) async {
        await startup.future;
        await PlayerWidgetService.control(player, action);
      });
      final first = command('play');
      final second = command('pause');
      await settle();
      expect(player.actions, isEmpty);
      startup.complete();
      await Future.wait([first, second]);
      expect(player.actions, ['play', 'pause']);
    },
  );

  test('a seek, a pause or a new song moves the progress line', () async {
    player.mediaItem.add(
      item('one').copyWith(duration: const Duration(minutes: 3)),
    );
    final start = DateTime(2026, 12, 11, 9);
    PlaybackState at(int seconds, {bool playing = true, int? clock}) =>
        PlaybackState(
          playing: playing,
          processingState: AudioProcessingState.ready,
          updatePosition: Duration(seconds: seconds),
          updateTime: start.add(Duration(seconds: clock ?? seconds)),
        );
    player.playbackState.add(at(0));
    await settle();
    expect(updates.last['duration'], 180000);
    expect(updates.last['position'], 0);
    expect(updates.last['positionAt'], start.millisecondsSinceEpoch);
    expect(updates.last['speed'], 1.0);

    player.playbackState.add(at(5));
    await settle();
    final steady = updates.length;
    // Ninety seconds in after five on the clock: a seek.
    player.playbackState.add(at(90, clock: 6));
    await settle();
    expect(updates.length, steady + 1);
    expect(updates.last['position'], 90000);

    player.playbackState.add(at(91, playing: false, clock: 7));
    await settle();
    expect(updates.last['playing'], isFalse);
    expect(updates.last['speed'], 0.0);
    expect(updates.last['position'], 91000);
  });

  test('the largest widget learns the next song, Loved and quality', () async {
    var loved = false;
    service.bind(player, isLoved: (media) => loved && media.id == 'one');
    final one = item('one').copyWith(
      extras: const {
        'source': '/private/music.flac',
        'format': 'flac',
        'bit_depth': 24,
        'sample_rate': 96000,
      },
    );
    player.queue.add([one, item('two')]);
    player.mediaItem.add(one);
    player.playbackState.add(PlaybackState(queueIndex: 0));
    await settle();
    expect(updates.last['song'], isTrue);
    expect(updates.last['loved'], isFalse);
    expect(updates.last['quality'], 'FLAC 24-bit/96kHz');
    expect(updates.last['nextTitle'], 'Track two');
    expect(updates.last['nextArtist'], 'Example Artist');
    expect(updates.last['repeat'], 'none');
    expect(updates.last['shuffle'], isFalse);
    expect(updates.last.toString(), isNot(contains('/private/music.flac')));

    // A star changed elsewhere reaches the widget with the next state.
    loved = true;
    player.playbackState.add(player.playbackState.value.copyWith());
    await settle();
    expect(updates.last['loved'], isTrue);

    player.playbackState.add(
      player.playbackState.value.copyWith(queueIndex: 1),
    );
    await settle();
    expect(updates.last['nextTitle'], isEmpty);
  });

  test('the next songs show the covers in their files', () async {
    MediaItem song(String id, {Uri? art}) => MediaItem(
      id: id,
      title: 'Track $id',
      artUri: art,
      extras: {'source': '/private/$id.flac'},
    );
    fileCovers['/private/two.flac'] = '/covers/two.jpg';
    final online = Uri.parse('https://example.com/three.jpg');
    player.queue.add([song('one'), song('two'), song('three', art: online)]);
    player.mediaItem.add(song('one'));
    player.playbackState.add(PlaybackState(queueIndex: 0));
    await service.initialize((_) async {});
    await settle();
    expect(
      [for (final next in updates.last['next'] as List) (next as Map)['cover']],
      ['file:///covers/two.jpg', '$online'],
    );
  });

  test('a song of the list plays from its place in the queue', () async {
    player.queue.add([for (final id in 'abcd'.split('')) item(id)]);
    player.mediaItem.add(item('b'));
    player.playbackState.add(PlaybackState(queueIndex: 1));
    await service.initialize(
      (action) => PlayerWidgetService.control(player, action),
    );
    await settle();
    expect(
      [for (final next in updates.last['next'] as List) (next as Map)['at']],
      [2, 3],
    );
    await command('queue:3');
    // The queue is shorter by now, or the command is not one of ours.
    await command('queue:4');
    await command('queue:x');
    expect(player.actions, ['to 3', 'play']);
  });

  test('only the Mornye widgets are told what was played lately', () async {
    const mornye = (style: AppThemeStyle.mornye, accent: 0xff123456);
    const id = 'mornye://library/album?name=Album&artist=Artist%3A';
    final asked = <int>[];
    fileCovers['/private/a.flac'] = '/covers/a.jpg';
    service.bind(
      player,
      recent: (limit) async {
        asked.add(limit);
        return [
          (
            id: id,
            album: true,
            title: 'Album',
            artist: 'Artist:',
            source: '/private/a.flac',
            cover: null,
          ),
        ];
      },
    );
    await service.initialize(
      (action) => PlayerWidgetService.control(player, action),
    );
    player.mediaItem.add(item('one'));
    await settle();
    expect(asked, isEmpty);
    expect(updates.last['style'], 'material');
    expect(updates.last['recent'], isEmpty);

    service.dress(OutsideShape.rounded, mornye);
    await settle();
    expect(updates.last['style'], 'mornye');
    expect(updates.last['accent'], 0xff123456);
    expect(updates.last['recent'], [
      {
        'id': id,
        'kind': 'album',
        'title': 'Album',
        'detail': 'Artist:',
        'cover': 'file:///covers/a.jpg',
      },
    ]);
    // The song before may have earned a play.
    final before = asked.length;
    player.mediaItem.add(item('two'));
    await settle();
    expect(asked.length, before + 1);

    // The widget shows the album that plays above the list.
    player.mediaItem.add(item('three').copyWith(album: 'Album'));
    await settle();
    expect(updates.last['recent'], isEmpty);
    player.mediaItem.add(item('four'));
    await settle();
    expect(updates.last['recent'], hasLength(1));

    await command('recent:$id');
    expect(player.actions, ['media $id']);
    service.dress(OutsideShape.rounded, materialWidgets);
    await settle();
    expect(updates.last['recent'], isEmpty);
  });

  test('shuffle, repeat and the star use the handler', () async {
    player.mediaItem.add(item('one'));
    await service.initialize(
      (action) => PlayerWidgetService.control(player, action),
    );
    await command('shuffle');
    expect(updates.last['shuffle'], isTrue);
    await command('shuffle');
    for (var i = 0; i < 3; i++) {
      await command('repeat');
    }
    await command('favorite');
    expect(player.actions, [
      'shuffle all',
      'shuffle none',
      'repeat all',
      'repeat one',
      'repeat none',
      PlaybackNotification.favoriteAction,
    ]);
  });

  group('a new song', () {
    final cover = PlayerWidgetArtwork(Uint8List.fromList([1]), 0xff223344);

    Future<void> follow(Duration coverPatience) async {
      await service.dispose();
      service = serve(coverPatience);
      player.mediaItem.add(item('one'));
      await settle();
      images['file:///artwork/one.png']!.complete(cover);
      await settle();
      expect(updates.last['artwork'], isNotNull);
      updates.clear();
      player.mediaItem.add(item('two'));
      await player.pause();
      await settle();
    }

    test('reaches the widget together with its cover', () async {
      await follow(const Duration(minutes: 1));
      final sent = service.publish(force: true);
      await settle();
      expect(updates, isEmpty);
      images['file:///artwork/two.png']!.complete(cover);
      // A command from the widget ends once the new song is there.
      await sent;
      expect(updates.single['id'], 'two');
      expect(updates.single['playing'], isFalse);
      expect(updates.single['artwork'], isNotNull);
    });

    test('does not wait long for a slow cover', () async {
      await follow(const Duration(milliseconds: 20));
      await service.publish();
      expect(updates.single['id'], 'two');
      expect(updates.single['artworkKey'], isEmpty);
      images['file:///artwork/two.png']!.complete(cover);
      await settle();
      expect(updates.last['artwork'], isNotNull);
    });

    test('without a cover is shown at once', () async {
      await follow(const Duration(minutes: 1));
      player.mediaItem.add(const MediaItem(id: 'three', title: 'Track three'));
      await settle();
      expect(updates.single['id'], 'three');
    });
  });

  test('quality reads lossless detail, lossy bitrate or the format', () {
    MediaItem tagged(Map<String, dynamic> extras) =>
        MediaItem(id: 'x', title: 'X', extras: extras);
    expect(
      playerWidgetQuality(tagged({'format': 'mp3', 'bitrate': 320})),
      'MP3 320kbps',
    );
    expect(
      playerWidgetQuality(
        tagged({'format': 'alac', 'bit_depth': 16, 'sample_rate': 44100}),
      ),
      'ALAC 16-bit/44.1kHz',
    );
    // A lossless file's bitrate says little; the format stands alone.
    expect(
      playerWidgetQuality(tagged({'format': 'flac', 'bitrate': 900})),
      'FLAC',
    );
    expect(playerWidgetQuality(tagged({})), isEmpty);
  });
}
