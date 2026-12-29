import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/audiobooks/audiobook_folders_screen.dart';
import 'package:mornye/screens/audiobooks/audiobook_network_folder_screen.dart';
import 'package:mornye/screens/audiobooks/audiobook_screen.dart';
import 'package:mornye/screens/audiobooks/audiobooks_screen.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/audiobooks/audiobook_add_folder.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart';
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
  final _changes = ValueNotifier<int>(0);
  int batchReads = 0;

  /// How long the started books take to come.
  Duration wait = Duration.zero;

  @override
  ValueListenable<int> get revision => _changes;

  void put(
    Audiobook book,
    int part, {
    required Duration position,
    bool finished = false,
    required DateTime at,
  }) {
    final id = book.partMediaId(part);
    items[id] = MediaProgress(
      mediaId: id,
      kind: MediaKind.book,
      collectionId: book.id,
      position: position,
      duration: book.parts[part].duration ?? Duration.zero,
      finished: finished,
      updatedAt: at,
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
  ) async {
    batchReads++;
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    return {for (final id in collectionIds) id: await forCollection(id)};
  }
}

/// The audiobooks notifier without a database or scanner: it serves a set
/// state and records what the screens ask of it.
class _Books extends AudiobooksNotifier {
  _Books(this.initial);

  final AudiobooksState initial;
  final added = <AudiobookPickedFolder>[];
  final removed = <String>[];
  final rescans = <String?>[];

  @override
  AudiobooksState build() => initial;

  void scan(AudiobookScanProgress progress) =>
      state = state.copyWith(scan: progress);

  void publish(List<Audiobook> books) => state = state.copyWith(books: books);

  @override
  Future<AudiobookFolder> addFolder({
    required AudiobookFolderKind kind,
    required String location,
    String? name,
    String? bookmark,
    bool scan = true,
  }) async {
    added.add((kind: kind, location: location, name: name, bookmark: bookmark));
    final folder = AudiobookFolder.create(
      kind: kind,
      location: location,
      name: name,
      bookmark: bookmark,
    );
    state = state.copyWith(
      folders: [...state.folders, folder],
      scan: AudiobookScanProgress(folderId: folder.id, running: true),
    );
    return folder;
  }

  @override
  Future<void> removeFolder(String id) async {
    removed.add(id);
    state = state.copyWith(
      folders: [
        for (final folder in state.folders)
          if (folder.id != id) folder,
      ],
    );
  }

  @override
  Future<void> rescan({String? folderId}) async => rescans.add(folderId);
}

/// One saved server with a folder of books inside.
class _Network extends NetworkStorageService {
  _Network() : super(read: () async => null, write: (_) async {});

  static const server = NetworkConnection(
    id: 'nas1',
    name: 'Home server',
    protocol: NetworkProtocol.webdav,
    address: 'https://nas.example.com/dav',
  );
  final listed = <String>[];

  /// Holds the next answers back.
  Completer<void>? hold;

  @override
  Future<List<NetworkConnection>> connections() async => const [server];

  @override
  Future<List<NetworkEntry>> list(
    NetworkConnection c, [
    String path = '',
  ]) async {
    listed.add(path);
    await hold?.future;
    return switch (path) {
      '' => const [
        NetworkEntry('Audiobooks', 'Audiobooks', directory: true),
        NetworkEntry('song.mp3', 'song.mp3'),
      ],
      _ => const [NetworkEntry('Audiobooks/Novel', 'Novel', directory: true)],
    };
  }
}

final _folder = AudiobookFolder(
  id: 'bookfolder:one',
  kind: AudiobookFolderKind.localPath,
  location: '/storage/books',
  name: 'Books',
  addedAt: DateTime(2026),
);

Audiobook _book(
  String title, {
  String author = 'Writer',
  int parts = 2,
  DateTime? added,
}) {
  final root = '/storage/books/$title';
  return Audiobook(
    id: audiobookIdFor(root),
    folderId: _folder.id,
    rootSource: root,
    title: title,
    author: author,
    parts: [
      for (var i = 0; i < parts; i++)
        AudiobookPart(
          index: i,
          source: '$root/${i + 1}.mp3',
          title: 'Part ${i + 1}',
          duration: const Duration(minutes: 30),
        ),
    ],
    addedAt: added ?? DateTime(2026, 1, 1),
  );
}

typedef _Played = ({List<PlayableMedia> items, int index, Duration? position});

class _Harness {
  _Harness(this.books, this.played, this.network, this.pagesRead);

  final _Books books;
  final List<_Played> played;
  final _Network network;

  /// The books whose bookmarks were asked for, as only their page does.
  final List<String> pagesRead;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  required bool mornye,
  required AudiobooksState state,
  void Function(_Store store)? progress,
  Widget home = const AudiobooksScreen(),
  AudiobookPickedFolder? picked,
  Size size = const Size(390, 844),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final books = _Books(state);
  final store = _Store();
  progress?.call(store);
  final played = <_Played>[];
  final network = _Network();
  final pagesRead = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(const AppSettings()),
        ),
        audiobooksProvider.overrideWith(() => books),
        audiobookProgressStoreProvider.overrideWithValue(store),
        audiobookBookmarksProvider.overrideWith((ref, id) async {
          pagesRead.add(id);
          return const [];
        }),
        audiobookPlayerProvider.overrideWithValue((
          items, {
          required index,
          position,
        }) async {
          played.add((items: items, index: index, position: position));
        }),
        audiobookDevicePickerProvider.overrideWithValue((_) async => picked),
        audiobookNetworkStorageProvider.overrideWithValue(network),
        playerUiEnabledProvider.overrideWithValue(true),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        playbackPlayingProvider.overrideWith((ref) => false),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  return _Harness(books, played, network, pagesRead);
}

/// Lets sheets and pages move without waiting for a skeleton's shimmer,
/// which never settles.
Future<void> _step(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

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
  _forBothStyles('first use explains a folder and adds one from the device', (
    tester,
    mornye,
  ) async {
    final harness = await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(isLoaded: true),
      picked: (
        kind: AudiobookFolderKind.localPath,
        location: '/storage/books',
        name: null,
        bookmark: null,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add your audiobooks'), findsOneWidget);
    expect(find.textContaining('each single file, is one book'), findsOne);
    expect(find.textContaining('apart from your music Library'), findsOne);

    await tester.tap(find.text('Add a folder'));
    await tester.pumpAndSettle();
    expect(find.text('On this device'), findsOneWidget);
    expect(find.text('On network storage'), findsOneWidget);

    await tester.tap(find.text('On this device'));
    await _step(tester);

    expect(harness.books.added, hasLength(1));
    expect(harness.books.added.single.kind, AudiobookFolderKind.localPath);
    expect(harness.books.added.single.location, '/storage/books');
    // The scan starts at once and says so without a dialog.
    expect(find.text('Looking for books'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
  });

  _forBothStyles('a folder on network storage is browsed and added', (
    tester,
    mornye,
  ) async {
    final harness = await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(isLoaded: true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('On network storage'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Home server'));
    await tester.pumpAndSettle();
    // Files are not folders, so the song is left out.
    expect(find.text('song.mp3'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('audiobook-network-folder:Audiobooks')),
    );
    await tester.pumpAndSettle();
    expect(harness.network.listed, ['', 'Audiobooks']);
    expect(find.text('Novel'), findsOneWidget);

    await tester.tap(find.text('Use this folder'));
    await _step(tester);

    final added = harness.books.added.single;
    expect(added.kind, AudiobookFolderKind.network);
    expect(added.location, NetworkStorageService.source('nas1', 'Audiobooks'));
    expect(added.name, 'Audiobooks');
  });

  _forBothStyles('going back up a server shows the folders at once', (
    tester,
    mornye,
  ) async {
    final harness = await _pump(
      tester,
      mornye: mornye,
      home: const AudiobookNetworkFolderScreen(),
      state: AudiobooksState(isLoaded: true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audiobooks'));
    await tester.pumpAndSettle();
    expect(find.text('Novel'), findsOneWidget);

    // The server is slow to answer again.
    final hold = harness.network.hold = Completer<void>();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Novel'), findsNothing);
    expect(find.text('Audiobooks'), findsWidgets);
    expect(harness.network.listed, ['', 'Audiobooks', '']);
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('Audiobooks'), findsWidgets);
  });

  _forBothStyles('books show their progress and Continue resumes a book', (
    tester,
    mornye,
  ) async {
    final started = _book('Started', added: DateTime(2026, 3, 1));
    final finished = _book('Heard', added: DateTime(2026, 2, 1));
    final fresh = _book('Fresh', added: DateTime(2026, 1, 1));
    final harness = await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [started, finished, fresh],
      ),
      progress: (store) {
        store.put(
          started,
          0,
          position: const Duration(minutes: 30),
          finished: true,
          at: DateTime(2026, 11, 1),
        );
        store.put(
          started,
          1,
          position: const Duration(minutes: 10),
          at: DateTime(2026, 11, 2),
        );
        for (final part in [0, 1]) {
          store.put(
            finished,
            part,
            position: const Duration(minutes: 30),
            finished: true,
            at: DateTime(2026, 10, 1),
          );
        }
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('All books'), findsOneWidget);
    // 40 of 60 minutes heard: 20 minutes left, two thirds of the line.
    expect(find.textContaining('20 min left'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('67% listened')), findsWidgets);
    expect(find.text('Finished'), findsOneWidget);
    for (final title in ['Started', 'Heard', 'Fresh']) {
      expect(find.text(title), findsWidgets);
    }

    // The Continue row is the first "Started" on the page.
    await tester.tap(find.text('Started').first);
    await tester.pumpAndSettle();
    expect(harness.played, hasLength(1));
    final play = harness.played.single;
    // The first file is finished, so listening goes on in the second.
    expect(play.index, 1);
    expect(play.position, isNull);
    expect(play.items.first.kind, MediaKind.book);
    expect(play.items.first.collectionId, started.id);
  });

  _forBothStyles('sort from More reorders the grid', (tester, mornye) async {
    await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [
          _book('Bravo', author: 'Zed', added: DateTime(2026, 3, 1)),
          _book('Alpha', author: 'Young', added: DateTime(2026, 1, 1)),
          _book('Charlie', author: 'Xavier', added: DateTime(2026, 2, 1)),
        ],
      ),
    );
    await tester.pumpAndSettle();

    List<String> order() {
      final positions = {
        for (final title in ['Alpha', 'Bravo', 'Charlie'])
          // Under the cover, which spells the title too.
          title: tester.getTopLeft(find.text(title).last),
      };
      return positions.keys.toList()..sort((a, b) {
        final byRow = positions[a]!.dy.compareTo(positions[b]!.dy);
        return byRow != 0
            ? byRow
            : positions[a]!.dx.compareTo(positions[b]!.dx);
      });
    }

    // Recently added first.
    expect(order(), ['Bravo', 'Charlie', 'Alpha']);

    Future<void> sortBy(String label) async {
      await tester.tap(findByTooltip('Show menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await sortBy('Title');
    expect(order(), ['Alpha', 'Bravo', 'Charlie']);
    await sortBy('Author');
    expect(order(), ['Charlie', 'Alpha', 'Bravo']);
  });

  _forBothStyles('a search field filters many books by title and author', (
    tester,
    mornye,
  ) async {
    final harness = await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [
          for (var i = 0; i < 13; i++) _book('Book $i', author: 'Writer $i'),
          _book('Odd one', author: 'Someone Else'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'someone');
    await tester.pumpAndSettle();
    expect(find.text('Odd one'), findsWidgets);
    expect(find.text('Book 1'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nothing like it');
    await tester.pumpAndSettle();
    expect(find.text('No books match your search'), findsOneWidget);

    // A shelf that gets short keeps the field until its text is cleared.
    harness.books.publish([_book('Odd one'), _book('Book 1')]);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Book 1'), findsWidgets);
    expect(find.byType(TextField), findsNothing);
  });

  _forBothStyles('the books wait for the ones to go on with', (
    tester,
    mornye,
  ) async {
    final book = _book('Novel');
    await _pump(
      tester,
      mornye: mornye,
      progress: (store) => store
        ..wait = const Duration(milliseconds: 100)
        ..put(
          book,
          0,
          position: const Duration(minutes: 10),
          at: DateTime(2026, 11, 3),
        ),
      state: AudiobooksState(isLoaded: true, folders: [_folder], books: [book]),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Novel'), findsNothing);
    await _step(tester);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('All books'), findsOneWidget);
  });

  _forBothStyles('a press on a book reads what its page shows', (
    tester,
    mornye,
  ) async {
    final book = _book('Novel');
    final harness = await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(isLoaded: true, folders: [_folder], books: [book]),
    );
    await tester.pumpAndSettle();
    expect(harness.pagesRead, isEmpty);
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(ValueKey('audiobook:${book.id}'))),
    );
    await tester.pump(kPressTimeout + const Duration(milliseconds: 20));
    expect(harness.pagesRead, [book.id]);
    await finger.up();
    await _step(tester);
    expect(find.byType(AudiobookScreen), findsOneWidget);
    expect(harness.pagesRead, [book.id]);
  });

  testWidgets('the line of a scan opens its room above the books', (
    tester,
  ) async {
    final book = _book('Novel');
    final harness = await _pump(
      tester,
      mornye: false,
      state: AudiobooksState(isLoaded: true, folders: [_folder], books: [book]),
    );
    await tester.pumpAndSettle();
    double top() =>
        tester.getTopLeft(find.byKey(ValueKey('audiobook:${book.id}'))).dy;
    final before = top();
    harness.books.scan(
      const AudiobookScanProgress(
        folderId: 'bookfolder:one',
        found: 40,
        read: 12,
        total: 40,
        running: true,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(top(), closeTo(before, 12));
    await tester.pumpAndSettle();
    expect(top(), greaterThan(before + 20));
  });

  _forBothStyles('the scan shows a quiet progress line', (
    tester,
    mornye,
  ) async {
    final book = _book('Novel');
    late _Store store;
    final harness = await _pump(
      tester,
      mornye: mornye,
      progress: (value) => store = value,
      state: AudiobooksState(isLoaded: true, folders: [_folder], books: [book]),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Reading'), findsNothing);

    harness.books.scan(
      const AudiobookScanProgress(
        folderId: 'bookfolder:one',
        found: 40,
        read: 12,
        total: 40,
        running: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Reading 12 of 40'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);

    // Reporting each file updates the line without replacing the grid or
    // querying Continue again until the scanner publishes actual books.
    final tile = find.byKey(ValueKey('audiobook:${book.id}'));
    final first = tester.widget(tile);
    final reads = store.batchReads;
    var replacements = 0;
    for (var read = 13; read <= 20; read++) {
      harness.books.scan(
        AudiobookScanProgress(
          folderId: book.folderId,
          found: 40,
          read: read,
          total: 40,
          running: true,
        ),
      );
      await tester.pumpAndSettle();
      if (!identical(tester.widget(tile), first)) replacements++;
    }
    expect(find.text('Reading 20 of 40'), findsOneWidget);
    expect((replacements, store.batchReads - reads), (0, 0));

    harness.books.publish([book.copyWith(title: 'Revised title')]);
    await tester.pumpAndSettle();
    expect(find.text('Revised title'), findsWidgets);
    expect(store.batchReads, reads + 1);

    harness.books.scan(AudiobookScanProgress.idle);
    await tester.pumpAndSettle();
    expect(find.text('Reading 20 of 40'), findsNothing);
    expect(store.batchReads, reads + 1);
  });

  _forBothStyles('a book in the grid answers a press on a phone', (
    tester,
    mornye,
  ) async {
    await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [_book('Novel')],
      ),
    );
    await tester.pumpAndSettle();
    final title = find.text('Novel').last;
    final width = tester.getRect(title).width;
    final gesture = await tester.startGesture(tester.getCenter(title));
    await tester.pump(kPressTimeout);
    // Frame by frame, as a screen draws: in a scroll view the press
    // deepens after its first frames, which one long pump skips.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final pressed = tester.getRect(title).width / width;
    final inked = find.ancestor(of: title, matching: find.byType(InkWell));
    if (mornye) {
      // Mornye keeps its plain tile.
      expect(pressed, 1);
      expect(inked, findsNothing);
    } else {
      expect(pressed, lessThan(1));
      expect(inked, findsOneWidget);
    }
    await gesture.up();
    await _step(tester);
    // The tap still opens the book.
    expect(find.byType(AudiobookScreen), findsOneWidget);
  });

  _forBothStyles('More rescans and opens the folders page', (
    tester,
    mornye,
  ) async {
    final harness = await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [_book('Novel')],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(findByTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rescan'));
    await tester.pumpAndSettle();
    expect(harness.books.rescans, [null]);

    await tester.tap(findByTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audiobook folders'));
    await tester.pumpAndSettle();
    expect(find.text('Books'), findsOneWidget);
    expect(find.textContaining('1 book'), findsOneWidget);
  });

  _forBothStyles('only the scanning folder rebuilds as files are read', (
    tester,
    mornye,
  ) async {
    final other = AudiobookFolder.create(
      kind: AudiobookFolderKind.localPath,
      location: '/storage/more',
      name: 'More books',
    );
    final harness = await _pump(
      tester,
      mornye: mornye,
      home: const AudiobookFoldersScreen(),
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder, other],
        books: [_book('Novel')],
        failures: {_folder.id: AudiobookScanFailure.failed},
      ),
    );
    await tester.pumpAndSettle();
    final first = find.widgetWithText(SettingsItem, _folder.name);
    final before = tester.widget<SettingsItem>(first);
    expect(before.subtitle, contains('1 book'));
    harness.books.scan(
      AudiobookScanProgress(
        folderId: other.id,
        running: true,
        read: 3,
        total: 8,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Reading 3 of 8'), findsOneWidget);
    expect(tester.widget<SettingsItem>(first), same(before));
    await tester.tap(find.text('Retry'), warnIfMissed: false);
    expect(harness.books.rescans, isEmpty);

    harness.books.publish([_book('Novel'), _book('Story')]);
    harness.books.scan(AudiobookScanProgress.idle);
    await tester.pumpAndSettle();
    expect(tester.widget<SettingsItem>(first).subtitle, contains('2 books'));
    expect(find.textContaining('Reading 3 of 8'), findsNothing);
    await tester.tap(find.text('Retry'));
    expect(harness.books.rescans, [_folder.id]);
  });

  _forBothStyles('the folders page confirms a removal and keeps the files', (
    tester,
    mornye,
  ) async {
    final harness = await _pump(
      tester,
      mornye: mornye,
      home: const AudiobookFoldersScreen(),
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [_book('Novel'), _book('Story')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('/storage/books'), findsOneWidget);
    expect(find.textContaining('2 books'), findsOneWidget);
    expect(find.text('Add another folder'), findsOneWidget);

    await tester.tap(findByTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove this folder?'), findsOneWidget);
    expect(find.textContaining('files themselves are not deleted'), findsOne);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(harness.books.removed, isEmpty);

    await tester.tap(findByTooltip('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppDialogAction, 'Remove'));
    await tester.pumpAndSettle();
    expect(harness.books.removed, ['bookfolder:one']);
  });

  _forBothStyles('the folders page is a plain list on a computer', (
    tester,
    mornye,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final harness = await _pump(
      tester,
      mornye: mornye,
      home: const AudiobookFoldersScreen(),
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [_book('Novel')],
        failures: const {'bookfolder:one': AudiobookScanFailure.failed},
      ),
    );
    await tester.pumpAndSettle();
    if (!mornye) {
      expect(find.byType(DesktopPlainRow), findsNothing);
      expect(find.byType(SettingsGroup), findsWidgets);
      return;
    }
    // Rows on the window: no group card and no Add row.
    expect(find.byType(SettingsGroup), findsNothing);
    expect(find.text('Add another folder'), findsNothing);
    final row = find.byType(DesktopPlainRow);
    expect(row, findsOneWidget);
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    expect(tester.widget<Text>(find.text('Books')).style?.fontSize, 13);
    expect(
      tester
          .widget<Text>(find.textContaining('/storage/books'))
          .style
          ?.fontSize,
      11,
    );
    expect(findByTooltip('Add a folder'), findsOneWidget);
    await tester.tap(find.widgetWithText(NetworkDesktopCapsule, 'Retry'));
    await tester.pumpAndSettle();
    expect(harness.books.rescans, ['bookfolder:one']);
    await tester.tap(findByTooltip('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppDialogAction, 'Remove'));
    await tester.pumpAndSettle();
    expect(harness.books.removed, ['bookfolder:one']);
  });

  _forBothStyles('a folder that cannot be read offers a retry', (
    tester,
    mornye,
  ) async {
    final harness = await _pump(
      tester,
      mornye: mornye,
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [_book('Novel')],
        failures: const {'bookfolder:one': AudiobookScanFailure.unavailable},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("1 folder can't be read"), findsOneWidget);

    await tester.tap(find.text("1 folder can't be read"));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Check that the storage is connected'),
      findsOne,
    );
    expect(find.text('Choose again'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(harness.books.rescans, ['bookfolder:one']);
  });

  testWidgets('inside the Library pager the page keeps its actions in More', (
    tester,
  ) async {
    await _pump(
      tester,
      mornye: false,
      home: const Scaffold(body: AudiobooksView(showHeader: false)),
      state: AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [_book('Novel')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Audiobooks'), findsNothing);
    expect(find.text('1 book'), findsOneWidget);
    // A phone sets the count under the headings' 24 and ends More on the
    // page margin.
    expect(tester.getTopLeft(find.text('1 book')).dx, 24);
    expect(tester.getTopRight(findByTooltip('Show menu')).dx, 390 - 16);

    await tester.tap(findByTooltip('Show menu'));
    await tester.pumpAndSettle();
    expect(find.text('Add a folder'), findsOneWidget);
    expect(find.text('Sort'), findsOneWidget);
  });

  // One sheet from the first question to the folder, with Back in between.
  for (final fromMenu in [true, false]) {
    testWidgets('adding a folder stays in one sheet, started from '
        '${fromMenu ? 'More' : 'the page'}', (tester) async {
      final harness = await _pump(
        tester,
        mornye: false,
        home: fromMenu
            ? const Scaffold(body: AudiobooksView(showHeader: false))
            : const AudiobooksScreen(),
        state: AudiobooksState(
          isLoaded: true,
          folders: [if (fromMenu) _folder],
          books: [if (fromMenu) _book('Novel')],
        ),
      );
      await tester.pumpAndSettle();
      if (fromMenu) {
        await tester.tap(findByTooltip('Show menu'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Add a folder'));
      await tester.pumpAndSettle();
      expect(openSurfaces(), 1);
      expect(backButton(), fromMenu ? findsOne : findsNothing);

      // The system's picker is left without a folder: the places stay.
      await tester.tap(find.text('On this device'));
      await tester.pumpAndSettle();
      expect(find.text('On network storage'), findsOne);
      expect(harness.books.added, isEmpty);

      await tester.tap(find.text('On network storage'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home server'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('audiobook-network-folder:Audiobooks')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Novel').hitTestable(), findsOne);
      expect(openSurfaces(), 1);

      // Back goes up the folders and the servers to the two places.
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('nas.example.com/'), findsOne);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Home server'), findsOne);
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('On this device').hitTestable(), findsOne);
      if (fromMenu) {
        await tester.tap(backButton());
        await tester.pumpAndSettle();
        expect(find.text('Rescan').hitTestable(), findsOne);
        await tester.tap(find.text('Add a folder'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('On network storage'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home server'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this folder'));
      await _step(tester);
      expect(openSurfaces(), 0);
      expect(harness.books.added.single.kind, AudiobookFolderKind.network);
    });
  }

  for (final (label, home, row) in [
    ('folders', const AudiobookFoldersScreen(), 'Add another folder'),
    ('servers', const AudiobookNetworkFolderScreen(), 'Home server'),
  ]) {
    testWidgets('a 1440 dp Material computer starts the $label group where '
        'the Settings pages start theirs', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _pump(
        tester,
        mornye: false,
        home: home,
        size: const Size(1440, 900),
        state: AudiobooksState(isLoaded: true, folders: [_folder]),
      );
      await tester.pumpAndSettle();
      // The page pads its content by the 80 dp wide inset; the group adds
      // only its own 16, not the inset again.
      final surface = tester.getRect(
        find
            .ancestor(of: find.text(row), matching: find.byType(Material))
            .first,
      );
      expect((surface.left, surface.right), (96, 1344));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tablet takes the phone look and sets Continue in two '
      'columns', (tester) async {
    final books = [
      for (final title in ['First', 'Second', 'Third']) _book(title, parts: 1),
    ];
    await _pump(
      tester,
      mornye: false,
      home: const Scaffold(body: AudiobooksView(showHeader: false)),
      size: const Size(1000, 1200),
      state: AudiobooksState(isLoaded: true, folders: [_folder], books: books),
      progress: (store) {
        for (final (index, book) in books.indexed) {
          store.put(
            book,
            0,
            position: const Duration(minutes: 10),
            at: DateTime(2026, 11, 3 - index),
          );
        }
      },
    );
    await tester.pumpAndSettle();
    // The count and More stand as on a phone.
    expect(tester.getTopLeft(find.text('3 books')).dx, 24);
    // The page's More comes before the rows' own.
    expect(tester.getTopRight(findByTooltip('Show menu').first).dx, 1000 - 16);
    // Down the first column, then the second.
    Rect row(String title) => tester.getRect(
      find
          .ancestor(of: find.text(title).first, matching: find.byType(Material))
          .first,
    );
    final first = row('First');
    final second = row('Second');
    final third = row('Third');
    expect(second.left, first.left);
    expect(second.top, greaterThan(first.top));
    expect(third.top, first.top);
    expect(third.left, greaterThan(first.center.dx));
    // A book without a cover shows its title on a colour, or only a glyph
    // beside its title in a row.
    Finder jacket(String title) => find.byWidgetPredicate(
      (widget) => widget is AudiobookTitleCover && widget.book.title == title,
    );
    expect(jacket('First'), findsNWidgets(2));
    expect(
      find.descendant(of: jacket('First'), matching: find.text('First')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  test('the outline lists files, or the chapters inside a file', () {
    final book = _book('Novel');
    final rows = audiobookOutline(book, [
      const [],
      const [
        MediaChapter(title: 'Opening', start: Duration.zero),
        MediaChapter(title: 'Middle', start: Duration(minutes: 10)),
      ],
    ]);
    expect([for (final row in rows) row.number], [1, 2, 3]);
    expect(rows[0].isChapter, isFalse);
    expect(rows[0].length, const Duration(minutes: 30));
    expect(rows[1].partIndex, 1);
    expect(rows[1].length, const Duration(minutes: 10));
    // The last chapter runs to the end of its file.
    expect(rows[2].length, const Duration(minutes: 20));
  });
}
