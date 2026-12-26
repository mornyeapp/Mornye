import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/link_protocol.dart';

import 'support/link_fakes.dart';

void main() {
  const track = Track(
    id: 'provider:1',
    name: 'Song',
    artistName: 'Artist',
    albumName: 'Album',
    duration: 200,
    isrc: 'USABC2400001',
  );

  test('a tracks body carries Track JSON and the optional choices', () {
    final body = linkDownloadTracksBody(
      [track],
      service: 'example-service',
      playlistName: 'Road Trip',
    );
    expect(body['tracks'], [linkDownloadTrackJson(track)]);
    expect(body['service'], 'example-service');
    expect(body['playlistName'], 'Road Trip');
    expect(body.containsKey('quality'), isFalse);

    final chosen = linkDownloadTracksBody(
      [track],
      service: 'example-service',
      quality: 'HI_RES_LOSSLESS',
    );
    expect(chosen['quality'], 'HI_RES_LOSSLESS');
    expect(chosen['service'], 'example-service');

    final bare = linkDownloadTracksBody([track], service: '', quality: null);
    expect(bare.keys, ['tracks']);
  });

  test('a track leaves out the fields it does not know', () {
    // Mornye-Python refuses a null `isrc`, `genre`, `composer`, `copyright`
    // or `upc` as "Malformed track".
    const bare = Track(
      id: 'provider:2',
      name: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 200,
    );
    final json = linkDownloadTrackJson(bare);
    expect(json.values, everyElement(isNotNull));
    for (final key in ['isrc', 'genre', 'composer', 'copyright', 'upc']) {
      expect(json.containsKey(key), isFalse, reason: key);
    }
    expect(json, containsPair('id', 'provider:2'));
    expect(json, containsPair('name', 'Song'));
    expect(json, containsPair('artistName', 'Artist'));
    expect(linkDownloadTrackJson(track), containsPair('isrc', 'USABC2400001'));
  });

  test('a link body carries the trimmed URL', () {
    expect(linkDownloadUrlBody(' https://music.example.com/a/1 '), {
      'url': 'https://music.example.com/a/1',
    });
  });

  test('queueing reports what the desktop queued', () async {
    final client = FakeLinkClient(onPost: (op, body) => {'queued': 12});
    final queued = await linkQueueDesktopDownloads(
      client,
      linkDownloadTracksBody([track]),
    );
    expect(queued, 12);
    expect(client.posts.single.op, LinkOps.downloads);

    client.onPost = (op, body) => {'ok': true};
    expect(
      await linkQueueDesktopDownloads(client, linkDownloadUrlBody('x')),
      0,
    );
  });

  test('queueing names the job on a host with downloads.jobs', () async {
    expect(linkParseQueuedDownloads({'queued': 3, 'job': 'j1'}), (
      queued: 3,
      job: 'j1',
    ));
    expect(linkParseQueuedDownloads({'queued': 2}), (queued: 2, job: null));
    expect(linkParseQueuedDownloads({'queued': 1, 'job': ''}).job, isNull);
    expect(linkParseQueuedDownloads(null), (queued: 0, job: null));
    final client = FakeLinkClient(onPost: (_, _) => {'queued': 4, 'job': 'j9'});
    expect(await linkQueueDownloads(client, {'url': 'u'}), (
      queued: 4,
      job: 'j9',
    ));
    expect(await linkQueueDesktopDownloads(client, {'url': 'u'}), 4);
    await client.close();
  });

  test('opening a link posts it to the desktop', () async {
    final client = FakeLinkClient();
    await linkOpenOnDesktop(client, ' https://music.example.com/t/2');
    expect(client.posts.single.op, LinkOps.open);
    expect(client.posts.single.body, {'url': 'https://music.example.com/t/2'});
  });

  test('download items accept fractions and percentages', () {
    final items = linkParseDownloads({
      'items': [
        {'id': 1, 'title': 'A', 'status': 'QUEUED'},
        {'id': 'b', 'title': 'B', 'status': 'downloading', 'progress': 0.25},
        {'id': 'c', 'title': 'C', 'status': 'downloading', 'progress': 75},
        {'title': 'no id'},
        'junk',
      ],
    });
    expect(items.map((item) => item.id), ['1', 'b', 'c']);
    expect(items.first.status, 'queued');
    expect(items.first.progress, isNull);
    expect(items[1].progress, 0.25);
    expect(items[2].progress, 0.75);
    expect(linkParseDownloads(null), isEmpty);
    expect(linkParseDownloads({'items': 'none'}), isEmpty);
  });

  test('delta validation never partially replaces the visible queue', () {
    final before = linkParseDownloads({
      'items': [
        {'id': 'a', 'title': 'A'},
      ],
    });
    for (final message in <Map<String, dynamic>>[
      {'items': <Object?>[], 'removed': 'a'},
      {
        'items': ['bad'],
        'removed': <String>[],
      },
      {
        'items': <Object?>[],
        'removed': [1],
      },
      {
        'items': <Object?>[],
        'removed': <String>[],
        'order': ['missing'],
      },
      {
        'items': <Object?>[],
        'removed': <String>[],
        'order': ['a', 'a'],
      },
      {'items': <Object?>[], 'removed': <String>[], 'order': <String>[]},
      {
        'items': List.filled(201, {'id': 'b'}),
        'removed': <String>[],
      },
    ]) {
      expect(linkApplyDownloadDelta(before, message), isNull);
      expect(before.single.title, 'A');
    }
  });

  group('linkDownloadFailure', () {
    test('sorts the host answers', () {
      expect(
        linkDownloadFailure(Exception('socket')),
        LinkDownloadFailure.unreachable,
      );
      for (final code in ['unavailable', 'timeout', 'unauthorized']) {
        expect(
          linkDownloadFailure(LinkException(code)),
          LinkDownloadFailure.unreachable,
        );
      }
      expect(
        linkDownloadFailure(
          const LinkException(
            'not_found',
            'Downloads are turned off on this computer',
          ),
        ),
        LinkDownloadFailure.turnedOff,
      );
      expect(
        linkDownloadFailure(
          const LinkException('not_found', 'Downloads are not available'),
        ),
        LinkDownloadFailure.noQueue,
      );
      expect(
        linkDownloadFailure(
          const LinkException('not_found', 'Could not resolve that link'),
        ),
        LinkDownloadFailure.linkUnresolved,
      );
      expect(
        linkDownloadFailure(const LinkException('invalid', 'Malformed track')),
        LinkDownloadFailure.refused,
      );
    });
  });
}
