import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/missing_song_files_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';

class _Controller extends MusicPlayerController {
  List<String> enqueued = [];
  bool insertedNext = false;

  @override
  Future<void> enqueueLibraryItems(
    List<UnifiedLibraryItem> items, {
    bool playNext = false,
  }) async {
    enqueued = items.map((item) => item.id).toList();
    insertedNext = playNext;
  }
}

class _Collections extends LibraryCollectionsNotifier {
  final toggled = <List<String>>[];

  @override
  LibraryCollectionsState build() => LibraryCollectionsState();

  @override
  Future<({bool removed, int count})> toggleLovedTracks(
    Iterable<Track> tracks,
  ) async {
    toggled.add([for (final track in tracks) track.name]);
    final removed = tracks.every(state.isLoved);
    state = LibraryCollectionsState(
      loved: [
        if (!removed)
          for (final track in tracks)
            CollectionTrackEntry(
              key: trackCollectionKey(track),
              track: track,
              addedAt: DateTime(2026),
            ),
      ],
    );
    return (removed: removed, count: tracks.length);
  }
}

void main() {
  testWidgets(
    'external playback keeps playlist actions without queue controls',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerUiEnabledProvider.overrideWithValue(false)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: LibrarySelectionPlaybackActions(
                items: const [],
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Play next'), findsNothing);
      expect(find.text('Add to queue'), findsNothing);
      expect(find.text('Add to playlist'), findsOneWidget);
    },
  );

  testWidgets('a selection offers its songs without a file again', (
    tester,
  ) async {
    final asked = <List<String>>[];
    List<UnifiedLibraryItem> items(List<String> paths) => [
      for (final path in paths)
        UnifiedLibraryItem.fromLocalLibrary(
          LocalLibraryItem(
            id: path,
            trackName: path,
            artistName: 'Artist',
            albumName: 'Album',
            filePath: path,
            scannedAt: DateTime(2026),
          ),
        ),
    ];
    Widget bar(List<String> paths) => ProviderScope(
      overrides: [
        playerUiEnabledProvider.overrideWithValue(false),
        missingSongFileCheckProvider.overrideWithValue((paths) async {
          asked.add(paths);
          return {
            for (final path in paths)
              if (path.contains('gone')) path,
          };
        }),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LibrarySelectionPlaybackActions(
            items: items(paths),
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpWidget(bar(['here-1']));
    await tester.pumpAndSettle();
    expect(find.textContaining('Download again'), findsNothing);
    await tester.pumpWidget(bar(['here-1', 'gone-1', 'gone-2']));
    await tester.pumpAndSettle();
    expect(find.text('Download again (2)'), findsOneWidget);
    // Songs already looked at are not looked at again.
    expect(asked, [
      ['here-1'],
      ['gone-1', 'gone-2'],
    ]);
    await tester.pumpWidget(bar(['here-1', 'gone-2']));
    await tester.pumpAndSettle();
    expect(find.text('Download again (1)'), findsOneWidget);
    expect(asked, hasLength(2));
  });

  testWidgets('the songs of a selection are loved in one go', (tester) async {
    final collections = _Collections();
    var closed = 0;
    late BuildContext menuContext;
    late WidgetRef menuRef;
    final items = [
      for (final id in ['one', 'two'])
        UnifiedLibraryItem.fromLocalLibrary(
          LocalLibraryItem(
            id: id,
            trackName: id,
            artistName: 'Artist',
            albumName: 'Album',
            filePath: '/music/$id.flac',
            scannedAt: DateTime(2026),
          ),
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerUiEnabledProvider.overrideWithValue(false),
          libraryCollectionsProvider.overrideWith(() => collections),
          missingSongFileCheckProvider.overrideWithValue((_) async => {}),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                menuContext = context;
                menuRef = ref;
                return LibrarySelectionPlaybackActions(
                  items: items,
                  onClose: () => closed++,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Loved'));
    await tester.pumpAndSettle();
    expect(collections.toggled.single, ['one', 'two']);
    expect(closed, 1);
    // Once all of them are loved the button takes them out.
    expect(find.text('Remove from Loved'), findsOneWidget);

    // The menu of the same songs offers it as well.
    final loved = libraryTrackMenuGroups(
      menuContext,
      menuRef,
      items: items,
      onDone: () => closed++,
    ).expand((group) => group).where((row) => row.label.contains('Loved'));
    expect(loved.single.label, 'Remove from Loved');
    loved.single.onSelected!();
    await tester.pumpAndSettle();
    expect(collections.toggled, hasLength(2));
    expect(find.text('Add to Loved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    for (final size in [const Size(390, 844), const Size(844, 390)]) {
      testWidgets('batch playback preserves selection order ($mornye, $size)', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = _Controller();
        var closed = false;
        final items = [
          for (final id in ['second', 'first'])
            UnifiedLibraryItem.fromLocalLibrary(
              LocalLibraryItem(
                id: id,
                trackName: id,
                artistName: 'Artist',
                albumName: 'Album',
                filePath: 'content://library/$id.flac',
                scannedAt: DateTime(2026),
              ),
            ),
        ];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              musicPlayerControllerProvider.overrideWithValue(controller),
            ],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: LibraryTrackSelectionBar(
                    selectedCount: 2,
                    allSelected: true,
                    onClose: () => closed = true,
                    onToggleSelectAll: () {},
                    bottomPadding: 0,
                    onReEnrich: (_) {},
                    onConvert: () {},
                    onReplayGain: ({required remove}) {},
                    onDelete: () {},
                    playbackActions: LibrarySelectionPlaybackActions(
                      items: items,
                      onClose: () => closed = true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // The bar groups the file actions behind its More button.
        expect(find.text('Edit Metadata'), findsNothing);
        await tester.tap(find.text('Play next'));
        await tester.pumpAndSettle();
        expect(controller.enqueued, items.map((item) => item.id));
        expect(controller.insertedNext, isTrue);
        expect(closed, isTrue);
        expect(find.text('Playing next'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
