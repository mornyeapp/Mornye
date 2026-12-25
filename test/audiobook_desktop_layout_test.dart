import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/audiobooks/audiobook_screen.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/radio/media_wall.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/spoken/spoken_rows.dart' show SpokenRow;
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

class _NoDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Progress kept in memory.
class _Store extends MediaProgressStore {
  _Store(this.items) : super.withDatabase(_NoDatabase());

  final Map<String, MediaProgress> items;
  final _changes = ValueNotifier<int>(0);

  @override
  ValueListenable<int> get revision => _changes;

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
}

class _Books extends AudiobooksNotifier {
  _Books(this.initial);

  final AudiobooksState initial;

  @override
  AudiobooksState build() => initial;

  @override
  Future<void> rescan({String? folderId}) async {}
}

final _folder = AudiobookFolder(
  id: 'bookfolder:one',
  kind: AudiobookFolderKind.localPath,
  location: '/storage/books',
  name: 'Books',
  addedAt: DateTime(2026),
);

const _root = '/storage/books/Novel';

final _book = Audiobook(
  id: audiobookIdFor(_root),
  folderId: _folder.id,
  rootSource: _root,
  title: 'Novel',
  author: 'Writer',
  parts: [
    for (var i = 0; i < 3; i++)
      AudiobookPart(
        index: i,
        source: '$_root/${i + 1}.mp3',
        title: 'Part ${i + 1}',
        duration: const Duration(minutes: 30),
      ),
  ],
  addedAt: DateTime(2026),
);

/// The second file is half heard, so the book shows under Continue.
Map<String, MediaProgress> _progress() => {
  _book.partMediaId(1): MediaProgress(
    mediaId: _book.partMediaId(1),
    kind: MediaKind.book,
    collectionId: _book.id,
    position: const Duration(minutes: 15),
    duration: const Duration(minutes: 30),
    finished: false,
    updatedAt: DateTime(2026, 11),
  ),
};

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  bool mornye = true,
  AudiobooksState? state,
  Set<String> missing = const {},
  int? playingPart,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(const AppSettings()),
        ),
        audiobooksProvider.overrideWith(
          () => _Books(
            state ??
                AudiobooksState(
                  isLoaded: true,
                  folders: [_folder],
                  books: [_book],
                ),
          ),
        ),
        audiobookProgressStoreProvider.overrideWithValue(_Store(_progress())),
        audiobookPlayerProvider.overrideWithValue(
          (items, {required index, position}) async {},
        ),
        audiobookPartChaptersProvider.overrideWithValue(
          (book, partIndex) async => const [],
        ),
        audiobookSourceExistsProvider.overrideWithValue(
          (source) async => !missing.contains(source),
        ),
        audiobookBookmarksProvider.overrideWith((ref, id) async => const []),
        playerUiEnabledProvider.overrideWithValue(true),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(
            playingPart == null
                ? null
                : MediaItem(
                    id: _book.partMediaId(playingPart),
                    title: 'Part',
                    extras: {
                      'kind': MediaKind.book.name,
                      'collectionId': _book.id,
                    },
                  ),
          ),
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
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _rowOf(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(DesktopMediaRow));

void main() {
  group('Mornye computer', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() => debugDesktopPlatformOverride = null);

    testWidgets('chapters are album page rows with no card', (tester) async {
      await _pump(tester, AudiobookScreen(bookId: _book.id), playingPart: 0);

      expect(find.byType(TrackCard), findsNothing);
      expect(find.byType(DesktopMediaRow), findsNWidgets(3));
      expect(
        tester.getSize(_rowOf('Part 3')).height,
        DesktopMediaRowLayout.height,
      );
      expect(tester.widget<Text>(find.text('Part 3')).style?.fontSize, 13);
      expect(
        find.descendant(
          of: _rowOf('Part 1'),
          matching: find.byType(DesktopMediaSpeaker),
        ),
        findsOne,
      );
      expect(find.text('3'), findsOne);
      expect(find.text('15 min left'), findsOne);
      expect(find.byType(DesktopMediaProgress), findsOne);
    });

    testWidgets('missing files are a line with a Rescan capsule', (
      tester,
    ) async {
      await _pump(
        tester,
        AudiobookScreen(bookId: _book.id),
        missing: {'$_root/2.mp3'},
      );
      expect(find.byType(SettingsInfoCard), findsNothing);
      expect(find.widgetWithText(NetworkDesktopCapsule, 'Rescan'), findsOne);
      expect(find.text('File missing'), findsOne);
    });

    testWidgets('an empty library is a gray line', (tester) async {
      await _pump(
        tester,
        const AudiobooksView(),
        state: AudiobooksState(isLoaded: true),
      );
      expect(find.byType(EmptyState), findsNothing);
      expect(find.byType(NetworkDesktopNote), findsOne);
    });
  });

  for (final mornye in [false, true]) {
    group('${mornye ? 'Mornye' : 'Material'} computer wall', () {
      setUp(() => debugDesktopPlatformOverride = true);
      tearDown(() => debugDesktopPlatformOverride = null);

      Audiobook book(String title, String author) => Audiobook(
        id: audiobookIdFor('/storage/books/$title'),
        folderId: _folder.id,
        rootSource: '/storage/books/$title',
        title: title,
        author: author,
        parts: [
          AudiobookPart(
            index: 0,
            source: '/storage/books/$title/1.mp3',
            title: 'Part',
            duration: const Duration(hours: 2),
          ),
        ],
        addedAt: DateTime(2026, 2),
      );
      final state = AudiobooksState(
        isLoaded: true,
        folders: [_folder],
        books: [
          book('Harbour', 'Other'),
          book('Lantern', 'other'),
          _book,
          book('Nameless', ''),
        ],
      );
      List<String> shown(WidgetTester tester) => [
        for (final cover in tester.widgetList<AudiobookCover>(
          find.byType(AudiobookCover),
        ))
          cover.book.title,
      ];
      Finder inColumn(String label) => find.descendant(
        of: find.byKey(const ValueKey('media-wall-column')),
        matching: find.text(label),
      );
      const page = Scaffold(body: AudiobooksView());

      testWidgets('leads with the book to go on with', (tester) async {
        await _pump(tester, page, mornye: mornye, state: state);
        expect(shown(tester).first, 'Novel');
        expect(shown(tester), hasLength(4));
        // Three files of half an hour, less what is heard of the second.
        expect(find.text('1 h 15 min left'), findsOneWidget);
        final covers = find.byType(AudiobookCover);
        expect(
          tester.getSize(covers.first).width,
          greaterThan(tester.getSize(covers.last).width * 2),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('the column narrows to the started books or an author', (
        tester,
      ) async {
        await _pump(tester, page, mornye: mornye, state: state);
        await tester.tap(inColumn('Continue'));
        await tester.pumpAndSettle();
        expect(shown(tester), ['Novel']);
        // Two spellings are one author; no name makes no row.
        await tester.tap(inColumn('Other'));
        await tester.pumpAndSettle();
        expect(shown(tester), ['Harbour', 'Lantern']);
        await tester.tap(inColumn('All books'));
        await tester.pumpAndSettle();
        expect(shown(tester), hasLength(4));
      });

      testWidgets('shows what is left and Play under the pointer, and opens '
          'the book on a click', (tester) async {
        await _pump(tester, page, mornye: mornye, state: state);
        final tile = find.byType(MediaWallTile).at(1);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(tile));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: tile, matching: find.text('2 h')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tile, matching: findByTooltip('Start')),
          findsOneWidget,
        );
        await tester.tapAt(tester.getTopLeft(tile) + const Offset(40, 30));
        await tester.pumpAndSettle();
        expect(find.byType(AudiobookScreen), findsOneWidget);
      });
    });
  }

  testWidgets('a phone keeps its cards', (tester) async {
    await _pump(tester, AudiobookScreen(bookId: _book.id));
    expect(find.byType(TrackCard), findsNWidgets(3));
    expect(find.byType(DesktopMediaRow), findsNothing);
  });

  testWidgets('Material on a computer has rows of its own', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(tester, AudiobookScreen(bookId: _book.id), mornye: false);
    expect(find.byType(SpokenRow), findsNWidgets(3));
    expect(find.byType(TrackCard), findsNothing);
    expect(find.byType(DesktopMediaRow), findsNothing);
  });
}
