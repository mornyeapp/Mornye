import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/audiobooks/audiobook_progress.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';

final _book = Audiobook(
  id: 'book:0000000000000001',
  folderId: 'f',
  rootSource: '/books/Novel',
  title: 'Novel',
  parts: [
    for (var i = 0; i < 3; i++)
      AudiobookPart(
        index: i,
        source: '/books/Novel/0$i.mp3',
        title: 'Part $i',
        duration: const Duration(minutes: 20),
      ),
  ],
  addedAt: DateTime(2026),
);

MediaProgress _at(
  int index,
  Duration position, {
  bool finished = false,
  int minute = 0,
  Duration duration = const Duration(minutes: 20),
}) => MediaProgress(
  mediaId: _book.partMediaId(index),
  kind: MediaKind.book,
  collectionId: _book.id,
  position: position,
  duration: duration,
  finished: finished,
  updatedAt: DateTime(2026, 11, 25, 12, minute),
);

void main() {
  test('nothing heard', () {
    final progress = AudiobookProgress.of(_book, const {});
    expect(progress.started, isFalse);
    expect(progress.finished, isFalse);
    expect(progress.currentPart, 0);
    expect(progress.total, const Duration(minutes: 60));
    expect(progress.remaining, const Duration(minutes: 60));
    expect(progress.fraction, 0);
  });

  test('the latest touched part is current and time left counts the rest', () {
    final progress = AudiobookProgress.of(_book, {
      _book.partMediaId(0): _at(
        0,
        const Duration(minutes: 20),
        finished: true,
        minute: 1,
      ),
      _book.partMediaId(1): _at(1, const Duration(minutes: 5), minute: 2),
    });
    expect(progress.currentPart, 1);
    expect(progress.position, const Duration(minutes: 5));
    expect(progress.listened, const Duration(minutes: 25));
    expect(progress.remaining, const Duration(minutes: 35));
    expect(progress.fraction, closeTo(25 / 60, 0.0001));
    expect(progress.inProgress, isTrue);
    expect(progress.updatedAt, DateTime(2026, 11, 25, 12, 2));
  });

  test('a finished latest part moves on to the next one', () {
    final progress = AudiobookProgress.of(_book, {
      _book.partMediaId(1): _at(
        1,
        const Duration(minutes: 20),
        finished: true,
        minute: 3,
      ),
    });
    expect(progress.currentPart, 2);
    expect(progress.position, Duration.zero);
    expect(progress.finished, isFalse);
  });

  test('every part finished finishes the book', () {
    final progress = AudiobookProgress.of(_book, {
      for (var i = 0; i < 3; i++)
        _book.partMediaId(i): _at(
          i,
          const Duration(minutes: 20),
          finished: true,
          minute: i,
        ),
    });
    expect(progress.finished, isTrue);
    expect(progress.inProgress, isFalse);
    expect(progress.fraction, 1);
    expect(progress.remaining, Duration.zero);
    expect(progress.currentPart, 2);
  });

  test('a part with no scanned length uses the stored one', () {
    final book = _book.copyWith(
      parts: [
        for (final part in _book.parts)
          AudiobookPart(index: part.index, source: part.source, title: ''),
      ],
    );
    final progress = AudiobookProgress.of(book, {
      book.partMediaId(0): _at(
        0,
        const Duration(minutes: 4),
        duration: const Duration(minutes: 8),
      ),
    });
    expect(progress.total, const Duration(minutes: 8));
    expect(progress.listened, const Duration(minutes: 4));
    expect(progress.fraction, 0.5);
  });
}
