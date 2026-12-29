import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_track_files_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _Loved extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    loved: [
      for (var i = 0; i < 3; i++)
        CollectionTrackEntry(
          key: 'key-$i',
          track: Track(
            id: 'song-$i',
            name: 'Song $i',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 180,
          ),
          addedAt: DateTime.utc(2026),
        ),
    ],
    isLoaded: true,
  );
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Local extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  // Only the first song has a file.
  Future<void> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1280, 820)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryCollectionsProvider.overrideWith(_Loved.new),
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          localLibraryProvider.overrideWith(_Local.new),
          downloadHistoryProvider.overrideWith(_History.new),
          collectionTrackFilesProvider.overrideWith(
            (ref, request) async => [
              for (final track in request.tracks)
                if (track.id == 'song-0')
                  playableFromTrack(track, '/music/song-0.flac'),
            ],
          ),
          collectionTrackFlacCandidatesProvider.overrideWith(
            (ref, request) async => const [],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LibraryTracksFolderScreen(
            mode: LibraryTracksFolderMode.loved,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> menuOf(WidgetTester tester, String song) async {
    await tester.tapAt(
      tester.getCenter(find.text(song).last),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a loved song without a file offers its download, not details', (
    tester,
  ) async {
    await open(tester);
    await menuOf(tester, 'Song 1');
    expect(find.text('Download (1)'), findsOneWidget);
    expect(find.text('Show details'), findsNothing);
  });

  testWidgets('a loved song with a file offers its details', (tester) async {
    await open(tester);
    await menuOf(tester, 'Song 0');
    expect(find.text('Show details'), findsOneWidget);
    expect(find.textContaining('Download ('), findsNothing);
  });
}
