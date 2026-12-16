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
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'support/fixed_settings.dart';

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

    testWidgets('Continue rows carry a 34 pt cover', (tester) async {
      await _pump(tester, const AudiobooksView());
      expect(find.byType(TrackCard), findsNothing);
      final row = _rowOf('Novel').first;
      expect(tester.getSize(row).height, DesktopMediaRowLayout.coverHeight);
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

  testWidgets('a phone keeps its cards', (tester) async {
    await _pump(tester, AudiobookScreen(bookId: _book.id));
    expect(find.byType(TrackCard), findsNWidgets(3));
    expect(find.byType(DesktopMediaRow), findsNothing);
  });

  testWidgets('Material on a computer keeps its cards', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(tester, AudiobookScreen(bookId: _book.id), mornye: false);
    expect(find.byType(TrackCard), findsNWidgets(3));
    expect(find.byType(DesktopMediaRow), findsNothing);
  });
}
