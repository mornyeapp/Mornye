import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/moving_cover_wiring.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/motion_artwork_folder.dart';
import 'package:mornye/services/motion_artwork_store.dart';

import 'support/fixed_settings.dart';

class _Store extends MotionArtworkStore {
  _Store(this.found);
  final Future<MotionArtwork?> Function(String album) found;

  @override
  Future<MotionArtwork?> find(MotionArtworkAlbum album) => found(album.album);
}

class _Folder extends MotionArtworkFolder {
  @override
  Future<MotionArtwork?> find(String song) async => null;
}

MediaItem _song(String id, {String album = 'moving', bool own = false}) =>
    MediaItem(
      id: id,
      title: id,
      artist: 'Artist',
      album: album,
      artUri: Uri.parse('file:///covers/$album.jpg'),
      extras: {'source': '/music/$id.flac', if (own) 'trackArtwork': true},
    );

void main() {
  late StreamController<MediaItem?> items;
  setUp(() => items = StreamController<MediaItem?>.broadcast());
  tearDown(() => unawaited(items.close()));

  Future<List<MovingCover>> watch(
    WidgetTester tester, {
    AppSettings settings = const AppSettings(),
    Future<MotionArtwork?> Function(String album)? find,
    bool channel = false,
  }) async {
    final sent = <MovingCover>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localMediaItemProvider.overrideWithBuild((_, _) => items.stream),
          settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
          motionArtworkFolderProvider.overrideWithValue(_Folder()),
          motionArtworkStoreProvider.overrideWithValue(
            _Store(
              find ??
                  (album) async => album == 'moving'
                      ? const MotionArtwork('file:///app/a%20b.mp4')
                      : null,
            ),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) => _Host(
            start: () => channel
                ? watchMovingCover(ref)
                : watchMovingCover(ref, send: (cover) async => sent.add(cover)),
          ),
        ),
      ),
    );
    return sent;
  }

  Future<void> play(WidgetTester tester, MediaItem? item) async {
    items.add(item);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  testWidgets('each song gets an answer, with its video or without', (
    tester,
  ) async {
    final sent = await watch(tester);
    await play(tester, _song('one'));
    await play(tester, _song('two', album: 'still'));
    await play(tester, _song('three', own: true));

    expect(sent, [
      (id: 'one', artUri: 'file:///covers/moving.jpg', path: '/app/a b.mp4'),
      (id: 'two', artUri: 'file:///covers/still.jpg', path: null),
      (id: 'three', artUri: 'file:///covers/moving.jpg', path: null),
    ]);
  });

  testWidgets('nothing is said while the video is looked up, nor again for '
      'new words of the same song', (tester) async {
    final found = Completer<MotionArtwork?>();
    final sent = await watch(tester, find: (_) => found.future);
    await play(tester, _song('one'));
    expect(sent, isEmpty);

    found.complete(const MotionArtwork('file:///app/a.mp4'));
    await tester.pump();
    await tester.pump();
    expect(sent.single.path, '/app/a.mp4');

    await play(
      tester,
      _song('one').copyWith(duration: const Duration(days: 1)),
    );
    expect(sent, hasLength(1));
  });

  testWidgets('animated covers turned off give the system none', (
    tester,
  ) async {
    final sent = await watch(
      tester,
      settings: const AppSettings(motionArtworkEnabled: false),
    );
    await play(tester, _song('one'));
    expect(sent.single.path, isNull);
  });

  testWidgets('the system player hears of it, and may be missing', (
    tester,
  ) async {
    const client = MethodChannel('com.ryanheise.audio_service.client.methods');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    await watch(tester, channel: true);
    await play(tester, _song('one'));
    expect(tester.takeException(), isNull);

    messenger.setMockMethodCallHandler(client, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(client, null));
    await play(tester, _song('two'));
    expect(calls.single.method, 'setMovingCover');
    expect(calls.single.arguments, {
      'id': 'two',
      'artUri': 'file:///covers/moving.jpg',
      'path': '/app/a b.mp4',
    });
  });
}

class _Host extends StatefulWidget {
  const _Host({required this.start});
  final ProviderSubscription<Object?> Function() start;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late final _subscription = widget.start();

  @override
  void initState() {
    super.initState();
    _subscription;
  }

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
