import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';

import 'support/fixed_settings.dart';
import 'support/selection_actions.dart';

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();

  @override
  Future<void> removePhysicalFiles(Iterable<String> filePaths) async {}

  @override
  Future<void> removeItems(Iterable<String> ids) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();

  @override
  Future<void> removePhysicalFiles(Iterable<String> filePaths) async {}
}

/// Deletes every song it is asked to.
class _Leftovers implements SongLeftovers {
  final deleted = <String?>[];

  @override
  Future<bool> delete(String? source) async {
    deleted.add(source);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Bounded pumps: the selection bar and rows animate.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  // Both styles delete through the same page code; the Material bar keeps
  // Delete under More.
  testWidgets('songs deleted on a local album page leave its list', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final leftovers = _Leftovers();
    final tracks = [
      for (final number in [1, 2, 3])
        LocalLibraryItem(
          id: '$number',
          trackName: 'Song $number',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: '/music/Album/song-$number.flac',
          trackNumber: number,
          scannedAt: DateTime(2026),
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          localLibraryProvider.overrideWith(_Library.new),
          downloadHistoryProvider.overrideWith(_History.new),
          songLeftoversProvider.overrideWithValue(leftovers),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LocalAlbumScreen(
            albumName: 'Album',
            artistName: 'Artist',
            tracks: tracks,
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('3 tracks'), findsOneWidget);

    await tester.longPress(find.text('Song 2'));
    await _settle(tester);
    await tapSelectionAction(tester, 'Delete');
    await _settle(tester);
    await tester.tap(find.text('Delete').last);
    await _settle(tester);

    expect(leftovers.deleted, ['/music/Album/song-2.flac']);
    expect(find.text('Song 2'), findsNothing);
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.text('Song 3'), findsOneWidget);
    expect(find.text('2 tracks'), findsOneWidget);
  });
}
