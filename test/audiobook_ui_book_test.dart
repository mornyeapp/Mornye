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
import 'package:mornye/widgets/audiobooks/book_line.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart' show backButton, openSurfaces;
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
  final speeds = <String, double?>{};
  final _changes = ValueNotifier<int>(0);

  @override
  ValueListenable<int> get revision => _changes;

  @override
  Future<double?> speedFor(String collectionId) async => speeds[collectionId];

  @override
  Future<void> setSpeed(String collectionId, double? speed) async =>
      speeds[collectionId] = speed;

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

class _Player extends MusicPlayerController {
  final seeks = <Duration>[];
  final toggles = <bool>[];
  int skips = 0;

  final paused = <({int index, Duration position})>[];

  @override
  Future<void> skipForward() async => skips++;

  @override
  Future<void> loadPaused(
    List<PlayableMedia> items, {
    required int index,
    required Duration position,
  }) async => paused.add((index: index, position: position));

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  Future<void> togglePlayPause(bool isPlaying) async => toggles.add(isPlaying);
}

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
  _Harness(this.books, this.store, this.player, this.played);

  final _Books books;
  final _Store store;
  final _Player player;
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
  Size size = const Size(390, 1600),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final books = _Books(AudiobooksState(isLoaded: true, books: [book]), [
    ...bookmarks,
  ]);
  final store = _Store();
  progress?.call(store);
  final player = _Player();
  final played = <_Played>[];
  final item = playingPart == null
      ? null
      : MediaItem(
          id: book.partMediaId(playingPart),
          title: book.parts[playingPart].title,
          duration: book.parts[playingPart].duration,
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
        musicPlayerControllerProvider.overrideWithValue(player),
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
  return _Harness(books, store, player, played);
}

/// The row of the chapter or bookmark list holding [text].
Finder _row(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(TrackCard)).first;

/// Two chapters and an unnamed third inside a file of an hour.
const _chapters = [
  MediaChapter(title: 'Opening', start: Duration.zero),
  MediaChapter(title: 'Middle', start: Duration(minutes: 20)),
  MediaChapter(title: '', start: Duration(minutes: 40)),
];

void main() {
  group('Mornye', _mornyeTests);
  group('Material', _materialTests);
}

void _mornyeTests() {
  testWidgets('a book of many files lists each file as a chapter', (
    tester,
  ) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: true,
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

  testWidgets('a book of one file lists the chapters inside it', (
    tester,
  ) async {
    final book = _book(parts: 1);
    final harness = await _pump(
      tester,
      mornye: true,
      book: book,
      chapters: _chapters,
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

  testWidgets('the chapter playing now is marked and a bookmark is added', (
    tester,
  ) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: true,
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

  testWidgets('bookmarks play, take a note and can be deleted', (tester) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: true,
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

  testWidgets('More marks the book finished and starts it over', (
    tester,
  ) async {
    final book = _book();
    final harness = await _pump(tester, mornye: true, book: book);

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

/// A label of the page, such as a tool's or Play's.
Finder _label(String label) => find.bySemanticsLabel(label);

void _materialTests() {
  testWidgets('a book opens with the time it takes, its line and its files', (
    tester,
  ) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: false,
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

    expect(find.text('Writer, read by Reader'), findsOne);
    expect(find.text('50 min'), findsOne);
    expect(find.text('left'), findsOne);
    expect(find.text('Chapter 2 of 3'), findsOne);
    expect(find.text('1 h 30 min in all'), findsOne);
    expect(find.text('You stopped here · 20 min left'), findsOne);
    expect(find.text('File missing'), findsOne);
    expect(
      find.textContaining("Some files of this book can't be found"),
      findsOne,
    );
    // One chapter heard is not worth a fold.
    expect(find.text('Part 1'), findsOne);
    expect(find.textContaining('Chapters 1 to'), findsNothing);

    // Play goes on where listening stopped.
    await tester.tap(find.byType(HeroMainButton));
    await tester.pumpAndSettle();
    expect(harness.played.single.index, 1);
    expect(harness.played.single.position, isNull);

    // A file already heard starts again, and a missing one does not play.
    await tester.tap(find.text('Part 1'));
    await tester.pumpAndSettle();
    expect(harness.played.last.index, 0);
    expect(harness.played.last.position, Duration.zero);
    await tester.tap(find.text('Part 3'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(harness.played, hasLength(2));
  });

  testWidgets('a chapter inside a file plays from its start', (tester) async {
    final book = _book(parts: 1);
    final harness = await _pump(
      tester,
      mornye: false,
      book: book,
      chapters: _chapters,
    );

    expect(find.text('1 h'), findsOne);
    expect(find.text('long'), findsOne);
    expect(find.text('3 chapters'), findsOne);
    // A chapter without a title is named by its number.
    expect(find.text('Chapter 3'), findsOne);

    await tester.tap(find.text('Middle'));
    await tester.pumpAndSettle();
    expect(harness.played.single.index, 0);
    expect(harness.played.single.position, const Duration(minutes: 20));

    // The player reads a zero start as "resume", so the file's place is set
    // to zero first.
    await tester.tap(find.text('Opening'));
    await tester.pumpAndSettle();
    expect(harness.store.saved.last.position, Duration.zero);
    expect(harness.played.last.position, Duration.zero);
  });

  testWidgets('chapters heard fold into one row', (tester) async {
    final book = _book(parts: 1);
    await _pump(
      tester,
      mornye: false,
      book: book,
      chapters: _chapters,
      progress: (store) =>
          store.put(book, 0, position: const Duration(minutes: 45)),
    );

    expect(find.text('Chapters 1 to 2'), findsOne);
    expect(find.text('Played · 40 min'), findsOne);
    expect(find.text('Opening'), findsNothing);
    expect(find.text('Chapter 3 of 3'), findsOne);

    await tester.tap(find.text('Chapters 1 to 2'));
    await tester.pumpAndSettle();
    expect(find.text('Opening'), findsOne);
    expect(find.text('Middle'), findsOne);

    await tester.tap(find.text('Chapters 1 to 2'));
    await tester.pumpAndSettle();
    expect(find.text('Opening'), findsNothing);
  });

  testWidgets('the line moves a book that waits without playing it', (
    tester,
  ) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: false,
      book: book,
      progress: (store) =>
          store.put(book, 0, position: const Duration(minutes: 10)),
    );
    final line = tester.getRect(find.byType(BookLine));
    await tester.tapAt(Offset(line.left + line.width / 2, line.center.dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(harness.played, isEmpty);
    expect(harness.store.saved.single.mediaId, book.partMediaId(1));
    expect(harness.store.saved.single.position.inSeconds, closeTo(15 * 60, 1));
    expect(find.text('45 min'), findsOne);

    // The way back stands there for a while.
    await tester.tap(find.text('Back to 10:00'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(harness.store.saved.last.mediaId, book.partMediaId(0));
    expect(harness.store.saved.last.position, const Duration(minutes: 10));
    expect(find.text('Back to 10:00'), findsNothing);
    expect(harness.played, isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('turning a tablet shows the line as it was', (tester) async {
    await _pump(
      tester,
      mornye: false,
      book: _book(),
      size: const Size(800, 1280),
    );
    final upright = tester.element(find.byType(BookLine));

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pump();
    final line = find.byType(BookLine);
    expect(tester.element(line), isNot(upright));
    expect(tester.widget<BookLine>(line).opens, isFalse);
    await tester.pumpAndSettle();
  });

  testWidgets('the way back goes away by itself', (tester) async {
    final book = _book();
    await _pump(
      tester,
      mornye: false,
      book: book,
      progress: (store) =>
          store.put(book, 0, position: const Duration(minutes: 10)),
    );
    await tester.tapAt(tester.getCenter(find.byType(BookLine)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Back to 10:00'), findsOne);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Back to 10:00'), findsNothing);
    expect(find.text('Chapter 2 of 3'), findsOne);
  });

  testWidgets('the line seeks in the file the player has', (tester) async {
    final book = _book(parts: 1);
    final harness = await _pump(
      tester,
      mornye: false,
      book: book,
      chapters: _chapters,
      playingPart: 0,
      position: const Duration(minutes: 5),
    );
    await tester.tapAt(tester.getCenter(find.byType(BookLine)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(harness.player.seeks.single.inSeconds, closeTo(30 * 60, 1));
    expect(harness.player.toggles, isEmpty);
    expect(harness.played, isEmpty);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('a paused book moves into another file without a sound', (
    tester,
  ) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: false,
      book: book,
      playingPart: 0,
      position: const Duration(minutes: 5),
    );
    await tester.tapAt(tester.getCenter(find.byType(BookLine)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(harness.played, isEmpty);
    final loaded = harness.player.paused.single;
    expect(loaded.index, 1);
    expect(loaded.position.inSeconds, closeTo(15 * 60, 1));
    // The place is kept too, for the next start of the app.
    expect(harness.store.saved.single.mediaId, book.partMediaId(1));
    expect(harness.store.saved.single.position, loaded.position);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('a bookmark is added once for a place', (tester) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: false,
      book: book,
      playingPart: 1,
      position: const Duration(minutes: 5),
    );
    // The file that plays is the player, and counts its own time.
    expect(find.byKey(const ValueKey('row-player-play-pause')), findsOne);
    expect(find.text('25 min left'), findsOne);
    await tester.tap(find.byKey(const ValueKey('row-player-skip-true')));
    await tester.pump();
    expect(harness.player.skips, 1);

    await tester.tap(find.byKey(const ValueKey('audiobook-add-bookmark')));
    await tester.pumpAndSettle();
    final added = harness.books.bookmarks.single;
    expect(added.partIndex, 1);
    expect(added.position, const Duration(minutes: 5));
    expect(find.text('Bookmark added'), findsOne);
    // The next message waits for this one to leave.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('audiobook-add-bookmark')));
    await tester.pumpAndSettle();
    expect(harness.books.bookmarks, hasLength(1));
    expect(find.text('Already marked here'), findsOne);
  });

  testWidgets('bookmarks play, take a note and can be deleted', (tester) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: false,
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
    Future<void> openTab() async {
      await tester.tap(find.text('Bookmarks'));
      await tester.pumpAndSettle();
    }

    expect(find.text('Big reveal'), findsNothing);
    await openTab();
    expect(find.text('Big reveal'), findsOne);
    expect(find.text('Part 2 · 5:00'), findsOne);
    expect(find.text('1:30'), findsOne);

    // Playing one leads back to the chapters.
    await tester.tap(find.text('Big reveal'));
    await tester.pumpAndSettle();
    expect(harness.played.single.index, 1);
    expect(harness.played.single.position, const Duration(minutes: 5));
    expect(find.text('Big reveal'), findsNothing);

    await openTab();
    await tester.tap(findByTooltip('Show menu').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit note'));
    await tester.pumpAndSettle();
    // The note is the menu's next page, and Back is the menu again.
    expect(openSurfaces(), 1);
    await tester.tap(backButton());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Where it turns');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(openSurfaces(), 0);
    expect(find.text('Where it turns'), findsOne);

    await tester.tap(findByTooltip('Show menu').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete bookmark'));
    await tester.pumpAndSettle();
    expect(harness.books.bookmarks.map((b) => b.id), ['early']);
    expect(find.text('Bookmark deleted'), findsOne);
  });

  testWidgets('More marks the book finished and starts it over', (
    tester,
  ) async {
    final book = _book();
    final harness = await _pump(tester, mornye: false, book: book);
    expect(_label('Start'), findsWidgets);

    await tester.tap(find.byType(HeaderMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as finished'));
    await tester.pumpAndSettle();
    for (final part in book.parts) {
      expect(harness.store.items[book.partMediaId(part.index)]!.finished, true);
    }
    expect(_label('Listen again'), findsWidgets);
    expect(find.text('Finished'), findsOne);
    expect(find.text('long'), findsOne);

    await tester.tap(find.byType(HeaderMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start over'));
    await tester.pumpAndSettle();
    expect(openSurfaces(), 1);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Mark as not finished').hitTestable(), findsOne);
    expect(harness.played, isEmpty);
    await tester.tap(find.text('Start over'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Start over'));
    await tester.pumpAndSettle();
    expect(openSurfaces(), 0);
    expect(harness.store.items.values.where((p) => p.finished), isEmpty);
    expect(harness.played.single.index, 0);
  });

  testWidgets('speed is kept for the book and counts its time', (tester) async {
    final book = _book();
    final harness = await _pump(
      tester,
      mornye: false,
      book: book,
      progress: (store) => store.speeds[book.id] = 1.5,
    );
    expect(find.text('1 h'), findsOne);

    await tester.tap(find.byKey(const ValueKey('audiobook-speed')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2x').last);
    await tester.pumpAndSettle();
    expect(harness.store.speeds[book.id], 2);
  });
}
