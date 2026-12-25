import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';

import 'support/tooltip_finder.dart';

const _track = Track(
  id: 'example-track',
  name: 'Example track',
  artistName: 'Example artist',
  albumName: 'Example album',
  duration: 180,
);

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      Extension.fromJson({
        'id': 'regional-catalog',
        'enabled': true,
        'capabilities': {
          'shareUrlTemplates': {
            'track': 'https://music.example.org/us/song/{id}',
          },
        },
      }),
    ],
  );
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _Collections extends LibraryCollectionsNotifier {
  List<PlaylistPickerSummary> _summaries = [];
  final additions = <String>[];
  final createdNames = <String>[];
  final pendingAdditions = <Completer<void>>[];
  final pendingToggles = <Completer<void>>[];

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  @override
  Future<bool> toggleLoved(Track track) async {
    if (pendingToggles.isNotEmpty) await pendingToggles.removeAt(0).future;
    state = state.copyWith(loved: [_entry(track)]);
    return true;
  }

  CollectionTrackEntry _entry(Track track) => CollectionTrackEntry(
    key: trackCollectionKey(track),
    track: track,
    addedAt: DateTime(2026),
  );

  @override
  Future<bool> toggleWishlist(Track track) async {
    if (pendingToggles.isNotEmpty) await pendingToggles.removeAt(0).future;
    state = state.copyWith(wishlist: [_entry(track)]);
    return true;
  }

  @override
  Future<String> createPlaylist(String name) async {
    createdNames.add(name);
    _summaries = [..._summaries, _playlist(name)];
    ref.invalidate(libraryPlaylistPickerSummariesProvider);
    return name;
  }

  @override
  Future<PlaylistAddBatchResult> addTracksToPlaylist(
    String playlistId,
    Iterable<Track> tracks, {
    bool preserveOccurrences = false,
  }) async {
    additions.add(playlistId);
    if (pendingAdditions.isNotEmpty) {
      await pendingAdditions.removeAt(0).future;
    }
    return PlaylistAddBatchResult(
      addedCount: tracks.length,
      alreadyInPlaylistCount: 0,
    );
  }
}

class _PopObserver extends NavigatorObserver {
  int pops = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pops++;
  }
}

VoidCallback? _doneAction(WidgetTester tester, bool mornye) => mornye
    ? tester.widget<AppActionButton>(find.byType(AppActionButton)).onPressed
    : tester.widget<ExpressiveButton>(find.byType(ExpressiveButton)).onPressed;

PlaylistPickerSummary _playlist(String name, {bool contains = false}) =>
    PlaylistPickerSummary(
      id: name,
      name: name,
      trackCount: 2,
      containsAllRequestedTracks: contains,
    );

Widget _app(
  Widget child,
  _Collections collections, {
  required Brightness brightness,
  bool mornye = true,
  double textScale = 1,
  List<NavigatorObserver> navigatorObservers = const [],
}) => ProviderScope(
  overrides: [
    extensionProvider.overrideWith(_Extensions.new),
    settingsProvider.overrideWith(_Settings.new),
    libraryCollectionsProvider.overrideWith(() => collections),
    libraryPlaylistPickerSummariesProvider.overrideWith(
      (ref, request) async => collections._summaries,
    ),
  ],
  child: MaterialApp(
    navigatorObservers: navigatorObservers,
    theme: mornye ? MornyeTheme.build(brightness) : ThemeData(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(body: child),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/InterVariable.ttf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  void testCopyLink(bool mornye, Track track, String origin, String url) {
    testWidgets('track menu copies the $origin link (Mornye: $mornye)', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        _app(
          TrackCollectionQuickActions(track: track),
          _Collections(),
          brightness: Brightness.light,
          mornye: mornye,
        ),
      );
      await tester.tap(find.byType(TrackCollectionQuickActions));
      await tester.pumpAndSettle();
      if (!mornye) {
        // Material keeps the copy choices one tap away.
        await tester.ensureVisible(find.text('Copy'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
      }
      final action = find.text('Copy Link');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(copied, url);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  const regionalPage =
      'https://music.example.org/gb/album/release/100?i=101&ls=1';
  final regionalSong = Track.fromBackendMap({
    'id': '101',
    'name': 'Example track',
    'album_id': '100',
    'external_urls': regionalPage,
  }, source: 'regional-catalog');
  final savedSong = _track.copyWith(id: '102', source: 'regional-catalog');
  for (final mornye in [true, false]) {
    testCopyLink(
      mornye,
      _track.copyWith(deezerId: '42'),
      'legacy',
      'https://www.deezer.com/track/42',
    );
    testCopyLink(
      mornye,
      Track.fromBackendMap({
        'id': 'song-1',
        'name': 'Example track',
        'external_urls': 'https://music.example.org/tracks/song-1',
      }, source: 'example-extension'),
      'catalog',
      'https://music.example.org/tracks/song-1',
    );
    testCopyLink(mornye, regionalSong, 'regional album track', regionalPage);
    testCopyLink(
      mornye,
      savedSong,
      'saved song',
      'https://music.example.org/us/song/102',
    );
  }

  testWidgets('Material track menu leads with actions and folds Copy', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      _app(
        const TrackCollectionQuickActions(track: _track),
        _Collections(),
        brightness: Brightness.dark,
        mornye: false,
      ),
    );
    await tester.tap(find.byType(TrackCollectionQuickActions));
    await tester.pumpAndSettle();

    for (final label in [
      'Download',
      'Love',
      'Playlist',
      'Wishlist',
      'Album',
      'Artist',
      'Copy',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Copy track name'), findsNothing);

    await tester.ensureVisible(find.text('Copy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    for (final label in [
      'Copy track name',
      'Copy artist',
      'Copy album',
      'Copy track and artist',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Copy album'));
    await tester.pumpAndSettle();
    expect(copied, 'Example album');
    // The choice closes the page and the menu.
    expect(find.text('Download'), findsNothing);
    expect(find.text('Copy artist'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (label, added) in [
    ('Add to Loved', 'Remove from Loved'),
    ('Add to Wishlist', 'Remove from Wishlist'),
  ]) {
    testWidgets('Material track menu shows a slow "$label" in place', (
      tester,
    ) async {
      final save = Completer<void>();
      final collections = _Collections()..pendingToggles.add(save);
      await tester.pumpWidget(
        _app(
          const TrackCollectionQuickActions(track: _track),
          collections,
          brightness: Brightness.light,
          mornye: false,
        ),
      );
      await tester.tap(find.byType(TrackCollectionQuickActions));
      await tester.pumpAndSettle();
      final action = findByTooltip(label);
      await tester.tap(action);
      // The menu stays, and turns the button only once it is saved.
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      save.complete();
      await tester.pumpAndSettle();
      expect(action, findsNothing);
      expect(findByTooltip(added), findsOneWidget);
      expect(
        tester.getSemantics(findByTooltip(added)),
        isSemantics(isToggled: true),
      );
      expect(find.textContaining('"Example track"'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('desktop track menu offers the link only when known', (
    tester,
  ) async {
    final labels = <String, List<String>>{};
    const linked = Track(
      id: 'deezer:42',
      name: 'Example track',
      artistName: 'Example artist',
      albumName: 'Example album',
      duration: 180,
    );
    await tester.pumpWidget(
      _app(
        Consumer(
          builder: (context, ref, _) {
            for (final track in [_track, linked, regionalSong, savedSong]) {
              labels[track.id] = [
                for (final group in trackOptionMenuGroups(context, ref, track))
                  for (final action in group) action.label,
              ];
            }
            return const SizedBox();
          },
        ),
        _Collections(),
        brightness: Brightness.light,
      ),
    );
    expect(labels['deezer:42'], contains('Copy Link'));
    expect(labels['101'], contains('Copy Link'));
    expect(labels['102'], contains('Copy Link'));
    expect(labels['example-track'], isNot(contains('Copy Link')));
  });

  testWidgets('track menu hides the link for an unknown service', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const TrackCollectionQuickActions(track: _track),
        _Collections(),
        brightness: Brightness.light,
      ),
    );
    await tester.tap(find.byIcon(CupertinoIcons.ellipsis));
    await tester.pumpAndSettle();
    expect(find.text('Copy Link'), findsNothing);
  });

  testWidgets('a pull down closes the Material track menu when rows scroll', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        const TrackCollectionQuickActions(track: _track),
        _Collections(),
        brightness: Brightness.light,
        mornye: false,
      ),
    );
    await tester.tap(find.byType(TrackCollectionQuickActions));
    await tester.pumpAndSettle();
    final rows = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(AppScrollableSheet),
        matching: find.byType(Scrollable),
      ),
    );

    // A drag up grows the sheet, the next one reaches the last row.
    await tester.drag(find.text('Download'), const Offset(0, -100));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Love'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(rows.position.pixels, greaterThan(0));
    expect(find.text('Copy').hitTestable(), findsOneWidget);
    // The rows are connected groups under the song, which stays put.
    expect(find.text('Example track').hitTestable(), findsOneWidget);

    await tester.drag(find.text('Copy'), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(rows.position.pixels, 0);
    await tester.drag(find.text('Download'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.byType(AppScrollableSheet), findsNothing);
  });

  testWidgets('a phone track menu gives a long title two lines and its mark', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const long = Track(
      id: 'example-track',
      name: 'An example track whose title runs past one line',
      artistName: 'Example artist',
      albumName: 'Example album',
      duration: 180,
      explicit: true,
    );
    await tester.pumpWidget(
      _app(
        const TrackCollectionQuickActions(track: long),
        _Collections(),
        brightness: Brightness.dark,
        mornye: false,
      ),
    );
    await tester.tap(find.byType(TrackCollectionQuickActions));
    await tester.pumpAndSettle();

    final header = find.byType(BottomSheet);
    final title = tester.widget<ExplicitTrackTitle>(
      find.descendant(of: header, matching: find.byType(ExplicitTrackTitle)),
    );
    expect(title.explicit, isTrue);
    expect(title.maxLines, 2);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('track menu reaches playlist creation in $brightness', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final collections = _Collections();
      await tester.pumpWidget(
        _app(
          const TrackCollectionQuickActions(track: _track),
          collections,
          brightness: brightness,
          textScale: 1.5,
        ),
      );
      await tester.tap(find.byIcon(CupertinoIcons.ellipsis));
      await tester.pumpAndSettle();
      expect(find.byType(MornyeGlassPanel), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      expect(find.byIcon(CupertinoIcons.doc_on_doc), findsNWidgets(2));

      await tester.ensureVisible(find.text('Add to playlist'));
      await tester.tap(find.text('Add to playlist'));
      await tester.pumpAndSettle();
      expect(find.text('No playlists yet'), findsOneWidget);
      expect(find.byType(MornyeGlassPanel), findsOneWidget);
      expect(find.text('Done').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Create playlist'));
      await tester.pumpAndSettle();
      expect(find.byType(AppAlertDialog), findsOneWidget);
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(collections.createdNames, isEmpty);
      await tester.enterText(find.byType(TextFormField), 'Evening music');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(collections.createdNames, ['Evening music']);
      expect(collections.additions, ['Evening music']);
      expect(find.byIcon(CupertinoIcons.checkmark_circle_fill), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(collections.additions, ['Evening music']);
      expect(find.text('Done'), findsNothing);
      // Only the confirmation is still on glass once the sheet has closed.
      final added = find.text('Added to "Evening music"');
      expect(added, findsOneWidget);
      expect(
        find.ancestor(of: added, matching: find.byType(MornyeGlassPanel)),
        findsOneWidget,
      );
      expect(find.byType(MornyeGlassPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [true, false]) {
    // Of the Material devices only a television still shows this picker.
    void onItsDevice() {
      debugAndroidTvOverride = !mornye;
      addTearDown(() => debugAndroidTvOverride = null);
    }

    testWidgets('picker submits and closes once (Mornye: $mornye)', (
      tester,
    ) async {
      onItsDevice();
      final addition = Completer<void>();
      final collections = _Collections()
        .._summaries = [_playlist('Road trip')]
        ..pendingAdditions.add(addition);
      final observer = _PopObserver();
      await tester.pumpWidget(
        _app(
          Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () =>
                  showAddTracksToPlaylistSheet(context, ref, [_track]),
              child: const Text('Open'),
            ),
          ),
          collections,
          brightness: Brightness.light,
          mornye: mornye,
          navigatorObservers: [observer],
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Road trip'));
      await tester.pump();
      final submit = _doneAction(tester, mornye)!;
      // A repeated callback can arrive before the disabled button is rebuilt.
      submit();
      submit();
      await tester.pump();
      expect(collections.additions, ['Road trip']);
      expect(_doneAction(tester, mornye), isNull);
      expect(observer.pops, 0);

      addition.complete();
      await tester.pump();
      // The route remains mounted while its closing animation runs.
      submit();
      await tester.pumpAndSettle();
      expect(collections.additions, ['Road trip']);
      expect(observer.pops, 1);
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('picker retains selections after failure (Mornye: $mornye)', (
      tester,
    ) async {
      onItsDevice();
      final firstAddition = Completer<void>()..complete();
      final secondAddition = Completer<void>();
      final collections = _Collections()
        .._summaries = [_playlist('Road trip'), _playlist('Evening music')]
        ..pendingAdditions.addAll([firstAddition, secondAddition]);
      final observer = _PopObserver();
      await tester.pumpWidget(
        _app(
          Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () =>
                  showAddTracksToPlaylistSheet(context, ref, [_track]),
              child: const Text('Open'),
            ),
          ),
          collections,
          brightness: Brightness.light,
          mornye: mornye,
          navigatorObservers: [observer],
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Road trip'));
      await tester.tap(find.text('Evening music'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pump();
      expect(collections.additions, ['Road trip', 'Evening music']);
      secondAddition.completeError(StateError('write failed'));
      await tester.pump();
      expect(observer.pops, 0);
      expect(_doneAction(tester, mornye), isNotNull);

      // Retrying keeps the failed selection and skips the persisted playlist.
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(collections.additions, [
        'Road trip',
        'Evening music',
        'Evening music',
      ]);
      expect(observer.pops, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('picker adds only new selections (Mornye: $mornye)', (
      tester,
    ) async {
      onItsDevice();
      final collections = _Collections()
        .._summaries = [
          _playlist('Already included', contains: true),
          _playlist('Road trip'),
          _playlist('Unselected playlist'),
        ];
      await tester.pumpWidget(
        _app(
          Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () =>
                  showAddTracksToPlaylistSheet(context, ref, [_track]),
              child: const Text('Open'),
            ),
          ),
          collections,
          brightness: Brightness.light,
          mornye: mornye,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Already included'));
      await tester.tap(find.text('Road trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(collections.additions, ['Road trip']);
      expect(tester.takeException(), isNull);
    });
  }
}
