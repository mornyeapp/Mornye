import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/player_track_navigation.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/screens/extension_collection_screens.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/services/artist_snapshot_store.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

UnifiedLibraryItem _song(String id) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: id,
    trackName: 'Song $id',
    artistName: 'Ana',
    albumName: 'First Album',
    filePath: 'network://example/$id.flac',
    scannedAt: DateTime(2026, 12, 25),
    duration: 200,
  ),
);

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      Extension.fromJson({
        'id': 'catalog',
        'name': 'Catalog',
        'enabled': true,
        'has_metadata_provider': true,
        'search_behavior': {'enabled': true},
      }),
    ],
    metadataProviderPriority: const ['catalog'],
  );

  @override
  Future<void> ensureInitialized() async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

const _playing = MediaItem(id: 'p1', title: 'Song', artist: 'Ana, Zed');

final _track = Track(
  id: 'song',
  name: 'Song',
  albumName: 'First Album',
  artistName: 'Guest',
  albumArtist: 'Ana',
  duration: 180,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Opens an artist from a page whose Library has two songs by Ana and by
/// Bea, and never answers for Busy. Returns the names looked up online; the
/// catalog does not know Bea.
Future<List<String>> _open(
  WidgetTester tester, {
  required void Function(BuildContext, WidgetRef) onPressed,
  bool mornye = false,
  void Function(String)? albumRead,
  Future<void>? reply,
  VoidCallback? onBusyClosed,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final asked = <String>[];
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(backend, (call) async {
    if (call.method != 'customSearchWithExtension') return null;
    final name = (call.arguments as Map)['query'] as String;
    asked.add(name);
    if (reply != null) await reply;
    return jsonEncode([
      if (name == 'First Album Ana') ...[
        {'id': 'namesake', 'name': 'First Album', 'artists': 'Anabel'},
        {
          'item_type': 'track',
          'id': 'song',
          'name': 'First Album',
          'album_id': 'release',
          'album_name': 'First Album',
          'artists': 'Guest',
          'album_artist': 'Ana',
        },
      ] else if (name == 'Second Record Ana' || name == 'Slow Record Ana')
        {'id': 'other', 'name': 'Unrelated release', 'artists': 'Ana'}
      else if (name == 'Second Record') ...[
        {'id': 'wrong', 'name': name, 'artists': 'Anabel'},
        {
          'item_type': '',
          'id': 'song',
          'name': 'Opening Song',
          'album_id': 'second',
          'album_name': name,
          'artists': 'Ana',
        },
      ] else if (name != 'Bea')
        {'id': 'id-$name', 'name': name},
    ]);
  });
  addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(listeningStatisticsEnabled: false),
          ),
        ),
        extensionProvider.overrideWith(_Extensions.new),
        downloadHistoryProvider.overrideWith(_History.new),
        playerCollectionTrackProvider.overrideWith((ref, item) => _track),
        libraryAlbumLookupProvider.overrideWithValue((key) async {
          albumRead?.call(key);
          if (key != 'first album|ana') return null;
          return const LibraryBrowseEntry(
            key: 'first album|ana',
            name: 'First Album',
            artist: 'Ana',
            source: 'downloaded',
            samplePath: '',
            trackCount: 2,
          );
        }),
        downloadedAlbumTracksProvider.overrideWith(
          (ref, request) async => const [],
        ),
        libraryBrowsePageLoaderProvider.overrideWithValue(
          (request) async => const LibraryBrowsePage([]),
        ),
        libraryArtistSongsProvider.overrideWith((ref, artist) {
          if (artist == 'Busy' && onBusyClosed != null) {
            ref.onCancel(onBusyClosed);
          }
          return switch (artist) {
            'Ana' || 'Bea' => [_song('a1'), _song('a2')],
            'Busy' => Completer<List<UnifiedLibraryItem>>().future,
            _ => const [],
          };
        }),
      ],
      child: MaterialApp(
        builder: (_, child) => AppScaffoldMessenger(child: child!),
        theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () => onPressed(context, ref),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await _settle(tester);
  return asked;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mornye in [false, true]) {
    testWidgets('Go to Album uses the saved album artist before looking online '
        '(mornye: $mornye)', (tester) async {
      final asked = await _open(
        tester,
        mornye: mornye,
        onPressed: (context, ref) => openPlayingAlbum(
          context,
          ref,
          mediaItem: _playing.copyWith(album: 'First Album', artist: 'Guest'),
          source: '/songs/one.flac',
        ),
      );
      expect(find.text('First Album'), findsOneWidget);
      expect(find.text('2 songs'), findsOneWidget);
      expect(find.text('Online'), findsOneWidget);
      expect(asked, isEmpty);
      await tester.tap(find.text('In your Library'));
      await _settle(tester);
      final page = tester.widget<DownloadedAlbumScreen>(
        find.byType(DownloadedAlbumScreen),
      );
      expect(page.artistName, 'Ana');
      expect(asked, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Online searches for the album only after the choice', (
    tester,
  ) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToTrackAlbum(context, _track),
    );
    expect(asked, isEmpty);
    await tester.tap(find.text('Online'));
    await _settle(tester);
    expect(asked, ['First Album Ana']);
    final page = tester.widget<ExtensionAlbumScreen>(
      find.byType(ExtensionAlbumScreen),
    );
    expect(page.albumId, 'release');
    expect(page.extensionId, 'catalog');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rapid taps on one album open a single question', (tester) async {
    final reads = <String>[];
    final asked = await _open(
      tester,
      albumRead: reads.add,
      onPressed: (context, _) {
        unawaited(navigateToTrackAlbum(context, _track));
        unawaited(navigateToTrackAlbum(context, _track));
      },
    );
    expect(find.text('Online'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await _settle(tester);
    expect(find.text('Online'), findsNothing);
    expect(reads, ['first album|ana']);
    await tester.tap(find.text('Open'));
    await _settle(tester);
    expect(find.text('Online'), findsOneWidget);
    expect(reads, ['first album|ana', 'first album|ana']);
    expect(asked, isEmpty);
  });

  testWidgets('a newer album tap supersedes a slow artist lookup', (
    tester,
  ) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) {
        unawaited(navigateToArtist(context, artistName: 'Busy'));
        unawaited(navigateToTrackAlbum(context, _track));
      },
    );
    expect(asked, isEmpty);
    expect(find.text('First Album'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await _settle(tester);
    expect(find.byType(ExtensionArtistScreen), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('leaving the page cancels a pending album question', (
    tester,
  ) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) {
        unawaited(navigateToTrackAlbum(context, _track));
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Other page')),
          ),
        );
      },
    );
    expect(find.text('Other page'), findsOneWidget);
    expect(find.text('Online'), findsNothing);
    expect(asked, isEmpty);
  });

  testWidgets('a late catalog reply cannot retry or cover the next choice', (
    tester,
  ) async {
    final reply = Completer<void>();
    var first = true;
    final asked = await _open(
      tester,
      reply: reply.future,
      onPressed: (context, _) {
        if (first) {
          first = false;
          unawaited(
            navigateToAlbum(
              context,
              albumName: 'Slow Record',
              artistName: 'Ana',
            ),
          );
          return;
        }
        unawaited(navigateToTrackAlbum(context, _track));
      },
    );
    expect(asked, ['Slow Record Ana']);
    await tester.tap(find.text('Open'));
    await _settle(tester);
    expect(find.text('Online'), findsOneWidget);
    reply.complete();
    await _settle(tester);
    expect(asked, ['Slow Record Ana']);
    expect(find.text('First Album'), findsOneWidget);
    expect(find.byType(ExtensionAlbumScreen), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await _settle(tester);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a player album still loading yields to the chosen artist', (
    tester,
  ) async {
    final asked = await _open(
      tester,
      onPressed: (context, ref) {
        unawaited(
          openPlayingAlbum(context, ref, mediaItem: _playing, source: ''),
        );
        unawaited(navigateToArtist(context, artistName: 'Ana'));
      },
    );
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('First Album'), findsNothing);
    expect(find.text('Online'), findsOneWidget);
    expect(asked, isEmpty);
  });

  testWidgets('a finished lookup leaves a newer message on screen', (
    tester,
  ) async {
    final reply = Completer<void>();
    final asked = await _open(
      tester,
      reply: reply.future,
      onPressed: (context, _) =>
          navigateToArtist(context, artistName: 'New Artist', askFirst: false),
    );
    expect(asked, ['New Artist']);
    final context = tester.element(find.text('Open'));
    showAppSnackBar(
      context,
      content: const Text('Download complete'),
      duration: const Duration(seconds: 8),
    );
    await _settle(tester);
    reply.complete();
    await _settle(tester);
    expect(find.byType(ExtensionArtistScreen), findsOneWidget);
    expect(find.text('Download complete'), findsOneWidget);
  });

  testWidgets('cancelling Go to Album opens neither source', (tester) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToTrackAlbum(context, _track),
    );
    expect(find.text('Online'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await _settle(tester);
    expect(find.text('Online'), findsNothing);
    expect(find.byType(DownloadedAlbumScreen), findsNothing);
    expect(find.byType(ExtensionAlbumScreen), findsNothing);
    expect(asked, isEmpty);
  });

  testWidgets('Go to Album retries by title before opening another release', (
    tester,
  ) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToAlbum(
        context,
        albumName: 'Second Record',
        artistName: 'Ana',
      ),
    );
    expect(asked, ['Second Record Ana', 'Second Record']);
    final page = tester.widget<ExtensionAlbumScreen>(
      find.byType(ExtensionAlbumScreen),
    );
    expect(page.albumId, 'second');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Go to Album opens the Library directly offline', (tester) async {
    const connectivity = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(connectivity, (_) async => ['none']);
    addTearDown(() => messenger.setMockMethodCallHandler(connectivity, null));
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToTrackAlbum(context, _track),
    );
    expect(find.text('Online'), findsNothing);
    expect(find.byType(DownloadedAlbumScreen), findsOneWidget);
    expect(asked, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a direct release link skips the album question', (tester) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToAlbum(
        context,
        albumName: 'First Album',
        artistName: 'Ana',
        albumId: 'direct',
        extensionId: 'catalog',
      ),
    );
    expect(find.text('Online'), findsNothing);
    expect(
      tester
          .widget<ExtensionAlbumScreen>(find.byType(ExtensionAlbumScreen))
          .albumId,
      'direct',
    );
    expect(asked, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  for (final mornye in [false, true]) {
    testWidgets('an artist in the Library asks before anything is looked up '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final asked = await _open(
        tester,
        mornye: mornye,
        onPressed: (context, _) => navigateToArtist(context, artistName: 'Ana'),
      );
      expect(find.text('Ana'), findsOneWidget);
      expect(find.text('In your Library'), findsOneWidget);
      expect(find.text('2 songs'), findsOneWidget);
      expect(find.text('Look up all albums and songs'), findsOneWidget);

      await tester.tap(find.text('In your Library'));
      await _settle(tester);
      expect(
        tester
            .widget<LibraryArtistScreen>(find.byType(LibraryArtistScreen))
            .artist,
        'Ana',
      );
      expect(asked, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Online looks the artist up', (tester) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToArtist(context, artistName: 'Ana'),
    );
    await tester.tap(find.text('Online'));
    await _settle(tester);
    expect(asked, ['Ana']);
    expect(
      tester
          .widget<ExtensionArtistScreen>(find.byType(ExtensionArtistScreen))
          .artistId,
      'id-Ana',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an online song of an artist in the Library asks too', (
    tester,
  ) async {
    await _open(
      tester,
      onPressed: (context, _) => navigateToArtist(
        context,
        artistName: 'Ana',
        artistId: 'known',
        extensionId: 'catalog',
      ),
    );
    expect(find.byType(ExtensionArtistScreen), findsNothing);
    await tester.tap(find.text('Online'));
    await _settle(tester);
    expect(
      tester
          .widget<ExtensionArtistScreen>(find.byType(ExtensionArtistScreen))
          .artistId,
      'known',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a link to the online page does not ask', (tester) async {
    await _open(
      tester,
      onPressed: (context, _) =>
          navigateToArtist(context, artistName: 'Ana', askFirst: false),
    );
    expect(find.text('In your Library'), findsNothing);
    expect(find.byType(ExtensionArtistScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an artist the Library does not have opens at once', (
    tester,
  ) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToArtist(context, artistName: 'Zed'),
    );
    expect(find.text('In your Library'), findsNothing);
    expect(asked, ['Zed']);
    expect(find.byType(ExtensionArtistScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closing the question opens nothing', (tester) async {
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToArtist(context, artistName: 'Ana'),
    );
    await tester.tapAt(const Offset(195, 40));
    await _settle(tester);
    expect(find.text('In your Library'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect(asked, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Online without an answer says so', (tester) async {
    await _open(
      tester,
      onPressed: (context, _) => navigateToArtist(context, artistName: 'Bea'),
    );
    await tester.tap(find.text('Online'));
    await _settle(tester);
    expect(find.byType(LibraryArtistScreen), findsNothing);
    expect(find.text('Artist information not available'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a Library that does not answer does not hold the artist up', (
    tester,
  ) async {
    var closed = false;
    final asked = await _open(
      tester,
      onBusyClosed: () => closed = true,
      onPressed: (context, _) => navigateToArtist(context, artistName: 'Busy'),
    );
    expect(asked, ['Busy']);
    expect(find.byType(ExtensionArtistScreen), findsOneWidget);
    expect(closed, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the player asks which artist of a shared song first', (
    tester,
  ) async {
    await _open(
      tester,
      onPressed: (context, ref) => openPlayingArtist(context, ref, _playing),
    );
    expect(find.text('Zed'), findsOneWidget);
    await tester.tap(find.text('Ana'));
    await _settle(tester);
    await tester.tap(find.text('In your Library'));
    await _settle(tester);
    expect(find.byType(LibraryArtistScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without a network the saved page is the other choice', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('artist_question');
    addTearDown(() => directory.deleteSync(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    const connectivity = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    messenger
      ..setMockMethodCallHandler(paths, (_) async => directory.path)
      ..setMockMethodCallHandler(connectivity, (_) async => ['none']);
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(paths, null)
        ..setMockMethodCallHandler(connectivity, null);
    });
    await tester.runAsync(
      () => ArtistSnapshotStore.instance.save(
        const ArtistSnapshot(artistId: 'saved', artistName: 'Ana', albums: []),
      ),
    );

    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToArtist(context, artistName: 'Ana'),
    );
    expect(find.text('The page as you last saw it'), findsOneWidget);
    await tester.tap(find.text('Online'));
    await _settle(tester);
    expect(
      tester.widget<ArtistScreen>(find.byType(ArtistScreen)).savedCopy,
      isTrue,
    );
    expect(asked, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
