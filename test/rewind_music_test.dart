import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/network_playback_cache.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/rewind_music.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/rewind_sounds.dart';

class _Stored extends Fake implements NetworkPlaybackCache {
  @override
  Future<String?> lookup(String source, {bool forPlayback = false}) async =>
      source == 'network://phone/song.flac' ? '/cache/song.flac' : null;
}

RewindSongs _one(String source, {String? origin}) => RewindSongs(
  [
    [_heard('A')],
  ],
  {
    'A': PlayableMedia(
      id: 'A',
      source: source,
      originSource: origin,
      title: 'A',
      artist: 'Example Artist',
      duration: const Duration(seconds: 200),
    ),
  },
);

ListeningTrack _heard(String title) => ListeningTrack(
  key: title,
  title: title,
  artist: 'Example Artist',
  album: 'Example Album',
);

PlayableMedia _song(String title) => PlayableMedia(
  id: title,
  source: '/music/$title.flac',
  title: title,
  artist: 'Example Artist',
  duration: const Duration(seconds: 200),
);

/// A plan of pages, each with the titles that suit it, best first.
RewindSongs _plan(List<List<String>> pages, {Set<String> missing = const {}}) =>
    RewindSongs(
      [
        for (final titles in pages) [for (final title in titles) _heard(title)],
      ],
      {
        for (final title in pages.expand((titles) => titles))
          if (!missing.contains(title)) title: _song(title),
      },
    );

List<String?> _played(RewindSongs songs) => [
  for (var page = 0; page < songs.length; page++) songs[page]?.title,
];

LyricLine _line(int seconds, String text) => LyricLine(
  time: Duration(seconds: seconds),
  text: text,
);

ParsedLyrics _lyrics(List<LyricLine> lines, {bool synced = true}) =>
    ParsedLyrics(
      synced: synced,
      wordSynced: false,
      lines: lines,
      plainText: '',
    );

Future<void> _until(bool Function() ready) async {
  for (var i = 0; i < 600 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(ready(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('the song of a page', () {
    test('goes on over a page without any of its own', () {
      final songs = _plan([
        ['A', 'B'],
        [],
        ['C'],
      ]);
      expect(_played(songs), ['A', 'A', 'C']);
    });

    test('is never taken from the page that names it', () {
      final songs = _plan([
        ['Top', 'B'],
        ['Top', 'C'],
        ['Top'],
      ]);
      expect(_played(songs), ['B', 'C', 'Top']);
    });

    test('a missing named song borrows another from the same story', () {
      final songs = _plan(
        [
          ['A'],
          ['Gone'],
          [],
          ['B', 'C'],
          ['Gone', 'Lost'],
        ],
        missing: {'Gone', 'Lost'},
      );
      expect(_played(songs), ['A', 'C', 'C', 'B', 'A']);
    });

    test('a missing first song can use the only playable track', () {
      final songs = _plan(
        [
          ['Gone'],
          [],
          ['B'],
        ],
        missing: {'Gone'},
      );
      expect(_played(songs), ['B', 'B', 'B']);
      songs.remove(_song('B'));
      expect(_played(songs), [null, null, null]);
      expect(songs.isEmpty, isTrue);
    });

    test('different history keys for one file do not count as a change', () {
      final songs = RewindSongs(
        [
          [_heard('A')],
          [_heard('Gone')],
          [_heard('B'), _heard('C')],
        ],
        {
          'A': _song('A'),
          'moved': _song('A'),
          'B': _song('B'),
          'C': _song('C'),
        },
      );
      expect(_played(songs), ['A', 'C', 'B']);
      songs.remove(_song('C'));
      expect(_played(songs), ['A', 'B', 'B']);
      songs.remove(_song('A'));
      expect(_played(songs), ['B', 'B', 'B']);
    });

    test('is another one after it failed to play', () {
      final songs = _plan([
        ['A', 'B'],
        ['A', 'B', 'C'],
      ]);
      expect(_played(songs), ['A', 'B']);
      songs.remove(_song('A'));
      expect(_played(songs), ['B', 'B']);
      songs.remove(_song('B'));
      expect(_played(songs), ['C', 'C']);
    });

    test('comes again only when there is no other, and then in turns', () {
      // An artist with two songs, on five pages.
      final songs = _plan([
        ['Top', 'B'],
        ['Top', 'B'],
        ['Top'],
        ['Top', 'B'],
        ['Top'],
      ]);
      expect(_played(songs), ['B', 'B', 'Top', 'Top', 'Top']);
      expect(_plan([[], []]).isEmpty, isTrue);
    });
  });

  group('the chorus', () {
    test('starts where the repeated lines do', () {
      expect(
        chorusOf(
          _lyrics([
            _line(10, 'A first verse'),
            _line(15, 'With its own words'),
            _line(40, 'Sing it with me'),
            _line(44, 'All night long'),
            _line(70, 'A second verse'),
            _line(100, 'Sing it with me!'),
            _line(104, 'All night long'),
            _line(140, 'sing it with me'),
            _line(144, 'all night long'),
          ]),
        ),
        const Duration(seconds: 40),
      );
    });

    test('is more than one short word', () {
      expect(
        chorusOf(
          _lyrics([
            for (var i = 0; i < 6; i++) _line(5 + i, 'Yeah'),
            _line(50, 'Hold on to the light'),
            _line(54, 'Never let it go'),
            _line(120, 'Hold on to the light'),
            _line(124, 'Never let it go'),
            _line(160, 'Hold on to the light'),
            _line(164, 'Never let it go'),
          ]),
        ),
        const Duration(seconds: 50),
      );
    });

    test('is unknown without times or without a repeated line', () {
      final lines = [_line(1, 'One'), _line(2, 'One')];
      expect(chorusOf(_lyrics(lines, synced: false)), isNull);
      expect(chorusOf(_lyrics([_line(1, 'One'), _line(9, 'Two')])), isNull);
    });
  });

  group('behind the story', () {
    late RewindSounds sounds;
    setUp(() => sounds = RewindSounds());

    test('each page brings its own song and the next one waits', () async {
      sounds.tags['/music/A.flac'] = {'replaygain_track_gain': '-9.0 dB'};
      final music = RewindMusic(sounds.runtime())
        ..songs = _plan([
          ['A'],
          ['B'],
        ])
        ..on = true;
      expect(music.available, isTrue);
      expect(music.song, isNull);
      await _until(
        () => sounds.voices.length == 2 && sounds.voices[1].files.isNotEmpty,
      );
      await _until(() => sounds.voices[0].volumes.last > .5);
      expect(music.song?.title, 'A');
      expect(sounds.playing, ['/music/A.flac']);
      // Nearly a third in, and 6 dB down: -9 from the tag and 3 back.
      expect(sounds.voices[0].seeks, [const Duration(seconds: 60)]);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(sounds.voices[0].volumes.last, closeTo(.501, .001));
      expect(sounds.voices[1].files, ['/music/B.flac']);
      expect(sounds.voices[1].state, isNot(PlaybackDeckState.playing));

      music.page = 1;
      await _until(() => sounds.playing.length == 2);
      await _until(() => sounds.voices[0].state == PlaybackDeckState.paused);
      expect(sounds.playing, ['/music/B.flac']);

      music.dispose();
      await _until(() => sounds.voices.every((deck) => deck.disposed));
    });

    test('a disconnected Link song plays its complete cached copy', () async {
      sounds.cache = _Stored();
      final music = RewindMusic(sounds.runtime())
        ..songs = _one('network://phone/song.flac')
        ..on = true;
      addTearDown(music.dispose);
      await _until(() => sounds.playing.isNotEmpty || !music.available);
      expect(sounds.playing, ['/cache/song.flac']);
      expect(sounds.requests, isEmpty);
    });

    test('an offline copy wins even when the phone is gone', () async {
      const source = 'network://phone/song.flac';
      sounds.offline[source] = '/music/saved.flac';
      sounds.cache = _Stored();
      final music = RewindMusic(sounds.runtime())
        ..songs = _one(source)
        ..on = true;
      addTearDown(music.dispose);
      await _until(() => sounds.playing.isNotEmpty || !music.available);
      expect(sounds.playing, ['/music/saved.flac']);
      expect(sounds.requests, isEmpty);
    });

    test(
      'Link can already hold the song while its phone is unreachable',
      () async {
        const source = 'network://phone/held.flac';
        sounds.held[source] = '/received/held.flac';
        final music = RewindMusic(sounds.runtime())
          ..songs = _one(source)
          ..on = true;
        addTearDown(music.dispose);
        await _until(() => sounds.playing.isNotEmpty || !music.available);
        expect(sounds.playing, ['/received/held.flac']);
        expect(sounds.requests, [source]);
      },
    );

    test('a slow Link response does not block a later local page', () async {
      const source = 'network://phone/slow.flac';
      final slow = Completer<void>();
      sounds.resolving = slow.future;
      sounds.remote[source] = 'http://127.0.0.1:5001/slow.flac';
      final music = RewindMusic(sounds.runtime())
        ..songs = RewindSongs(
          [
            [_heard('A')],
            [_heard('B')],
          ],
          {
            'A': const PlayableMedia(
              id: 'A',
              source: source,
              title: 'A',
              artist: 'Band',
            ),
            'B': _song('B'),
          },
        )
        ..on = true;
      addTearDown(music.dispose);
      await _until(() => sounds.requests.isNotEmpty);
      music.page = 1;
      try {
        await _until(() => sounds.playing.contains('/music/B.flac'));
      } finally {
        slow.complete();
      }
      await Future<void>.delayed(Duration.zero);
      expect(music.song?.title, 'B');
      expect(sounds.voices.expand((deck) => deck.files), ['/music/B.flac']);
    });

    test(
      'a song still arriving over Link starts without a range seek',
      () async {
        const source = 'network://phone/arriving.flac';
        const url = 'http://127.0.0.1:5001/arriving.flac';
        final ready = Completer<void>();
        sounds.remote[source] = url;
        final runtime = sounds.runtime()
          ..streamWhileArriving(
            '/received/arriving.flac',
            url: url,
            done: ready.future,
          );
        final music = RewindMusic(runtime)
          ..songs = _one(source)
          ..on = true;
        addTearDown(music.dispose);
        addTearDown(ready.complete);
        await _until(() => sounds.playing.isNotEmpty);
        expect(sounds.playing, [url]);
        expect(sounds.voices.first.seeks, isEmpty);
      },
    );

    test('removing the last library match gives the queue back', () async {
      final runtime = sounds.runtime();
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_song('Mine')]);
      await _until(() => handler.playbackState.value.playing);
      final music = RewindMusic(runtime)
        ..songs = _one('/received/song.flac')
        ..on = true;
      addTearDown(music.dispose);
      await _until(() => sounds.playing.isNotEmpty);
      expect(handler.playbackState.value.playing, isFalse);
      music.songs = _plan(
        [
          ['A'],
        ],
        missing: {'A'},
      );
      await _until(() => handler.playbackState.value.playing);
      expect(sounds.playing, isEmpty);
      expect(music.song, isNull);
    });

    test(
      'a delayed decoder failure clears the title and returns the queue',
      () async {
        final runtime = sounds.runtime();
        final handler = await runtime.initialize();
        await handler.setQueueAndPlay([_song('Mine')]);
        await _until(() => handler.playbackState.value.playing);
        final music = RewindMusic(runtime)
          ..songs = _one('/received/song.flac')
          ..on = true;
        addTearDown(music.dispose);
        await _until(() => sounds.playing.isNotEmpty);
        expect(music.song, isNotNull);
        expect(handler.playbackState.value.playing, isFalse);
        sounds.voices.first.failStream();
        await _until(() => handler.playbackState.value.playing);
        expect(music.song, isNull);
        expect(music.available, isFalse);
      },
    );

    test('a missing received song can resume from its paired phone', () async {
      const old = '/received/song.flac';
      const stream = 'http://127.0.0.1:5001/song.flac';
      sounds.recovered[old] = stream;
      sounds.seekable = false;
      final music = RewindMusic(sounds.runtime())
        ..songs = _one(old)
        ..on = true;
      addTearDown(music.dispose);
      await _until(() => sounds.playing.isNotEmpty || !music.available);
      expect(sounds.playing, [stream]);
    });

    test('a removed offline file falls back to its Link origin', () async {
      const source = 'network://phone/song.flac';
      const stream = 'http://127.0.0.1:5001/song.flac';
      sounds.remote[source] = stream;
      sounds.broken.add('/missing.flac');
      final music = RewindMusic(sounds.runtime())
        ..songs = _one('/missing.flac', origin: source)
        ..on = true;
      addTearDown(music.dispose);
      await _until(() => sounds.playing.isNotEmpty || !music.available);
      expect(sounds.playing, [stream]);
      expect(sounds.requests, [source]);
    });

    test(
      'the sound line waits for playback and skips a failed start',
      () async {
        final ready = Completer<void>();
        sounds.beforePlay = (path) async {
          if (path == '/music/A.flac') {
            await ready.future;
            throw StateError('No decoder');
          }
        };
        final music = RewindMusic(sounds.runtime())
          ..songs = _plan([
            ['A', 'B'],
          ])
          ..on = true;
        addTearDown(music.dispose);
        await _until(() => sounds.voices.isNotEmpty);
        expect(music.song, isNull);
        ready.complete();
        await _until(() => sounds.playing.contains('/music/B.flac'));
        expect(music.song?.title, 'B');
      },
    );

    test(
      'a late start on the previous page cannot take back the title',
      () async {
        final ready = Completer<void>();
        sounds.beforePlay = (path) async {
          if (path == '/music/A.flac') await ready.future;
        };
        final music = RewindMusic(sounds.runtime())
          ..songs = _plan([
            ['A'],
            ['B'],
          ])
          ..on = true;
        addTearDown(music.dispose);
        await _until(() => sounds.voices.length == 2);
        expect(music.song, isNull);
        music.page = 1;
        await _until(() => sounds.playing.contains('/music/B.flac'));
        ready.complete();
        await _until(
          () => sounds.voices.first.state == PlaybackDeckState.paused,
        );
        expect(sounds.playing, ['/music/B.flac']);
        expect(music.song?.title, 'B');
      },
    );

    test('the caption follows pauses reported by the player itself', () async {
      final music = RewindMusic(sounds.runtime())
        ..songs = _one('/music/A.flac')
        ..on = true;
      addTearDown(music.dispose);
      await _until(() => sounds.playing.isNotEmpty);
      final deck = sounds.voices.single;
      expect(music.song?.title, 'A');
      await deck.pause();
      await Future<void>.delayed(Duration.zero);
      expect(music.song, isNull);
      await deck.resume();
      await _until(() => music.song != null);
      expect(music.song?.title, 'A');
    });

    test('starts at the chorus', () async {
      sounds.tags['/music/A.flac'] = {
        'lyrics':
            '[00:05.00]A verse\n[00:50.00]Sing it with me\n'
            '[00:54.00]All night\n[01:30.00]Sing it with me\n'
            '[01:34.00]All night\n',
      };
      final music = RewindMusic(sounds.runtime())
        ..songs = _plan([
          ['A'],
        ])
        ..on = true;
      await _until(
        () => sounds.voices.isNotEmpty && sounds.voices.first.sounds,
      );
      expect(sounds.voices.first.seeks, [const Duration(milliseconds: 48800)]);
      music.dispose();
      await _until(() => sounds.voices.every((deck) => deck.disposed));
    });

    test('a song that does not play leaves its page to another', () async {
      sounds.broken.add('/music/A.flac');
      final music = RewindMusic(sounds.runtime())
        ..songs = _plan([
          ['A', 'B'],
        ])
        ..on = true;
      await _until(() => sounds.playing.isNotEmpty);
      expect(sounds.playing, ['/music/B.flac']);
      expect(music.song?.title, 'B');
      music.dispose();
      await _until(() => sounds.voices.every((deck) => deck.disposed));
    });

    for (final failure in ['offline', 'lookup', 'stream']) {
      test(
        'a missing Link highlight starts a different song and labels it ($failure)',
        () async {
          const missing = 'network://phone/gone.flac';
          final lateReply = Completer<void>();
          if (failure != 'offline') {
            sounds.remote[missing] = 'http://127.0.0.1:5001/late.flac';
          }
          if (failure == 'lookup') sounds.resolving = lateReply.future;
          if (failure == 'stream') sounds.openingStream = lateReply.future;
          final songs = RewindSongs(
            [
              [_heard('Unavailable')],
              [_heard('B'), _heard('C')],
            ],
            {
              'Unavailable': const PlayableMedia(
                id: 'old',
                source: missing,
                title: 'Unavailable',
                artist: 'Band',
              ),
              'Elsewhere': const PlayableMedia(
                id: 'remote',
                source: 'network://phone/other.flac',
                title: 'Elsewhere',
                artist: 'Band',
              ),
              'B': _song('B'),
              'C': _song('C'),
            },
          );
          final music = RewindMusic(sounds.runtime())
            ..songs = songs
            ..on = true;
          addTearDown(music.dispose);
          final captions = <String?>[];
          music.addListener(() => captions.add(music.song?.title));
          try {
            await _until(() => sounds.playing.isNotEmpty);
          } finally {
            lateReply.complete();
          }
          await Future<void>.delayed(Duration.zero);
          expect(sounds.playing, ['/music/C.flac']);
          expect(music.song?.title, 'C');
          expect(captions, isNot(contains('Unavailable')));
          expect(sounds.requests, [missing]);
          if (failure == 'stream') expect(sounds.voices.first.cancellations, 1);
          expect(songs[1]?.title, 'B');
        },
      );
    }

    test('a late lookup cannot replace a newer story', () async {
      final pending = Completer<Map<String, PlayableMedia>>();
      final music = RewindMusic(sounds.runtime())
        ..songs = RewindSongs(
          [
            [_heard('Gone')],
          ],
          const {},
          findMore: () => pending.future,
        )
        ..on = true;
      addTearDown(music.dispose);
      music.songs = _one('/music/New.flac');
      await _until(() => sounds.playing.isNotEmpty);
      pending.complete({'Old': _song('Old')});
      await Future<void>.delayed(Duration.zero);
      expect(sounds.playing, ['/music/New.flac']);
      expect(music.song?.source, '/music/New.flac');
    });

    test(
      'a failed highlight switches songs without resuming the main queue',
      () async {
        final runtime = sounds.runtime();
        final handler = await runtime.initialize();
        await handler.setQueueAndPlay([_song('Mine')]);
        await _until(() => handler.playbackState.value.playing);
        final music = RewindMusic(runtime)
          ..songs = _plan([
            ['A'],
            ['B'],
          ])
          ..on = true;
        addTearDown(music.dispose);
        await _until(() => sounds.playing.contains('/music/A.flac'));
        sounds.voices.first.failStream();
        await _until(() => sounds.playing.contains('/music/B.flac'));
        expect(music.song?.title, 'B');
        expect(handler.playbackState.value.playing, isFalse);
        sounds.voices.firstWhere((voice) => voice.sounds).failStream();
        await _until(() => handler.playbackState.value.playing);
        expect(music.available, isFalse);
        expect(music.song, isNull);
      },
    );

    test('a song that ends starts again', () async {
      final music = RewindMusic(sounds.runtime())
        ..songs = _plan([
          ['A'],
        ])
        ..on = true;
      await _until(
        () => sounds.voices.isNotEmpty && sounds.voices.first.sounds,
      );
      sounds.voices.first.finish();
      await _until(() => sounds.playing.isNotEmpty);
      expect(sounds.voices.expand((deck) => deck.files), hasLength(2));
      expect(sounds.playing, ['/music/A.flac']);
      music.dispose();
      await _until(() => sounds.voices.every((deck) => deck.disposed));
    });

    test('music that played comes back when the story closes', () async {
      final runtime = sounds.runtime();
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_song('Mine')]);
      await _until(
        () => sounds.players.first.state == PlaybackDeckState.playing,
      );

      final music = RewindMusic(runtime)
        ..songs = _plan([
          ['A'],
        ])
        ..on = true;
      await _until(() => sounds.playing.isNotEmpty);
      expect(handler.playbackState.value.playing, isFalse);

      // The button gives it back too, and takes it again.
      music.on = false;
      await _until(() => handler.playbackState.value.playing);
      expect(sounds.playing, isEmpty);
      expect(music.song, isNull);
      music.on = true;
      await _until(() => sounds.playing.isNotEmpty);
      expect(handler.playbackState.value.playing, isFalse);

      music.dispose();
      await _until(() => handler.playbackState.value.playing);
      expect(sounds.voices.any((deck) => deck.sounds), isFalse);
      await _until(() => sounds.voices.every((deck) => deck.disposed));
    });

    test('Play is for the listener\'s own queue', () async {
      final runtime = sounds.runtime();
      final handler = await runtime.initialize();
      final music = RewindMusic(runtime)
        ..songs = _plan([
          ['A'],
          ['B'],
        ])
        ..on = true;
      await _until(() => sounds.playing.isNotEmpty);

      await handler.setQueueAndPlay([_song('Mine')]);
      await _until(() => sounds.playing.isEmpty);
      expect(music.on, isFalse);
      music.page = 1;
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(sounds.playing, isEmpty);
      expect(handler.playbackState.value.playing, isTrue);

      music.dispose();
      await _until(() => sounds.voices.every((deck) => deck.disposed));
      expect(handler.playbackState.value.playing, isTrue);
    });

    test('is quiet while the app is away', () async {
      // As the system tells it, with the states in between.
      Future<void> become(AppLifecycleState state) => TestWidgetsFlutterBinding
          .instance
          .defaultBinaryMessenger
          .handlePlatformMessage(
            SystemChannels.lifecycle.name,
            SystemChannels.lifecycle.codec.encodeMessage('$state'),
            (_) {},
          );
      await become(AppLifecycleState.resumed);
      addTearDown(() => become(AppLifecycleState.resumed));
      final music = RewindMusic(sounds.runtime())
        ..songs = _plan([
          ['A'],
        ])
        ..on = true;
      await _until(() => sounds.playing.isNotEmpty);
      // Android may bring a new activity, which starts from detached.
      for (final left in [
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      ]) {
        await become(left);
        await _until(() => sounds.playing.isEmpty);
        expect(music.on, isTrue);
        await become(AppLifecycleState.resumed);
        await _until(() => sounds.playing.isNotEmpty);
      }
      music.dispose();
      await _until(() => sounds.voices.every((deck) => deck.disposed));
    });

    test('a call is not talked over, unplugged headphones end it', () async {
      final music = RewindMusic(sounds.runtime())
        ..songs = _plan([
          ['A'],
        ])
        ..on = true;
      await _until(() => sounds.playing.isNotEmpty);
      sounds.session.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await _until(() => sounds.playing.isEmpty);
      expect(music.on, isTrue);
      sounds.session.interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await _until(() => sounds.playing.isNotEmpty);
      sounds.session.noisy.add(null);
      await _until(() => sounds.playing.isEmpty);
      expect(music.on, isFalse);
      music.dispose();
      await _until(() => sounds.voices.every((deck) => deck.disposed));
    });
  });
}
