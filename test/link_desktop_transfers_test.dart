import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/desktop/link_arriving_files.dart';
import 'package:mornye/services/link/desktop/link_catalog_index.dart';
import 'package:mornye/services/link/desktop/link_desktop_transfers.dart';
import 'package:mornye/services/link/desktop/link_transfer_songs.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';

import 'support/link_desktop_fakes.dart';

const _phone = 'phone-1';

String _fileId(int i) => i.toRadixString(16).padLeft(32, '0');

String _transferId(int i) => i.toRadixString(16).padLeft(32, 'a');

typedef _Fetch =
    Future<String> Function(
      String name,
      void Function(int received, int size)? onProgress,
    );

void main() {
  late Directory received;
  late Directory music;
  late ProviderContainer container;
  late FakeTransferDownloads downloads;
  late LinkTransferDownloads Function() downloadsOf;
  late List<({Map<String, dynamic> message, String deviceId})> sent;
  late Set<String> connected;
  late int delivered;
  late DesktopLinkCatalogIndex? index;
  late List<String> fetched;
  late _Fetch fetch;
  late List<String> savedFrom;
  late List<LinkTransfer> offered;
  late DateTime clock;
  final coverId = _fileId(0xc0);

  /// Writes the phone song [name] into the received folder, as an upload.
  String receivedFile(String name) {
    final file = File('${received.path}/$name')..writeAsBytesSync([1, 2, 3]);
    return file.path;
  }

  setUp(() async {
    received = await Directory.systemTemp.createTemp('link-received-');
    music = await Directory.systemTemp.createTemp('link-music-');
    container = ProviderContainer();
    downloads = FakeTransferDownloads(music);
    downloadsOf = () => downloads;
    sent = [];
    connected = {_phone};
    delivered = 1;
    index = DesktopLinkCatalogIndex(serverId: 'server-1', songs: const []);
    fetched = [];
    fetch = (name, onProgress) async {
      onProgress?.call(1, 3);
      return receivedFile(name);
    };
    savedFrom = [];
    offered = [];
    clock = DateTime(2026, 10, 25, 12);
  });

  final engines = <LinkDesktopTransfers>[];

  tearDown(() async {
    for (final engine in engines) {
      engine.close();
    }
    engines.clear();
    container.dispose();
    await received.delete(recursive: true);
    await music.delete(recursive: true);
  });

  LinkTransfers store() => container.read(linkTransfersProvider.notifier);

  LinkDesktopTransfers transfers({
    Duration window = const Duration(seconds: 30),
    bool Function(String deviceId)? withheld,
  }) {
    var ids = 0;
    final engine = LinkDesktopTransfers(
      store: store,
      send: (message, deviceId) async {
        sent.add((message: message, deviceId: deviceId));
        return delivered;
      },
      fetch: (deviceId, name, {onProgress}) {
        fetched.add(name);
        return fetch(name, onProgress);
      },
      index: () => index,
      downloads: () => downloadsOf(),
      connected: connected.contains,
      deviceName: (deviceId) => deviceId == _phone ? 'Pixel' : deviceId,
      isPhone: (deviceId) async => deviceId.startsWith('phone-'),
      withheld: withheld,
      covers: (_) async => {coverId: '/covers/$coverId.jpg'},
      onSaved: savedFrom.add,
      onOffer: offered.add,
      now: () => clock,
      newId: () => _transferId(++ids),
      reconnectWindow: window,
    );
    engines.add(engine);
    return engine;
  }

  LinkPhoneSong song(
    int i, {
    String? title,
    String? isrc,
    String? cover,
    String suffix = 'flac',
  }) => LinkPhoneSong(
    fileId: _fileId(i),
    suffix: suffix,
    title: title ?? 'Song $i',
    artist: 'Artist',
    album: 'Album',
    albumArtist: 'Band',
    track: i,
    year: 2020,
    durationMs: 200000,
    isrc: isrc,
    bitRate: 900,
    sampleRate: 44100,
    bitDepth: 16,
    size: 3,
    coverId: cover,
  );

  Future<Object?> offer(
    LinkDesktopTransfers engine,
    List<Object?> songs, {
    Object? transferId,
    String deviceId = _phone,
    bool wait = false,
  }) {
    final router = LinkHostRouter();
    engine.register(router);
    return router.dispatch(
      LinkRequest(
        requestId: 'r1',
        op: LinkOps.transfersOffer,
        deviceId: deviceId,
        args: {
          '_method': 'POST',
          'transferId': transferId ?? _transferId(0x51),
          'songs': songs,
          if (wait) 'wait': true,
        },
      ),
    );
  }

  List<Map<String, dynamic>> statuses([String? transferId]) => [
    for (final entry in sent)
      if (entry.message['type'] == LinkMessageTypes.transfersStatus &&
          (transferId == null || entry.message['transferId'] == transferId))
        entry.message,
  ];

  String steps(List<Map<String, dynamic>> messages) => [
    for (final message in messages) '${message['state']}:${message['index']}',
  ].join(' ');

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(done(), isTrue, reason: 'timed out');
  }

  bool finished(String id) => store().byId(id)?.active == false;

  Matcher linkError(String code) =>
      isA<LinkException>().having((error) => error.code, 'code', code);

  group('incoming', () {
    test('saves offered songs as downloads, skipping ones it has', () async {
      index = DesktopLinkCatalogIndex(
        serverId: 'server-1',
        songs: [catalogSong('l:same', title: 'Other', isrc: 'USAAA0000001')],
      );
      final engine = transfers();
      final id = _transferId(0x51);
      final reply = await offer(engine, [
        song(1, cover: coverId).toJson(),
        song(2, isrc: 'USAAA0000001').toJson(),
        {'fileId': 'not-a-file', 'suffix': 'flac', 'title': 'Bad'},
      ]);
      expect(reply, {'accepted': 2});
      expect(offered, hasLength(1));
      final transfer = offered.single;
      expect(transfer.direction, LinkTransferDirection.incoming);
      expect(transfer.peerId, _phone);
      expect(transfer.peerName, 'Pixel');
      expect(
        [for (final entry in transfer.entries) entry.title],
        ['Song 1', 'Song 2'],
      );
      expect(transfer.entries.first.coverPath, '/covers/$coverId.jpg');
      expect(transfer.entries.last.coverPath, isNull);

      await until(() => finished(id));
      expect(fetched, ['${_fileId(1)}.flac']);
      final record = downloads.records.single;
      expect(record.id, linkTransferHistoryId(_phone, '${_fileId(1)}.flac'));
      expect(record.id, startsWith('link_'));
      expect(record.service, 'Mornye Link');
      expect(record.trackName, 'Song 1');
      expect(record.albumName, 'Album');
      expect(record.albumArtist, 'Band');
      expect(record.trackNumber, 1);
      expect(record.duration, 200);
      expect(record.releaseDate, '2020');
      expect(record.format, 'flac');
      expect(record.storageMode, 'app');
      expect(record.downloadedAt, clock);
      final sep = Platform.pathSeparator;
      expect(record.filePath, '${music.path}${sep}Song 1.flac');
      expect(File(record.filePath).existsSync(), isTrue);
      // The received file stays for playback until the folder is pruned.
      expect(File('${received.path}/${_fileId(1)}.flac').existsSync(), isTrue);

      expect(steps(statuses(id)), 'queued:0 running:0 running:1 done:2');
      expect(statuses(id).last['skipped'], [1]);
      expect(sent.every((entry) => entry.deviceId == _phone), isTrue);
      final status = store().byId(id)!.status;
      expect(status.state, LinkTransferState.done);
      expect(status.saved, 1);
      expect(status.skipped, [1]);
      expect(savedFrom, [_phone]);
    });

    test('answers an offer sent again and refuses bad ones', () async {
      final engine = transfers();
      expect(await offer(engine, [song(1).toJson()]), {'accepted': 1});
      expect(await offer(engine, [song(2).toJson()]), {'accepted': 1});
      expect(offered, hasLength(1));
      await expectLater(
        offer(engine, [song(1).toJson()], transferId: 'nope'),
        throwsA(linkError('invalid')),
      );
      await expectLater(
        offer(engine, [
          {'title': 'No file'},
        ], transferId: _transferId(0x52)),
        throwsA(linkError('invalid')),
      );
      await expectLater(
        offer(
          engine,
          [song(1).toJson()],
          transferId: _transferId(0x53),
          deviceId: 'subsonic-app',
        ),
        throwsA(linkError('invalid')),
      );
      // Another phone cannot take over a transfer id.
      await expectLater(
        offer(engine, [song(1).toJson()], deviceId: 'phone-2'),
        throwsA(linkError('invalid')),
      );
    });

    test('fails a song the phone cannot send and goes on', () async {
      fetch = (name, _) async {
        if (name.startsWith(_fileId(1))) {
          throw const LinkException('unavailable', 'not_found');
        }
        return receivedFile(name);
      };
      final engine = transfers();
      final id = _transferId(0x51);
      await offer(engine, [song(1).toJson(), song(2).toJson()]);
      await until(() => finished(id));
      final status = store().byId(id)!.status;
      expect(status.state, LinkTransferState.done);
      expect(status.failed, [0]);
      expect(status.saved, 1);
      expect(downloads.records.single.trackName, 'Song 2');
    });

    test('a record that fails leaves no copy behind', () async {
      downloads.recordError = StateError('database');
      final engine = transfers();
      final id = _transferId(0x51);
      await offer(engine, [song(1).toJson()]);
      await until(() => finished(id));
      expect(store().byId(id)!.status.failed, [0]);
      expect(music.listSync(recursive: true).whereType<File>(), isEmpty);
      expect(savedFrom, isEmpty);
    });

    test('skips a song an earlier transfer saved', () async {
      downloads.held.add(linkTransferHistoryId(_phone, '${_fileId(1)}.flac'));
      final engine = transfers();
      final id = _transferId(0x51);
      await offer(engine, [song(1).toJson()]);
      await until(() => finished(id));
      expect(fetched, isEmpty);
      expect(store().byId(id)!.status.skipped, [0]);
    });

    test('fails without a download folder', () async {
      downloadsOf = () => throw StateError('no folder');
      final engine = transfers();
      final id = _transferId(0x51);
      await offer(engine, [song(1).toJson()]);
      await until(() => finished(id));
      final status = store().byId(id)!.status;
      expect(status.state, LinkTransferState.failed);
      expect(status.reason, 'no_folder');
      expect(statuses(id).last['reason'], 'no_folder');
    });

    test('runs one transfer at a time, in arrival order', () async {
      final first = Completer<String>();
      fetch = (name, _) async =>
          name.startsWith(_fileId(1)) ? await first.future : receivedFile(name);
      final engine = transfers();
      await offer(engine, [song(1).toJson()], transferId: _transferId(0x51));
      await offer(engine, [song(2).toJson()], transferId: _transferId(0x52));
      await until(() => fetched.isNotEmpty);
      await pumpEventQueue();
      expect(fetched, ['${_fileId(1)}.flac']);
      expect(
        store().byId(_transferId(0x52))!.status.state,
        LinkTransferState.queued,
      );
      first.complete(receivedFile('${_fileId(1)}.flac'));
      await until(() => finished(_transferId(0x52)));
      expect(fetched, ['${_fileId(1)}.flac', '${_fileId(2)}.flac']);
      expect(downloads.records, hasLength(2));
    });

    test('the phone cancels a running transfer', () async {
      fetch = (name, _) => Completer<String>().future;
      final engine = transfers();
      final id = _transferId(0x51);
      await offer(engine, [song(1).toJson(), song(2).toJson()]);
      await until(() => fetched.isNotEmpty);
      final cancel = {
        'type': LinkMessageTypes.transfersCancel,
        'transferId': id,
      };
      // Only the phone that offered it can.
      expect(engine.onMessage('phone-2', cancel), isTrue);
      await pumpEventQueue();
      expect(store().byId(id)!.active, isTrue);
      expect(engine.onMessage(_phone, cancel), isTrue);
      await until(() => finished(id));
      final status = store().byId(id)!.status;
      expect(status.state, LinkTransferState.cancelled);
      expect(status.index, 0);
      expect(downloads.records, isEmpty);
      expect(statuses(id).last['state'], 'cancelled');
    });

    test('the Transfers list cancels a queued transfer at once', () async {
      final first = Completer<String>();
      fetch = (name, _) => first.future;
      final engine = transfers();
      await offer(engine, [song(1).toJson()], transferId: _transferId(0x51));
      await offer(engine, [song(2).toJson()], transferId: _transferId(0x52));
      store().cancel(_transferId(0x52));
      expect(
        store().byId(_transferId(0x52))!.status.state,
        LinkTransferState.cancelled,
      );
      expect(statuses(_transferId(0x52)).last['state'], 'cancelled');
      store().cancel(_transferId(0x51));
      await until(() => finished(_transferId(0x51)));
      expect(fetched, ['${_fileId(1)}.flac']);
    });

    test('a phone that drops fails its transfers silently', () async {
      fetch = (name, _) => Completer<String>().future;
      final engine = transfers();
      await offer(engine, [song(1).toJson()], transferId: _transferId(0x51));
      await offer(engine, [song(2).toJson()], transferId: _transferId(0x52));
      await until(() => fetched.isNotEmpty);
      final before = sent.length;
      connected = {};
      engine.keepConnected(const {});
      await until(() => finished(_transferId(0x51)));
      for (final id in [_transferId(0x51), _transferId(0x52)]) {
        final status = store().byId(id)!.status;
        expect(status.state, LinkTransferState.failed);
        expect(status.reason, 'disconnected');
      }
      expect(sent, hasLength(before));
    });

    group('a phone that offered with wait', () {
      /// Song 2's first fetch hangs, as a download cut off by a drop.
      void hangOnce(int i) {
        var hung = false;
        fetch = (name, onProgress) {
          if (name.startsWith(_fileId(i)) && !hung) {
            hung = true;
            return Completer<String>().future;
          }
          return Future.value(receivedFile(name));
        };
      }

      void drop(LinkDesktopTransfers engine) {
        connected.clear();
        engine.keepConnected(const {});
      }

      void back(LinkDesktopTransfers engine) {
        connected
          ..clear()
          ..add(_phone);
        engine.keepConnected(const {_phone});
      }

      test('waits through a drop and goes on with the song it was '
          'copying', () async {
        hangOnce(2);
        final engine = transfers();
        final id = _transferId(0x51);
        await offer(engine, [song(1).toJson(), song(2).toJson()], wait: true);
        await until(() => fetched.length == 2);

        drop(engine);
        await until(() => store().byId(id)!.status.waiting);
        final status = store().byId(id)!.status;
        expect(status.state, LinkTransferState.running);
        expect(status.index, 1);
        final quiet = sent.length;
        await pumpEventQueue();
        // The phone hears nothing while it is away.
        expect(sent, hasLength(quiet));

        back(engine);
        await until(() => finished(id));
        expect(store().byId(id)!.status.state, LinkTransferState.done);
        expect(store().byId(id)!.status.saved, 2);
        // The song saved before the drop is not asked for again.
        expect(fetched, [
          '${_fileId(1)}.flac',
          '${_fileId(2)}.flac',
          '${_fileId(2)}.flac',
        ]);
        expect(downloads.records, hasLength(2));
        expect(statuses(id).last['state'], 'done');
      });

      test(
        'asks once more for a song whose upload failed after the drop',
        () async {
          var calls = 0;
          fetch = (name, _) async {
            calls++;
            // The upload cut off by the drop, then its late failure.
            if (calls == 1) return Completer<String>().future;
            if (calls == 2) throw const LinkException('unavailable', 'broke');
            return receivedFile(name);
          };
          final engine = transfers();
          final id = _transferId(0x51);
          await offer(engine, [song(1).toJson()], wait: true);
          await until(() => fetched.isNotEmpty);
          drop(engine);
          await until(() => store().byId(id)!.status.waiting);
          back(engine);
          await until(() => finished(id));
          expect(store().byId(id)!.status.saved, 1);
          expect(fetched, hasLength(3));

          // Without a drop a failed song fails at once.
          calls = 1;
          fetched.clear();
          await offer(
            engine,
            [song(2).toJson()],
            transferId: _transferId(0x52),
            wait: true,
          );
          await until(() => finished(_transferId(0x52)));
          expect(store().byId(_transferId(0x52))!.status.failed, [0]);
          expect(fetched, hasLength(1));
        },
      );

      test('asks once more for a song whose upload broke off, only when the '
          'phone sent it resumable', () async {
        for (final resumable in [true, false]) {
          var calls = 0;
          fetch = (name, _) async {
            // The phone keeps what it sent; the next try sends the rest.
            if (++calls == 1) {
              throw LinkUploadBrokeOff('unavailable', 'stalled', resumable);
            }
            return receivedFile(name);
          };
          fetched.clear();
          final engine = transfers();
          final id = _transferId(resumable ? 0x51 : 0x52);
          await offer(engine, [song(1).toJson()], transferId: id, wait: true);
          await until(() => finished(id));
          final status = store().byId(id)!.status;
          expect(status.saved, resumable ? 1 : 0, reason: '$resumable');
          expect(fetched, hasLength(resumable ? 2 : 1));
        }

        // Save to this computer goes by the same mark, whatever the phone.
        for (final resumable in [true, false]) {
          var calls = 0;
          fetch = (name, _) async {
            if (++calls == 1) {
              throw LinkUploadBrokeOff('unavailable', 'stalled', resumable);
            }
            return receivedFile(name);
          };
          fetched.clear();
          final saving = transfers().receive(_phone, [
            (song: song(1), coverPath: null),
          ]).single;
          await until(() => finished(saving.id));
          final status = store().byId(saving.id)!.status;
          expect(
            status.failed,
            resumable ? isEmpty : [0],
            reason: '$resumable',
          );
          expect(fetched, hasLength(resumable ? 2 : 1));
        }
      });

      test('asks for a song once more at most, through a drop and a '
          'broken upload', () async {
        var calls = 0;
        fetch = (name, _) async {
          // Song 1 cut off by the drop, then broken off twice; song 2 broken
          // off once.
          if (++calls == 1) return Completer<String>().future;
          if (calls <= 4) {
            throw const LinkUploadBrokeOff('unavailable', 'stalled', true);
          }
          return receivedFile(name);
        };
        final engine = transfers();
        final id = _transferId(0x51);
        await offer(engine, [song(1).toJson(), song(2).toJson()], wait: true);
        await until(() => fetched.isNotEmpty);
        drop(engine);
        await until(() => store().byId(id)!.status.waiting);
        back(engine);
        await until(() => finished(id));
        final status = store().byId(id)!.status;
        expect(status.failed, [0]);
        // The next song has an ask of its own.
        expect(status.saved, 1);
        expect(fetched, [
          '${_fileId(1)}.flac',
          '${_fileId(1)}.flac',
          '${_fileId(1)}.flac',
          '${_fileId(2)}.flac',
          '${_fileId(2)}.flac',
        ]);
      });

      test('a computer out of room stops the transfer as no_space', () async {
        fetch = (name, _) async =>
            throw const LinkUploadBrokeOff(linkTransferNoSpace, 'full');
        final engine = transfers();
        final id = _transferId(0x51);
        await offer(engine, [song(1).toJson(), song(2).toJson()], wait: true);
        await until(() => finished(id));
        final status = store().byId(id)!.status;
        expect(status.state, LinkTransferState.failed);
        expect(status.reason, linkTransferNoSpace);
        expect(fetched, hasLength(1));
      });

      test('fails once the window passes without the phone', () async {
        hangOnce(1);
        final engine = transfers(window: const Duration(milliseconds: 30));
        final id = _transferId(0x51);
        await offer(engine, [song(1).toJson()], wait: true);
        await until(() => fetched.isNotEmpty);
        drop(engine);
        await until(() => finished(id));
        final status = store().byId(id)!.status;
        expect(status.state, LinkTransferState.failed);
        expect(status.reason, 'disconnected');
        expect(status.waiting, isFalse);

        // The phone, whose own window ran later, offers it again: it goes
        // on here with the song it was copying, and can be stopped again.
        back(engine);
        await offer(engine, [song(1).toJson()], wait: true);
        await until(() => finished(id));
        expect(store().byId(id)!.status.state, LinkTransferState.done);
        expect(statuses(id).last['state'], 'done');
        expect(downloads.records, hasLength(1));
      });

      test(
        'a phone whose songs this computer no longer takes ends its '
        'transfers at once, waiting or back, and is not asked again',
        () async {
          final withheld = <String>{};
          hangOnce(1);
          final engine = transfers(withheld: withheld.contains);
          final id = _transferId(0x51);
          await offer(engine, [song(1).toJson(), song(2).toJson()], wait: true);
          await until(() => fetched.isNotEmpty);
          drop(engine);
          await until(() => store().byId(id)!.status.waiting);
          // Narrowed while the phone is away: it does not wait 30 s for it.
          withheld.add(_phone);
          engine.refuseWithheld();
          var status = store().byId(id)!.status;
          expect(status.state, LinkTransferState.failed);
          expect(status.reason, linkHostForbiddenCode);
          expect(status.waiting, isFalse);
          // The phone retries its own songs: none of them was copied.
          expect(store().byId(id)!.retryable, [0, 1]);
          back(engine);
          await pumpEventQueue();
          expect(fetched, hasLength(1));

          // Back from a drop, a song refused here or by the phone is not
          // asked for once more, nor are the songs after it.
          for (final (error, reason) in [
            (
              const LinkException(linkHostForbiddenCode, 'withheld'),
              linkHostForbiddenCode,
            ),
            (const LinkRefused('stream'), linkForbiddenCode),
          ]) {
            withheld.clear();
            fetched.clear();
            var calls = 0;
            fetch = (name, _) async {
              if (++calls == 1) return Completer<String>().future;
              throw error;
            };
            final next = _transferId(reason == linkForbiddenCode ? 0x53 : 0x52);
            await offer(
              engine,
              [song(3).toJson(), song(4).toJson()],
              transferId: next,
              wait: true,
            );
            await until(() => fetched.isNotEmpty);
            drop(engine);
            await until(() => store().byId(next)!.status.waiting);
            back(engine);
            await until(() => finished(next));
            status = store().byId(next)!.status;
            expect(status.reason, reason);
            expect(fetched, hasLength(2), reason: reason);
            expect(store().byId(next)!.retryable, [0, 1]);
            expect(statuses(next).last['reason'], reason);
          }
        },
      );

      test('a transfer given up a day ago or by another phone stays '
          'failed', () async {
        hangOnce(1);
        final engine = transfers(window: const Duration(milliseconds: 30));
        final id = _transferId(0x51);
        await offer(engine, [song(1).toJson()], wait: true);
        await until(() => fetched.isNotEmpty);
        drop(engine);
        await until(() => finished(id));

        connected.add('phone-2');
        await expectLater(
          offer(engine, [song(1).toJson()], deviceId: 'phone-2', wait: true),
          throwsA(linkError('invalid')),
        );
        clock = clock.add(linkTransferRevivable + const Duration(minutes: 1));
        back(engine);
        await offer(engine, [song(1).toJson()], wait: true);
        await until(() => statuses(id).last['state'] == 'failed');
        await pumpEventQueue();
        expect(store().byId(id)!.status.state, LinkTransferState.failed);
        expect(fetched, hasLength(1));
      });

      test('a transfer taken up again stops when cancelled', () async {
        hangOnce(1);
        final engine = transfers(window: const Duration(milliseconds: 30));
        final id = _transferId(0x51);
        fetch = (name, _) => Completer<String>().future;
        await offer(engine, [song(1).toJson()], wait: true);
        await until(() => fetched.isNotEmpty);
        drop(engine);
        await until(() => finished(id));
        back(engine);
        await offer(engine, [song(1).toJson()], wait: true);
        await until(() => fetched.length == 2);
        store().cancel(id);
        await until(() => finished(id));
        expect(store().byId(id)!.status.state, LinkTransferState.cancelled);
      });

      test('goes on when the phone offers it again', () async {
        hangOnce(1);
        final engine = transfers();
        final id = _transferId(0x51);
        await offer(engine, [song(1).toJson()], wait: true);
        await until(() => fetched.isNotEmpty);
        drop(engine);
        await until(() => store().byId(id)!.status.waiting);
        // The phone is back before the host list says so.
        connected.add(_phone);
        expect(await offer(engine, [song(1).toJson()], wait: true), {
          'accepted': 1,
        });
        await until(() => finished(id));
        expect(store().byId(id)!.status.state, LinkTransferState.done);
      });

      test('lets other phones run while it waits', () async {
        hangOnce(1);
        final engine = transfers();
        await offer(
          engine,
          [song(1).toJson()],
          transferId: _transferId(0x51),
          wait: true,
        );
        await until(() => fetched.isNotEmpty);
        connected
          ..clear()
          ..add('phone-2');
        engine.keepConnected(const {'phone-2'});
        await offer(
          engine,
          [song(3).toJson()],
          transferId: _transferId(0x52),
          deviceId: 'phone-2',
        );
        await until(() => finished(_transferId(0x52)));
        expect(store().byId(_transferId(0x51))!.status.waiting, isTrue);

        back(engine);
        await until(() => finished(_transferId(0x51)));
        expect(
          store().byId(_transferId(0x51))!.status.state,
          LinkTransferState.done,
        );
      });

      test('a queued one waits too, and cancel still ends it', () async {
        final engine = transfers();
        fetch = (name, _) => Completer<String>().future;
        await offer(
          engine,
          [song(1).toJson()],
          transferId: _transferId(0x51),
          wait: true,
        );
        await offer(
          engine,
          [song(2).toJson()],
          transferId: _transferId(0x52),
          wait: true,
        );
        await until(() => fetched.isNotEmpty);
        drop(engine);
        await until(() => store().byId(_transferId(0x52))!.status.waiting);
        expect(
          store().byId(_transferId(0x52))!.status.state,
          LinkTransferState.queued,
        );
        store().cancel(_transferId(0x52));
        expect(
          store().byId(_transferId(0x52))!.status.state,
          LinkTransferState.cancelled,
        );
      });

      test('has no Retry here: the phone retries its own songs', () async {
        fetch = (name, _) async => throw const LinkException('unavailable');
        final engine = transfers();
        final id = _transferId(0x51);
        await offer(engine, [song(1).toJson()], wait: true);
        await until(() => finished(id));
        expect(store().byId(id)!.status.failed, [0]);
        expect(store().canRetry(id), isFalse);
      });
    });

    test('a full disk stops the transfer as no_space', () async {
      downloads.recordError = const FileSystemException(
        'Write failed',
        '/music/song.flac',
        OSError('No space left on device', 28),
      );
      final engine = transfers();
      final id = _transferId(0x51);
      await offer(engine, [song(1).toJson(), song(2).toJson()]);
      await until(() => finished(id));
      final status = store().byId(id)!.status;
      expect(status.state, LinkTransferState.failed);
      expect(status.reason, linkTransferNoSpace);
      expect(status.failed, [0]);
      expect(fetched, hasLength(1));
      expect(statuses(id).last['reason'], linkTransferNoSpace);
    });

    test('Save to this computer waits for the phone and Retry asks again '
        'for the failed songs only', () async {
      fetch = (name, _) async {
        if (name.startsWith(_fileId(1)) && fetched.length == 1) {
          throw const LinkException('unavailable', 'not_found');
        }
        return receivedFile(name);
      };
      final engine = transfers();
      final first = engine.receive(_phone, [
        (song: song(1), coverPath: null),
        (song: song(2), coverPath: null),
      ]).single;
      await until(() => finished(first.id));
      expect(store().byId(first.id)!.status.failed, [0]);
      expect(store().canRetry(first.id), isTrue);

      // Without the phone nothing starts, and the list says why.
      connected.clear();
      expect(await store().retry(first.id), LinkRetryRefusal.disconnected);
      connected.add(_phone);
      expect(await store().retry(first.id), isNull);
      expect(store().byId(first.id), isNull);
      final again = container.read(linkTransfersProvider).single;
      expect(again.status.total, 1);
      await until(() => finished(again.id));
      expect(again.entries.single.title, 'Song 1');
      expect(fetched, [
        '${_fileId(1)}.flac',
        '${_fileId(2)}.flac',
        '${_fileId(1)}.flac',
      ]);
      expect(downloads.records, hasLength(2));
    });

    test('reports byte progress at most four times a second', () async {
      fetch = (name, onProgress) async {
        for (var i = 1; i <= 10; i++) {
          clock = clock.add(const Duration(milliseconds: 100));
          onProgress!(i * 100, 1000);
        }
        return receivedFile(name);
      };
      final engine = transfers();
      final id = _transferId(0x51);
      await offer(engine, [song(1).toJson()]);
      await until(() => finished(id));
      final progress = [
        for (final status in statuses(id))
          if ((status['received'] ?? 0) as int > 0)
            (status['received'], status['size']),
      ];
      expect(progress, [(300, 1000), (600, 1000), (900, 1000)]);
    });

    test('Save to this computer runs as an incoming transfer', () async {
      final engine = transfers();
      final started = engine.receive(_phone, [
        (song: song(1), coverPath: '/covers/one.jpg'),
      ]);
      expect(started.single.entries.single.coverPath, '/covers/one.jpg');
      expect(offered, isEmpty);
      await until(() => finished(started.single.id));
      expect(downloads.records, hasLength(1));
      expect(statuses(started.single.id).first['state'], 'queued');
    });
  });

  group('outgoing', () {
    LinkOutgoingSong outgoing(int i) => (
      song: LinkTransferSong(
        songId: 'd:$i',
        suffix: 'flac',
        title: 'Desk $i',
        artist: 'Artist',
        album: 'Album',
        size: 1000,
      ),
      coverPath: '/covers/$i.jpg',
    );

    test('offers songs and follows the phone status', () async {
      final engine = transfers();
      final started = await engine.send(_phone, [outgoing(1), outgoing(2)]);
      final transfer = started.single;
      expect(transfer.direction, LinkTransferDirection.outgoing);
      expect(transfer.peerName, 'Pixel');
      expect(transfer.entries.first.coverPath, '/covers/1.jpg');
      expect(transfer.status.state, LinkTransferState.queued);
      final message = sent.single.message;
      expect(sent.single.deviceId, _phone);
      expect(message['type'], LinkMessageTypes.transfersOffer);
      expect(message['transferId'], transfer.id);
      expect(message['songs'], [
        outgoing(1).song.toJson(),
        outgoing(2).song.toJson(),
      ]);

      Map<String, dynamic> status(LinkTransferState state, int index) => {
        'type': LinkMessageTypes.transfersStatus,
        ...LinkTransferStatus(
          transferId: transfer.id,
          state: state,
          total: 2,
          index: index,
        ).toJson(),
      };
      // Another phone's status does not count.
      expect(
        engine.onMessage('phone-2', status(LinkTransferState.running, 1)),
        isTrue,
      );
      expect(store().byId(transfer.id)!.status.state, LinkTransferState.queued);
      engine.onMessage(_phone, status(LinkTransferState.running, 1));
      expect(store().byId(transfer.id)!.status.index, 1);
      engine.onMessage(_phone, status(LinkTransferState.done, 2));
      expect(store().byId(transfer.id)!.status.state, LinkTransferState.done);
      // A finished transfer takes no more status.
      engine.onMessage(_phone, status(LinkTransferState.running, 1));
      expect(store().byId(transfer.id)!.status.state, LinkTransferState.done);
    });

    test('splits a large choice into offers of at most 1000 songs', () async {
      final engine = transfers();
      final started = await engine.send(_phone, [
        for (var i = 0; i < linkTransferOfferLimit + 1; i++) outgoing(i),
      ]);
      expect(
        [for (final transfer in started) transfer.status.total],
        [linkTransferOfferLimit, 1],
      );
      expect(sent, hasLength(2));
    });

    test('cancel asks the phone, or ends at once without it', () async {
      final engine = transfers();
      final first = (await engine.send(_phone, [outgoing(1)])).single;
      store().cancel(first.id);
      await pumpEventQueue();
      expect(sent.last.message, {
        'type': LinkMessageTypes.transfersCancel,
        'transferId': first.id,
      });
      expect(store().byId(first.id)!.active, isTrue);
      engine.onMessage(_phone, {
        'type': LinkMessageTypes.transfersStatus,
        ...LinkTransferStatus(
          transferId: first.id,
          state: LinkTransferState.cancelled,
          total: 1,
        ).toJson(),
      });
      expect(store().byId(first.id)!.status.state, LinkTransferState.cancelled);

      final second = (await engine.send(_phone, [outgoing(2)])).single;
      delivered = 0;
      store().cancel(second.id);
      await pumpEventQueue();
      expect(
        store().byId(second.id)!.status.state,
        LinkTransferState.cancelled,
      );
    });

    Map<String, dynamic> phoneStatus(
      String transferId,
      LinkTransferState state, {
      int total = 2,
      int index = 0,
      List<int> failed = const [],
    }) => {
      'type': LinkMessageTypes.transfersStatus,
      ...LinkTransferStatus(
        transferId: transferId,
        state: state,
        total: total,
        index: index,
        failed: failed,
      ).toJson(),
    };

    test('waits for a phone that is gone, then fails', () async {
      final engine = transfers(window: const Duration(milliseconds: 30));
      delivered = 0;
      final undelivered = (await engine.send(_phone, [outgoing(1)])).single;
      expect(store().byId(undelivered.id)!.status.reason, 'disconnected');

      delivered = 1;
      final active = (await engine.send(_phone, [outgoing(2)])).single;
      engine.keepConnected({'phone-2'});
      var status = store().byId(active.id)!.status;
      expect(status.state, LinkTransferState.queued);
      expect(status.waiting, isTrue);
      await until(() => finished(active.id));
      status = store().byId(active.id)!.status;
      expect(status.state, LinkTransferState.failed);
      expect(status.reason, 'disconnected');
      expect(status.waiting, isFalse);
    });

    test('a phone back in time clears the wait and goes on', () async {
      final engine = transfers();
      final transfer = (await engine.send(_phone, [
        outgoing(1),
        outgoing(2),
      ])).single;
      engine.onMessage(
        _phone,
        phoneStatus(transfer.id, LinkTransferState.running, index: 1),
      );
      engine.keepConnected(const {});
      expect(store().byId(transfer.id)!.status.waiting, isTrue);
      engine.keepConnected(const {_phone});
      expect(store().byId(transfer.id)!.status.waiting, isFalse);
      expect(store().byId(transfer.id)!.status.index, 1);
      engine.onMessage(
        _phone,
        phoneStatus(transfer.id, LinkTransferState.done, index: 2),
      );
      expect(store().byId(transfer.id)!.status.state, LinkTransferState.done);
    });

    test('a transfer the phone finished after the wait ended still ends '
        'finished', () async {
      final engine = transfers(window: const Duration(milliseconds: 20));
      final transfer = (await engine.send(_phone, [
        outgoing(1),
        outgoing(2),
      ])).single;
      engine.keepConnected(const {});
      await until(() => finished(transfer.id));
      expect(store().byId(transfer.id)!.status.state, LinkTransferState.failed);

      // Another phone cannot finish it.
      engine.onMessage(
        'phone-2',
        phoneStatus(transfer.id, LinkTransferState.done, index: 2),
      );
      expect(store().byId(transfer.id)!.status.state, LinkTransferState.failed);
      engine.keepConnected(const {_phone});
      engine.onMessage(
        _phone,
        phoneStatus(
          transfer.id,
          LinkTransferState.done,
          index: 2,
          failed: const [1],
        ),
      );
      final status = store().byId(transfer.id)!.status;
      expect(status.state, LinkTransferState.done);
      expect(status.failed, [1]);
      // It took its one late status.
      engine.onMessage(
        _phone,
        phoneStatus(transfer.id, LinkTransferState.running, index: 1),
      );
      expect(store().byId(transfer.id)!.status.state, LinkTransferState.done);
    });

    test('a transfer retried after the wait ended is not taken up by the '
        'phone\'s later status', () async {
      final engine = transfers(window: const Duration(milliseconds: 20));
      final transfer = (await engine.send(_phone, [outgoing(1)])).single;
      engine.keepConnected(const {});
      await until(() => finished(transfer.id));
      engine.keepConnected(const {_phone});
      expect(await store().retry(transfer.id), isNull);
      // A phone still running it stops it.
      expect(sent.last.message, {
        'type': LinkMessageTypes.transfersCancel,
        'transferId': transfer.id,
      });
      final again = container.read(linkTransfersProvider).single;
      engine.onMessage(
        _phone,
        phoneStatus(transfer.id, LinkTransferState.running, total: 1),
      );
      expect(store().byId(transfer.id), isNull);
      expect(container.read(linkTransfersProvider).single.id, again.id);
    });

    test('a Retry of some of its songs leaves the transfer running on the '
        'phone, which still finishes it here', () async {
      final engine = transfers(window: const Duration(milliseconds: 20));
      final transfer = (await engine.send(_phone, [
        outgoing(1),
        outgoing(2),
      ])).single;
      engine.keepConnected(const {});
      await until(() => finished(transfer.id));
      engine.keepConnected(const {_phone});
      expect(store().retryableOf(transfer.id), [0, 1]);
      final before = sent.length;
      expect(await store().retry(transfer.id, [0]), isNull);
      expect(sent.sublist(before).map((entry) => entry.message['type']), [
        LinkMessageTypes.transfersOffer,
      ]);
      // The phone went on with the other song and says so.
      engine.onMessage(
        _phone,
        phoneStatus(transfer.id, LinkTransferState.running, index: 1),
      );
      expect(
        store().byId(transfer.id)!.status.state,
        LinkTransferState.running,
      );
    });

    test(
      'a phone that retried a transfer given up here ends it for good',
      () async {
        fetch = (name, _) => Completer<String>().future;
        final engine = transfers(window: const Duration(milliseconds: 20));
        final id = _transferId(0x51);
        await offer(engine, [song(1).toJson()], transferId: id, wait: true);
        await until(() => fetched.isNotEmpty);
        connected.clear();
        engine.keepConnected(const {});
        await until(() => finished(id));
        connected.add(_phone);
        engine.keepConnected(const {_phone});
        engine.onMessage(_phone, {
          'type': LinkMessageTypes.transfersCancel,
          'transferId': id,
        });
        fetched.clear();
        await offer(engine, [song(1).toJson()], transferId: id, wait: true);
        await pumpEventQueue();
        expect(store().byId(id)!.status.state, LinkTransferState.failed);
        expect(fetched, isEmpty);
      },
    );

    test('a cancel the phone could not hear reaches it once back', () async {
      final engine = transfers();
      final transfer = (await engine.send(_phone, [outgoing(1)])).single;
      engine.keepConnected(const {});
      delivered = 0;
      store().cancel(transfer.id);
      await pumpEventQueue();
      expect(
        store().byId(transfer.id)!.status.state,
        LinkTransferState.cancelled,
      );
      delivered = 1;
      final before = sent.length;
      engine.keepConnected(const {_phone});
      expect(sent.sublist(before).single.message, {
        'type': LinkMessageTypes.transfersCancel,
        'transferId': transfer.id,
      });
      engine.keepConnected(const {_phone});
      expect(sent, hasLength(before + 1));
    });

    test('Retry offers only the failed songs again', () async {
      final engine = transfers();
      final transfer = (await engine.send(_phone, [
        outgoing(1),
        outgoing(2),
      ])).single;
      engine.onMessage(
        _phone,
        phoneStatus(
          transfer.id,
          LinkTransferState.done,
          index: 2,
          failed: const [0],
        ),
      );
      expect(store().retryableOf(transfer.id), [0]);
      final before = sent.length;
      expect(await store().retry(transfer.id), isNull);
      final [offer, replaced] = [
        for (final entry in sent.sublist(before)) entry.message,
      ];
      expect(offer['type'], LinkMessageTypes.transfersOffer);
      expect(offer['transferId'], isNot(transfer.id));
      expect(offer['songs'], [outgoing(1).song.toJson()]);
      expect(store().byId(transfer.id), isNull);
      // The transfer it replaces ends on the phone too.
      expect(replaced, {
        'type': LinkMessageTypes.transfersCancel,
        'transferId': transfer.id,
      });

      // A phone that does not take the offer leaves the failed row.
      final failed = (await engine.send(_phone, [outgoing(3)])).single;
      engine.onMessage(
        _phone,
        phoneStatus(failed.id, LinkTransferState.failed, total: 1),
      );
      final rows = container.read(linkTransfersProvider).length;
      delivered = 0;
      expect(await store().retry(failed.id), LinkRetryRefusal.disconnected);
      expect(store().byId(failed.id), isNotNull);
      expect(store().canRetry(failed.id), isTrue);
      // The offer that went nowhere leaves no row of its own.
      expect(container.read(linkTransfersProvider), hasLength(rows));
    });

    test('closing ends waiting, queued and running transfers here, without '
        'a Retry that could do nothing', () async {
      fetch = (name, _) => Completer<String>().future;
      final engine = transfers();
      await offer(
        engine,
        [song(1).toJson()],
        transferId: _transferId(0x51),
        wait: true,
      );
      await offer(
        engine,
        [song(2).toJson()],
        transferId: _transferId(0x52),
        wait: true,
      );
      await until(() => fetched.isNotEmpty);
      connected.clear();
      engine.keepConnected(const {});
      await until(() => store().byId(_transferId(0x51))!.status.waiting);
      connected.add(_phone);
      final saving = engine.receive(_phone, [
        (song: song(3), coverPath: null),
      ]).single;
      final sending = (await engine.send(_phone, [outgoing(4)])).single;

      engine.close();
      for (final id in [_transferId(0x51), _transferId(0x52), saving.id]) {
        final status = store().byId(id)!.status;
        expect(status.state, LinkTransferState.failed, reason: id);
        expect(status.reason, 'disconnected');
        expect(status.waiting, isFalse);
        expect(store().canRetry(id), isFalse);
      }
      expect(store().byId(sending.id)!.status.state, LinkTransferState.failed);
      expect(store().canRetry(sending.id), isFalse);
    });
  });
}
