import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/queue_dedup.dart';
import 'package:mornye/services/playable_media.dart';

PlayableMedia _song(String source, {String? id}) => PlayableMedia(
  id: id ?? source,
  source: source,
  title: source,
  artist: 'Artist',
);

List<String> _sources(List<PlayableMedia> media) => [
  for (final item in media) item.source,
];

void main() {
  group('queueIdentityKey', () {
    test('matches one file whatever id it was queued with', () {
      expect(
        queueIdentityKey(_song('/music/a.flac', id: 'library-7')),
        queueIdentityKey(_song('/music/a.flac', id: 'history-3')),
      );
    });

    test('a file URI counts as its path', () {
      expect(
        queueIdentityKey(_song('file:///music/a%20b.flac')),
        '/music/a b.flac',
      );
    });

    test('a SAF document matches through a folder tree', () {
      const document =
          'content://com.android.externalstorage.documents/document/'
          'primary%3AMusic%2Fa.flac';
      const tree =
          'content://com.android.externalstorage.documents/tree/'
          'primary%3AMusic/document/primary%3AMusic%2Fa.flac';
      expect(queueIdentityKey(_song(tree)), queueIdentityKey(_song(document)));
      expect(
        queueIdentityKey(_song(document)),
        isNot(
          queueIdentityKey(
            _song(
              'content://com.android.externalstorage.documents/document/'
              'primary%3AMusic%2Fb.flac',
            ),
          ),
        ),
      );
    });

    test('other providers and sources keep their own identity', () {
      expect(
        queueIdentityKey(_song('content://media/external/audio/media/42')),
        'content://media/external/audio/media/42',
      );
      expect(
        queueIdentityKey(_song('network://nas/Album/a.flac')),
        'network://nas/Album/a.flac',
      );
      expect(
        queueIdentityKey(_song('https://example.com/a.flac?token=1')),
        isNot(queueIdentityKey(_song('https://example.com/a.flac?token=2'))),
      );
      expect(
        queueIdentityKey(_song('/music/album.cue#track01')),
        isNot(queueIdentityKey(_song('/music/album.cue#track02'))),
      );
    });

    test('a different file with the same tags is a different song', () {
      expect(
        queueIdentityKey(_song('/music/a.flac')),
        isNot(queueIdentityKey(_song('/music/a.mp3'))),
      );
    });

    test('a malformed URI cannot block the next addition', () {
      for (final source in [
        'content://provider/document/%FF',
        'content://provider/tree/%FA/document/track',
        'file:///Music/%FF.flac',
      ]) {
        expect(queueIdentityKey(_song(source)), source);
      }
    });

    test('SAF document ids stay opaque across folders and encodings', () {
      const source = 'content://provider/tree/Music/document/';
      String key(String tail) => queueIdentityKey(_song('$source$tail'));
      expect(key('folder%2fa'), key('folder%2Fa'));
      expect(key('folder%252Fa'), isNot(key('folder%2Fa')));
      expect(key('folder%2FA'), isNot(key('folder%2Fa')));
      expect(key('a%20b'), isNot(key('a+b')));
      expect(key('a%20b'), key('a b'));
    });

    test('common volume paths agree with decoded SAF documents', () {
      const provider = 'content://com.android.externalstorage.documents';
      for (final volume in ['primary', '12AB-5678']) {
        for (final name in [
          "Music/A !()*'~_.- 100%/Track.flac",
          'Music/Disc:2/a%2Fb.flac',
          'Music/あ/Ü + #1?.flac',
        ]) {
          final id = Uri.encodeComponent('$volume:$name');
          final direct = '$provider/document/$id';
          final tree = '$provider/tree/$volume%3AMusic/document/$id';
          expect(queueIdentityKey(_song(direct)), direct);
          expect(queueIdentityKey(_song(tree)), direct);
          expect(queueIdentityKey(_song('$tree?display=1')), direct);
          expect(
            queueIdentityKey(_song(tree.replaceAll('%2F', '%2f'))),
            direct,
          );
        }
      }
    });
  });

  group('planQueueWithoutDuplicates', () {
    final queue = [
      _song('/played.flac'),
      _song('/current.flac'),
      _song('/next.flac'),
      _song('/later.flac'),
    ];

    test('replaces upcoming copies, highest index first', () {
      final plan = planQueueWithoutDuplicates(
        queue: queue,
        current: 1,
        incoming: [_song('/next.flac'), _song('/later.flac')],
      );
      expect(plan.remove, [3, 2]);
      expect(_sources(plan.insert), ['/next.flac', '/later.flac']);
    });

    test('never touches the current or played songs', () {
      final plan = planQueueWithoutDuplicates(
        queue: queue,
        current: 1,
        incoming: [_song('/current.flac'), _song('/played.flac')],
      );
      expect(plan.remove, isEmpty);
      expect(_sources(plan.insert), ['/current.flac', '/played.flac']);
    });

    test('adds each song of a batch once, in order', () {
      final plan = planQueueWithoutDuplicates(
        queue: queue,
        current: 1,
        incoming: [
          _song('/new.flac'),
          _song('/later.flac'),
          _song('/new.flac', id: 'again'),
        ],
      );
      expect(plan.remove, [3]);
      expect(_sources(plan.insert), ['/new.flac', '/later.flac']);
    });

    test('an empty queue only drops repeats within the batch', () {
      final plan = planQueueWithoutDuplicates(
        queue: const [],
        current: -1,
        incoming: [_song('/a.flac'), _song('/a.flac')],
      );
      expect(plan.remove, isEmpty);
      expect(_sources(plan.insert), ['/a.flac']);
    });

    test('a batch through one tree matches individual document lookups', () {
      const tree = 'content://documents/tree/Music/document/';
      const direct = 'content://documents/document/';
      const ids = [
        'first',
        'primary%3AMusic%2Fa',
        'primary%3AMusic%2F%F0%9F%8C%92',
        'あ%20song',
        'a+b',
        'a%20b',
        'a%2520b',
        'a%3Fb%23c',
        'invalid%',
        '%FF',
        'track?name=other',
        'track#fragment',
        'dir/child',
        '.',
        '..',
        'document',
        '',
      ];
      for (final id in ids) {
        final source = '$tree$id';
        final incoming = '$direct$id';
        // Distinct entries so a prior lookup cannot warm the batch.
        final matches =
            queueIdentityKey(_song(source)) ==
            queueIdentityKey(_song(incoming));
        final plan = planQueueWithoutDuplicates(
          queue: [
            _song('/current.flac'),
            _song(source),
            _song('${tree}last'),
            _song('content://other/document/$id'),
          ],
          current: 0,
          incoming: [_song(incoming)],
        );
        expect(plan.remove, matches ? [1] : isEmpty, reason: id);
      }
    });

    test('local filenames keep the platform file URI rules in a batch', () {
      const file = 'file:///Music/Album%20A/';
      for (final leaf in [
        'track.flac',
        'a%20b.flac',
        'a%2Fb.flac',
        'a%252Fb.flac',
        'a%5Cb.flac',
        'a%3Fb.flac',
        'a#part',
        'a?part',
        '%FF',
        '..',
        '../b.flac',
        'a\\b.flac',
        'あ.ogg',
        'side/a.ogg',
      ]) {
        final source = '$file$leaf';
        final expected = queueIdentityKey(_song(source));
        final plan = planQueueWithoutDuplicates(
          queue: [_song(source), _song('${file}last.flac')],
          current: -1,
          incoming: [_song(expected)],
        );
        expect(plan.remove, [0], reason: leaf);
      }
    });

    test('a replay with the same ids still uses the current sources', () {
      const direct = 'content://documents/document/one';
      const alias = 'content://documents/tree/Music/document/one';
      final entries = [_song('/current'), _song(alias, id: 'same')];
      List<int> remove() => planQueueWithoutDuplicates(
        queue: entries,
        current: 0,
        incoming: [
          _song(direct),
          _song(Uri.parse('file:///new.flac').toFilePath()),
        ],
      ).remove;
      expect(remove(), [1]);
      entries[1] = _song('/old.flac', id: 'same');
      expect(remove(), isEmpty);
      entries[1] = _song('file:///new.flac', id: 'same');
      expect(remove(), [1]);
    });
  });

  test('the setting defaults to off and round-trips through JSON', () {
    expect(const AppSettings().queueNoDuplicates, isFalse);
    expect(AppSettings.fromJson(const {}).queueNoDuplicates, isFalse);
    final on = const AppSettings().copyWith(queueNoDuplicates: true);
    expect(on.toJson()['queueNoDuplicates'], isTrue);
    expect(AppSettings.fromJson(on.toJson()).queueNoDuplicates, isTrue);
  });
}
