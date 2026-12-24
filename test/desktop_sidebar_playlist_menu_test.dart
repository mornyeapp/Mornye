import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenu;
import 'package:mornye/widgets/desktop/desktop_sidebar_playlist_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _song(String name) => Track(
  id: name,
  name: name,
  artistName: 'An artist',
  albumName: 'An album',
  duration: 180,
);

final _playlist = UserPlaylistCollection(
  id: 'mix',
  name: 'Road trip',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  tracks: [
    for (final name in ['Second song', 'First song'])
      CollectionTrackEntry(
        key: name,
        track: _song(name),
        addedAt: DateTime(2026),
      ),
  ],
);

class _Collections extends LibraryCollectionsNotifier {
  final deleted = <String>[];
  (String, String)? _renamed;

  @override
  LibraryCollectionsState build() =>
      LibraryCollectionsState(isLoaded: true, playlists: [_playlist]);

  @override
  Future<void> ensurePlaylistLoaded(String playlistId) async {}

  @override
  Future<void> renamePlaylist(String playlistId, String newName) async {
    _renamed = (playlistId, newName);
  }

  @override
  Future<int> deletePlaylists(Iterable<String> playlistIds) async {
    deleted.addAll(playlistIds);
    return deleted.length;
  }
}

class _Sorts extends CollectionTrackSorts {
  _Sorts(this.sorts);

  final Map<String, CollectionTrackSort> sorts;

  @override
  Map<String, CollectionTrackSort> build() => sorts;
}

class _Playback extends PlaybackController {
  final played = <(List<String>, int)>[];

  @override
  PlaybackState build() => const PlaybackState();

  @override
  Future<void> playTrackList(
    List<Track> tracks, {
    int startIndex = 0,
    String? startPath,
  }) async =>
      played.add(([for (final track in tracks) track.name], startIndex));

  /// The songs that have a file.
  final files = <String>{};

  @override
  Future<List<String?>> resolveTrackFilePaths(
    List<Track> tracks, {
    bool Function()? isCancelled,
  }) async => [
    for (final track in tracks)
      files.contains(track.name) ? '/music/${track.name}.flac' : null,
  ];
}

class _Player implements MusicPlayerController {
  final shuffles = <bool>[];

  @override
  Future<void> setShuffle(bool enabled) async => shuffles.add(enabled);

  final queued = <(List<String>, bool)>[];

  @override
  Future<void> enqueueMedia(
    List<PlayableMedia> media, {
    bool playNext = false,
  }) async => queued.add(([for (final item in media) item.title], playNext));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Collections collections;
  late _Playback playback;
  late _Player player;
  late int opened;
  late int deletions;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    collections = _Collections();
    playback = _Playback();
    player = _Player();
    opened = 0;
    deletions = 0;
  });

  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> open(
    WidgetTester tester, {
    Map<String, CollectionTrackSort> sorts = const {},
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryCollectionsProvider.overrideWith(() => collections),
          collectionTrackSortsProvider.overrideWith(() => _Sorts(sorts)),
          playbackProvider.overrideWith(() => playback),
          musicPlayerControllerProvider.overrideWithValue(player),
          playerUiEnabledProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showSidebarPlaylistMenu(
                  context,
                  ref,
                  _playlist,
                  const Offset(200, 200),
                  onOpen: () => opened++,
                  onDeleted: () => deletions++,
                ),
                child: const Text('menu'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('menu'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String row) async {
    await tester.tap(
      find.descendant(of: find.byType(CompactMenu), matching: find.text(row)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Play starts the playlist in its saved order, unshuffled', (
    tester,
  ) async {
    await open(tester);
    await choose(tester, 'Play');
    expect(playback.played.single.$1, ['Second song', 'First song']);
    expect(playback.played.single.$2, 0);
    expect(player.shuffles, [false]);
  });

  testWidgets('Play follows the order the playlist page is sorted by', (
    tester,
  ) async {
    await open(
      tester,
      sorts: {playlistTrackSortKey('mix'): CollectionTrackSort.title},
    );
    await choose(tester, 'Play');
    expect(playback.played.single.$1, ['First song', 'Second song']);
  });

  testWidgets('Shuffle starts a song and then turns shuffle on', (
    tester,
  ) async {
    await open(tester);
    await choose(tester, 'Shuffle');
    expect(playback.played.single.$1, hasLength(2));
    expect(player.shuffles, [true]);
  });

  testWidgets('Add to queue skips songs without a file and says so', (
    tester,
  ) async {
    await open(tester);
    playback.files.add('First song');
    await choose(tester, 'Add to queue');
    expect(player.queued.single.$1, ['First song']);
    expect(player.queued.single.$2, isFalse);
    expect(
      find.text('Added to queue. 1 song without a file was skipped'),
      findsOneWidget,
    );
  });

  testWidgets('Play next with no file at all queues nothing', (tester) async {
    await open(tester);
    await choose(tester, 'Play next');
    expect(player.queued.single.$1, isEmpty);
    expect(find.text('None of these songs has a file to play'), findsOneWidget);
  });

  testWidgets('Rename survives the sidebar closing under the dialog', (
    tester,
  ) async {
    await open(tester);
    final page = ModalRoute.of(tester.element(find.text('menu')))!;
    await choose(tester, 'Rename playlist');
    page.navigator!.replace(
      oldRoute: page,
      newRoute: MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await tester.pumpAndSettle();
    expect(find.text('menu', skipOffstage: false), findsNothing);
    await tester.enterText(find.byType(EditableText), '  Evening  ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(collections._renamed, ('mix', 'Evening'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Delete asks first and then tells the sidebar', (tester) async {
    await open(tester);
    await choose(tester, 'Delete playlist');
    expect(find.text('Delete 1 playlist?'), findsOneWidget);
    expect(collections.deleted, isEmpty);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(collections.deleted, ['mix']);
    expect(deletions, 1);
    expect(opened, 0);
    expect(tester.takeException(), isNull);
  });
}
