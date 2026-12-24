import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_phone_playback.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_desktop_fakes.dart';

/// This computer's own player, which must stay silent: it counts each
/// start and never makes one.
class _SilentRuntime extends MusicPlayerRuntime {
  int starts = 0;

  @override
  Future<MusicPlayerHandler> initialize() {
    starts++;
    return Future.error(StateError('No player in this test'));
  }
}

const _phone = LinkClientInfo(
  deviceId: 'p1',
  name: 'Pixel',
  platform: 'android',
);
// The first phone on a new connection.
const _back = LinkClientInfo(
  deviceId: 'p1',
  name: 'Pixel',
  platform: 'android',
  connectedMs: 1,
);
// Another phone with the same name.
const _twin = LinkClientInfo(
  deviceId: 'p2',
  name: 'Pixel',
  platform: 'android',
);

void main() {
  late FakeLinkBackend backend;
  late FakeLinkPlayer player;
  late _SilentRuntime runtime;
  late ProviderContainer container;

  setUp(() {
    debugDesktopPlatformOverride = true;
    backend = FakeLinkBackend()
      ..catalogSongs = 2
      ..deviceList = [
        const LinkPairedDevice(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
        ),
        const LinkPairedDevice(
          deviceId: 'p2',
          name: 'Pixel',
          platform: 'android',
        ),
      ];
    player = FakeLinkPlayer();
    runtime = _SilentRuntime();
  });

  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
  }

  LinkDesktopHost host() => container.read(linkDesktopHostProvider.notifier);
  LinkDesktopHostState hostState() => container.read(linkDesktopHostProvider);
  MusicPlayerController controller() =>
      container.read(musicPlayerControllerProvider);

  Future<void> boot(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      linkDesktopEnabledKey: true,
      linkDesktopNameKey: 'Studio',
    });
    container = ProviderContainer(
      overrides: [
        ...linkHostOverrides(
          backend: backend,
          player: player,
          exporter: FakeLinkCatalogExporter(
            songs: [
              catalogSong('l:a', title: 'First', artist: 'Band'),
              catalogSong('l:b', title: 'Second', artist: 'Band'),
            ],
          ),
        ),
        musicPlayerRuntimeProvider.overrideWithValue(runtime),
        activeRemotePlaybackProvider.overrideWith(
          (ref) => ref.watch(linkFollowedPhonePlaybackProvider),
        ),
        pickRemotePlaybackProvider.overrideWith(
          (ref) => ref.watch(linkPickPhonePlaybackProvider),
        ),
      ],
    );
    container.read(linkDesktopHostProvider);
    container.listen(activeRemotePlaybackProvider, (_, _) {});
    await flush(tester);
  }

  Future<void> shutdown(WidgetTester tester) async {
    container.dispose();
    await tester.pump();
  }

  void announce(String deviceId) => backend.message(deviceId, {
    'type': LinkQueueControl.clientFeatures,
    'features': [LinkQueueControl.phoneFeature],
  });

  const first = TrackRef(title: 'First', artist: 'Band', songId: 'l:a');
  const second = TrackRef(title: 'Second', artist: 'Band', songId: 'l:b');

  void phonePlays(String deviceId, {bool playing = true}) =>
      backend.message(deviceId, {
        'type': LinkMessageTypes.playerState,
        'state': LinkPlayerState(
          track: second,
          playing: playing,
          positionMs: 40000,
          durationMs: 200000,
          updatedMs: DateTime.now().millisecondsSinceEpoch,
          queue: const [first, second],
          index: 1,
        ).toJson(),
      });

  /// Commands each device got, in order.
  List<Map<String, dynamic>> commandsTo(String deviceId) => [
    for (final sent in backend.sent)
      if (sent.deviceId == deviceId &&
          sent.message['type'] == LinkMessageTypes.command)
        sent.message,
  ];

  void answer(String deviceId, Map<String, dynamic> command, {int? added}) =>
      backend.message(deviceId, {
        'type': LinkQueueControl.commandResult,
        LinkQueueControl.commandId: command[LinkQueueControl.commandId],
        'ok': true,
        'added': ?added,
      });

  void refuse(String deviceId, Map<String, dynamic> command, String reason) =>
      backend.message(deviceId, {
        'type': LinkQueueControl.commandResult,
        LinkQueueControl.commandId: command[LinkQueueControl.commandId],
        'ok': false,
        'reason': reason,
      });

  PlayableMedia song(int i) => PlayableMedia(
    id: 'm$i',
    source: '/music/m$i.flac',
    title: 'Song $i',
    artist: 'Artist',
  );

  List<String> titles(Map<String, dynamic> command) => [
    for (final ref in (command['args'] as Map)['queue'] as List)
      (ref as Map)['title'] as String,
  ];

  /// Connects [clients], each saying it edits its queue, and has nothing
  /// current on this computer.
  Future<void> connect(
    WidgetTester tester,
    List<LinkClientInfo> clients,
  ) async {
    backend.connect(clients);
    await flush(tester);
    for (final client in clients) {
      announce(client.deviceId);
    }
    await flush(tester);
  }

  /// Picks [deviceId] in the Devices choices while it plays.
  Future<void> choose(WidgetTester tester, String deviceId) async {
    phonePlays(deviceId);
    await flush(tester);
    expect(await host().choosePhone(deviceId), isTrue);
    await flush(tester);
    expect(hostState().chosenPhone, deviceId);
  }

  testWidgets('picks on the computer play on the chosen phone only', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    expect(hostState().followedPhone, 'p1');

    // Another song of an album.
    final album = [song(0), song(1), song(2)];
    final played = controller().playAll(album, initialIndex: 1);
    await flush(tester);
    final play = commandsTo('p1').last;
    expect(play['action'], LinkActions.playQueue);
    expect(titles(play), ['Song 0', 'Song 1', 'Song 2']);
    expect((play['args'] as Map)['index'], 1);
    expect((play['args'] as Map)['playing'], isTrue);
    expect((play['args'] as Map)['shuffle'], isFalse);
    answer('p1', play, added: 3);
    await played;

    // Another album, then Play next and Add to queue.
    final other = controller().playAll([song(5), song(6)]);
    await flush(tester);
    expect(titles(commandsTo('p1').last), ['Song 5', 'Song 6']);
    answer('p1', commandsTo('p1').last, added: 2);
    await other;
    final next = controller().playNext(song(7));
    await flush(tester);
    final queued = commandsTo('p1').last;
    expect(queued['action'], LinkQueueControl.enqueue);
    expect((queued['args'] as Map)['next'], isTrue);
    answer('p1', queued, added: 1);
    await next;
    final later = controller().addToQueue(song(8));
    await flush(tester);
    expect((commandsTo('p1').last['args'] as Map)['next'], isFalse);
    answer('p1', commandsTo('p1').last, added: 1);
    await later;

    // The computer made no sound and kept its own queue.
    expect(runtime.starts, 0);
    expect(player.calls, isEmpty);
    expect(hostState().chosenPhone, 'p1');
    expect(hostState().followedPhone, 'p1');
    await shutdown(tester);
  });

  testWidgets('a phone allowed everything is chosen and takes Play, Play '
      'next, Add to queue and Clear; without the player it cannot be', (
    tester,
  ) async {
    backend.deviceList = [
      LinkPairedDevice(
        deviceId: 'p1',
        name: 'Pixel',
        platform: 'android',
        permissions: LinkPermission.all,
      ),
    ];
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');

    final played = controller().playAll([song(0), song(1)]);
    await flush(tester);
    expect(commandsTo('p1').last['action'], LinkActions.playQueue);
    answer('p1', commandsTo('p1').last, added: 2);
    await played;
    final next = controller().playNext(song(2));
    await flush(tester);
    expect((commandsTo('p1').last['args'] as Map)['next'], isTrue);
    answer('p1', commandsTo('p1').last, added: 1);
    await next;
    final later = controller().addToQueue(song(3));
    await flush(tester);
    expect((commandsTo('p1').last['args'] as Map)['next'], isFalse);
    answer('p1', commandsTo('p1').last, added: 1);
    await later;
    final remote = container.read(activeRemotePlaybackProvider);
    final cleared = (remote! as RemoteQueueEditing).clearUpcoming();
    await flush(tester);
    expect(commandsTo('p1').last['action'], LinkQueueControl.clearUpcoming);
    answer('p1', commandsTo('p1').last);
    await cleared;
    expect(runtime.starts, 0);
    expect(hostState().chosenPhone, 'p1');

    // The player turned off for it here ends the choice; it cannot be
    // chosen again until it is back on.
    await host().setPermissions('p1', {
      for (final permission in LinkPermission.all)
        if (permission != LinkPermission.player) permission,
    });
    await flush(tester);
    expect(hostState().chosenPhone, isNull);
    expect(hostState().mayPlayOn('p1'), isFalse);
    final before = commandsTo('p1').length;
    expect(await host().choosePhone('p1'), isFalse);
    await flush(tester);
    expect(hostState().chosenPhone, isNull);
    expect(commandsTo('p1'), hasLength(before));
    // Nor does it take over the player screens by playing.
    phonePlays('p1', playing: false);
    await flush(tester);
    phonePlays('p1');
    await flush(tester);
    expect(hostState().followedPhone, isNull);
    await shutdown(tester);
  });

  testWidgets('a phone that does not let this computer control its player '
      'refuses a pick in plain words; the choice ends', (tester) async {
    await boot(tester);
    final refusals = <LinkDeviceRefusal>[];
    final subscription = host().refusals().listen(refusals.add);
    addTearDown(subscription.cancel);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');

    final played = controller().playAll([song(0), song(1)]);
    await flush(tester);
    final play = commandsTo('p1').last;
    // As a phone that refuses answers: why, then the command's result.
    backend.message('p1', {
      'type': 'refused',
      'about': LinkMessageTypes.command,
      'permission': 'player',
    });
    refuse('p1', play, 'forbidden');
    await played;
    await flush(tester);
    expect(refusals.single.deviceId, 'p1');
    expect(refusals.single.error.known, LinkPermission.player);
    expect(refusals.single.here, isFalse);
    // No other message takes its place; the next pick plays here.
    expect(container.read(linkPhoneNoticesProvider), isNull);
    expect(hostState().chosenPhone, isNull);
    await shutdown(tester);
  });

  testWidgets('Shuffle on plays the picked song first, the rest shuffled', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final remote = container.read(activeRemotePlaybackProvider)!;
    final shuffled = remote.setShuffle(true);
    await flush(tester);
    answer('p1', commandsTo('p1').last);
    await shuffled;
    final songs = [for (var i = 0; i < 6; i++) song(i)];
    final played = controller().playAll(songs, initialIndex: 3);
    await flush(tester);
    final play = commandsTo('p1').last;
    expect((play['args'] as Map)['shuffle'], isTrue);
    expect((play['args'] as Map)['index'], 0);
    expect(titles(play).first, 'Song 3');
    expect(titles(play).toSet(), {for (final s in songs) s.title});
    answer('p1', play, added: 6);
    await played;
    expect(runtime.starts, 0);
    await shutdown(tester);
  });

  testWidgets('a phone followed by itself keeps today: a pick plays here', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone]);
    // It started playing while the computer did not.
    phonePlays('p1');
    await flush(tester);
    expect(hostState().followedPhone, 'p1');
    expect(hostState().chosenPhone, isNull);
    final before = commandsTo('p1').length;

    await controller().playAll([song(0), song(1)]);
    await flush(tester);
    expect(commandsTo('p1'), hasLength(before));
    expect(hostState().followedPhone, isNull);
    expect(runtime.starts, 1);
    await shutdown(tester);
  });

  testWidgets('an older phone is followed, never chosen', (tester) async {
    await boot(tester);
    backend.connect([_phone]);
    await flush(tester);
    phonePlays('p1');
    await flush(tester);
    expect(await host().choosePhone('p1'), isTrue);
    expect(hostState().followedPhone, 'p1');
    expect(hostState().chosenPhone, isNull);
    await controller().playAll([song(0)]);
    await flush(tester);
    expect(hostState().followedPhone, isNull);
    expect(runtime.starts, 1);
    await shutdown(tester);
  });

  testWidgets('two phones with one name stay two choices', (tester) async {
    await boot(tester);
    await connect(tester, [_phone, _twin]);
    phonePlays('p1');
    await flush(tester);
    // The first one playing is followed; the person picks the other.
    expect(hostState().followedPhone, 'p1');
    await choose(tester, 'p2');
    expect(hostState().followedPhone, 'p2');
    final toFirst = commandsTo('p1').length;

    final played = controller().playAll([song(0)]);
    await flush(tester);
    expect(commandsTo('p1'), hasLength(toFirst));
    final play = commandsTo('p2').last;
    expect(titles(play), ['Song 0']);
    answer('p2', play, added: 1);
    await played;

    // The first one starting again does not take the choice over.
    phonePlays('p1', playing: false);
    await flush(tester);
    phonePlays('p1');
    await flush(tester);
    expect(hostState().chosenPhone, 'p2');
    expect(hostState().followedPhone, 'p2');
    expect(runtime.starts, 0);
    await shutdown(tester);
  });

  testWidgets('a chosen phone away keeps the choice; picks wait for it', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone, _twin]);
    await choose(tester, 'p2');
    final toFirst = commandsTo('p1').length;
    final toSecond = commandsTo('p2').length;

    // It leaves; the other phone with its name stays.
    backend.connect([_phone]);
    await flush(tester);
    expect(hostState().chosenPhone, 'p2');
    expect(hostState().followedPhone, 'p2');
    expect(hostState().chosenPhoneAway, isTrue);
    // Its last state stays shown, held where it was.
    expect(hostState().phoneStates['p2']!.playing, isFalse);
    expect(hostState().phoneStates['p2']!.track, second);

    await controller().playAll([song(0), song(1)]);
    await flush(tester);
    expect(hostState().pickWaiting, isTrue);
    final notice = container.read(linkPhoneNoticesProvider)!;
    expect(notice.kind, LinkPhoneNoticeKind.away);
    expect(notice.deviceName, 'Pixel');
    await controller().addToQueue(song(2));
    await flush(tester);
    // A pause fails at once and says the phone is away.
    final picked = container.read(linkPhoneNoticesProvider);
    await container.read(activeRemotePlaybackProvider)!.pause();
    final paused = container.read(linkPhoneNoticesProvider)!;
    expect(identical(paused, picked), isFalse);
    expect(paused.kind, LinkPhoneNoticeKind.away);

    // Try again while it is away sends nothing anywhere.
    expect((await host().retryPick())!.outcome, LinkPickOutcome.away);
    expect(commandsTo('p1'), hasLength(toFirst));
    expect(commandsTo('p2'), hasLength(toSecond));
    expect(runtime.starts, 0);
    expect(player.calls, isEmpty);

    // Back again: Try again sends what waited to it, in order.
    await connect(tester, [_phone, _twin]);
    expect(hostState().chosenPhoneAway, isFalse);
    final retried = host().retryPick();
    await flush(tester);
    final play = commandsTo('p2').last;
    expect(titles(play), ['Song 0', 'Song 1']);
    answer('p2', play, added: 2);
    await flush(tester);
    final queued = commandsTo('p2').last;
    expect(queued['action'], LinkQueueControl.enqueue);
    expect(titles(queued), ['Song 2']);
    answer('p2', queued, added: 1);
    expect((await retried)!.outcome, LinkPickOutcome.sent);
    expect(hostState().pickWaiting, isFalse);
    expect(commandsTo('p1'), hasLength(toFirst));
    expect(runtime.starts, 0);
    await shutdown(tester);
  });

  testWidgets('Play here plays the waiting picks on the computer', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    // A Play in flight when it leaves, then picks while it is away.
    final inFlight = controller().playAll([song(9)]);
    await flush(tester);
    final sentBefore = commandsTo('p1').length;
    backend.connect(const []);
    await flush(tester);
    // The Devices control stays for the phone that is away.
    expect(container.read(linkDevicesAvailableProvider), isTrue);
    await controller().playAll([song(0), song(1)], initialIndex: 1);
    await controller().playNext(song(2));
    await flush(tester);
    expect(hostState().pickWaiting, isTrue);

    expect(await host().playHereInstead(), isTrue);
    await inFlight;
    expect(player.calls, ['playQueue', 'playNext']);
    expect(player.playedQueue!.map((m) => m.title), ['Song 0', 'Song 1']);
    expect(player.playedIndex, 1);
    expect(player.appended.single.single.title, 'Song 2');
    expect(hostState().chosenPhone, isNull);
    expect(hostState().followedPhone, isNull);
    expect(hostState().phoneStates.containsKey('p1'), isFalse);

    // The phone coming back gets nothing that waited before.
    await connect(tester, [_phone]);
    expect(commandsTo('p1'), hasLength(sentBefore));
    await shutdown(tester);
  });

  testWidgets('Play here goes on with the phone song the computer has', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    backend.connect(const []);
    await flush(tester);

    expect(await host().playHereInstead(), isTrue);
    expect(player.calls, ['playQueue']);
    expect(player.playedQueue!.map((m) => m.title), ['First', 'Second']);
    expect(player.playedIndex, 1);
    expect(player.playedPosition!.inSeconds, 40);
    expect(hostState().chosenPhone, isNull);
    await shutdown(tester);
  });

  testWidgets('this computer playing, or the phone unpaired, ends a choice', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone, _twin]);
    await choose(tester, 'p1');
    player.emit(
      LinkPlayerSnapshot(
        queue: [playerItem('a')],
        index: 0,
        playing: true,
        positionMs: 0,
        updatedMs: 0,
      ),
    );
    await flush(tester);
    expect(hostState().chosenPhone, isNull);
    expect(hostState().followedPhone, isNull);

    player.emit(
      const LinkPlayerSnapshot(
        queue: [],
        index: -1,
        playing: false,
        positionMs: 0,
        updatedMs: 0,
      ),
    );
    await flush(tester);
    await choose(tester, 'p2');
    await host().revoke('p2');
    expect(hostState().chosenPhone, isNull);
    await shutdown(tester);
  });

  testWidgets('Continue the song here keeps the choice until the phone '
      'hands the song over', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final refused = host().continueOnComputer();
    await flush(tester);
    final handoff = commandsTo('p1').last;
    expect(handoff['action'], LinkActions.playOnDesktop);
    expect(hostState().chosenPhone, 'p1');
    refuse('p1', handoff, LinkQueueControl.unavailable);
    expect(await refused, isFalse);
    expect(hostState().chosenPhone, 'p1');
    expect(hostState().followedPhone, 'p1');

    final taken = host().continueOnComputer();
    await flush(tester);
    answer('p1', commandsTo('p1').last);
    expect(await taken, isTrue);
    expect(hostState().chosenPhone, isNull);
    await shutdown(tester);
  });

  testWidgets('a newer Play, or the end of the choice, stops the rest of a '
      'long Play', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final library = [for (var i = 0; i < 450; i++) song(i)];
    final long = controller().playAll(library);
    await flush(tester);
    answer('p1', commandsTo('p1').last, added: 200);
    await flush(tester);
    // The next 200 are on their way when an album is played.
    final part = commandsTo('p1').last;
    expect(part['action'], LinkQueueControl.enqueue);
    expect(titles(part).first, 'Song 200');
    final album = controller().playAll([song(900), song(901)]);
    await flush(tester);
    final play = commandsTo('p1').last;
    expect(titles(play), ['Song 900', 'Song 901']);
    answer('p1', part, added: 200);
    answer('p1', play, added: 2);
    await long;
    await album;
    await flush(tester);
    expect(commandsTo('p1').last, same(play));

    // The same when the choice ends while the rest goes.
    final again = controller().playAll(library);
    await flush(tester);
    answer('p1', commandsTo('p1').last, added: 200);
    await flush(tester);
    final next = commandsTo('p1').last;
    expect(next['action'], LinkQueueControl.enqueue);
    host().stopFollowingPhone();
    answer('p1', next, added: 200);
    await again;
    await flush(tester);
    expect(commandsTo('p1').last, same(next));
    await shutdown(tester);
  });

  testWidgets('Try again stops when another album is played meanwhile', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    backend.connect(const []);
    await flush(tester);
    await controller().playAll([song(0)]);
    await controller().addToQueue(song(1));
    await flush(tester);
    await connect(tester, [_phone]);

    final retried = host().retryPick();
    await flush(tester);
    final first = commandsTo('p1').last;
    expect(titles(first), ['Song 0']);
    final album = controller().playAll([song(5)]);
    await flush(tester);
    final play = commandsTo('p1').last;
    expect(titles(play), ['Song 5']);
    answer('p1', first, added: 1);
    answer('p1', play, added: 1);
    await retried;
    await album;
    await flush(tester);
    // Song 1 waited for the queue of Song 0; it never joins Song 5's.
    expect(commandsTo('p1').last, same(play));
    expect(hostState().pickWaiting, isFalse);
    await shutdown(tester);
  });

  testWidgets('Try again sends a pick under its own id; a late answer is '
      'taken', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final played = controller().playAll([song(0), song(1)]);
    await flush(tester);
    final play = commandsTo('p1').last;
    await tester.pump(LinkDesktopHost.commandTimeout);
    await played;
    expect(hostState().pickWaiting, isTrue);
    expect(
      container.read(linkPhoneNoticesProvider)!.kind,
      LinkPhoneNoticeKind.noAnswer,
    );

    // The phone may have it already: the same id, so it is not taken twice.
    final retried = host().retryPick();
    await flush(tester);
    final again = commandsTo('p1').last;
    expect(again, isNot(same(play)));
    expect(again[LinkQueueControl.commandId], play[LinkQueueControl.commandId]);
    await tester.pump(LinkDesktopHost.commandTimeout);
    expect((await retried)!.outcome, LinkPickOutcome.noAnswer);
    expect(hostState().pickWaiting, isTrue);

    // Its answer comes after all: the pick plays there, it waits no more.
    answer('p1', play, added: 2);
    await flush(tester);
    expect(hostState().pickWaiting, isFalse);
    expect(hostState().chosenPhone, 'p1');
    expect(commandsTo('p1').last, same(again));
    expect(runtime.starts, 0);
    await shutdown(tester);
  });

  testWidgets('a late Play after Play here pauses the phone', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final played = controller().playAll([song(0)]);
    await flush(tester);
    final play = commandsTo('p1').last;
    await tester.pump(LinkDesktopHost.commandTimeout);
    await played;
    expect(await host().playHereInstead(), isTrue);
    expect(player.calls, ['playQueue']);
    await flush(tester);
    final before = commandsTo('p1').length;

    answer('p1', play, added: 1);
    await flush(tester);
    expect(commandsTo('p1'), hasLength(before + 1));
    expect(commandsTo('p1').last['action'], LinkActions.pause);
    await shutdown(tester);
  });

  testWidgets('choosing a phone marks it at once; the player bar stays on '
      'the computer until the phone takes its song', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    player.emit(
      LinkPlayerSnapshot(
        queue: [playerItem('a')],
        index: 0,
        playing: true,
        positionMs: 0,
        updatedMs: 0,
      ),
    );
    await flush(tester);
    final chosen = host().choosePhone('p1');
    await flush(tester);
    final handoff = commandsTo('p1').last;
    expect(handoff['action'], LinkActions.playQueue);
    expect(hostState().chosenPhone, 'p1');
    // The bar drives what sounds: this computer's own song.
    expect(hostState().followedPhone, isNull);
    expect(container.read(activeRemotePlaybackProvider), isNull);
    // A pick meanwhile goes to the phone, after the song handed over.
    final added = controller().addToQueue(song(4));
    await flush(tester);
    expect(commandsTo('p1').last, same(handoff));
    await tester.pump(LinkDesktopHost.commandTimeout);
    expect(await chosen, isTrue);
    expect(hostState().chosenPhone, 'p1');
    expect(hostState().pickWaiting, isTrue);
    expect(hostState().followedPhone, isNull);
    // This computer goes on until the phone has the song.
    expect(player.calls, isNot(contains('pause')));
    await flush(tester);
    final queued = commandsTo('p1').last;
    expect(queued['action'], LinkQueueControl.enqueue);
    expect(titles(queued), ['Song 4']);
    answer('p1', queued, added: 1);
    await added;

    answer('p1', handoff, added: 1);
    await flush(tester);
    expect(player.calls, contains('pause'));
    expect(hostState().followedPhone, 'p1');
    expect(container.read(activeRemotePlaybackProvider), isNotNull);
    expect(hostState().pickWaiting, isFalse);
    // The phone starting is no reason to take the choice away.
    phonePlays('p1');
    await flush(tester);
    expect(hostState().chosenPhone, 'p1');
    final next = controller().playAll([song(3)]);
    await flush(tester);
    expect(titles(commandsTo('p1').last), ['Song 3']);
    answer('p1', commandsTo('p1').last, added: 1);
    await next;
    expect(runtime.starts, 0);
    await shutdown(tester);
  });

  testWidgets('Play here starts at the next song the computer has, never '
      'an earlier one', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    backend.message('p1', {
      'type': LinkMessageTypes.playerState,
      'state': LinkPlayerState(
        track: const TrackRef(title: 'Gone', artist: 'Nobody'),
        playing: true,
        positionMs: 90000,
        durationMs: 200000,
        updatedMs: DateTime.now().millisecondsSinceEpoch,
        queue: const [
          first,
          TrackRef(title: 'Gone', artist: 'Nobody'),
          second,
        ],
        index: 1,
      ).toJson(),
    });
    await flush(tester);

    expect(await host().playHereInstead(), isTrue);
    expect(player.playedQueue!.map((m) => m.title), ['First', 'Second']);
    expect(player.playedIndex, 1);
    expect(player.playedPosition, Duration.zero);
    await shutdown(tester);
  });

  testWidgets('shuffle the phone did not take does not shuffle the next '
      'album', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    backend.connect(const []);
    await flush(tester);
    final remote =
        container.read(activeRemotePlaybackProvider)! as LinkPhonePlayback;
    await remote.setShuffle(true);
    expect(remote.shuffleOn, isFalse);

    await connect(tester, [_phone]);
    final played = controller().playAll([song(0), song(1), song(2)]);
    await flush(tester);
    final play = commandsTo('p1').last;
    expect((play['args'] as Map)['shuffle'], isFalse);
    expect(titles(play), ['Song 0', 'Song 1', 'Song 2']);
    answer('p1', play, added: 3);
    await played;
    await shutdown(tester);
  });

  testWidgets('a Play deep in a long list sends the songs before it too', (
    tester,
  ) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final list = [for (var i = 0; i < 650; i++) song(i)];
    final played = controller().playAll(list, initialIndex: 450);
    await flush(tester);
    final play = commandsTo('p1').last;
    // The 200 around the song first.
    expect(titles(play).first, 'Song 350');
    expect((play['args'] as Map)['index'], 100);
    answer('p1', play, added: 200);
    final parts = <Map<String, dynamic>>[];
    for (var i = 0; i < 3; i++) {
      await flush(tester);
      parts.add(commandsTo('p1').last);
      answer('p1', parts.last, added: titles(parts.last).length);
    }
    await played;
    // The ones before go to the start, last part first, then the rest.
    expect(
      [for (final part in parts) titles(part).first],
      ['Song 200', 'Song 0', 'Song 550'],
    );
    expect([for (final part in parts) titles(part).length], [150, 200, 100]);
    expect(
      [
        for (final part in parts)
          (part['args'] as Map)[LinkQueueControl.atStart] == true,
      ],
      [true, true, false],
    );
    await shutdown(tester);
  });

  testWidgets('after a drop the rest of a long Play goes on from the part '
      'not confirmed', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final list = [for (var i = 0; i < 1000; i++) song(i)];
    final played = controller().playAll(list);
    await flush(tester);
    final play = commandsTo('p1').last;
    final count = commandsTo('p1').length;
    // It drops while the first 200 wait for their answer.
    backend.connect(const []);
    await flush(tester);
    await connect(tester, [_back]);
    expect(commandsTo('p1'), hasLength(count + 1));
    final resent = commandsTo('p1').last;
    expect(
      resent[LinkQueueControl.commandId],
      play[LinkQueueControl.commandId],
    );
    answer('p1', resent, added: 200);
    await flush(tester);
    final first = commandsTo('p1').last;
    expect(titles(first).first, 'Song 200');
    answer('p1', first, added: 200);
    await flush(tester);

    // It drops again with the next part on its way, for longer.
    final second = commandsTo('p1').last;
    expect(titles(second).first, 'Song 400');
    backend.connect(const []);
    await flush(tester);
    await tester.pump(LinkDesktopHost.commandTimeout);
    await flush(tester);
    final sent = commandsTo('p1').length;
    await connect(tester, [_phone]);
    expect(commandsTo('p1'), hasLength(sent + 1));
    final again = commandsTo('p1').last;
    expect(
      again[LinkQueueControl.commandId],
      second[LinkQueueControl.commandId],
    );
    answer('p1', again, added: 200);
    for (final from in ['Song 600', 'Song 800']) {
      await flush(tester);
      final part = commandsTo('p1').last;
      expect(titles(part).first, from);
      answer('p1', part, added: 200);
    }
    await played;
    await flush(tester);
    expect(titles(commandsTo('p1').last).first, 'Song 800');
    await shutdown(tester);
  });

  testWidgets('each part names its Play; a phone that plays another queue '
      'ends the rest', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final played = controller().playAll([
      for (var i = 0; i < 650; i++) song(i),
    ]);
    await flush(tester);
    final play = commandsTo('p1').last;
    answer('p1', play, added: 200);
    await flush(tester);
    final part = commandsTo('p1').last;
    expect(
      (part['args'] as Map)[LinkQueueControl.partOf],
      play[LinkQueueControl.commandId],
    );
    // The person played another album on the phone itself.
    refuse('p1', part, LinkQueueControl.stale);
    await played;
    await flush(tester);
    expect(commandsTo('p1').last, same(part));
    // Nor does it go on once the phone is back from a drop.
    backend.connect(const []);
    await flush(tester);
    await connect(tester, [_back]);
    expect(commandsTo('p1').last, same(part));
    await shutdown(tester);
  });

  testWidgets('songs added while a long Play goes out go after its last '
      'part', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final played = controller().playAll([
      for (var i = 0; i < 1000; i++) song(i),
    ]);
    await flush(tester);
    answer('p1', commandsTo('p1').last, added: 200);
    await flush(tester);
    final added = controller().addToQueue(song(2000));
    await flush(tester);
    for (final from in ['Song 200', 'Song 400', 'Song 600', 'Song 800']) {
      final part = commandsTo('p1').last;
      expect(titles(part).first, from);
      answer('p1', part, added: 200);
      await flush(tester);
    }
    final queued = commandsTo('p1').last;
    expect(titles(queued), ['Song 2000']);
    expect((queued['args'] as Map)['next'], isFalse);
    answer('p1', queued, added: 1);
    await added;
    await played;
    await shutdown(tester);
  });

  testWidgets('This computer with only songs waiting to be added takes the '
      'phone queue over, then adds them', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    await choose(tester, 'p1');
    final added = controller().addToQueue(song(7));
    await flush(tester);
    await tester.pump(LinkDesktopHost.commandTimeout);
    await added;
    expect(hostState().pickWaiting, isTrue);

    final moved = host().continueOnComputer();
    await flush(tester);
    final handoff = commandsTo('p1').last;
    expect(handoff['action'], LinkActions.playOnDesktop);
    expect(player.calls, isEmpty);
    answer('p1', handoff);
    expect(await moved, isTrue);
    await flush(tester);
    expect(player.calls, ['append']);
    expect(player.appended.single.single.title, 'Song 7');
    expect(hostState().chosenPhone, isNull);
    await shutdown(tester);
  });

  testWidgets('This computer before the phone took its song keeps it '
      'playing here', (tester) async {
    await boot(tester);
    await connect(tester, [_phone]);
    player.emit(
      LinkPlayerSnapshot(
        queue: [playerItem('a')],
        index: 0,
        playing: true,
        positionMs: 0,
        updatedMs: 0,
      ),
    );
    // The phone has a song of its own, paused there.
    phonePlays('p1', playing: false);
    await flush(tester);
    final chosen = host().choosePhone('p1');
    await flush(tester);
    final handoff = commandsTo('p1').last;
    final sent = commandsTo('p1').length;

    final here = host().continueOnComputer();
    await flush(tester);
    expect(commandsTo('p1'), hasLength(sent));
    expect(await here, isTrue);
    expect(player.calls, isEmpty);
    expect(hostState().chosenPhone, isNull);
    // Its late answer pauses the phone: this computer kept the song.
    answer('p1', handoff, added: 1);
    await chosen;
    await flush(tester);
    expect(commandsTo('p1').last['action'], LinkActions.pause);
    expect(player.calls, isEmpty);
    await shutdown(tester);
  });

  for (final older in [false, true]) {
    testWidgets('this computer playing hands its song to the chosen '
        '${older ? 'older ' : ''}phone while another phone plays too', (
      tester,
    ) async {
      await boot(tester);
      backend.connect([_phone, _twin]);
      await flush(tester);
      announce('p1');
      if (!older) announce('p2');
      await flush(tester);
      player.emit(
        LinkPlayerSnapshot(
          queue: [playerItem('a')],
          index: 0,
          playing: true,
          positionMs: 0,
          updatedMs: 0,
        ),
      );
      await flush(tester);
      // The other phone started its own music after this computer did.
      phonePlays('p1');
      await flush(tester);

      final chosen = host().choosePhone('p2');
      await flush(tester);
      final handoff = commandsTo('p2').single;
      expect(handoff['action'], LinkActions.playQueue);
      expect(titles(handoff), ['Title a']);
      if (!older) answer('p2', handoff, added: 1);
      expect(await chosen, isTrue);
      await flush(tester);
      expect(player.calls, contains('pause'));
      expect(hostState().followedPhone, 'p2');
      expect(commandsTo('p1').map((command) => command['action']), isEmpty);
      await shutdown(tester);
    });
  }
}
