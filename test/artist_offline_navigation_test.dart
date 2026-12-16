import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

const _album = LibraryBrowseEntry(
  source: 'local',
  key: 'first album|ana',
  name: 'First Album',
  artist: 'Ana',
  samplePath: '',
  trackCount: 1,
);

final _song = UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: 'a1',
    trackName: 'Song a1',
    artistName: 'Ana',
    albumName: 'First Album',
    filePath: 'network://example/a1.flac',
    scannedAt: DateTime(2026, 11, 17),
    duration: 200,
  ),
);

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

/// A page with one button that asks for [credit]'s artist page. No catalog
/// is installed here, so every lookup comes back empty, as it does offline.
Future<void> _pump(
  WidgetTester tester,
  String credit, {
  bool libraryFallback = true,
  String? artistId,
  String? extensionId,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(listeningStatisticsEnabled: false),
          ),
        ),
        downloadHistoryProvider.overrideWith(_History.new),
        libraryBrowsePageLoaderProvider.overrideWithValue(
          (request) async => const LibraryBrowsePage([_album]),
        ),
        libraryArtistSongsProvider.overrideWith(
          (ref, artist) async => artist == 'Ana' ? [_song] : const [],
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => navigateToArtist(
                context,
                artistName: credit,
                artistId: artistId,
                extensionId: extensionId,
                libraryFallback: libraryFallback,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  // The saved page is looked for on disk, which the test clock cannot wait
  // for.
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('an artist no catalog answers for opens from the Library', (
    tester,
  ) async {
    await _pump(tester, 'Ana');
    final page = tester.widget<LibraryArtistScreen>(
      find.byType(LibraryArtistScreen),
    );
    expect(page.artist, 'Ana');
    expect(find.text('Artist information not available'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a credit of two names opens the one the Library has', (
    tester,
  ) async {
    await _pump(tester, 'Zed, Ana');
    final page = tester.widget<LibraryArtistScreen>(
      find.byType(LibraryArtistScreen),
    );
    expect(page.artist, 'Ana');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without a network a catalog artist opens from the Library', (
    tester,
  ) async {
    const connectivity = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(connectivity, (_) async => ['none']);
    addTearDown(() => messenger.setMockMethodCallHandler(connectivity, null));

    // Online, an artist with an ID opens the catalog page without a lookup.
    await _pump(tester, 'Ana', artistId: 'artist-1', extensionId: 'example');
    expect(find.byType(ArtistScreen), findsNothing);
    expect(find.byType(LibraryArtistScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an artist the Library does not have says so', (tester) async {
    await _pump(tester, 'Zed');
    expect(find.byType(LibraryArtistScreen), findsNothing);
    expect(find.text('Artist information not available'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the Library page itself asks for no Library page', (
    tester,
  ) async {
    await _pump(tester, 'Ana', libraryFallback: false);
    expect(find.byType(LibraryArtistScreen), findsNothing);
    expect(find.text('Artist information not available'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
