import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_phone_session.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_lyrics_translations.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/lyrics_translation_sharing.dart';
import 'package:mornye/services/share_intent_service.dart';

import 'support/link_fakes.dart';

void main() {
  late FakeLinkClient client;
  late FakePhonePlayer player;
  late List<String> opened;
  late int desktopStarts;
  late LyricsTranslationSharing sharing;
  var now = 1000;
  var queueLocked = false;

  LinkPhoneSession session([
    FakeLibraryLookup? lookup,
    Duration? limit,
    LinkComputerAllows? allows,
  ]) {
    final records = lookup ?? FakeLibraryLookup();
    final refs = LinkTrackRefCache(lookup: records, server: client.server);
    return LinkPhoneSession(
      client: client,
      player: player,
      refs: refs,
      handoff: LinkHandoff(
        client: client,
        player: player,
        refs: refs,
        resolver: LinkTrackResolver(lookup: records, server: client.server),
      ),
      openUrl: opened.add,
      allows: allows,
      queueLocked: () => queueLocked,
      onDesktopPlaybackStarted: () => desktopStarts++,
      lyricsTranslations: LinkLyricsTranslations(
        sharing: sharing,
        send: (message, _) => client.send(message),
      ),
      nowMs: () => now,
      commandLimit: limit ?? const Duration(seconds: 12),
    );
  }

  // The player keeps its queue list until the queue changes.
  final queue = [
    for (final id in ['a', 'b', 'c'])
      linkMediaItem(linkLocalMedia(id, title: 'Song $id')),
  ];

  LinkPhoneSnapshot playing({int positionMs = 0, int index = 0}) =>
      LinkPhoneSnapshot(
        queue: queue,
        index: index,
        playing: true,
        positionMs: positionMs,
        durationMs: 200000,
      );

  setUp(() {
    client = FakeLinkClient();
    player = FakePhonePlayer(playing());
    opened = [];
    desktopStarts = 0;
    sharing = LyricsTranslationSharing();
    now = 1000;
    queueLocked = false;
  });
  tearDown(() => sharing.dispose());

  group('state push', () {
    testWidgets('sends once 250 ms after a burst of changes', (tester) async {
      final linked = session()..start();
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(1));
      expect(client.sentStates.single.track?.title, 'Song a');
      expect(client.sentStates.single.updatedMs, 1000);

      player.update(playing(index: 1));
      await tester.pump(const Duration(milliseconds: 100));
      player.update(playing(index: 2));
      await tester.pump(const Duration(milliseconds: 249));
      expect(client.sentStates, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(client.sentStates, hasLength(2));
      expect(client.sentStates.last.index, 2);
      expect(client.sentStates.last.queue, hasLength(3));
      linked.dispose();
    });

    testWidgets('position ticks wait for the heartbeat, a seek does not', (
      tester,
    ) async {
      final linked = session()..start();
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(1));

      // Playback moving on as expected is no news.
      now += 5000;
      player.update(playing(positionMs: 5000));
      await tester.pump(const Duration(seconds: 1));
      expect(client.sentStates, hasLength(1));

      player.update(playing(positionMs: 90000));
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(2));
      expect(client.sentStates.last.positionMs, 90000);

      await tester.pump(const Duration(seconds: 15));
      expect(client.sentStates, hasLength(3));
      linked.dispose();
    });

    testWidgets('sends again after a reconnect', (tester) async {
      final linked = session()..start();
      await tester.pump(const Duration(milliseconds: 250));
      client.setConnection(LinkConnectionState.disconnected);
      client.setConnection(LinkConnectionState.connected);
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(2));
      linked.dispose();
      await tester.pump(const Duration(seconds: 30));
      expect(client.sentStates, hasLength(2));
    });

    testWidgets('disconnected sessions do not build or resolve player state', (
      tester,
    ) async {
      final lookup = FakeLibraryLookup();
      client.setConnection(LinkConnectionState.disconnected);
      final linked = session(lookup)..start();
      linked.pushState();
      player.update(playing(index: 1));
      await tester.pump(const Duration(seconds: 60));
      expect(linked.lastSent, isNull);
      expect(lookup.queries, isEmpty);
      expect(client.sentStates, isEmpty);

      client.setConnection(LinkConnectionState.connected);
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(1));
      expect(client.sentStates.single.index, 1);
      final last = linked.lastSent;
      final queries = lookup.queries.length;
      await player.pause();
      client.setConnection(LinkConnectionState.disconnected);
      linked.pushState();
      await tester.pump(const Duration(seconds: 60));
      expect(linked.lastSent, same(last));
      expect(lookup.queries, hasLength(queries));

      client.setConnection(LinkConnectionState.connected);
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(2));
      expect(client.sentStates.last.playing, isFalse);
      linked.dispose();
    });

    testWidgets('paused players send changes without periodic heartbeats', (
      tester,
    ) async {
      final linked = session()..start();
      await tester.pump(const Duration(milliseconds: 250));
      await player.pause();
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(2));
      expect(client.sentStates.last.playing, isFalse);
      await tester.pump(const Duration(seconds: 60));
      expect(client.sentStates, hasLength(2));

      await player.seek(const Duration(seconds: 12));
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(3));
      expect(client.sentStates.last.positionMs, 12000);
      await player.play();
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates, hasLength(4));
      expect(client.sentStates.last.playing, isTrue);
      await tester.pump(const Duration(milliseconds: 14999));
      expect(client.sentStates, hasLength(4));
      await tester.pump(const Duration(milliseconds: 1));
      expect(client.sentStates, hasLength(5));
      linked.dispose();
    });
  });

  group('incoming messages', () {
    testWidgets(
      'phone sends completed lyrics and refreshes on desktop updates',
      (tester) async {
        final linked = session()..start();
        final hash = List.filled(64, 'b').join();
        sharing.publish(
          SharedLyricsTranslation(
            sourceHash: hash,
            language: 'id',
            updatedMs: 1,
            result: const LyricsTranslationResult(['From the phone']),
          ),
        );
        await tester.pump();
        expect(
          client.sent.where(
            (message) => message['type'] == LinkMessageTypes.lyricsTranslation,
          ),
          hasLength(1),
        );
        client.push({
          'type': LinkMessageTypes.lyricsTranslation,
          'translation': SharedLyricsTranslation(
            sourceHash: hash,
            language: 'id',
            updatedMs: 2,
            result: const LyricsTranslationResult(['From the computer']),
          ).toJson(),
        });
        await tester.pump();
        expect(sharing.receivedFor(hash)?.result.translations, [
          'From the computer',
        ]);
        expect(
          client.sent.where(
            (message) => message['type'] == LinkMessageTypes.lyricsTranslation,
          ),
          hasLength(1),
        );
        sharing.request(hash);
        await tester.pump();
        client.sent.clear();
        client.setConnection(LinkConnectionState.disconnected);
        client.setConnection(LinkConnectionState.connected);
        await tester.pump();
        expect(
          client.sent.where(
            (message) =>
                message['type'] == LinkMessageTypes.lyricsTranslationRequest,
          ),
          hasLength(1),
        );
        linked.dispose();
      },
    );

    Future<void> command(
      LinkPhoneSession linked,
      String action, [
      Map<String, dynamic> args = const {},
    ]) => linked.handle({
      'type': LinkMessageTypes.command,
      'action': action,
      'args': args,
    });

    testWidgets('reports a short remote seek while the phone is paused', (
      tester,
    ) async {
      await player.pause();
      final linked = session()..start();
      addTearDown(linked.dispose);
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates.single.positionMs, 0);

      await command(linked, LinkActions.seek, {'positionMs': 1000});
      await tester.pump(const Duration(milliseconds: 250));

      expect(client.sentStates, hasLength(2));
      expect(client.sentStates.last.positionMs, 1000);
      expect(client.sentStates.last.playing, isFalse);
    });

    testWidgets('every command drives the phone player', (tester) async {
      final linked = session()..start();
      await command(linked, LinkActions.pause);
      await command(linked, LinkActions.play);
      await command(linked, LinkActions.toggle);
      await command(linked, LinkActions.next);
      await command(linked, LinkActions.previous);
      await command(linked, LinkActions.seek, {'positionMs': 1234});
      await command(linked, LinkActions.volume, {'value': 1.7});
      await command(linked, LinkActions.shuffle, {'enabled': true});
      await command(linked, LinkActions.repeat, {'mode': 'one'});
      await command(linked, LinkActions.repeat, {'mode': 'sideways'});
      await command(linked, LinkActions.autoplay, {'enabled': true});
      await command(linked, LinkActions.autoMix, {'enabled': true});
      await command(linked, LinkActions.jump, {'index': 2});
      await command(linked, LinkActions.jump, {'index': 9});
      await command(linked, 'dance');
      expect(player.calls, [
        'pause',
        'play',
        'pause',
        'next',
        'previous',
        'seek 1234',
        'volume 1.0',
        'shuffle true',
        'repeat one',
        'autoplay true',
        'autoMix true',
        'jump 2',
      ]);
      await tester.pump(const Duration(milliseconds: 250));
      linked.dispose();
    });

    testWidgets('a command frame drives local playback while it is playing', (
      tester,
    ) async {
      final linked = session()..start();
      await tester.pump(const Duration(milliseconds: 250));
      expect(player.snapshot.playing, isTrue);

      client.push({
        'type': LinkMessageTypes.command,
        'action': LinkActions.next,
      });
      await tester.pump();

      expect(player.calls, ['next']);
      linked.dispose();
    });

    testWidgets('jump indexes count from the window the desktop saw', (
      tester,
    ) async {
      player.update(
        LinkPhoneSnapshot(
          queue: [
            for (var i = 0; i < 300; i++) linkMediaItem(linkLocalMedia('t$i')),
          ],
          index: 150,
          playing: true,
        ),
      );
      final linked = session()..start();
      await tester.pump(const Duration(milliseconds: 250));
      expect(client.sentStates.single.index, 50);
      await command(linked, LinkActions.jump, {'index': 51});
      expect(player.calls, ['jump 151']);
      linked.dispose();
    });

    testWidgets('play_queue continues the given queue on the phone', (
      tester,
    ) async {
      final linked = session(
        FakeLibraryLookup([LinkLocalTrack(linkLocalMedia('x', title: 'X'))]),
      )..start();
      await command(linked, LinkActions.playQueue, {
        'queue': [
          {'title': 'Missing', 'artist': 'Artist'},
          {'title': 'X', 'artist': 'Artist'},
        ],
        'index': 1,
        'positionMs': 4000,
        'playing': false,
      });
      final played = player.played!;
      expect(played.items.single.id, 'x');
      expect(played.index, 0);
      expect(played.position, const Duration(seconds: 4));
      expect(played.playing, isFalse);
      await tester.pump(const Duration(milliseconds: 250));
      linked.dispose();
    });

    testWidgets('open messages go to the shared link handler', (tester) async {
      final linked = session()..start();
      client.push({
        'type': LinkMessageTypes.open,
        'url': '  https://music.example.com/album/1 ',
      });
      client.push({'type': LinkMessageTypes.open, 'url': ' '});
      client.push({'type': LinkMessageTypes.open});
      await tester.pump();
      expect(opened, ['https://music.example.com/album/1']);
      await tester.pump(const Duration(milliseconds: 250));
      linked.dispose();
    });

    List<Map<String, dynamic>> refused() => [
      for (final message in client.sent)
        if (message['type'] == LinkPermissionMessages.refused) message,
    ];

    testWidgets('a computer that may not control or open is told why', (
      tester,
    ) async {
      client = _KnowsPermissions();
      var granted = <LinkPermission>{};
      final linked = session(
        null,
        null,
        (serverId, permission) =>
            serverId == client.server.serverId && granted.contains(permission),
      )..start();
      await command(linked, LinkActions.pause);
      await linked.handle({
        'type': LinkMessageTypes.open,
        'url': 'https://music.example.com/album/1',
      });
      expect(player.calls, isEmpty);
      expect(opened, isEmpty);
      expect(refused(), [
        {'type': 'refused', 'about': 'command', 'permission': 'player'},
        {'type': 'refused', 'about': 'open', 'permission': 'transfers'},
      ]);

      // A change applies to the next message.
      granted = LinkPermission.all;
      await command(linked, LinkActions.pause);
      expect(player.calls, ['pause']);
      expect(refused(), hasLength(2));
      await tester.pump(const Duration(milliseconds: 250));
      linked.dispose();
    });

    testWidgets('a computer that may not see the songs gets no translated '
        'lyrics', (tester) async {
      var granted = <LinkPermission>{};
      final linked = session(
        null,
        null,
        (serverId, permission) => granted.contains(permission),
      )..start();
      final hash = List.filled(64, 'c').join();
      sharing.publish(
        SharedLyricsTranslation(
          sourceHash: hash,
          language: 'id',
          updatedMs: 1,
          result: const LyricsTranslationResult(['From the phone']),
        ),
      );
      await tester.pump();
      client.sent.clear();
      Iterable<Map<String, dynamic>> translations() => client.sent.where(
        (message) => message['type'] == LinkMessageTypes.lyricsTranslation,
      );
      final ask = {
        'type': LinkMessageTypes.lyricsTranslationRequest,
        'sourceHash': hash,
      };
      await linked.handle(ask);
      await tester.pump();
      expect(translations(), isEmpty);
      // It fails quietly, as asking for lyrics does.
      expect(refused(), isEmpty);

      granted = {LinkPermission.catalog};
      await linked.handle(ask);
      await tester.pump();
      expect(translations(), hasLength(1));
      await tester.pump(const Duration(milliseconds: 250));
      linked.dispose();
    });

    testWidgets('an older computer is not sent a refusal it cannot read', (
      tester,
    ) async {
      final linked = session(null, null, (_, _) => false)..start();
      await command(linked, LinkActions.pause);
      expect(player.calls, isEmpty);
      expect(refused(), isEmpty);
      await tester.pump(const Duration(milliseconds: 250));
      linked.dispose();
    });

    test('device picker returns the current phone queue to desktop', () async {
      client.onPost = (op, body) => {'resolved': 3, 'missing': <int>[]};
      final linked = session()..start();
      await command(linked, LinkActions.playOnDesktop);
      expect(client.posts.single.op, LinkOps.handoffPlay);
      expect(client.posts.single.body['queue'], hasLength(3));
      expect(player.calls, ['pause']);
      expect(desktopStarts, 1);
      expect(client.sentStates, hasLength(1));
      expect(client.sentStates.single.playing, isFalse);
      linked.dispose();
    });

    test('Play on desktop immediately reports the phone paused once', () async {
      client.onPost = (op, body) => {'resolved': 3, 'missing': <int>[]};
      final linked = session()..start();
      final stateCount = client.sentStates.length;

      await command(linked, LinkActions.playOnDesktop);

      expect(player.snapshot.playing, isFalse);
      expect(client.sentStates.length, stateCount + 1);
      expect(client.sentStates.last.playing, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(client.sentStates.length, stateCount + 1);
      linked.dispose();
    });

    test('the in-app handoff publishes paused state immediately', () async {
      client.onPost = (op, body) => {'resolved': 3, 'missing': <int>[]};
      final linked = session()..start();

      final result = await linked.handoff.playOnDesktop();

      expect(result?.started, isTrue);
      expect(client.sentStates, hasLength(1));
      expect(client.sentStates.single.playing, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(client.sentStates, hasLength(1));
      linked.dispose();
    });

    test('failed desktop handoff leaves the phone as player', () async {
      client.onPost = (op, body) => {
        'resolved': 0,
        'missing': [0, 1, 2],
      };
      final linked = session()..start();
      await command(linked, LinkActions.playOnDesktop);
      expect(player.calls, isEmpty);
      expect(desktopStarts, 0);
      linked.dispose();
    });

    test('the default open hook is the shared link path', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final received = ShareIntentService().sharedUrlStream.first;
      container.read(linkOpenUrlProvider)('https://music.example.com/t/9');
      expect(await received, 'https://music.example.com/t/9');
      // A shell that mounts later still picks the link up.
      expect(
        ShareIntentService().consumePendingUrl(),
        'https://music.example.com/t/9',
      );
    });
  });

  group('queue control from the host', () {
    final songA = linkMediaItem(linkLocalMedia('a', title: 'Song A'));
    final songB = linkMediaItem(linkLocalMedia('b', title: 'Song B'));
    final library = [
      for (final id in ['c', 'd'])
        LinkLocalTrack(linkLocalMedia(id, title: 'Song ${id.toUpperCase()}')),
    ];
    var ids = 0;

    Map<String, dynamic> ref(String title) =>
        TrackRef(title: title, artist: 'Artist').toJson();

    /// Sends a command with a new id (or [id]) and returns that id.
    Future<String> run(
      LinkPhoneSession linked,
      String action,
      Map<String, dynamic> args, {
      String? id,
    }) async {
      final commandId = id ?? (++ids).toRadixString(16).padLeft(32, '0');
      await linked.handle({
        'type': LinkMessageTypes.command,
        'action': action,
        'args': args,
        LinkQueueControl.commandId: commandId,
      });
      return commandId;
    }

    List<Map<String, dynamic>> answers() => [
      for (final message in client.sent)
        if (message['type'] == LinkQueueControl.commandResult) message,
    ];

    List<String> titles() => [
      for (final item in player.snapshot.queue) item.title,
    ];

    /// The `queueRev` of the last state sent.
    int sentRev() => client.sentStates.last.queueRev!;

    setUp(() => ids = 0);

    test('tells the host on every connect that it takes queue edits', () {
      final linked = session()..start();
      addTearDown(linked.dispose);
      client.setConnection(LinkConnectionState.disconnected);
      client.setConnection(LinkConnectionState.connected);
      final announced = [
        for (final message in client.sent)
          if (message['type'] == LinkQueueControl.clientFeatures)
            message['features'],
      ];
      expect(announced, [
        [LinkQueueControl.phoneFeature],
        [LinkQueueControl.phoneFeature],
      ]);
    });

    test('says what it lets this host do, and again when that changes', () {
      client = FakeLinkClient(
        server: linkTestServer.copyWith(
          features: const [LinkHostFeatures.connectDevices],
        ),
      );
      var grants = true;
      final linked = session(
        null,
        null,
        (_, permission) => permission != LinkPermission.player || grants,
      )..start();
      addTearDown(linked.dispose);
      grants = false;
      linked.announceAllows();
      final allowed = [
        for (final message in client.sent)
          if (message['type'] == LinkQueueControl.clientFeatures)
            (message[LinkQueueControl.allows] as List).contains(
              LinkPermission.player.wire,
            ),
      ];
      expect(allowed, [true, false]);
    });

    test('songs another device sends: a locked queue refuses them, an '
        'empty queue takes them without starting', () async {
      final library = FakeLibraryLookup([
        LinkLocalTrack(linkLocalMedia('c', title: 'Song C')),
      ]);
      queueLocked = true;
      final linked = session(library)..start();
      addTearDown(linked.dispose);
      final refused = await run(linked, LinkActions.playQueue, {
        'queue': [ref('Song C')],
        'index': 0,
        LinkQueueControl.relayed: true,
      });
      expect(answers().single, {
        'type': 'command.result',
        'commandId': refused,
        'ok': false,
        'reason': LinkQueueControl.locked,
      });
      // An add is refused the same way.
      final added = await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
        'next': true,
        LinkQueueControl.relayed: true,
      });
      expect(answers().last, {
        'type': 'command.result',
        'commandId': added,
        'ok': false,
        'reason': LinkQueueControl.locked,
      });
      expect(player.calls, isEmpty);
      // The person's own computer is not another device.
      await run(linked, LinkActions.playQueue, {
        'queue': [ref('Song C')],
        'index': 0,
      });
      expect(player.calls, contains('playQueue'));

      queueLocked = false;
      player = FakePhonePlayer(const LinkPhoneSnapshot());
      final empty = session(library)..start();
      addTearDown(empty.dispose);
      await run(empty, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
        'next': false,
        LinkQueueControl.relayed: true,
      });
      expect(player.played!.items.single.title, 'Song C');
      expect(player.played!.playing, isFalse);
      expect(player.snapshot.playing, isFalse);
    });

    test('Play next and Add to queue keep the current song playing', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(
          queue: [songA, songB],
          index: 0,
          playing: true,
          positionMs: 42000,
          durationMs: 200000,
        ),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);

      final next = await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
        'next': true,
      });
      expect(titles(), ['Song A', 'Song C', 'Song B']);
      final added = await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song D')],
        'next': false,
      });
      expect(titles(), ['Song A', 'Song C', 'Song B', 'Song D']);
      expect(player.snapshot.index, 0);
      expect(player.snapshot.playing, isTrue);
      expect(player.snapshot.positionMs, 42000);
      expect(player.calls, ['enqueue next 1', 'enqueue 1']);
      expect(answers(), [
        {'type': 'command.result', 'commandId': next, 'ok': true, 'added': 1},
        {'type': 'command.result', 'commandId': added, 'ok': true, 'added': 1},
      ]);
    });

    test('a computer that may not control the player has each command '
        'refused before it runs, and none is kept', () async {
      client = _KnowsPermissions();
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      var granted = <LinkPermission>{};
      final linked = session(
        FakeLibraryLookup(library),
        null,
        (_, permission) => granted.contains(permission),
      )..start();
      addTearDown(linked.dispose);
      const rev = 1;
      final sent = [
        await run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song C')],
          'next': true,
        }),
        await run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song D')],
          LinkQueueControl.atStart: true,
          LinkQueueControl.partOf: 'f' * 32,
        }),
        await run(linked, LinkQueueControl.clearUpcoming, const {}),
        await run(linked, LinkActions.move, {
          'from': 1,
          'to': 0,
          LinkQueueControl.queueRev: rev,
        }),
        await run(linked, LinkActions.remove, {
          'index': 1,
          LinkQueueControl.queueRev: rev,
        }),
        await run(linked, LinkActions.playQueue, {
          'queue': [ref('Song C')],
          'index': 0,
        }),
        await run(linked, LinkActions.playOnDesktop, const {}),
      ];
      expect(titles(), ['Song A', 'Song B']);
      expect(player.calls, isEmpty);
      expect(client.posts, isEmpty);
      expect(answers(), [
        for (final id in sent)
          {
            'type': 'command.result',
            'commandId': id,
            'ok': false,
            'reason': 'forbidden',
          },
      ]);
      expect(
        client.sent.where(
          (message) => message['type'] == LinkPermissionMessages.refused,
        ),
        everyElement({
          'type': 'refused',
          'about': 'command',
          'permission': 'player',
        }),
      );

      // Allowed, the same command sent again runs: the refusal was not kept.
      granted = LinkPermission.all;
      client.sent.clear();
      await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
        'next': true,
      }, id: sent.first);
      expect(titles(), ['Song A', 'Song C', 'Song B']);
      expect(answers(), [
        {
          'type': 'command.result',
          'commandId': sent.first,
          'ok': true,
          'added': 1,
        },
      ]);
    });

    test('a retried command adds once, a repeated pick adds again', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);
      final args = {
        'queue': [ref('Song C')],
        'next': true,
      };

      final id = await run(linked, LinkQueueControl.enqueue, args);
      // The host lost the answer and sends the same command again.
      await run(linked, LinkQueueControl.enqueue, args, id: id);
      expect(titles(), ['Song A', 'Song C', 'Song B']);
      expect(answers().map((answer) => answer['ok']), [true, true]);

      // The listener picks the same song once more: a new command.
      await run(linked, LinkQueueControl.enqueue, args);
      expect(titles(), ['Song A', 'Song C', 'Song C', 'Song B']);
      expect(player.calls, ['enqueue next 1', 'enqueue next 1']);
    });

    test('commands fired together run in the order they came', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);
      await Future.wait([
        run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song C')],
        }),
        run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song D')],
        }),
      ]);
      expect(titles(), ['Song A', 'Song B', 'Song C', 'Song D']);
    });

    test(
      'songs only on the host stream from it; missing ones are named',
      () async {
        player = FakePhonePlayer(
          LinkPhoneSnapshot(queue: [songA], index: 0, playing: true),
        );
        final linked = session(FakeLibraryLookup(library))..start();
        addTearDown(linked.dispose);
        await run(linked, LinkQueueControl.enqueue, {
          'queue': [
            ref('Nowhere'),
            TrackRef(
              title: 'Only There',
              artist: 'Artist',
              songId: 's9',
              serverId: linkTestServer.serverId,
            ).toJson(),
            ref('Song C'),
          ],
        });
        expect(titles(), ['Song A', 'Only There', 'Song C']);
        expect(
          player.snapshot.queue[1].extras?['source'],
          linkDesktopSongSource(linkTestServer, 's9'),
        );
        expect(answers().single, containsPair('added', 2));
        expect(answers().single, containsPair('missing', [0]));
      },
    );

    test('a choice the phone has none of leaves its queue alone', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);
      await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Nowhere'), ref('Neither')],
        'next': true,
      });
      expect(titles(), ['Song A', 'Song B']);
      expect(player.calls, isEmpty);
      expect(answers().single, {
        'type': 'command.result',
        'commandId': answers().single['commandId'],
        'ok': false,
        'reason': LinkQueueControl.unavailable,
        'missing': [0, 1],
      });
    });

    test(
      'Play next with shuffle on goes right after the current song',
      () async {
        player = FakePhonePlayer(
          LinkPhoneSnapshot(
            queue: [songB, songA],
            index: 1,
            playing: true,
            shuffle: true,
          ),
        );
        final linked = session(FakeLibraryLookup(library))..start();
        addTearDown(linked.dispose);
        await run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song C')],
          'next': true,
        });
        expect(titles(), ['Song B', 'Song A', 'Song C']);
        expect(player.snapshot.shuffle, isTrue);
        expect(player.calls, ['enqueue next 1']);
      },
    );

    test('edits count from the window the host saw in a long queue', () async {
      player.update(
        LinkPhoneSnapshot(
          queue: [
            for (var i = 0; i < 300; i++)
              linkMediaItem(linkLocalMedia('t$i', title: 'T$i')),
          ],
          index: 150,
          playing: true,
        ),
      );
      final linked = session()..start();
      addTearDown(linked.dispose);
      linked.pushState();
      // The window starts at entry 100, so the host's 51 is entry 151.
      final rev = sentRev();
      await run(linked, LinkActions.move, {
        'from': 51,
        'to': 53,
        LinkQueueControl.queueRev: rev,
      });
      expect(titles().sublist(150, 155), [
        'T150',
        'T152',
        'T153',
        'T151',
        'T154',
      ]);
      await run(linked, LinkActions.remove, {
        'indexes': [52, 54],
        LinkQueueControl.queueRev: rev,
      });
      expect(titles().sublist(150, 153), ['T150', 'T153', 'T151']);
      await run(linked, LinkActions.remove, {
        'index': 50,
        LinkQueueControl.queueRev: rev,
      });
      expect(answers().last['reason'], LinkQueueControl.current);
      expect(player.snapshot.queue, hasLength(298));
      await run(linked, LinkActions.jump, {
        'index': 53,
        LinkQueueControl.queueRev: rev,
      });
      expect(player.snapshot.current?.title, 'T153');
    });

    test('fast removals against one window take the rows shown', () async {
      player.update(
        LinkPhoneSnapshot(
          queue: [
            for (final id in ['a', 'b', 'c', 'd', 'e'])
              linkMediaItem(linkLocalMedia(id, title: id)),
          ],
          index: 0,
          playing: true,
        ),
      );
      final linked = session()..start();
      addTearDown(linked.dispose);
      linked.pushState();
      final rev = sentRev();
      // Two clicks before the next state arrives, then one on a row gone.
      for (final index in [1, 2, 1]) {
        await run(linked, LinkActions.remove, {
          'index': index,
          LinkQueueControl.queueRev: rev,
        });
      }
      expect(titles(), ['a', 'd', 'e']);
      expect(answers().map((answer) => answer['reason']), [
        null,
        null,
        LinkQueueControl.gone,
      ]);
      // A window the phone no longer keeps cannot be read.
      await run(linked, LinkActions.remove, {
        'index': 1,
        LinkQueueControl.queueRev: rev + 100,
      });
      expect(answers().last['reason'], LinkQueueControl.stale);
      expect(titles(), ['a', 'd', 'e']);
    });

    test('a song queued twice moves the row the host picked', () async {
      final first = linkMediaItem(linkLocalMedia('x', title: 'X'));
      final second = linkMediaItem(linkLocalMedia('x', title: 'X'));
      player.update(
        LinkPhoneSnapshot(
          queue: [songA, first, songB, second],
          index: 0,
          playing: true,
        ),
      );
      final linked = session()..start();
      addTearDown(linked.dispose);
      linked.pushState();
      await run(linked, LinkActions.move, {
        'from': 3,
        'to': 1,
        LinkQueueControl.queueRev: sentRev(),
      });
      expect(player.snapshot.queue[1], same(second));
      expect(player.snapshot.queue[2], same(first));
      await run(linked, LinkActions.remove, {
        'index': 1,
        LinkQueueControl.queueRev: client.sentStates.first.queueRev,
      });
      // Row 1 of that window was the first copy, wherever it is now.
      expect(player.snapshot.queue, [songA, second, songB]);
      expect(player.snapshot.queue[1], same(second));
    });

    test(
      'a reconnect keeps the answers, so a resent command runs once',
      () async {
        player = FakePhonePlayer(
          LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
        );
        final linked = session(FakeLibraryLookup(library))..start();
        addTearDown(linked.dispose);
        client.setConnection(LinkConnectionState.disconnected);
        final id = await run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song C')],
        });
        // The answer could not go out while the link was down.
        expect(answers(), isEmpty);
        client.setConnection(LinkConnectionState.connected);
        await run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song C')],
        }, id: id);
        expect(titles(), ['Song A', 'Song B', 'Song C']);
        expect(answers().single['ok'], isTrue);
      },
    );

    test('an older host without ids still moves and removes', () async {
      player.update(
        LinkPhoneSnapshot(
          queue: [
            for (final id in ['a', 'b', 'c', 'd'])
              linkMediaItem(linkLocalMedia(id, title: id)),
          ],
          index: 0,
          playing: true,
        ),
      );
      final linked = session()..start();
      addTearDown(linked.dispose);
      linked.pushState();
      await linked.handle({
        'type': LinkMessageTypes.command,
        'action': LinkActions.move,
        'args': {'from': 3, 'to': 1},
      });
      await linked.handle({
        'type': LinkMessageTypes.command,
        'action': LinkActions.remove,
        'args': {'index': 2},
      });
      // That host shows only what the phone sent, so both count from that
      // window: d moved up, then row 2 there, c, went.
      expect(titles(), ['a', 'd', 'b']);
      expect(answers(), isEmpty);
    });

    test('songs sent for the start go before the queue, the song plays '
        'on', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(
          queue: [songA, songB],
          index: 0,
          playing: true,
          positionMs: 42000,
        ),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);
      await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C'), ref('Song D')],
        LinkQueueControl.atStart: true,
      });
      expect(titles(), ['Song C', 'Song D', 'Song A', 'Song B']);
      expect(player.snapshot.current?.title, 'Song A');
      expect(player.snapshot.positionMs, 42000);
      expect(player.calls, ['prepend 2']);
      expect(answers().single, containsPair('added', 2));
    });

    test('Clear takes every song after the current one, past the window '
        'too', () async {
      player.update(
        LinkPhoneSnapshot(
          queue: [
            for (var i = 0; i < 600; i++)
              linkMediaItem(linkLocalMedia('t$i', title: 'T$i')),
          ],
          index: 10,
          playing: true,
        ),
      );
      final linked = session()..start();
      addTearDown(linked.dispose);
      linked.pushState();
      await run(linked, LinkQueueControl.clearUpcoming, {});
      expect(titles(), [for (var i = 0; i <= 10; i++) 'T$i']);
      expect(player.calls, ['remove 589']);
      expect(player.snapshot.current?.title, 'T10');
      expect(answers().single['ok'], isTrue);
    });

    test(
      'a command that does not finish in time lets the next one run',
      () async {
        player = FakePhonePlayer(
          LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
        );
        final held = Completer<void>();
        final slow = FakeLibraryLookup(library)..hold = held;
        final linked = session(slow, const Duration(milliseconds: 20))..start();
        addTearDown(linked.dispose);
        final stuck = run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song C')],
        });
        final clear = run(linked, LinkQueueControl.clearUpcoming, {});
        await Future.wait([stuck, clear]);
        expect(answers().map((answer) => answer['reason']), [
          LinkQueueControl.timeout,
          null,
        ]);
        expect(titles(), ['Song A']);
        // Found once its time ran out, the song stays out.
        held.complete();
        await pumpEventQueue();
        expect(titles(), ['Song A']);
        expect(player.calls, ['remove 1']);

        // The host sends it again: this time it runs.
        slow.hold = null;
        await run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song C')],
        }, id: answers().first['commandId'] as String);
        expect(titles(), ['Song A', 'Song C']);
        expect(answers().last['ok'], isTrue);
      },
    );

    test('after a reconnect a stuck command holds up none', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final held = Completer<void>();
      final slow = FakeLibraryLookup(library)..hold = held;
      final linked = session(slow)..start();
      addTearDown(linked.dispose);
      final stuck = run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
      });
      client.setConnection(LinkConnectionState.disconnected);
      client.setConnection(LinkConnectionState.connected);
      await run(linked, LinkQueueControl.clearUpcoming, {});
      expect(titles(), ['Song A']);
      expect(answers().single['ok'], isTrue);
      held.complete();
      await stuck;
    });

    test('transport waits for a play before it, never for songs being '
        'added', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);
      final starting = Completer<void>();
      player.holdPlayQueue = starting;
      final played = run(linked, LinkActions.playQueue, {
        'queue': [ref('Song C')],
        'index': 0,
        'positionMs': 0,
        'playing': true,
      });
      // Pause pressed right after Play pauses the new song.
      final paused = run(linked, LinkActions.pause, {});
      await pumpEventQueue();
      expect(player.calls, isEmpty);
      starting.complete();
      await Future.wait([played, paused]);
      expect(player.calls, ['playQueue', 'pause']);
      expect(player.snapshot.current?.title, 'Song C');
      expect(player.snapshot.playing, isFalse);

      final adding = Completer<void>();
      player.holdEnqueue = adding;
      final added = run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song D')],
      });
      await run(linked, LinkActions.play, {});
      await run(linked, LinkActions.seek, {'positionMs': 5000});
      expect(player.calls, ['playQueue', 'pause', 'play', 'seek 5000']);
      adding.complete();
      await added;
      expect(titles(), ['Song C', 'Song D']);
    });

    test('a new play does not wait for songs added to the queue it '
        'replaces', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final held = Completer<void>();
      final slow = FakeLibraryLookup(library)..hold = held;
      final linked = session(slow)..start();
      addTearDown(linked.dispose);
      final adding = run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
      });
      await pumpEventQueue();
      slow.hold = null;
      await run(linked, LinkActions.playQueue, {
        'queue': [ref('Song D')],
        'index': 0,
        'positionMs': 0,
        'playing': true,
      });
      expect(titles(), ['Song D']);
      held.complete();
      await adding;
      // The song was for the queue the play replaced.
      expect(titles(), ['Song D']);
      expect(answers().map((answer) => answer['reason']), [
        null,
        LinkQueueControl.stale,
      ]);
    });

    test('a play that began answers how it ended, also past the limit; '
        'sent again it does not start over', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final linked = session(
        FakeLibraryLookup(library),
        const Duration(milliseconds: 20),
      )..start();
      addTearDown(linked.dispose);
      final starting = Completer<void>();
      player.holdPlayQueue = starting;
      final args = {
        'queue': [ref('Song C'), ref('Song D')],
        'index': 0,
        'positionMs': 0,
        'playing': true,
      };
      final id = 'e' * 32;
      final first = run(linked, LinkActions.playQueue, args, id: id);
      // The first song is slow to start, past the phone's limit.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(answers(), isEmpty);
      // The host stopped waiting and sends it again under the same id.
      final again = run(linked, LinkActions.playQueue, args, id: id);
      starting.complete();
      await Future.wait([first, again]);
      expect(player.calls, ['playQueue']);
      expect(titles(), ['Song C', 'Song D']);
      expect(answers().map((answer) => answer['added']), [2, 2]);

      // Songs being added past the limit are answered the same way.
      final adding = Completer<void>();
      player.holdEnqueue = adding;
      final added = run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
      });
      await Future<void>.delayed(const Duration(milliseconds: 60));
      adding.complete();
      await added;
      expect(answers().last['ok'], isTrue);
      expect(titles(), ['Song C', 'Song D', 'Song C']);
    });

    test('a command waits for transport sent before it', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);
      var moving = Completer<void>();
      player.holdSeek = moving;
      final sought = run(linked, LinkActions.seek, {'positionMs': 5000});
      // Next, then an album, pressed while the seek is still going.
      final skipped = run(linked, LinkActions.next, {});
      final played = run(linked, LinkActions.playQueue, {
        'queue': [ref('Song C'), ref('Song D')],
        'index': 0,
        'positionMs': 0,
        'playing': true,
      });
      await pumpEventQueue();
      expect(player.calls, isEmpty);
      moving.complete();
      await Future.wait([sought, skipped, played]);
      expect(player.calls, ['seek 5000', 'next', 'playQueue']);
      expect(player.snapshot.current?.title, 'Song C');

      player.holdSeek = moving = Completer<void>();
      final again = run(linked, LinkActions.seek, {'positionMs': 1000});
      final cleared = run(linked, LinkQueueControl.clearUpcoming, {});
      await pumpEventQueue();
      expect(titles(), ['Song C', 'Song D']);
      moving.complete();
      await Future.wait([again, cleared]);
      expect(titles(), ['Song C']);
      expect(player.calls.sublist(3), ['seek 1000', 'remove 1']);
    });

    test('transport waits neither for songs being added nor for an edit '
        'behind them', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
      );
      final held = Completer<void>();
      final slow = FakeLibraryLookup(library)..hold = held;
      final linked = session(slow)..start();
      addTearDown(linked.dispose);
      final adding = run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
      });
      final cleared = run(linked, LinkQueueControl.clearUpcoming, {});
      final paused = run(linked, LinkActions.pause, {});
      await pumpEventQueue();
      expect(player.calls, ['pause']);
      held.complete();
      await Future.wait([adding, cleared, paused]);
      expect(player.calls.first, 'pause');
      expect(titles(), ['Song A']);
    });

    test(
      'Continue on the computer neither waits in line nor holds it up',
      () async {
        player = FakePhonePlayer(
          LinkPhoneSnapshot(queue: [songA, songB], index: 0, playing: true),
        );
        client.onPost = (op, body) => {'resolved': 2, 'missing': <int>[]};
        final linked = session(FakeLibraryLookup(library))..start();
        addTearDown(linked.dispose);
        final moving = Completer<void>();
        player.holdSeek = moving;
        final sought = run(linked, LinkActions.seek, {'positionMs': 5000});
        final sending = Completer<void>();
        client.holdPost = sending;
        final moved = run(linked, LinkActions.playOnDesktop, {});
        await pumpEventQueue();
        expect(client.posts.map((post) => post.op), [LinkOps.handoffPlay]);
        moving.complete();
        await sought;
        // A Pause while the phone still sends its songs runs on the phone.
        final paused = run(linked, LinkActions.pause, {});
        await pumpEventQueue();
        expect(player.calls, ['seek 5000', 'pause']);
        sending.complete();
        await Future.wait([moved, paused]);
        expect(desktopStarts, 1);
      },
    );

    test('a Play keeps its queue through more parts and additions than '
        'the phone keeps answers for', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA], index: 0, playing: true),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);
      final play = await run(linked, LinkActions.playQueue, {
        'queue': [ref('Song C')],
        'index': 0,
        'positionMs': 0,
        'playing': true,
      });
      for (var part = 0; part < 80; part++) {
        await run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song D')],
          LinkQueueControl.partOf: play,
        });
      }
      for (var pick = 0; pick < 80; pick++) {
        await run(linked, LinkQueueControl.enqueue, {
          'queue': [ref('Song C')],
        });
      }
      await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song D')],
        LinkQueueControl.partOf: play,
      });
      expect(answers().where((answer) => answer['ok'] != true), isEmpty);
      expect(titles(), hasLength(162));
      expect(titles().last, 'Song D');
    });

    test('a part goes in only while the queue it names still plays', () async {
      player = FakePhonePlayer(
        LinkPhoneSnapshot(queue: [songA], index: 0, playing: true),
      );
      final linked = session(FakeLibraryLookup(library))..start();
      addTearDown(linked.dispose);
      final play = await run(linked, LinkActions.playQueue, {
        'queue': [ref('Song C')],
        'index': 0,
        'positionMs': 0,
        'playing': true,
      });
      await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song D')],
        LinkQueueControl.partOf: play,
      });
      expect(titles(), ['Song C', 'Song D']);

      // The person plays another album on the phone itself.
      player.queueGeneration++;
      await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song D')],
        LinkQueueControl.atStart: true,
        LinkQueueControl.partOf: play,
      });
      expect(titles(), ['Song C', 'Song D']);
      expect(answers().last['reason'], LinkQueueControl.stale);
      // A Play this phone never played names no queue of its own.
      await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song D')],
        LinkQueueControl.partOf: 'f' * 32,
      });
      expect(answers().last['reason'], LinkQueueControl.stale);
      expect(player.calls, ['playQueue', 'enqueue 1']);

      // A first part the phone found none of still names its queue.
      final none = await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Nowhere')],
      });
      await run(linked, LinkQueueControl.enqueue, {
        'queue': [ref('Song C')],
        LinkQueueControl.partOf: none,
      });
      expect(titles(), ['Song C', 'Song D', 'Song C']);
      // The rest of the played list, then the rest of an addition.
      expect(player.enqueuedAtEnd, [true, false]);
    });
  });
}

/// A session with a host that announced permissions.
class _KnowsPermissions extends FakeLinkClient
    implements LinkHostPermissionsClient {
  @override
  Set<LinkPermission>? get hostPermissions => LinkPermission.all;

  @override
  Stream<Set<LinkPermission>?> get hostPermissionChanges =>
      const Stream.empty();
}
