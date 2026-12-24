import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/settings_group.dart' show SettingsChoiceMark;

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _FailingCollections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  @override
  Future<String> createPlaylist(String name) async =>
      throw StateError('disk full');
}

class _RecordingCollections extends LibraryCollectionsNotifier {
  static final created = <String>[];

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  @override
  Future<String> createPlaylist(String name) async {
    created.add(name);
    throw StateError('stop here');
  }
}

const _track = Track(
  id: 'song',
  name: 'Song',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
);

Future<void> _open(
  WidgetTester tester, {
  required bool mornye,
  required Future<List<PlaylistPickerSummary>> Function() load,
  LibraryCollectionsNotifier Function()? collections,
  String? prefill,
}) async {
  final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        if (collections != null)
          libraryCollectionsProvider.overrideWith(collections),
        libraryPlaylistPickerSummariesProvider.overrideWith(
          (ref, request) => load(),
        ),
      ],
      child: MaterialApp(
        theme: theme,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () => showAddTracksToPlaylistSheet(context, ref, [
                _track,
              ], playlistNamePrefill: prefill),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mornye in [false, true]) {
    testWidgets('a failed load is not shown as no playlists ($mornye)', (
      tester,
    ) async {
      await _open(
        tester,
        mornye: mornye,
        load: () async => throw StateError('unreadable'),
      );
      expect(find.text("Couldn't load your playlists"), findsOneWidget);
      expect(find.text('No playlists yet'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no playlists says so ($mornye)', (tester) async {
      await _open(tester, mornye: mornye, load: () async => const []);
      expect(find.text('No playlists yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed new playlist says so in the sheet ($mornye)', (
      tester,
    ) async {
      await _open(
        tester,
        mornye: mornye,
        load: () async => const [],
        collections: _FailingCollections.new,
      );
      await tester.tap(find.text('Create playlist').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Evening');
      await tester.tap(find.text('Create').last);
      await tester.pumpAndSettle();
      // The sheet stays open and names the failure above Done.
      expect(find.text('Done'), findsOneWidget);
      expect(
        find.textContaining('disk full', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new playlist starts with the given name, which can still '
        'be changed ($mornye)', (tester) async {
      _RecordingCollections.created.clear();
      await _open(
        tester,
        mornye: mornye,
        load: () async => const [],
        collections: _RecordingCollections.new,
        prefill: albumPlaylistName(album: 'Album', artist: 'Artist'),
      );
      await tester.tap(find.text('Create playlist').last);
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, 'Artist - Album');

      await tester.enterText(
        find.byType(EditableText),
        'Artist - Album (live)',
      );
      await tester.tap(find.text('Create').last);
      await tester.pumpAndSettle();
      expect(_RecordingCollections.created, ['Artist - Album (live)']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a name to start from the field is empty ($mornye)', (
      tester,
    ) async {
      await _open(tester, mornye: mornye, load: () async => const []);
      await tester.tap(find.text('Create playlist').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Material phone marks each playlist with a check', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await _open(
      tester,
      mornye: false,
      load: () async => const [
        PlaylistPickerSummary(
          id: 'a',
          name: 'Morning run',
          trackCount: 4,
          containsAllRequestedTracks: false,
        ),
        PlaylistPickerSummary(
          id: 'b',
          name: 'Late night',
          trackCount: 2,
          containsAllRequestedTracks: true,
        ),
      ],
    );
    // The playlist that already holds the song keeps a still check; the
    // other shows its ring with the shared check waiting over it.
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
    final mark = find.byType(SettingsChoiceMark);
    expect(mark, findsOneWidget);
    expect(tester.widget<SettingsChoiceMark>(mark).selected, isFalse);
    // The title is the sheet title, not a list row.
    expect(
      find.ancestor(
        of: find.text('Add to playlist'),
        matching: find.byType(ListTile),
      ),
      findsNothing,
    );

    await tester.tap(find.text('Morning run'));
    await tester.pump();
    // The check is on its way in at once, then settles.
    expect(tester.widget<SettingsChoiceMark>(mark).selected, isTrue);
    expect(
      tester.widget<AnimatedOpacity>(
        find.descendant(of: mark, matching: find.byType(AnimatedOpacity)),
      ),
      isA<AnimatedOpacity>().having((fade) => fade.opacity, 'opacity', 1),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('Morning run')),
      isSemantics(isChecked: true, hasCheckedState: true),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material tablet shows the same title and checks', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1600, 2560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await _open(
      tester,
      mornye: false,
      load: () async => const [
        PlaylistPickerSummary(
          id: 'a',
          name: 'Morning run',
          trackCount: 4,
          containsAllRequestedTracks: false,
        ),
      ],
    );
    expect(find.byType(SettingsChoiceMark), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Add to playlist'),
        matching: find.byType(ListTile),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  test('an album\'s playlist name is its artist, then the album', () {
    expect(
      albumPlaylistName(album: 'Album', artist: 'Artist'),
      'Artist - Album',
    );
    expect(
      albumPlaylistName(album: ' Album ', artist: ' Artist '),
      'Artist - Album',
    );
    // No artist: the album alone, with no dash left over.
    expect(albumPlaylistName(album: 'Album'), 'Album');
    expect(albumPlaylistName(album: 'Album', artist: '  '), 'Album');
    // No album name: nothing to start from.
    expect(albumPlaylistName(album: '', artist: 'Artist'), isNull);
    expect(albumPlaylistName(album: '  '), isNull);
  });
}
