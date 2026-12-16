import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/audiobooks/audiobook_screen.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

/// No database at all: every call the screens make is overridden below.
class _NoDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Progress kept in memory, raising [revision] after each write like the
/// real store.
class _Store extends MediaProgressStore {
  _Store() : super.withDatabase(_NoDatabase());

  final items = <String, MediaProgress>{};
  final saved = <({String mediaId, Duration position})>[];
  final _changes = ValueNotifier<int>(0);

  @override
  ValueListenable<int> get revision => _changes;

  void put(
    Audiobook book,
    int part, {
    required Duration position,
    bool finished = false,
  }) {
    final id = book.partMediaId(part);
    items[id] = MediaProgress(
      mediaId: id,
      kind: MediaKind.book,
      collectionId: book.id,
      position: position,
      duration: book.parts[part].duration ?? Duration.zero,
      finished: finished,
      updatedAt: DateTime(2026, 11, 1),
    );
  }

  @override
  Future<Map<String, MediaProgress>> forCollection(String collectionId) async =>
      {
        for (final entry in items.entries)
          if (entry.value.collectionId == collectionId) entry.key: entry.value,
      };

  @override
  Future<Map<String, Map<String, MediaProgress>>> forCollections(
    Iterable<String> collectionIds,
  ) async => {for (final id in collectionIds) id: await forCollection(id)};

  @override
  Future<void> save({
    required String mediaId,
    required MediaKind kind,
    String collectionId = '',
    required Duration position,
    Duration? duration,
    DateTime? now,
  }) async {
    saved.add((mediaId: mediaId, position: position));
    items[mediaId] = MediaProgress(
      mediaId: mediaId,
      kind: kind,
      collectionId: collectionId,
      position: position,
      duration: duration ?? Duration.zero,
      finished: false,
      updatedAt: now ?? DateTime(2026, 11, 2),
    );
    _changes.value++;
  }

  @override
  Future<void> setFinished({
    required String mediaId,
    required MediaKind kind,
    String collectionId = '',
    required bool finished,
    Duration? duration,
    DateTime? now,
  }) async {
    items[mediaId] = MediaProgress(
      mediaId: mediaId,
      kind: kind,
      collectionId: collectionId,
      position: Duration.zero,
      duration: duration ?? Duration.zero,
      finished: finished,
      updatedAt: now ?? DateTime(2026, 11, 2),
    );
    _changes.value++;
  }

  @override
  Future<void> setFinishedBatch({
    required List<({String mediaId, Duration? duration})> items,
    required MediaKind kind,
    String collectionId = '',
    required bool finished,
    DateTime? now,
  }) async {
    for (final item in items) {
      this.items[item.mediaId] = MediaProgress(
        mediaId: item.mediaId,
        kind: kind,
        collectionId: collectionId,
        position: Duration.zero,
        duration: item.duration ?? Duration.zero,
        finished: finished,
        updatedAt: now ?? DateTime(2026, 11, 2),
      );
    }
    _changes.value++;
  }
}

/// The audiobooks notifier without a database: it serves the books and
/// keeps bookmarks in memory.
class _Books extends AudiobooksNotifier {
  _Books(this.initial, this.bookmarks);

  final AudiobooksState initial;
  final List<AudiobookBookmark> bookmarks;

  @override
  AudiobooksState build() => initial;

  void _changed(String bookId) =>
      ref.invalidate(audiobookBookmarksProvider(bookId));

  @override
  Future<AudiobookBookmark> addBookmark(
    String bookId, {
    required int partIndex,
    required Duration position,
    String note = '',
  }) async {
    final bookmark = AudiobookBookmark(
      id: 'mark${bookmarks.length}',
      bookId: bookId,
      partIndex: partIndex,
      position: position,
      note: note,
      createdAt: DateTime(2026, 11, 3),
    );
    bookmarks.add(bookmark);
    _changed(bookId);
    return bookmark;
  }

  @override
  Future<void> editBookmarkNote(AudiobookBookmark bookmark, String note) async {
    final at = bookmarks.indexWhere((b) => b.id == bookmark.id);
    bookmarks[at] = bookmark.copyWith(note: note);
    _changed(bookmark.bookId);
  }

  @override
  Future<void> deleteBookmark(AudiobookBookmark bookmark) async {
    bookmarks.removeWhere((b) => b.id == bookmark.id);
    _changed(bookmark.bookId);
  }

  @override
  Future<void> rescan({String? folderId}) async {}
}

const _hour = Duration(hours: 1);

/// A book of [parts] files of half an hour each, or one file of an hour.
Audiobook _book({int parts = 3}) {
  const root = '/storage/books/Novel';
  return Audiobook(
    id: audiobookIdFor(root),
    folderId: 'bookfolder:one',
    rootSource: root,
    title: 'Novel',
    author: 'Writer',
    narrator: 'Reader',
    parts: [
      for (var i = 0; i < parts; i++)
        AudiobookPart(
          index: i,
          source: '$root/${i + 1}.mp3',
          title: 'Part ${i + 1}',
          duration: parts == 1 ? _hour : const Duration(minutes: 30),
        ),
    ],
    addedAt: DateTime(2026, 1, 1),
  );
}

typedef _Played = ({List<PlayableMedia> items, int index, Duration? position});

class _Harness {
  _Harness(this.books, this.store, this.played);

  final _Books books;
  final _Store store;
  final List<_Played> played;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  required bool mornye,
  required Audiobook book,
  List<MediaChapter> chapters = const [],
  Set<String> missing = const {},
  List<AudiobookBookmark> bookmarks = const [],
  void Function(_Store store)? progress,
  int? playingPart,
  Duration position = Duration.zero,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final books = _Books(AudiobooksState(isLoaded: true, books: [book]), [
    ...bookmarks,
  ]);
  final store = _Store();
  progress?.call(store);
  final played = <_Played>[];
  final item = playingPart == null
      ? null
      : MediaItem(
          id: book.partMediaId(playingPart),
          title: book.parts[playingPart].title,
          extras: {'kind': MediaKind.book.name, 'collectionId': book.id},
        );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(const AppSettings()),
        ),
        audiobooksProvider.overrideWith(() => books),
        audiobookProgressStoreProvider.overrideWithValue(store),
        audiobookPlayerProvider.overrideWithValue((
          items, {
          required index,
          position,
        }) async {
          played.add((items: items, index: index, position: position));
        }),
        audiobookPartChaptersProvider.overrideWithValue(
          (book, partIndex) async => partIndex == 0 ? chapters : const [],
        ),
        audiobookSourceExistsProvider.overrideWithValue(
          (source) async => !missing.contains(source),
        ),
        audiobookBookmarksProvider.overrideWith((ref, bookId) async {
          return [
            for (final bookmark in books.bookmarks)
              if (bookmark.bookId == bookId) bookmark,
          ]..sort((a, b) {
            final byPart = a.partIndex.compareTo(b.partIndex);
            return byPart != 0 ? byPart : a.position.compareTo(b.position);
          });
        }),
        playerUiEnabledProvider.overrideWithValue(true),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(item),
        ),
        playbackPlayingProvider.overrideWith((ref) => false),
        playbackPositionProvider.overrideWithValue(position),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AudiobookScreen(bookId: book.id),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(books, store, played);
}

/// The row of the chapter or bookmark list holding [text].
Finder _row(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(TrackCard)).first;

void _forBothStyles(
  String description,
  Future<void> Function(WidgetTester tester, bool mornye) body,
) {
  for (final mornye in [false, true]) {
    testWidgets('$description (${mornye ? 'Mornye' : 'Material'})', (
      tester,
    ) async {
      await body(tester, mornye);
    });
  }
}

void main() {
  _forBothStyles('a book of many files lists each file as a chapter', (
    tester,
    mornye,
  ) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: mornye,
      book: book,
      missing: {book.parts[2].source},
      progress: (store) {
        store.put(
          book,
          0,
          position: const Duration(minutes: 30),
          finished: true,
        );
        store.put(book, 1, position: const Duration(minutes: 10));
      },
    );

    expect(find.text('Novel'), findsWidgets);
    expect(find.text('Writer'), findsOneWidget);
    expect(find.textContaining('Read by Reader'), findsOneWidget);
    expect(find.textContaining('1 h 30 min'), findsOneWidget);
    expect(find.textContaining('50 min left'), findsWidgets);
    expect(find.widgetWithText(HeaderFilledButton, 'Continue'), findsOne);

    expect(find.text('Part 1'), findsOneWidget);
    expect(find.textContaining('Played'), findsOneWidget);
    expect(find.textContaining('You stopped here'), findsOneWidget);
    expect(find.textContaining('20 min left'), findsOneWidget);
    expect(find.textContaining('File missing'), findsOneWidget);
    expect(
      find.textContaining("Some files of this book can't be found"),
      findsOne,
    );

    // A file row plays its file and lets the player resume inside it.
    await tester.tap(_row('Part 1'));
    await tester.pumpAndSettle();
    expect(harness.played.single.index, 0);
    expect(harness.played.single.position, isNull);
    expect(harness.played.single.items, hasLength(3));

    // A missing file does not play.
    await tester.tap(_row('Part 3'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(harness.played, hasLength(1));

    // The main button goes on where listening stopped.
    await tester.tap(find.widgetWithText(HeaderFilledButton, 'Continue'));
    await tester.pumpAndSettle();
    expect(harness.played.last.index, 1);
    expect(harness.played.last.position, isNull);
  });

  _forBothStyles('a book of one file lists the chapters inside it', (
    tester,
    mornye,
  ) async {
    final book = _book(parts: 1);
    final harness = await _pump(
      tester,
      mornye: mornye,
      book: book,
      chapters: const [
        MediaChapter(title: 'Opening', start: Duration.zero),
        MediaChapter(title: 'Middle', start: Duration(minutes: 20)),
        MediaChapter(title: '', start: Duration(minutes: 40)),
      ],
    );

    expect(find.widgetWithText(HeaderFilledButton, 'Start'), findsOne);
    expect(find.text('Opening'), findsOneWidget);
    expect(find.text('Middle'), findsOneWidget);
    // A chapter without a title is named by its number.
    expect(find.text('Chapter 3'), findsOneWidget);
    expect(find.textContaining('20:00'), findsOneWidget);

    await tester.tap(_row('Middle'));
    await tester.pumpAndSettle();
    expect(harness.played.single.index, 0);
    expect(harness.played.single.position, const Duration(minutes: 20));

    // A chapter at the start of its file first sets the file's place to
    // zero, since the player reads a zero start as "resume".
    await tester.tap(_row('Opening'));
    await tester.pumpAndSettle();
    expect(harness.store.saved.single.mediaId, book.partMediaId(0));
    expect(harness.store.saved.single.position, Duration.zero);
    expect(harness.played.last.position, Duration.zero);
  });

  _forBothStyles('the chapter playing now is marked and a bookmark is added', (
    tester,
    mornye,
  ) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: mornye,
      book: book,
      playingPart: 1,
      position: const Duration(minutes: 5),
    );

    expect(tester.widget<TrackCard>(_row('Part 2')).isCurrent, isTrue);
    expect(tester.widget<TrackCard>(_row('Part 1')).isCurrent, isFalse);
    expect(find.textContaining('No bookmarks yet'), findsOneWidget);

    await tester.tap(find.text('Add bookmark'));
    await tester.pumpAndSettle();
    final added = harness.books.bookmarks.single;
    expect(added.partIndex, 1);
    expect(added.position, const Duration(minutes: 5));
    expect(find.text('Bookmark added'), findsOneWidget);
    expect(find.text('5:00'), findsOneWidget);
  });

  _forBothStyles('bookmarks play, take a note and can be deleted', (
    tester,
    mornye,
  ) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: mornye,
      book: book,
      bookmarks: [
        AudiobookBookmark(
          id: 'late',
          bookId: book.id,
          partIndex: 1,
          position: const Duration(minutes: 5),
          note: 'Big reveal',
          createdAt: DateTime(2026, 11, 1),
        ),
        AudiobookBookmark(
          id: 'early',
          bookId: book.id,
          partIndex: 0,
          position: const Duration(seconds: 90),
          createdAt: DateTime(2026, 11, 1),
        ),
      ],
    );

    expect(find.text('Big reveal'), findsOneWidget);
    expect(find.text('Part 2 · 5:00'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);

    await tester.tap(find.text('Big reveal'));
    await tester.pumpAndSettle();
    expect(harness.played.single.index, 1);
    expect(harness.played.single.position, const Duration(minutes: 5));

    Future<void> openMenu(String text) async {
      await tester.tap(
        find.descendant(of: _row(text), matching: findByTooltip('Show menu')),
      );
      await tester.pumpAndSettle();
    }

    await openMenu('1:30');
    await tester.tap(find.text('Edit note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Where it starts');
    await tester.tap(find.widgetWithText(AppDialogAction, 'Save'));
    await tester.pumpAndSettle();
    expect(
      harness.books.bookmarks.firstWhere((b) => b.id == 'early').note,
      'Where it starts',
    );
    expect(find.text('Where it starts'), findsOneWidget);

    await openMenu('Big reveal');
    await tester.tap(find.text('Delete bookmark'));
    await tester.pumpAndSettle();
    expect(harness.books.bookmarks.map((b) => b.id), ['early']);
    expect(find.text('Big reveal'), findsNothing);
    expect(find.text('Bookmark deleted'), findsOneWidget);
  });

  _forBothStyles('More marks the book finished and starts it over', (
    tester,
    mornye,
  ) async {
    final book = _book();
    final harness = await _pump(tester, mornye: mornye, book: book);

    await tester.tap(find.byType(HeaderMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as finished'));
    await tester.pumpAndSettle();
    for (final part in book.parts) {
      expect(harness.store.items[book.partMediaId(part.index)]!.finished, true);
    }
    expect(find.widgetWithText(HeaderFilledButton, 'Listen again'), findsOne);
    expect(find.textContaining('Played'), findsNWidgets(3));

    await tester.tap(find.byType(HeaderMoreButton));
    await tester.pumpAndSettle();
    expect(find.text('Mark as not finished'), findsOneWidget);
    await tester.tap(find.text('Start over'));
    await tester.pumpAndSettle();
    expect(find.text('Start this book over?'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppDialogAction, 'Start over'));
    await tester.pumpAndSettle();
    expect(harness.store.items.values.where((p) => p.finished), isEmpty);
    expect(harness.played.single.index, 0);
    expect(find.widgetWithText(HeaderFilledButton, 'Start'), findsOne);
  });
}
