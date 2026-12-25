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
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/screens/extension_collection_screens.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/services/artist_snapshot_store.dart';
import 'package:mornye/theme/mornye_theme.dart';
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
    return jsonEncode([
      if (name != 'Bea') {'id': 'id-$name', 'name': name},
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
        libraryBrowsePageLoaderProvider.overrideWithValue(
          (request) async => const LibraryBrowsePage([]),
        ),
        libraryArtistSongsProvider.overrideWith(
          (ref, artist) => switch (artist) {
            'Ana' || 'Bea' => [_song('a1'), _song('a2')],
            'Busy' => Completer<List<UnifiedLibraryItem>>().future,
            _ => const [],
          },
        ),
      ],
      child: MaterialApp(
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
    testWidgets('an artist in the Library asks before anything is looked up '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final asked = await _open(
        tester,
        mornye: mornye,
        onPressed: (context, _) => navigateToArtist(context, artistName: 'Ana'),
      );
      expect(find.text('Ana'), findsOneWidget);
      expect(find.text('In your Library'), findsOneWidget);
      expect(find.text('2 tracks'), findsOneWidget);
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
    final asked = await _open(
      tester,
      onPressed: (context, _) => navigateToArtist(context, artistName: 'Busy'),
    );
    expect(asked, ['Busy']);
    expect(find.byType(ExtensionArtistScreen), findsOneWidget);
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
