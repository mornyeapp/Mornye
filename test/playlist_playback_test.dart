import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/preview_button.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/destructive_selection_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'support/app_icon_finder.dart';
import 'support/fixed_settings.dart';
import 'support/selection_actions.dart';
import 'support/tooltip_finder.dart';

final _tracks = [
  for (final name in ['First', 'Unavailable', 'Selected', 'Last'])
    Track(
      id: name,
      name: name,
      artistName: 'Artist',
      albumName: 'Album',
      duration: 180,
    ),
];

class _Settings extends SettingsNotifier {
  _Settings({this.includeLocal = false});

  final bool includeLocal;

  @override
  AppSettings build() =>
      AppSettings(playerMode: 'internal', localLibraryEnabled: includeLocal);

  @override
  void setPlayerMode(String mode) => state = state.copyWith(playerMode: mode);
}

/// Starts the song on its own, then queues its neighbours, as the player
/// does. The call ends with the queue, so a test can read it at once.
class _Handler extends Fake implements MusicPlayerHandler {
  _Handler(this.player);

  final _Player player;

  @override
  Future<void> playWithQueue(
    PlayableMedia song,
    PlaybackQueueLoader load,
  ) async {
    await player.playAll([song]);
    final queue = await load(Completer<void>().future);
    if (queue == null || !identical(player.queue.single, song)) return;
    await player.playAll(queue.items, initialIndex: queue.index);
  }
}

class _Player extends MusicPlayerController {
  int initializations = 0;
  List<PlayableMedia> queue = [];
  int? index;
  bool? shuffle;
  bool? insertedNext;

  @override
  Future<void> enqueueMedia(
    List<PlayableMedia> media, {
    bool playNext = false,
  }) async {
    queue = media;
    insertedNext = playNext;
  }

  @override
  Future<MusicPlayerHandler?> ensureInitialized() async {
    initializations++;
    return _Handler(this);
  }

  @override
  Future<void> setShuffle(bool enabled) async => shuffle = enabled;

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async {
    queue = items;
    index = initialIndex;
  }
}

class _Playback extends PlaybackController {
  _Playback({super.openExternal});

  final List<List<String>> resolvedRequests = [];

  /// Holds back the lookups of the tracks named in it.
  final Map<String, Completer<void>> held = {};
  final Map<String, String?> paths = {
    'First': 'content://library/first',
    'Selected': 'content://library/selected',
    'Last': 'content://library/last',
  };

  @override
  Future<List<String?>> resolveTrackFilePaths(List<Track> tracks) async {
    final names = tracks.map((track) => track.id).toList();
    resolvedRequests.add(names);
    await held[names.join(' ')]?.future;
    return [for (final track in tracks) paths[track.id]];
  }
}

/// Records where a played list starts instead of playing it.
class _RecordingPlayback extends _Playback {
  final List<int> started = [];

  @override
  Future<void> playTrackList(
    List<Track> tracks, {
    int startIndex = 0,
    String? startPath,
  }) async => started.add(startIndex);
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [
      UserPlaylistCollection(
        id: 'playlist',
        name: 'Playlist',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: [
          for (final track in _tracks)
            CollectionTrackEntry(
              key: track.id,
              track: track,
              addedAt: DateTime(2026),
            ),
        ],
      ),
    ],
  );

  @override
  Future<void> ensurePlaylistLoaded(String playlistId) async {}
}

/// Two songs with no file: only the first carries a preview link.
class _PreviewCollections extends _Collections {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [
      UserPlaylistCollection(
        id: 'playlist',
        name: 'Playlist',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: [
          for (final (name, link) in [
            ('Sampled', 'https://example.test/sample.m4a'),
            ('Silent', null),
          ])
            CollectionTrackEntry(
              key: name,
              track: Track(
                id: name,
                name: name,
                artistName: 'Artist',
                albumName: 'Album',
                duration: 180,
                previewUrl: link,
              ),
              addedAt: DateTime(2026),
            ),
        ],
      ),
    ],
  );
}

class _LocalCollections extends _Collections {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [
      UserPlaylistCollection(
        id: 'playlist',
        name: 'Local playlist',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: [
          for (var i = 0; i < 620; i++)
            CollectionTrackEntry(
              key: 'local:$i',
              track: Track(
                id: 'local_$i',
                name: 'Local song $i',
                artistName: 'Local artist',
                albumName: 'Local album',
                source: 'local',
                duration: 180,
              ),
              addedAt: DateTime(2026).add(Duration(seconds: i)),
            ),
        ],
      ),
    ],
  );
}

class _EmptyCollections extends _Collections {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [
      UserPlaylistCollection(
        id: 'playlist',
        name: 'Playlist',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: const [],
      ),
    ],
  );
}

/// How reading the songs of [_UnloadedCollections] goes: it waits for
/// [reply], then fails while [fail] holds.
class _PlaylistRead {
  final reply = Completer<void>();
  bool fail = true;
  int loads = 0;
}

/// A playlist whose songs are not read yet.
class _UnloadedCollections extends _Collections {
  _UnloadedCollections(this._read);
  final _PlaylistRead _read;

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [
      UserPlaylistCollection(
        id: 'playlist',
        name: 'Playlist',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: const [],
        tracksLoaded: false,
        trackKeys: {for (final track in _tracks) track.id},
      ),
    ],
  );

  @override
  Future<void> ensurePlaylistLoaded(String playlistId) async {
    _read.loads++;
    await _read.reply.future;
    if (_read.fail) throw StateError('unreadable');
    state = super.build();
  }
}

class _RemovalCollections extends _Collections {
  _RemovalCollections(this._record);
  final void Function(String, List<String>) _record;

  @override
  LibraryCollectionsState build() {
    final initial = super.build();
    final tracks = initial.playlists.single.tracks;
    return initial.copyWith(wishlist: tracks, loved: tracks);
  }

  Future<int> _remove(String kind, Iterable<String> keys) async {
    final selected = keys.toSet();
    _record(kind, selected.toList());
    List<CollectionTrackEntry> keep(List<CollectionTrackEntry> entries) =>
        entries.where((entry) => !selected.contains(entry.key)).toList();
    state = switch (kind) {
      'wishlist' => state.copyWith(wishlist: keep(state.wishlist)),
      'loved' => state.copyWith(loved: keep(state.loved)),
      _ => state.copyWith(
        playlists: [
          state.playlists.single.copyWith(
            tracks: keep(state.playlists.single.tracks),
          ),
        ],
      ),
    };
    return selected.length;
  }

  @override
  Future<int> removeWishlistTracks(Iterable<String> keys) =>
      _remove('wishlist', keys);

  @override
  Future<int> removeLovedTracks(Iterable<String> keys) =>
      _remove('loved', keys);

  @override
  Future<int> removeTracksFromPlaylist(String id, Iterable<String> keys) =>
      _remove('playlist', keys);
}

class _Library extends LocalLibraryNotifier {
  _Library({this.matches = const {}});

  final Map<String, LocalLibraryItem> matches;
  final removedFiles = <String>[];

  @override
  LocalLibraryState build() => LocalLibraryState();

  @override
  Future<List<LocalLibraryItem?>> findExistingBatchAsync(
    List<LocalLibraryBatchLookupRequest> requests,
  ) async => [for (final request in requests) matches[request.trackName]];

  @override
  Future<void> removePhysicalFiles(Iterable<String> paths) async {
    removedFiles.addAll(paths);
  }
}

class _History extends DownloadHistoryNotifier {
  final removedFiles = <String>[];
  final deletionCompleted = Completer<void>();

  @override
  DownloadHistoryState build() => DownloadHistoryState();

  @override
  Future<void> removePhysicalFiles(Iterable<String> paths) async {
    removedFiles.addAll(paths);
    deletionCompleted.complete();
  }
}

Widget _selectionApp({
  required bool mornye,
  required _Player player,
  required _Playback playback,
  _Collections? collections,
  _Library? library,
  _History? history,
  bool internalPlayer = true,
  bool includeLocal = false,
}) => ProviderScope(
  overrides: [
    settingsProvider.overrideWith(() => _Settings(includeLocal: includeLocal)),
    playerUiEnabledProvider.overrideWithValue(internalPlayer),
    musicPlayerControllerProvider.overrideWithValue(player),
    playbackProvider.overrideWith(() => playback),
    libraryCollectionsProvider.overrideWith(
      () => collections ?? _Collections(),
    ),
    localLibraryProvider.overrideWith(() => library ?? _Library()),
    downloadHistoryProvider.overrideWith(() => history ?? _History()),
    downloadHistoryVisibleBatchExistsProvider.overrideWith(
      (ref, request) => const {},
    ),
    localLibraryCoverProvider.overrideWith((ref, request) async => null),
    localLibraryFirstCoverProvider.overrideWith((ref, request) async => null),
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const SelectionOverlayHost(
      child: LibraryTracksFolderScreen(
        mode: LibraryTracksFolderMode.playlist,
        playlistId: 'playlist',
      ),
    ),
  ),
);

/// The selection action labelled [label]. The Material phone bar shows its
/// most used actions without a count that repeats its title's, and opens
/// the rest from More.
Future<Finder> _selectionAction(WidgetTester tester, String label) async {
  final button = find.widgetWithText(SelectionActionButton, label);
  if (button.evaluate().isNotEmpty) return button;
  final plain = label.replaceFirst(RegExp(r' \(\d+\)$'), '');
  Finder inBar(String text) => find.descendant(
    of: find.byType(SelectionBottomBar),
    matching: find.text(text),
  );
  for (final text in {label, plain}) {
    if (inBar(text).evaluate().isNotEmpty) return inBar(text);
    // A computer's line short of room names its buttons by tooltips.
    final named = find.descendant(
      of: find.byType(SelectionBottomBar),
      matching: findByTooltip(text),
    );
    if (named.evaluate().isNotEmpty) return named;
  }
  await tester.tap(findByTooltip('More'));
  await tester.pumpAndSettle();
  final row = find.text(label);
  return row.evaluate().isNotEmpty ? row : find.text(plain);
}

Future<void> _selectAllTracks(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('First'));
  if (isDesktopPlatform) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('First'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  } else {
    await tester.longPress(find.text('First'));
  }
  await tester.pumpAndSettle();
  tester
      .widget<SelectionBottomBar>(find.byType(SelectionBottomBar))
      .onToggleSelectAll();
  await tester.pumpAndSettle();
}

class _DownloadSelection extends DownloadQueueNotifier {
  _DownloadSelection(this._record);
  final void Function(List<Track>, String) _record;

  @override
  DownloadQueueState build() => const DownloadQueueState();

  @override
  void addMultipleToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    String? playlistName,
    List<int?>? playlistPositions,
  }) => _record(tracks, service);
}

class _DownloadExtensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    extensions: [
      Extension(
        id: 'example',
        name: 'example',
        displayName: 'Example',
        version: '1',
        description: '',
        enabled: true,
        status: 'loaded',
        hasDownloadProvider: true,
      ),
    ],
  );
}

/// The app's English strings under any locale: the app has no right-to-left
/// language, so the mirrored layout test supplies its own.
class _EnglishStrings extends LocalizationsDelegate<AppLocalizations> {
  const _EnglishStrings();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture(lookupAppLocalizations(const Locale('en')));

  @override
  bool shouldReload(_EnglishStrings old) => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mornye in [false, true]) {
    for (final desktop in [false, true]) {
      for (final next in <bool?>[null, true, false]) {
        testWidgets(
          'playlist selection plays or enqueues in order ($mornye, $desktop, $next)',
          (tester) async {
            debugDesktopPlatformOverride = desktop;
            addTearDown(() => debugDesktopPlatformOverride = null);
            tester.view.physicalSize = desktop
                ? const Size(1000, 900)
                : const Size(360, 780);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final player = _Player();
            final playback = _Playback();
            await tester.pumpWidget(
              _selectionApp(mornye: mornye, player: player, playback: playback),
            );
            await _selectAllTracks(tester);
            final action = await _selectionAction(
              tester,
              next == null
                  ? 'Play'
                  : next
                  ? 'Play next'
                  : 'Add to queue',
            );
            await tester.ensureVisible(action);
            await tester.tap(action);
            await tester.pumpAndSettle();

            expect(player.queue.map((item) => item.title), [
              'First',
              'Selected',
              'Last',
            ]);
            expect(player.insertedNext, next);
            if (next == null) expect(player.index, 0);
            expect(find.byType(SelectionBottomBar), findsNothing);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    for (final desktop in [false, true]) {
      testWidgets(
        'playlist queues eligible FLAC selections ($mornye, $desktop)',
        (tester) async {
          debugDesktopPlatformOverride = desktop;
          addTearDown(() => debugDesktopPlatformOverride = null);
          tester.view.physicalSize = desktop
              ? const Size(1000, 900)
              : const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final library = _Library(
            matches: {
              for (final (name, format) in [
                ('First', 'mp3'),
                ('Selected', 'FLAC'),
                ('Last', 'm4a'),
              ])
                name: LocalLibraryItem(
                  id: name,
                  trackName: name,
                  artistName: 'Artist',
                  albumName: 'Album',
                  filePath: 'content://library/$name',
                  scannedAt: DateTime(2026),
                  format: format,
                ),
            },
          );
          final player = _Player();
          await tester.pumpWidget(
            _selectionApp(
              mornye: mornye,
              player: player,
              playback: _Playback(),
              library: library,
              includeLocal: true,
            ),
          );
          await _selectAllTracks(tester);
          final queue = await _selectionAction(tester, 'Queue FLAC (2)');
          expect(queue, findsOneWidget);
          await tester.ensureVisible(queue);
          await tester.tap(queue);
          await tester.pumpAndSettle();
          final l10n = lookupAppLocalizations(const Locale('en'));
          expect(find.text(l10n.queueFlacConfirmMessage(2)), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(find.byType(SelectionBottomBar), findsOneWidget);
          expect(library.removedFiles, isEmpty);
          expect(player.queue, isEmpty);

          if (desktop) {
            tester
                .widget<SelectionBottomBar>(find.byType(SelectionBottomBar))
                .onClose();
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.text('First'));
            final gesture = await tester.startGesture(
              tester.getCenter(find.text('First')),
              kind: PointerDeviceKind.mouse,
              buttons: kSecondaryButton,
            );
            await gesture.up();
            await tester.pumpAndSettle();
            expect(find.text('Queue FLAC (1)'), findsOneWidget);
            await tester.tap(find.text('Queue FLAC (1)'));
            await tester.pumpAndSettle();
            expect(find.text(l10n.queueFlacConfirmMessage(1)), findsOneWidget);
            await tester.tap(find.text('Cancel'));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final removed in [false, true]) {
      testWidgets(
        removed
            ? 'playlist menu ignores a song removed during sync ($mornye)'
            : 'playlist desktop menu acts on its clicked track ($mornye)',
        (tester) async {
          debugDesktopPlatformOverride = true;
          addTearDown(() => debugDesktopPlatformOverride = null);
          tester.view.physicalSize = const Size(1000, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final player = _Player();
          final collections = _RemovalCollections((_, _) {});
          await tester.pumpWidget(
            _selectionApp(
              mornye: mornye,
              player: player,
              playback: _Playback(),
              collections: collections,
            ),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('First'));
          await tester.tap(
            find.text('First'),
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryButton,
          );
          await tester.pumpAndSettle();
          expect(find.text('Add to queue'), findsOneWidget);
          expect(find.text('Delete 1 track'), findsOneWidget);
          expect(find.text('Remove from playlist (1)'), findsOneWidget);
          if (removed) {
            await collections.removeTracksFromPlaylist('playlist', ['First']);
            await tester.pumpAndSettle();
            expect(find.text('First'), findsNothing);
          }
          await tester.tap(find.text('Play next'));
          await tester.pumpAndSettle();
          expect(player.queue.map((item) => item.title), [
            if (!removed) 'First',
          ]);
          if (!removed) expect(player.insertedNext, isTrue);
          expect(find.byType(SelectionBottomBar), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('a desktop playlist row plays a song that is only a file, '
        'not a download ($mornye)', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // No row is in the download history; all but Unavailable have files.
      final playback = _RecordingPlayback();
      await tester.pumpWidget(
        _selectionApp(mornye: mornye, player: _Player(), playback: playback),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Selected'));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Selected')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      // The header's Play, then the menu's.
      expect(find.text('Play'), findsNWidgets(2));
      await tester.tap(find.text('Play').last);
      await tester.pumpAndSettle();
      expect(playback.started, [2]);

      // The first click starts playback. A quick second click keeps it going.
      await tester.tap(find.text('First'), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      expect(playback.started, [2, 0]);
      await tester.tap(find.text('First'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(playback.started, [2, 0]);

      // A song without a file has no Play to offer.
      final unavailable = await tester.startGesture(
        tester.getCenter(find.text('Unavailable')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await unavailable.up();
      await tester.pumpAndSettle();
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Show details'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'playlist file deletion confirms and cleans both indexes ($mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final folder = Directory.systemTemp.createTempSync('playlist-delete-');
        addTearDown(() => folder.delete(recursive: true));
        final files = [
          File('${folder.path}/first.flac'),
          File('${folder.path}/selected.flac'),
        ];
        for (final file in files) {
          file.writeAsBytesSync([1]);
        }
        final playback = _Playback()
          ..paths.addAll({
            'First': files.first.path,
            'Selected': files.last.path,
            'Last': 'network://example/song.flac',
          });
        final library = _Library();
        final history = _History();
        await tester.pumpWidget(
          _selectionApp(
            mornye: mornye,
            player: _Player(),
            playback: playback,
            library: library,
            history: history,
          ),
        );
        await _selectAllTracks(tester);
        // Mornye phones end the selection bar with the full-width delete
        // button; the Material phone bar lists it last in More.
        Future<void> tapDelete() async {
          final delete = mornye
              ? find.widgetWithText(
                  DestructiveSelectionButton,
                  'Delete 2 tracks',
                )
              : await _selectionAction(tester, 'Delete 2 tracks');
          await tester.ensureVisible(delete);
          await tester.tap(delete);
          await tester.pumpAndSettle();
        }

        await tapDelete();
        expect(find.text('Delete'), findsOneWidget);
        expect(
          find.textContaining('Permanently delete 2 audio files'),
          findsOneWidget,
        );
        expect(files.every((file) => file.existsSync()), isTrue);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(library.removedFiles, isEmpty);
        expect(history.removedFiles, isEmpty);

        await tapDelete();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        for (
          var attempt = 0;
          attempt < 100 && !history.deletionCompleted.isCompleted;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        expect(history.deletionCompleted.isCompleted, isTrue);
        expect(files.any((file) => file.existsSync()), isFalse);
        expect(library.removedFiles, files.map((file) => file.path));
        expect(history.removedFiles, files.map((file) => file.path));
        expect(find.byType(SelectionBottomBar), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('playlist queues CUE tracks but never deletes them ($mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final playback = _Playback()..paths.clear();
      playback.paths['First'] = '/album.cue#track01';
      await tester.pumpWidget(
        _selectionApp(mornye: mornye, player: _Player(), playback: playback),
      );
      await _selectAllTracks(tester);
      if (mornye) {
        final next = tester.widget<SelectionActionButton>(
          find.widgetWithText(SelectionActionButton, 'Play next'),
        );
        expect(next.onPressed, isNotNull);
      } else {
        final next = tester.widget<ExpressiveIconButton>(
          find.ancestor(
            of: findByTooltip('Play next'),
            matching: find.byType(ExpressiveIconButton),
          ),
        );
        expect(next.onPressed, isNotNull);
      }
      expect(
        await _selectionAction(tester, 'Remove from playlist (4)'),
        findsOneWidget,
      );
      expect(find.textContaining('Delete '), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('external player hides collection queue controls ($mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _selectionApp(
          mornye: mornye,
          player: _Player(),
          playback: _Playback(),
          internalPlayer: false,
        ),
      );
      await _selectAllTracks(tester);
      expect(find.text('Play next'), findsNothing);
      expect(find.text('Add to queue'), findsNothing);
      expect(find.textContaining('Add to playlist'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('large local playlist renders and scrolls ($mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <CollectionSuggestionsRequest>[];
      final historyBatches = <int>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            libraryCollectionsProvider.overrideWith(_LocalCollections.new),
            collectionSuggestionsProvider.overrideWith((_, request) async {
              requests.add(request);
              return CollectionSuggestions(
                tracks: [_tracks.first],
                related: true,
              );
            }),
            localLibraryProvider.overrideWith(_Library.new),
            downloadHistoryProvider.overrideWith(_History.new),
            downloadHistoryVisibleBatchExistsProvider.overrideWith((
              ref,
              request,
            ) {
              historyBatches.add(request.tracks.length);
              return const {};
            }),
            localLibraryCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
            localLibraryFirstCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LibraryTracksFolderScreen(
              mode: LibraryTracksFolderMode.playlist,
              playlistId: 'playlist',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('620 tracks'), findsOneWidget);
      expect(find.text('Local song 0'), findsOneWidget);
      expect(historyBatches, [64]);
      expect(requests, isEmpty);
      await tester.scrollUntilVisible(
        find.text('Local song 619'),
        1000,
        maxScrolls: 100,
      );
      expect(find.text('Local song 619'), findsOneWidget);
      expect(historyBatches, everyElement(lessThanOrEqualTo(64)));
      expect(historyBatches, contains(44));
      await tester.pumpAndSettle();
      expect(requests.single.tracks.first.name, 'Local song 619');
      await tester.scrollUntilVisible(find.text('First'), 200);
      expect(find.text('First'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Wishlist enqueues one selection without the songs already '
        'downloaded (Mornye: $mornye)', (tester) async {
      tester.view.physicalSize = const Size(800, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final calls = <(List<Track>, String)>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                const AppSettings(
                  playerMode: 'internal',
                  askQualityBeforeDownload: false,
                ),
              ),
            ),
            musicPlayerControllerProvider.overrideWithValue(_Player()),
            playbackProvider.overrideWith(_Playback.new),
            libraryCollectionsProvider.overrideWith(
              () => _RemovalCollections((_, _) {}),
            ),
            extensionProvider.overrideWith(_DownloadExtensions.new),
            downloadQueueProvider.overrideWith(
              () => _DownloadSelection(
                (tracks, service) => calls.add((tracks, service)),
              ),
            ),
            localLibraryProvider.overrideWith(_Library.new),
            downloadHistoryProvider.overrideWith(_History.new),
            downloadHistoryBatchExistsProvider.overrideWith(
              (ref, request) async => {
                historyLookupForTrack(_tracks[2]).lookupKey,
              },
            ),
            downloadHistoryVisibleBatchExistsProvider.overrideWith(
              (ref, request) => const {},
            ),
            localLibraryCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
            localLibraryFirstCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LibraryTracksFolderScreen(
              mode: LibraryTracksFolderMode.wishlist,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Unavailable'));
      await tester.longPress(find.text('Unavailable'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('First'));
      await tester.tap(find.text('First'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Selected'));
      await tester.tap(find.text('Selected'));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(LibraryTracksFolderScreen)),
      );
      await tapSelectionAction(tester, '${l10n.settingsDownload} (3)');
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
      expect(calls.single.$1, [_tracks[0], _tracks[1]]);
      expect(calls.single.$2, 'example');
      expect(findAppIcon(Icons.remove_circle_outline), findsNothing);
      expect(
        find.text(l10n.discographySkippedDownloaded(2, 1)),
        findsOneWidget,
      );
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mode in LibraryTracksFolderMode.values) {
    for (final mornye in [false, true]) {
      testWidgets('empty ${mode.name} names its menu item (Mornye: $mornye)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(400, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(_Settings.new),
              musicPlayerControllerProvider.overrideWithValue(_Player()),
              playbackProvider.overrideWith(_Playback.new),
              libraryCollectionsProvider.overrideWith(_EmptyCollections.new),
              localLibraryProvider.overrideWith(_Library.new),
              downloadHistoryProvider.overrideWith(_History.new),
              localLibraryCoverProvider.overrideWith(
                (ref, request) async => null,
              ),
              localLibraryFirstCoverProvider.overrideWith(
                (ref, request) async => null,
              ),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: LibraryTracksFolderScreen(
                mode: mode,
                playlistId: mode == LibraryTracksFolderMode.playlist
                    ? 'playlist'
                    : null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final action = switch (mode) {
          LibraryTracksFolderMode.wishlist => 'Add to Wishlist',
          LibraryTracksFolderMode.loved => mornye ? 'Favorite' : 'Add to Loved',
          LibraryTracksFolderMode.playlist => 'Add to playlist',
        };
        expect(find.byType(EmptyState), findsOneWidget);
        expect(find.textContaining('Choose $action in'), findsOneWidget);
        expect(find.textContaining('+'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'selection dispatches one ${mode.name} removal (Mornye: $mornye)',
        (tester) async {
          tester.view.physicalSize = const Size(400, 850);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final calls = <(String, List<String>)>[];
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                settingsProvider.overrideWith(_Settings.new),
                musicPlayerControllerProvider.overrideWithValue(_Player()),
                playbackProvider.overrideWith(_Playback.new),
                libraryCollectionsProvider.overrideWith(
                  () => _RemovalCollections(
                    (kind, keys) => calls.add((kind, keys)),
                  ),
                ),
                localLibraryProvider.overrideWith(_Library.new),
                downloadHistoryProvider.overrideWith(_History.new),
                downloadHistoryVisibleBatchExistsProvider.overrideWith(
                  (ref, request) => const {},
                ),
                localLibraryCoverProvider.overrideWith(
                  (ref, request) async => null,
                ),
                localLibraryFirstCoverProvider.overrideWith(
                  (ref, request) async => null,
                ),
              ],
              child: MaterialApp(
                theme: mornye
                    ? MornyeTheme.build(Brightness.dark)
                    : AppTheme.light(),
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: LibraryTracksFolderScreen(
                  mode: mode,
                  playlistId: mode == LibraryTracksFolderMode.playlist
                      ? 'playlist'
                      : null,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('First'));
          await tester.longPress(find.text('First'));
          await tester.pumpAndSettle();
          // Removal names the list it takes songs off, never a folder.
          final bar = tester.widget<SelectionBottomBar>(
            find.byType(SelectionBottomBar),
          );
          expect(
            [
              for (final grid in bar.children.whereType<SelectionActionGrid>())
                for (final action
                    in grid.children.whereType<SelectionActionButton>())
                  action.label,
            ],
            contains(switch (mode) {
              LibraryTracksFolderMode.wishlist => 'Remove from Wishlist (1)',
              LibraryTracksFolderMode.loved => 'Remove from Loved (1)',
              LibraryTracksFolderMode.playlist => 'Remove from playlist (1)',
            }),
          );
          await Scrollable.ensureVisible(
            tester.element(find.text('Unavailable')),
            alignment: 0.15,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Unavailable'));
          await tester.pumpAndSettle();
          // The Material phone bar lists removal in its More sheet.
          if (!mornye) {
            await tester.tap(findByTooltip('More'));
            await tester.pumpAndSettle();
          }
          await tester.tap(findAppIcon(Icons.remove_circle_outline));
          await tester.pumpAndSettle();
          expect(calls, hasLength(1));
          expect(calls.single.$1, mode.name);
          expect(calls.single.$2, ['First', 'Unavailable']);
          expect(find.text('First'), findsNothing);
          expect(find.text('Unavailable'), findsNothing);
          expect(findAppIcon(Icons.remove_circle_outline), findsNothing);
          final l10n = AppLocalizations.of(
            tester.element(find.byType(LibraryTracksFolderScreen)),
          );
          expect(find.text(l10n.collectionRemovedTracks(2)), findsOneWidget);
          expect(find.text('Removed 2 tracks'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final mornye in [false, true]) {
    for (final tapPlays in [false, true]) {
      testWidgets('playlist row queues its neighbors from '
          '${tapPlays ? 'a tap' : 'its Play button'} (Mornye: $mornye)', (
        tester,
      ) async {
        final player = _Player();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(_Settings.new),
              librarySongTapPlaysProvider.overrideWithValue(tapPlays),
              musicPlayerControllerProvider.overrideWithValue(player),
              playbackProvider.overrideWith(_Playback.new),
              libraryCollectionsProvider.overrideWith(_Collections.new),
              localLibraryProvider.overrideWith(_Library.new),
              downloadHistoryProvider.overrideWith(_History.new),
              downloadHistoryVisibleBatchExistsProvider.overrideWith(
                (ref, request) => {
                  for (final track in request.tracks)
                    if (track.spotifyId != 'Unavailable') track.lookupKey,
                },
              ),
              localLibraryCoverProvider.overrideWith(
                (ref, request) async => null,
              ),
              localLibraryFirstCoverProvider.overrideWith(
                (ref, request) async => null,
              ),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const LibraryTracksFolderScreen(
                mode: LibraryTracksFolderMode.playlist,
                playlistId: 'playlist',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final row = find.ancestor(
          of: find.text('Selected'),
          matching: find.byType(TrackCard),
        );
        await tester.scrollUntilVisible(row, 200);
        // The whole row, so the tap lands on its button.
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: row, matching: findByTooltip('Show details')),
          tapPlays ? findsOneWidget : findsNothing,
        );
        await tester.tap(
          tapPlays
              ? find.text('Selected')
              : find.descendant(
                  of: row,
                  matching: findAppIcon(Icons.play_arrow),
                ),
        );
        await tester.pumpAndSettle();

        expect(player.queue.map((item) => item.title), [
          'First',
          'Selected',
          'Last',
        ]);
        expect(player.index, 1);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('playlist header shuffles every song (Mornye: $mornye)', (
      tester,
    ) async {
      // A narrow phone, so Play, Shuffle and Download all must share it.
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final player = _Player();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(player),
            playbackProvider.overrideWith(_Playback.new),
            libraryCollectionsProvider.overrideWith(_Collections.new),
            localLibraryProvider.overrideWith(_Library.new),
            downloadHistoryProvider.overrideWith(_History.new),
            localLibraryCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
            localLibraryFirstCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LibraryTracksFolderScreen(
              mode: LibraryTracksFolderMode.playlist,
              playlistId: 'playlist',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('collection-shuffle')));
      await tester.pumpAndSettle();

      expect(player.shuffle, isTrue);
      // The unresolved song drops out; the rest play from a random one.
      expect(player.queue.map((item) => item.title), [
        'First',
        'Selected',
        'Last',
      ]);
      expect(player.index, inInclusiveRange(0, 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a playlist song with no file offers its preview ($mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(_Player()),
            playbackProvider.overrideWith(() => _Playback()..paths.clear()),
            libraryCollectionsProvider.overrideWith(_PreviewCollections.new),
            localLibraryProvider.overrideWith(_Library.new),
            downloadHistoryProvider.overrideWith(_History.new),
            localLibraryCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
            localLibraryFirstCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: LibraryTracksFolderScreen(
                mode: LibraryTracksFolderMode.playlist,
                playlistId: 'playlist',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Silent'));
      await tester.pumpAndSettle();
      // Only the song that carries a preview link gets the button.
      final button = find.byType(PreviewButton);
      expect(button, findsOneWidget);
      expect(
        tester.getCenter(button).dy,
        closeTo(tester.getCenter(find.text('Sampled')).dy, 24),
      );
      expect(findByTooltip('Play preview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('header shuffle without files keeps shuffle off ($mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final player = _Player();
      final playback = _Playback()..paths.clear();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(player),
            playbackProvider.overrideWith(() => playback),
            libraryCollectionsProvider.overrideWith(_Collections.new),
            localLibraryProvider.overrideWith(_Library.new),
            downloadHistoryProvider.overrideWith(_History.new),
            localLibraryCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
            localLibraryFirstCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: LibraryTracksFolderScreen(
                mode: LibraryTracksFolderMode.playlist,
                playlistId: 'playlist',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('collection-shuffle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(player.shuffle, isNull);
      expect(player.queue, isEmpty);
      expect(find.textContaining('Exception'), findsNothing);
      expect(find.textContaining('Cannot open file'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('playlist loads with a skeleton, fails with Retry ($mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final read = _PlaylistRead();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(_Player()),
            playbackProvider.overrideWith(_Playback.new),
            libraryCollectionsProvider.overrideWith(
              () => _UnloadedCollections(read),
            ),
            localLibraryProvider.overrideWith(_Library.new),
            downloadHistoryProvider.overrideWith(_History.new),
            localLibraryCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
            localLibraryFirstCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LibraryTracksFolderScreen(
              mode: LibraryTracksFolderMode.playlist,
              playlistId: 'playlist',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(TrackListSkeleton), findsOneWidget);
      expect(find.text('Playlist is empty'), findsNothing);

      read.reply.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(TrackListSkeleton), findsNothing);
      expect(find.byType(ErrorCard), findsOneWidget);
      expect(find.text("Could not load this playlist's songs"), findsOneWidget);
      expect(find.text('Playlist is empty'), findsNothing);

      read.fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(read.loads, 2);
      expect(find.byType(ErrorCard), findsNothing);
      expect(find.text('First'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('playlist header mirrors in Arabic (Mornye: $mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(_Player()),
            playbackProvider.overrideWith(_Playback.new),
            libraryCollectionsProvider.overrideWith(_Collections.new),
            localLibraryProvider.overrideWith(_Library.new),
            downloadHistoryProvider.overrideWith(_History.new),
            localLibraryCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
            localLibraryFirstCoverProvider.overrideWith(
              (ref, request) async => null,
            ),
          ],
          child: MaterialApp(
            locale: const Locale('ar'),
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: const [
              _EnglishStrings(),
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: const [Locale('ar')],
            home: const LibraryTracksFolderScreen(
              mode: LibraryTracksFolderMode.playlist,
              playlistId: 'playlist',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final width = tester.view.physicalSize.width;
      // Back sits at the reading start, the right edge in Arabic.
      expect(
        tester.getCenter(findByTooltip('رجوع').first).dx,
        greaterThan(width / 2),
      );
      // Download All, Play and Shuffle run from the right, and only Play
      // carries a label.
      final download = tester.getCenter(
        find.byKey(const ValueKey('collection-download-all')),
      );
      final play = tester.getCenter(find.byType(HeaderFilledButton));
      final shuffle = tester.getCenter(
        find.byKey(const ValueKey('collection-shuffle')),
      );
      expect(download.dx, greaterThan(play.dx));
      expect(play.dx, greaterThan(shuffle.dx));
      expect(tester.takeException(), isNull);
    });
  }

  late ProviderContainer container;
  late _Player player;
  late _Playback playback;
  setUp(() {
    player = _Player();
    playback = _Playback();
    container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        musicPlayerControllerProvider.overrideWithValue(player),
        playbackProvider.overrideWith(() => playback),
      ],
    );
    addTearDown(container.dispose);
  });

  test(
    'starting at the last track does not rotate earlier tracks after it',
    () async {
      await container
          .read(playbackProvider.notifier)
          .playTrackList(_tracks, startIndex: 3);
      expect(player.queue.map((item) => item.title), [
        'First',
        'Selected',
        'Last',
      ]);
      expect(player.index, player.queue.length - 1);
    },
  );

  test(
    'a start file found elsewhere plays when the lookup misses it',
    () async {
      await container
          .read(playbackProvider.notifier)
          .playTrackList(_tracks, startIndex: 1, startPath: '/found.flac');
      expect(player.queue.map((item) => item.title), [
        'First',
        'Unavailable',
        'Selected',
        'Last',
      ]);
      expect(player.queue[1].source, '/found.flac');
      expect(player.index, 1);
    },
  );

  test(
    'single-file and catalog playback keep the genre for Autoplay',
    () async {
      final controller = container.read(playbackProvider.notifier);
      await controller.playLocalPath(
        path: '/jazz.flac',
        title: 'Jazz',
        artist: 'Artist',
        genre: 'Jazz',
      );
      expect(player.queue.single.genre, 'Jazz');

      await controller.playTrackList([
        _tracks.first.copyWith(genre: 'Rock'),
        _tracks.last.copyWith(genre: 'Pop'),
      ]);
      expect(player.queue.map((item) => item.genre), ['Rock', 'Pop']);
    },
  );

  test('a CUE track plays in its place in the track list', () async {
    playback.paths['Unavailable'] = '/album.cue#track02';
    await container
        .read(playbackProvider.notifier)
        .playTrackList(_tracks, startIndex: 2);
    expect(player.queue.map((item) => item.title), [
      'First',
      'Unavailable',
      'Selected',
      'Last',
    ]);
    expect(player.queue[1].source, '/album.cue#track02');
    expect(player.index, 2);
  });

  test('repeated tracks retain the selected occurrence', () async {
    await container.read(playbackProvider.notifier).playTrackList([
      _tracks.first,
      _tracks.last,
      _tracks.first,
      _tracks[2],
    ], startIndex: 2);
    expect(player.queue.map((item) => item.title), [
      'First',
      'Last',
      'First',
      'Selected',
    ]);
    expect(player.index, 2);
  });

  test('unavailable selection starts the next playable track', () async {
    await container
        .read(playbackProvider.notifier)
        .playTrackList(_tracks, startIndex: 1);
    expect(player.queue[player.index!].title, 'Selected');
  });

  test('a list ending in songs without files starts at its top', () async {
    playback.paths
      ..remove('Selected')
      ..remove('Last');
    await container
        .read(playbackProvider.notifier)
        .playTrackList(_tracks, startIndex: 2);
    expect(player.queue.map((item) => item.title), ['First']);
    expect(player.index, 0);
  });

  test('the chosen song plays before the rest of its list is found', () async {
    final rest = playback.held['First Unavailable Selected Last'] =
        Completer<void>();
    final played = container
        .read(playbackProvider.notifier)
        .playTrackList(_tracks, startIndex: 2);
    await pumpEventQueue();
    expect(player.queue.map((item) => item.title), ['Selected']);
    expect(player.index, 0);

    rest.complete();
    await played;
    expect(player.queue.map((item) => item.title), [
      'First',
      'Selected',
      'Last',
    ]);
    expect(player.index, 1);
  });

  test('a slow first tap does not play over a later one', () async {
    final slow = playback.held['First'] = Completer<void>();
    final controller = container.read(playbackProvider.notifier);
    final first = controller.playTrackList(_tracks);
    await pumpEventQueue();
    await controller.playTrackList(_tracks, startIndex: 3);
    slow.complete();
    await first;
    expect(player.queue[player.index!].title, 'Last');
  });

  test('empty playlist leaves existing playback alone', () async {
    await container.read(playbackProvider.notifier).playTrackList([]);
    expect(player.index, isNull);
  });

  test(
    'no playable files reports an error without replacing playback',
    () async {
      playback.paths.clear();
      await expectLater(
        container.read(playbackProvider.notifier).playTrackList(_tracks),
        throwsA(isA<Exception>()),
      );
      expect(player.index, isNull);
    },
  );

  test('external mode opens only the selected available file', () async {
    container.read(settingsProvider.notifier).setPlayerMode('external');
    final calls = <MethodCall>[];
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await container
        .read(playbackProvider.notifier)
        .playTrackList(_tracks, startIndex: 2);
    expect(calls.single.method, 'openContentUri');
    expect(
      calls.single.arguments,
      containsPair('uri', 'content://library/selected'),
    );
    expect(player.index, isNull);
    expect(playback.resolvedRequests, [
      ['Selected'],
    ]);
  });

  test('external mode skips unavailable and CUE candidates lazily', () async {
    container.read(settingsProvider.notifier).setPlayerMode('external');
    playback.paths['Selected'] = '/album.cue#track02';
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await container
        .read(playbackProvider.notifier)
        .playTrackList(_tracks, startIndex: 1);
    expect(playback.resolvedRequests, [
      ['Unavailable'],
      ['Selected'],
      ['Last'],
    ]);
    expect(
      calls.single.arguments,
      containsPair('uri', 'content://library/last'),
    );
  });

  test(
    'external mode opens the selected network fallback without an internal queue',
    () async {
      container.read(settingsProvider.notifier).setPlayerMode('external');
      final opened = <String>[];
      playback = _Playback(openExternal: (source) async => opened.add(source))
        ..paths['Selected'] = 'network://storage/track.flac';
      await container
          .read(playbackProvider.notifier)
          .playTrackList(_tracks, startIndex: 1);
      expect(opened, ['network://storage/track.flac']);
      expect(player.queue, isEmpty);
      expect(player.initializations, 0);
      expect(playback.resolvedRequests, [
        ['Unavailable'],
        ['Selected'],
      ]);
    },
  );

  for (final source in [
    'network://storage/track.flac',
    'network://paired-computer/track.m4a',
  ]) {
    test(
      'external mode respects single and queued playback of $source',
      () async {
        final opened = <String>[];
        playback = _Playback(openExternal: (path) async => opened.add(path));
        container.read(settingsProvider.notifier).setPlayerMode('external');
        final controller = container.read(playbackProvider.notifier);
        await controller.playLocalPath(
          path: source,
          title: 'Song',
          artist: 'Artist',
        );
        await controller.playMediaQueue(
          [
            PlayableMedia(
              id: source,
              source: source,
              title: 'Song',
              artist: 'Artist',
            ),
          ],
          startIndex: 0,
          externalPath: source,
        );
        expect(opened, [source, source]);
        expect(player.queue, isEmpty);
        expect(player.initializations, 0);
      },
    );
  }

  test(
    'external launch failure never falls back to the internal player',
    () async {
      playback = _Playback(
        openExternal: (_) async => throw StateError('no player'),
      );
      container.read(settingsProvider.notifier).setPlayerMode('external');
      await expectLater(
        container
            .read(playbackProvider.notifier)
            .playLocalPath(
              path: 'network://storage/track.flac',
              title: 'Song',
              artist: 'Artist',
            ),
        throwsStateError,
      );
      expect(player.initializations, 0);
      expect(player.queue, isEmpty);
    },
  );
}
